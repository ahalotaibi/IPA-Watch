"""Export app metadata from one trusted USB-connected iPhone or iPad."""
import argparse
import json
import plistlib
import re
import subprocess
from pathlib import Path


BUNDLE_ID = re.compile(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+")
ATTRIBUTES = ("CFBundleIdentifier", "CFBundleDisplayName", "CFBundleName",
              "CFBundleShortVersionString", "CFBundleVersion")


def export_apps(apps):
    if not isinstance(apps, list):
        raise ValueError("The device did not return an application list.")
    result = {}
    for app in apps:
        if not isinstance(app, dict):
            continue
        bundle_id = app.get("CFBundleIdentifier")
        if not isinstance(bundle_id, str) or not BUNDLE_ID.fullmatch(bundle_id):
            continue
        entry = {"bundleIdentifier": bundle_id}
        name = app.get("CFBundleDisplayName") or app.get("CFBundleName")
        if isinstance(name, str) and name.strip():
            entry["name"] = name.strip()
        for attribute, key in (("CFBundleShortVersionString", "installedVersion"),
                               ("CFBundleVersion", "installedBuildVersion")):
            value = app.get(attribute)
            if isinstance(value, str) and value.strip():
                entry[key] = value.strip()
        result.setdefault(bundle_id.lower(), entry)
    if not result:
        raise ValueError("The device returned no user apps with valid bundle identifiers.")
    return {"installedApps": sorted(result.values(), key=lambda item: item.get("name", item["bundleIdentifier"]).casefold())}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tool", default="ideviceinstaller", help="Path to ideviceinstaller")
    parser.add_argument("--udid", help="Select a device when more than one iPhone or iPad is connected")
    parser.add_argument("--output", type=Path, default=Path("IPA-Watch-installed-apps.json"))
    args = parser.parse_args()

    command = [args.tool]
    if args.udid:
        command += ["--udid", args.udid]
    try:
        help_text = subprocess.run([args.tool, "--help"], capture_output=True, timeout=10)
        if b"--list-apps" in help_text.stdout + help_text.stderr:
            command += ["--list-apps", "-o", "list_user", "-o", "xml"]
        else:
            command += ["list", "--user", "--xml"]
            for attribute in ATTRIBUTES:
                command += ["-a", attribute]
        scan = subprocess.run(command, capture_output=True, check=True, timeout=45)
        document = export_apps(plistlib.loads(scan.stdout))
        with args.output.open("x", encoding="utf-8") as destination:
            json.dump(document, destination, ensure_ascii=False, indent=2)
            destination.write("\n")
    except FileNotFoundError:
        parser.exit(1, "ideviceinstaller was not found, or the output directory does not exist.\n")
    except FileExistsError:
        parser.exit(1, "The output file already exists. Choose a different --output path.\n")
    except (subprocess.SubprocessError, plistlib.InvalidFileException):
        parser.exit(1, "Unable to read the device. Connect and unlock it, accept the Trust prompt, and confirm ideviceinstaller can read the phone.\n")
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Exported {len(document['installedApps'])} apps to {args.output}")


if __name__ == "__main__":
    main()
