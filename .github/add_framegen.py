"""Add the frame generation library from the official 4.0 release; the Xcode project doesn't build it.
Usage: add_framegen.py LiveContainer.app [local release .ipa]
"""
import hashlib, io, os, shutil, sys, urllib.request, zipfile

URL = "https://github.com/huzaifahshahid71-ops/Strata/releases/download/v4.0.0/Strata-4.0+SideStore.ipa"
IPA_SHA256 = "8444f3e0736ce0f5b665ed0d188289e705f2deb6779b907143e1e519db0c1695"  # as in RELEASE.json

app = sys.argv[1]
if len(sys.argv) > 2:
    with open(sys.argv[2], "rb") as f:
        data = f.read()
else:
    with urllib.request.urlopen(URL, timeout=120) as response:
        data = response.read()
if hashlib.sha256(data).hexdigest() != IPA_SHA256:
    sys.exit("Release checksum mismatch")
library = zipfile.ZipFile(io.BytesIO(data)).read("Payload/LiveContainer.app/Frameworks/StrataFrameGen.dylib")
path = os.path.join(app, "Frameworks/StrataFrameGen.dylib")
with open(path, "wb") as f:
    f.write(library)
os.chmod(path, 0o755)
os.makedirs(os.path.join(app, "ThirdPartyLicenses"), exist_ok=True)
shutil.copyfile("Vendor/MetalFG/LICENSE", os.path.join(app, "ThirdPartyLicenses/MetalFG.txt"))
print("[framegen] added", len(library), "bytes")
