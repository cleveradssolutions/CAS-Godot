import argparse
import os
import re
import sys
import urllib.request

_PLUGIN_VERSION = "4.8.3"
_CAS_VERSION = "4.8.3"

# Plugin publishing flow (from the project root):
# $ python3 updater.py
# $ python3 Source/iOS/build.py
# $ cd Source/Android && ./gradlew installDebugAar installReleaseAar && cd ../..
# $ godot --headless --path . --script res://tests/test_gdscript_api.gd
# [device test: example project on iOS and Android]
# $ python3 tools/make_release.py
# $ git commit -am "Release <version>" && git tag <version> && git push origin HEAD --tags
# [GitHub release <version>: release notes, attach build/CAS-Godot-<version>.zip]
# https://github.com/cleveradssolutions/CAS-Godot/releases

_ROOT = os.path.dirname(os.path.abspath(__file__))
_PACKAGE_URL = "https://raw.githubusercontent.com/cleveradssolutions/CAS-iOS/%s/Package.swift"


def update_version_in_file(file_path, prefix, suffix):
    path = os.path.join(_ROOT, file_path)
    with open(path, 'r', encoding='utf-8') as file:
        lines = file.readlines()

    success = False
    with open(path, 'w', encoding='utf-8') as file:
        for line in lines:
            if line.startswith(prefix):
                file.write(prefix + suffix + '\n')
                success = True
            else:
                file.write(line)

    if success:
        print("Updated " + file_path)
    else:
        raise RuntimeError(f"Prefix {prefix} not found in file: {file_path}")


def update_plugin_version():
    update_version_in_file(
        os.path.join('addons', 'cas_ai', 'plugin.cfg'),
        'version="',
        _PLUGIN_VERSION + '"'
    )


def update_cas_sdk_version_ios():
    update_version_in_file(
        os.path.join('addons', 'cas_ai', 'cas_settings.gd'),
        'const IOS_SDK_VERSION := "',
        _CAS_VERSION + '"'
    )


def update_cas_sdk_version_android():
    update_version_in_file(
        os.path.join('addons', 'cas_ai', 'cas_settings.gd'),
        'const ANDROID_SDK_VERSION := "',
        _CAS_VERSION + '"'
    )
    update_version_in_file(
        os.path.join('Source', 'Android', 'build.gradle.kts'),
        'val casSdkVersion = "',
        _CAS_VERSION + '"'
    )


def check_cas_sdk_ios():
    """The iOS export resolves the exact CAS-iOS tag: it must exist and have the products the plugin uses."""
    with open(os.path.join(_ROOT, 'addons', 'cas_ai', 'cas_settings.gd'), encoding='utf-8') as file:
        settings = file.read()
    products = re.findall(r'"([A-Za-z]+Solutions)"', settings)
    products.append(re.search(r'const IOS_BASE_PRODUCT := "([^"]+)"', settings).group(1))
    try:
        with urllib.request.urlopen(_PACKAGE_URL % _CAS_VERSION, timeout=30) as response:
            package = response.read().decode()
    except Exception as error:
        raise RuntimeError(f"CAS-iOS {_CAS_VERSION}: cannot read Package.swift ({error})")
    missing = [name for name in products if '"%s"' % name not in package]
    if missing:
        raise RuntimeError(f"CAS-iOS {_CAS_VERSION} Package.swift has no products: {', '.join(missing)}")
    print(f"CAS-iOS {_CAS_VERSION}: Package.swift OK")


def main():
    parser = argparse.ArgumentParser(description="Updates the plugin and CAS SDK versions.")
    parser.add_argument('--check', action='store_true', help="only check the CAS-iOS tag, change nothing")
    args = parser.parse_args()

    if "-" in _CAS_VERSION:
        print(f"Warning: CAS {_CAS_VERSION} is a prerelease, do not publish a plugin release with it.")
    check_cas_sdk_ios()
    if args.check:
        return
    update_plugin_version()
    update_cas_sdk_version_ios()
    update_cas_sdk_version_android()


if __name__ == '__main__':
    try:
        main()
    except RuntimeError as error:
        sys.exit(str(error))