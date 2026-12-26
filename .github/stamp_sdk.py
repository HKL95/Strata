"""Set the SDK version recorded in Strata's own binaries, keeping their entitlements.

iOS 27 hands an external display scene to every app whose main binary was built with an older SDK. Apps
opened inside Strata then receive one they never asked for. The 4.0 release was built with SDK 27.2.
Usage: stamp_sdk.py LiveContainer.app 27.2
"""
import os, plistlib, shutil, struct, subprocess, sys, tempfile

BINARIES = [
    "LiveContainer",
    "PlugIns/LiveProcess.appex/LiveProcess",
    "PlugIns/ShareExtension.appex/ShareExtension",
    "PlugIns/JITHelper.appex/ShareExtension",
    "Frameworks/TweakLoader.dylib",
    "Frameworks/StrataFrameGen.dylib",
    "Frameworks/SideStoreSupport.framework/SideStoreSupport",
    "Frameworks/LiveContainerShared.framework/LiveContainerShared",
    "Frameworks/LiveContainerSwiftUI.framework/LiveContainerSwiftUI",
]
LC_CODE_SIGNATURE, LC_BUILD_VERSION, MH_MAGIC_64, PLATFORM_IOS = 0x1D, 0x32, 0xFEEDFACF, 2


def stamp(data, sdk):
    """Patch a thin 64-bit Mach-O in place. Returns (old sdk, has a signature)."""
    if struct.unpack_from("<I", data)[0] != MH_MAGIC_64:
        raise ValueError("not a thin 64-bit Mach-O")
    old, signed, offset = None, False, 32
    for _ in range(struct.unpack_from("<I", data, 16)[0]):
        command, size = struct.unpack_from("<II", data, offset)
        if command == LC_BUILD_VERSION and struct.unpack_from("<I", data, offset + 8)[0] == PLATFORM_IOS:
            old = struct.unpack_from("<I", data, offset + 16)[0]
            struct.pack_into("<I", data, offset + 16, sdk)
        elif command == LC_CODE_SIGNATURE:
            signed = True
        offset += size
    if old is None:
        raise ValueError("no iOS build version")
    return old, signed


def entitlements(path):
    out = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", path], check=True, capture_output=True).stdout
    return plistlib.loads(out) if out.strip() else {}


def main(app, version):
    major, minor = map(int, version.split("."))
    sdk = major << 16 | minor << 8
    for name in BINARIES:
        path = os.path.join(app, name)
        with open(path, "rb") as f:
            data = bytearray(f.read())
        old, signed = stamp(data, sdk)
        with tempfile.TemporaryDirectory() as folder:
            # Signed outside the bundle, so codesign handles only this file.
            copy = os.path.join(folder, os.path.basename(path))
            before = entitlements(path) if signed else None
            with open(copy, "wb") as f:
                f.write(data)
            if signed:
                subprocess.run(["codesign", "-f", "-s", "-", "--preserve-metadata=identifier,entitlements", copy], check=True)
                if entitlements(copy) != before:
                    sys.exit(f"{name}: entitlements changed while signing")
            shutil.copyfile(copy, path)
        with open(path, "rb") as f:
            now = stamp(bytearray(f.read()), sdk)[0]
        if now != sdk:
            sys.exit(f"{name}: SDK is still {now:#x}")
        print(f"[sdk] {name}: {old >> 16}.{old >> 8 & 255} -> {version}, signed={signed}, entitlements={len(before or {})}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
