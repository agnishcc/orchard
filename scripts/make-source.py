#!/usr/bin/env python3
"""Write build/apps.json, the source that Feather and AltStore read.

usage: scripts/make-source.py <version> <build-number> <owner/repo>

Run it after scripts/build-ipa.sh, which makes the IPA it describes.
"""

import json
import plistlib
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path


def main() -> None:
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    version, build, repo = sys.argv[1:]
    root = Path(__file__).resolve().parent.parent
    ipa = root / "build" / f"Orchard-{version}.ipa"

    with zipfile.ZipFile(ipa) as archive:
        info = plistlib.loads(archive.read("Payload/Orchard.app/Info.plist"))
    if (info["CFBundleShortVersionString"], info["CFBundleVersion"]) != (version, build):
        sys.exit(f"{ipa.name} is not version {version} ({build})")

    entitlements = plistlib.loads((root / "Orchard" / "Orchard.entitlements").read_bytes())
    website = f"https://github.com/{repo}"
    icon = f"https://raw.githubusercontent.com/{repo}/main/docs/icon.png"
    source = {
        "name": "Orchard",
        "identifier": f"{info['CFBundleIdentifier']}.source",
        "subtitle": "Several small apps in one",
        "website": website,
        "iconURL": icon,
        "apps": [
            {
                "name": "Orchard",
                "bundleIdentifier": info["CFBundleIdentifier"],
                "developerName": repo.split("/")[0],
                "subtitle": "Several small apps in one",
                "localizedDescription": (
                    "Wattery tracks your water intake. BotQ reads bot inboxes and "
                    "sends them messages through channels. Emily tracks EMIs and "
                    "accounts. Ciggy logs cigarettes and spending on your iPhone. "
                    "AI Usage shows how much of your AI plan limits is used. "
                    "Wallet Leak keeps your cards encrypted behind Face ID."
                ),
                "iconURL": icon,
                "tintColor": "#D97706",
                "versions": [
                    {
                        "version": version,
                        "buildVersion": build,
                        "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                        "localizedDescription": f"See {website}/releases/tag/v{version}",
                        "downloadURL": f"{website}/releases/download/v{version}/{ipa.name}",
                        "size": ipa.stat().st_size,
                        "minOSVersion": info["MinimumOSVersion"],
                    }
                ],
                "appPermissions": {
                    "entitlements": sorted(entitlements),
                    "privacy": {k: v for k, v in sorted(info.items()) if k.endswith("UsageDescription")},
                },
            }
        ],
        "news": [],
    }
    output = root / "build" / "apps.json"
    output.write_text(json.dumps(source, indent=2) + "\n")
    print(output)


if __name__ == "__main__":
    main()
