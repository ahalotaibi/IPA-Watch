"""Create a one-app QA manifest from an already-signed IPA; does not upload or sign."""
import argparse
import hashlib
from pathlib import Path
import plistlib
from urllib.parse import urlsplit
from zipfile import ZipFile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("signed_ipa", type=Path)
parser.add_argument("base_https", help="Private HTTPS folder for both the IPA and the manifest")
parser.add_argument("output", type=Path)
args = parser.parse_args()
assert args.output.suffix.lower() == ".plist", "Output must use .plist"
base = urlsplit(args.base_https)
assert base.scheme == "https" and base.hostname and not (
    base.username or base.password or base.query or base.fragment
), "Use a private HTTPS folder without credentials in the URL."
with ZipFile(args.signed_ipa) as ipa:
    assert ipa.testzip() is None, "Damaged IPA"
    plists = [name for name in ipa.namelist()
              if len(name.split("/")) == 3 and name.startswith("Payload/") and name.endswith(".app/Info.plist")]
    assert len(plists) == 1, "Expected one iPhone application."
    app_root = plists[0].rsplit("/", 1)[0]
    assert f"{app_root}/_CodeSignature/CodeResources" in ipa.namelist(), "Signed resources not present."
    assert f"{app_root}/embedded.mobileprovision" in ipa.namelist(), "Provisioning profile not embedded."
    info = plistlib.loads(ipa.read(plists[0]))
    assert info.get("CFBundleIdentifier") == "org.ipawatch.app", "Wrong app"
    assert info.get("CFBundleShortVersionString") == "1.3.1" and info.get("CFBundleVersion") == "64", "Wrong test version"
name = "IPA-Watch-1.3.1-build-64-signed.ipa"
assert args.signed_ipa.name == name, f"Name the verified signed export {name}"
package = args.base_https.rstrip("/") + "/" + name
manifest = {"items": [{"assets": [{"kind": "software-package", "url": package}],
                       "metadata": {"bundle-identifier": "org.ipawatch.app", "bundle-version": "64",
                                    "kind": "software", "title": "IPA Watch"}}]}
with args.output.open("xb") as target:
    plistlib.dump(manifest, target, fmt=plistlib.FMT_XML)
print("Created manifest; only iOS can confirm that the certificate and profile authorize this update.")
print("SHA-256: " + hashlib.sha256(args.signed_ipa.read_bytes()).hexdigest())
