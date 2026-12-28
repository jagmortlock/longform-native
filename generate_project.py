"""Offline deterministic generator for the two-target Xcode project."""
from pathlib import Path
import hashlib, json
from xml.etree.ElementTree import Element, SubElement, tostring
p=Path(__file__).parent
objects={}
def ref(n): return hashlib.sha1(n.encode()).hexdigest()[:24].upper()
def add(n, isa, **fields):
    i=ref(n); objects[i]={'isa':isa,**fields}; return i
def ref_file(n,path,kind,source='<group>'):
    return add(n,'PBXFileReference',lastKnownFileType=kind,path=path,sourceTree=source)
def build(n,f,**kw): return add(n,'PBXBuildFile',fileRef=f,**kw)
files={}
for path in ['Shared/Models.swift','Shared/Store.swift','Shared/Theme.swift','iPhone/LongformPhone.swift','Watch/LongformWatch.swift','Resources/programme.json','iPhone/Assets.xcassets','Watch/Assets.xcassets','Watch/Info.plist']:
    suffix=Path(path).suffix
    files[path]=ref_file('file:'+path,path,{'.swift':'sourcecode.swift','.json':'text.json','.xcassets':'folder.assetcatalog','.plist':'text.plist.xml'}[suffix],'SOURCE_ROOT')
prod_ios=add('prod_ios','PBXFileReference',explicitFileType='wrapper.application',includeInIndex=0,path='Longform.app',sourceTree='BUILT_PRODUCTS_DIR')
prod_watch=add('prod_watch','PBXFileReference',explicitFileType='wrapper.application',includeInIndex=0,path='Longform Watch.app',sourceTree='BUILT_PRODUCTS_DIR')
products=add('products','PBXGroup',children=[prod_ios,prod_watch],name='Products',sourceTree='<group>')
main=add('main','PBXGroup',children=[*files.values(),products],sourceTree='<group>')
def configs(n,settings):
    cs=[]
    for config in ['Debug','Release']:
        st=dict(settings)
        if n=='project':
            st.update({'SWIFT_OPTIMIZATION_LEVEL':'-Onone' if config=='Debug' else '-O','DEBUG_INFORMATION_FORMAT':'dwarf' if config=='Debug' else 'dwarf-with-dsym','SWIFT_ACTIVE_COMPILATION_CONDITIONS':'DEBUG' if config=='Debug' else ''})
        cs.append(add(n+'_'+config,'XCBuildConfiguration',buildSettings=st,name=config))
    return add(n+'_configs','XCConfigurationList',buildConfigurations=cs,defaultConfigurationIsVisible=0,defaultConfigurationName='Release')
project_config=configs('project',{'SWIFT_VERSION':'5.0','CLANG_ENABLE_MODULES':'YES','ENABLE_USER_SCRIPT_SANDBOXING':'YES','DEVELOPMENT_LANGUAGE':'en','GCC_C_LANGUAGE_STANDARD':'gnu17'})
shared=['Shared/Models.swift','Shared/Store.swift','Shared/Theme.swift']
targets=[]
for mode,srcs,prod,name in [('phone',shared+['iPhone/LongformPhone.swift'],prod_ios,'Longform'),('watch',shared+['Watch/LongformWatch.swift'],prod_watch,'Longform Watch')]:
    sources=add(mode+'_sources','PBXSourcesBuildPhase',buildActionMask=2147483647,files=[build(mode+'src'+f,files[f]) for f in srcs],runOnlyForDeploymentPostprocessing=0)
    rs=['Resources/programme.json','iPhone/Assets.xcassets' if mode=='phone' else 'Watch/Assets.xcassets']
    resources=add(mode+'_resources','PBXResourcesBuildPhase',buildActionMask=2147483647,files=[build(mode+'res'+f,files[f]) for f in rs],runOnlyForDeploymentPostprocessing=0)
    frameworks=add(mode+'_frameworks','PBXFrameworksBuildPhase',buildActionMask=2147483647,files=[],runOnlyForDeploymentPostprocessing=0)
    isphone=mode=='phone'
    base={'ASSETCATALOG_COMPILER_APPICON_NAME':'AppIcon','CODE_SIGN_STYLE':'Automatic','CURRENT_PROJECT_VERSION':'1','MARKETING_VERSION':'0.1.0','PRODUCT_NAME':name,'PRODUCT_BUNDLE_IDENTIFIER':'com.jagmorty.longform' if isphone else 'com.jagmorty.longform.watchkitapp','GENERATE_INFOPLIST_FILE':'YES','INFOPLIST_KEY_CFBundleDisplayName':'Longform','SDKROOT':'iphoneos' if isphone else 'watchos','TARGETED_DEVICE_FAMILY':'1,2' if isphone else '4','SUPPORTED_PLATFORMS':'iphoneos iphonesimulator' if isphone else 'watchos watchsimulator','SWIFT_EMIT_LOC_STRINGS':'YES'}
    if isphone:
        base.update({'IPHONEOS_DEPLOYMENT_TARGET':'17.0','INFOPLIST_KEY_UILaunchScreen_Generation':'YES','INFOPLIST_KEY_UIApplicationSceneManifest_Generation':'YES','INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone':'UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight','INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad':'UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight','LD_RUNPATH_SEARCH_PATHS':'$(inherited) @executable_path/Frameworks'})
        embed=add('embedwatch','PBXCopyFilesBuildPhase',buildActionMask=2147483647,dstPath='$(CONTENTS_FOLDER_PATH)/Watch',dstSubfolderSpec=16,files=[build('embeddedwatch',prod_watch,settings={'ATTRIBUTES':['RemoveHeadersOnCopy']})],name='Embed Watch Content',runOnlyForDeploymentPostprocessing=0)
        proxy=add('watch_proxy','PBXContainerItemProxy',containerPortal=ref('project'),proxyType=1,remoteGlobalIDString=ref('watch_target'),remoteInfo='Longform Watch')
        dep=add('watch_dependency','PBXTargetDependency',target=ref('watch_target'),targetProxy=proxy)
        phases=[sources,frameworks,resources,embed]; deps=[dep]
    else:
        base.update({'WATCHOS_DEPLOYMENT_TARGET':'10.0','INFOPLIST_FILE':'Watch/Info.plist','SKIP_INSTALL':'YES','LD_RUNPATH_SEARCH_PATHS':'$(inherited) @executable_path/Frameworks'})
        phases=[sources,frameworks,resources];deps=[]
    targets.append(add(mode+'_target','PBXNativeTarget',buildConfigurationList=configs(mode,base),buildPhases=phases,buildRules=[],dependencies=deps,name=name,productName=name,productReference=prod,productType='com.apple.product-type.application'))
