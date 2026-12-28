from pathlib import Path
import json, re, plistlib, xml.etree.ElementTree as ET
p=Path(__file__).resolve().parent.parent
plan=json.loads((p/'Resources/programme.json').read_text())
assert len(plan['days'])==4 and len(plan['weeks'])==8
assert [w['week'] for w in plan['weeks']]==list(range(1,9))
assert plan['weeks'][-1]['clusters']==0
forms=plan['formDemos'];count=0
for day in plan['days']:
 assert len(day['exercises'])==len({e['id'] for e in day['exercises']})
 for ex in day['exercises']:
  for variant in ex.get('options',[ex['name']]):
   key='deficit-pushup' if variant=='Deficit push-up' else 'db-rdl' if variant=='DB Romanian deadlift' else ex['id']
   demo=forms[key]
   assert re.fullmatch(r'[A-Za-z0-9_-]{11}',demo['video'])
   assert all(demo[k].strip() for k in ['setup','stretch','finish','avoid'])
   count+=1
assert count==29 and len(forms)==24
project=(p/'Longform.xcodeproj/project.pbxproj').read_text()
for path in re.findall(r'path = "((?:Shared|iPhone|Watch|Resources)/[^"]+)";',project):
 assert (p/path).exists(),path
assert project.count('isa = "PBXNativeTarget"')==2
assert 'Embed Watch Content' in project and 'SDKROOT = "watchos"' in project
assert 'SDKROOT = "iphoneos"' in project
assert 'WATCHOS_DEPLOYMENT_TARGET = "10.0"' in project
assert 'IPHONEOS_DEPLOYMENT_TARGET = "17.0"' in project
assert 'INFOPLIST_FILE = "Watch/Info.plist"' in project
watch=plistlib.loads((p/'Watch/Info.plist').read_bytes())
assert watch['WKApplication'] is True and watch['WKCompanionAppBundleIdentifier']=='com.jagmorty.longform'
ids=set(re.findall(r'^\s*([A-F0-9]{24}) = \{',project,re.M))
assert len(ids)==47
for ident in re.findall(r'"([A-F0-9]{24})"',project):
 assert ident in ids, 'unresolved reference '+ident
for scheme in (p/'Longform.xcodeproj/xcshareddata/xcschemes').glob('*.xcscheme'):
 root=ET.parse(scheme).getroot()
 for ref in root.iter('BuildableReference'): assert ref.attrib['BlueprintIdentifier'] in ids
for folder in ['iPhone','Watch']:
 icon=p/folder/'Assets.xcassets/AppIcon.appiconset'
 j=json.loads((icon/'Contents.json').read_text())
 assert (icon/j['images'][0]['filename']).is_file()
print('PASS: 4 days / 8 weeks, 29 variants / 24 form demos, project paths, 47 object references, application metadata, schemes, icons')
