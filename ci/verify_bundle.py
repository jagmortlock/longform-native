#!/usr/bin/env python3
"""Reject absent, mismatched or simulator-only embedded Watch companions.
Reads actual info plists and Mach-O headers (not only source target metadata).
Pure stdlib so the verifier is also unit-testable outside macOS.
"""
import argparse
import hashlib
import json
import os
import plistlib
import struct
from pathlib import Path

# Mach-O platform IDs (mach-o/loader.h).
IOS, WATCHOS = 2, 4
ARM, ARM64, ARM64_32 = 12, 0x0100000C, 0x0200000C
CPU_NAMES = {ARM: "arm", ARM64: "arm64", ARM64_32: "arm64_32"}
MH_EXECUTE, LC_BUILD_VERSION = 2, 0x32
LC_VERSION_MIN_IPHONEOS, LC_VERSION_MIN_WATCHOS = 0x25, 0x30

def require(ok, msg):
    if not ok:
        raise ValueError(msg)

def read_sha(path):
    with Path(path).open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

def slices(data):
    magic = data[:4]
    fat = {
        b"\xca\xfe\xba\xbe": (">", False),
        b"\xbe\xba\xfe\xca": ("<", False),
        b"\xca\xfe\xba\xbf": (">", True),
        b"\xbf\xba\xfe\xca": ("<", True),
    }
    if magic not in fat:
        return [data]
    endian, wide = fat[magic]
    n = struct.unpack_from(endian + "I", data, 4)[0]
    require(0 < n <= 32, "Invalid universal Mach-O architecture count")
    layout = endian + ("IIQQII" if wide else "IIIII")
    stride = struct.calcsize(layout)
    result = []
    for i in range(n):
        _, _, off, size, *_ = struct.unpack_from(layout, data, 8 + i * stride)
        require(size > 0 and off + size <= len(data), "Universal Mach-O slice out of bounds")
        result.append(data[off:off+size])
    return result

def version(n):
    return f"{n >> 16}.{(n >> 8) & 255}.{n & 255}"

def parse_binary(path, platform):
    result = []
    for data in slices(Path(path).read_bytes()):
        magic = data[:4]
        thin = {
            b"\xcf\xfa\xed\xfe": ("<", 32),
            b"\xfe\xed\xfa\xcf": (">", 32),
            b"\xce\xfa\xed\xfe": ("<", 28),
            b"\xfe\xed\xfa\xce": (">", 28),
        }
        require(magic in thin, f"{path}: Not a Mach-O binary")
        endian, header = thin[magic]
        require(len(data) >= header, f"{path}: truncated Mach-O header")
        cpu, _, file_type, ncmds, sizeofcmds, _ = struct.unpack_from(endian + "6I", data, 4)
        require(file_type == MH_EXECUTE, f"{path}: Binary is not an executable")
        allowed = {ARM64} if platform == IOS else {ARM, ARM64, ARM64_32}
        require(cpu in allowed, f"{path}: Non-device CPU architecture {cpu:#x}")
        limit = header + sizeofcmds
        require(limit <= len(data), f"{path}: invalid load-command size")
        off = header
        found = []
        for _ in range(ncmds):
            require(off + 8 <= limit, f"{path}: truncated load command")
            cmd, size = struct.unpack_from(endian + "II", data, off)
            require(size >= 8 and off + size <= limit, f"{path}: invalid load command")
            if cmd == LC_BUILD_VERSION:
                require(size >= 24, "Truncated LC_BUILD_VERSION")
                target, minimum, sdk, _ = struct.unpack_from(endian + "4I", data, off+8)
                found.append((target, minimum, sdk))
            elif cmd in (LC_VERSION_MIN_IPHONEOS, LC_VERSION_MIN_WATCHOS):
                require(size >= 16, "Truncated legacy version command")
                minimum, sdk = struct.unpack_from(endian + "II", data, off+8)
                found.append((IOS if cmd == LC_VERSION_MIN_IPHONEOS else WATCHOS, minimum, sdk))
            off += size
        require(off == limit, f"{path}: load commands don't match header")
        require(found and all(t == platform for t, _, _ in found),
                f"{path}: Wrong Mach-O platform; expected {platform}, found {found}")
        result.append({"architecture": CPU_NAMES[cpu], "platform": "iOS" if platform == IOS else "watchOS",
                       "minimum_os": version(found[0][1]), "sdk": version(found[0][2])})
    return result

def verify_app(path, platform, supported, expected_id, original_plan):
    path = Path(path)
    require(path.is_dir(), f"Missing app bundle: {path}")
    with (path / "Info.plist").open("rb") as f:
        info = plistlib.load(f)
    require(info.get("CFBundleIdentifier") == expected_id, f"Wrong bundle ID: {path}")
    require(info.get("CFBundlePackageType") == "APPL", f"Not an app package: {path}")
    require(info.get("CFBundleSupportedPlatforms") == [supported],
            f"{path}: Unexpected platform plist {info.get('CFBundleSupportedPlatforms')}")
    exe = info.get("CFBundleExecutable", "")
    require(bool(exe) and Path(exe).name == exe, f"{path}: missing or invalid executable")
    executable = path / exe
    require(executable.is_file() and os.access(executable, os.X_OK), f"Missing executable: {executable}")
    plan = path / "programme.json"
    require(plan.is_file(), f"Missing training programme in {path}")
    require(read_sha(plan) == original_plan, f"Wrong programme data in {path}")
    return info, {
        "bundle_id": info["CFBundleIdentifier"],
        "bundle_name": path.name,
        "version": info.get("CFBundleShortVersionString"),
        "build": info.get("CFBundleVersion"),
        "bundle_supported_platforms": info["CFBundleSupportedPlatforms"],
        "executable": exe,
        "executable_sha256": read_sha(executable),
        "mach_o": parse_binary(executable, platform),
        "programme_sha256": original_plan,
    }

def verify(phone, plan_path):
    phone = Path(phone)
    plan_sha = read_sha(plan_path)
    pi, pd = verify_app(phone, IOS, "iPhoneOS", "com.jagmorty.longform", plan_sha)
    watches = list((phone / "Watch").glob("*.app"))
    require(len(watches) == 1, f"Expected exactly one embedded watch app, found {len(watches)}")
    wi, wd = verify_app(watches[0], WATCHOS, "WatchOS", "com.jagmorty.longform.watchkitapp", plan_sha)
    require(wi.get("WKApplication") is True, "Watch bundle lacks WKApplication=true")
    require(wi.get("WKCompanionAppBundleIdentifier") == pi["CFBundleIdentifier"],
            "Watch companion identifier doesn't match the iPhone bundle")
    require(wd["bundle_id"].startswith(pd["bundle_id"] + "."), "Invalid Watch bundle ID prefix")
    require(wd["version"] == pd["version"] and wd["build"] == pd["build"],
            "Watch and iPhone bundle versions do not match")
    return {"iphone": pd, "watch": wd, "watch_embedded_path": "Watch/" + watches[0].name}

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("app", type=Path)
    parser.add_argument("--programme", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    options = parser.parse_args()
    try:
        info = verify(options.app, options.programme)
        options.output.write_text(json.dumps(info, indent=2) + "\n")
        print("PASS: iPhone and embedded Watch app physical-device Mach-O executables, bundle identifiers, versions and programme data")
    except (ValueError, OSError, plistlib.InvalidFileException, struct.error) as exc:
        raise SystemExit(f"Watch package verification failed: {exc}")
