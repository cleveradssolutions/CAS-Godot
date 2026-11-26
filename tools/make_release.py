#!/usr/bin/env python3
"""Packages the CAS.AI Godot plugin: build/CAS-Godot-<version>.zip.

Usage (after updater.py, Source/iOS/build.py and the Android AAR build):
    python3 tools/make_release.py [--refresh-ids]

The version comes from addons/cas_ai/plugin.cfg.
The default CAS iOS SDK version (cas_settings.gd) must be a stable CAS-iOS tag, see updater.py.
--refresh-ids downloads the current SKAdNetwork / AdAttributionKit lists from CAS-iOS into
addons/cas_ai/export/ios/ (the fallback used when the export has no network).

The zip contains the two folders a publisher copies into the Godot project:
    addons/cas_ai/        editor plugin, export plugins, GDScript API, Android AARs
    ios/plugins/cas_ai/   CASGodot.gdip, CASGodot.debug.xcframework, CASGodot.release.xcframework
"""

import argparse
import os
import re
import subprocess
import sys
import urllib.request
import zipfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
FOLDERS = ["addons/cas_ai", "ios/plugins/cas_ai"]
REQUIRED = [
    "ios/plugins/cas_ai/CASGodot.gdip",
    "ios/plugins/cas_ai/CASGodot.debug.xcframework/Info.plist",
    "ios/plugins/cas_ai/CASGodot.release.xcframework/Info.plist",
    "addons/cas_ai/bin/android/debug/CASGodot-debug.aar",
    "addons/cas_ai/bin/android/release/CASGodot-release.aar",
    "addons/cas_ai/LICENSE.md",
]
SKIPPED_NAMES = {".DS_Store"}
IDS_URL = "https://raw.githubusercontent.com/cleveradssolutions/CAS-iOS/master/AdNetworkIdentifiers/"
IDS_FILES = ["SKAdNetworkCompact.txt", "AdNetworkCompact.txt"]


def read(path):
    with open(os.path.join(ROOT, path)) as file:
        return file.read()


def refresh_ids():
    for name in IDS_FILES:
        with urllib.request.urlopen(IDS_URL + name, timeout=30) as response:
            text = response.read().decode()
        ids = [line.strip() for line in text.splitlines() if line.strip()]
        if not ids:
            sys.exit("Empty list: " + name)
        with open(os.path.join(ROOT, "addons/cas_ai/export/ios", name), "w") as file:
            file.write("\n".join(ids) + "\n")
        print("%s: %d ids" % (name, len(ids)))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--refresh-ids", action="store_true", help="update the identifier lists first")
    parser.add_argument("--allow-prerelease", action="store_true", help="allow a prerelease CAS SDK version")
    args = parser.parse_args()

    sdk_version = re.search(r'const IOS_SDK_VERSION := "([^"]+)"', read("addons/cas_ai/cas_settings.gd")).group(1)
    if "-" in sdk_version and not args.allow_prerelease:
        sys.exit("IOS_SDK_VERSION %s is a prerelease (use --allow-prerelease for a test build)" % sdk_version)
    subprocess.run([sys.executable, os.path.join(ROOT, "updater.py"), "--check"], check=True)

    version = re.search(r'^version="([^"]+)"', read("addons/cas_ai/plugin.cfg"), re.M).group(1)
    for path in REQUIRED:
        if not os.path.exists(os.path.join(ROOT, path)):
            sys.exit("Missing %s: build the native plugins first (see updater.py)" % path)
    if args.refresh_ids:
        refresh_ids()

    output = os.path.join(ROOT, "build", "CAS-Godot-%s.zip" % version)
    os.makedirs(os.path.dirname(output), exist_ok=True)
    count = 0
    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as archive:
        for folder in FOLDERS:
            for directory, _, files in os.walk(os.path.join(ROOT, folder)):
                for name in sorted(files):
                    if name in SKIPPED_NAMES:
                        continue
                    path = os.path.join(directory, name)
                    archive.write(path, os.path.relpath(path, ROOT))
                    count += 1
    print("%s: %d files" % (os.path.relpath(output, ROOT), count))


if __name__ == "__main__":
    main()