project=add('project','PBXProject',attributes={'BuildIndependentTargetsInParallel':'YES','LastSwiftUpdateCheck':'1600','LastUpgradeCheck':'1600','TargetAttributes':{t:{'CreatedOnToolsVersion':'16.0'} for t in targets}},buildConfigurationList=project_config,compatibilityVersion='Xcode 14.0',developmentRegion='en',hasScannedForEncodings=0,knownRegions=['en','Base'],mainGroup=main,productRefGroup=products,projectDirPath='',projectRoot='',targets=targets)
def encode(val,level=0):
    indent='\t'*level
    if isinstance(val,dict): return '{\n'+''.join(indent+'\t'+key+' = '+encode(v,level+1)+';\n' for key,v in val.items())+indent+'}'
    if isinstance(val,list): return '(\n'+''.join(indent+'\t'+encode(x,level+1)+',\n' for x in val)+indent+')'
    if isinstance(val,int): return str(val)
    return json.dumps(val,ensure_ascii=False)
out={'archiveVersion':1,'classes':{},'objectVersion':56,'objects':objects,'rootObject':project}
(p/'Longform.xcodeproj/project.pbxproj').write_text('// !$*UTF8*$!\n'+encode(out)+'\n')
for target,name,product in zip(targets,['Longform','Longform Watch'],['Longform.app','Longform Watch.app']):
    root=Element('Scheme',LastUpgradeVersion='1600',version='1.7')
    action=SubElement(root,'BuildAction',parallelizeBuildables='YES',buildImplicitDependencies='YES')
    entries=SubElement(action,'BuildActionEntries')
    ent=SubElement(entries,'BuildActionEntry',buildForTesting='YES',buildForRunning='YES',buildForProfiling='YES',buildForArchiving='YES',buildForAnalyzing='YES')
    attrs={'BuildableIdentifier':'primary','BlueprintIdentifier':target,'BuildableName':product,'BlueprintName':name,'ReferencedContainer':'container:Longform.xcodeproj'}
    SubElement(ent,'BuildableReference',attrs)
    SubElement(root,'TestAction',buildConfiguration='Debug',selectedDebuggerIdentifier='Xcode.DebuggerFoundation.Debugger.LLDB',selectedLauncherIdentifier='Xcode.DebuggerFoundation.Launcher.LLDB',shouldUseLaunchSchemeArgsEnv='YES')
    launch=SubElement(root,'LaunchAction',buildConfiguration='Debug',selectedDebuggerIdentifier='Xcode.DebuggerFoundation.Debugger.LLDB',selectedLauncherIdentifier='Xcode.DebuggerFoundation.Launcher.LLDB',launchStyle='0',useCustomWorkingDirectory='NO',ignoresPersistentStateOnLaunch='NO',debugDocumentVersioning='YES',allowLocationSimulation='YES')
    runnable=SubElement(launch,'BuildableProductRunnable',runnableDebuggingMode='0');SubElement(runnable,'BuildableReference',attrs)
    profile=SubElement(root,'ProfileAction',buildConfiguration='Release',shouldUseLaunchSchemeArgsEnv='YES',savedToolIdentifier='',useCustomWorkingDirectory='NO',debugDocumentVersioning='YES')
    runnable=SubElement(profile,'BuildableProductRunnable',runnableDebuggingMode='0');SubElement(runnable,'BuildableReference',attrs)
    SubElement(root,'AnalyzeAction',buildConfiguration='Debug')
    SubElement(root,'ArchiveAction',buildConfiguration='Release',revealArchiveInOrganizer='YES')
    (p/f'Longform.xcodeproj/xcshareddata/xcschemes/{name}.xcscheme').write_bytes(b'<?xml version="1.0" encoding="UTF-8"?>\n'+tostring(root))
print('Generated',len(objects),'Xcode objects and two shared schemes')
