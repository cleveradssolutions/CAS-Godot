import argparse
import os
import re
import shutil
import subprocess
import sys
import urllib.request
import zipfile

GODOT_TAG = "4.7.2-stable"
MIN_IOS = "15.0"

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SOURCE_DIR = os.path.join(ROOT, "Source", "iOS", "CASGodot")
BUILD_DIR = os.path.join(ROOT, "Source", "iOS", ".build")
OUTPUT_DIR = os.path.join(ROOT, "ios", "plugins", "cas_ai")
LIB_NAME = "CASGodot"

GODOT_GENERATED_HEADERS = [
    "core/version_generated.gen.h",
    "core/disabled_classes.gen.h",
    "core/extension/gdextension_interface.gen.h",
]

# Defines of the Godot iOS platform (platform/ios/detect.py, SConstruct).
GODOT_DEFINES = ["IOS_ENABLED", "APPLE_EMBEDDED_ENABLED", "UNIX_ENABLED", "COREAUDIO_ENABLED", "THREADS_ENABLED"]
CONFIG_DEFINES = {
    "debug": ["DEBUG_ENABLED"],
    "release": ["NDEBUG"],
}
CONFIG_FLAGS = {
    "debug": ["-O0", "-g"],
    "release": ["-O2"],
}

# (name, sdk, clang target, CAS xcframework slice)
SLICES = [
    ("ios-arm64", "iphoneos", "arm64-apple-ios" + MIN_IOS, "ios-arm64"),
    ("sim-arm64", "iphonesimulator", "arm64-apple-ios" + MIN_IOS + "-simulator", "ios-arm64_x86_64-simulator"),
    ("sim-x86_64", "iphonesimulator", "x86_64-apple-ios" + MIN_IOS + "-simulator", "ios-arm64_x86_64-simulator"),
]


def log(message):
    print("[build] " + message, flush=True)


def run(args, cwd=None):
    subprocess.check_call(args, cwd=cwd)


def output(args):
    return subprocess.check_output(args, text=True).strip()


# MARK: Godot headers

def prepare_godot(tag):
    godot_dir = os.path.join(BUILD_DIR, "godot-" + tag)
    if not os.path.isdir(godot_dir):
        log("Cloning Godot " + tag)
        run(["git", "clone", "--depth", "1", "--branch", tag, "https://github.com/godotengine/godot.git", godot_dir])

    missing = [h for h in GODOT_GENERATED_HEADERS if not os.path.isfile(os.path.join(godot_dir, h))]
    if missing:
        try:
            import SCons  # noqa: F401
            scons = [sys.executable, "-m", "SCons"]
        except ImportError:
            if shutil.which("scons") is None:
                sys.exit("SCons is required: python3 -m pip install scons (or brew install scons)")
            scons = ["scons"]
        log("Generating Godot headers")
        # These headers do not depend on the platform; "macos" is a fallback when SCons rejects "ios".
        for platform in ("ios", "macos"):
            result = subprocess.call(
                scons + ["platform=" + platform, "target=template_release"] + GODOT_GENERATED_HEADERS,
                cwd=godot_dir)
            if result == 0:
                break
        else:
            sys.exit("Failed to generate Godot headers with SCons")
    return godot_dir


# MARK: CAS headers

def prepare_cas(version):
    cas_dir = os.path.join(BUILD_DIR, "cas-" + version)
    framework = os.path.join(cas_dir, "CleverAdsSolutions.xcframework")
    if os.path.isdir(framework):
        return framework

    package_url = "https://raw.githubusercontent.com/cleveradssolutions/CAS-iOS/%s/Package.swift" % version
    log("Reading " + package_url)
    with urllib.request.urlopen(package_url) as response:
        package = response.read().decode("utf-8")
    match = re.search(r'url:\s*"([^"]+/CleverAdsSolutions-[^"/]+\.zip)"', package)
    if not match:
        sys.exit("CleverAdsSolutions binary URL not found in Package.swift of " + version)

    os.makedirs(cas_dir, exist_ok=True)
    archive = os.path.join(cas_dir, "cas.zip")
    log("Downloading " + match.group(1))
    urllib.request.urlretrieve(match.group(1), archive)
    with zipfile.ZipFile(archive) as zip_file:
        zip_file.extractall(cas_dir)
    os.remove(archive)
    if not os.path.isdir(framework):
        sys.exit("CleverAdsSolutions.xcframework not found in the archive")
    # zipfile does not keep symlinks and permissions; headers and module maps are enough to compile.
    return framework


# MARK: Compile

def compile_slice(config, slice_info, godot_dir, cas_framework):
    name, sdk, target, cas_slice = slice_info
    obj_dir = os.path.join(BUILD_DIR, "obj", config, name)
    os.makedirs(obj_dir, exist_ok=True)
    sdk_path = output(["xcrun", "--sdk", sdk, "--show-sdk-path"])

    defines = GODOT_DEFINES + CONFIG_DEFINES[config]
    if sdk == "iphonesimulator":
        defines.append("IOS_SIMULATOR")

    flags = [
        "-target", target,
        "-isysroot", sdk_path,
        "-std=gnu++17",
        "-fobjc-arc",
        "-fmodules",
        "-fcxx-modules",
        "-fmodules-cache-path=" + os.path.join(BUILD_DIR, "ModuleCache"),
        "-F", os.path.join(cas_framework, cas_slice),
        "-I", godot_dir,
        "-I", os.path.join(godot_dir, "platform", "ios"),
        "-I", SOURCE_DIR,
    ] + CONFIG_FLAGS[config] + ["-D" + d for d in defines]

    objects = []
    for source in sorted(os.listdir(SOURCE_DIR)):
        if not source.endswith(".mm"):
            continue
        obj = os.path.join(obj_dir, source + ".o")
        run(["xcrun", "--sdk", sdk, "clang++", "-c", os.path.join(SOURCE_DIR, source), "-o", obj] + flags)
        objects.append(obj)

    library = os.path.join(obj_dir, "lib%s.a" % LIB_NAME)
    if os.path.exists(library):
        os.remove(library)
    run(["xcrun", "libtool", "-static", "-o", library] + objects)
    return library


def build_config(config, godot_dir, cas_framework):
    log("Building " + config)
    libraries = {s[0]: compile_slice(config, s, godot_dir, cas_framework) for s in SLICES}

    simulator = os.path.join(BUILD_DIR, "obj", config, "sim", "lib%s.a" % LIB_NAME)
    os.makedirs(os.path.dirname(simulator), exist_ok=True)
    run(["xcrun", "lipo", "-create", libraries["sim-arm64"], libraries["sim-x86_64"], "-output", simulator])

    xcframework = os.path.join(OUTPUT_DIR, "%s.%s.xcframework" % (LIB_NAME, config))
    if os.path.isdir(xcframework):
        shutil.rmtree(xcframework)
    run(["xcodebuild", "-create-xcframework",
         "-library", libraries["ios-arm64"],
         "-library", simulator,
         "-output", xcframework])
    log("Created " + os.path.relpath(xcframework, ROOT))


def default_cas_version():
    with open(os.path.join(ROOT, "addons", "cas_ai", "cas_settings.gd")) as file:
        return re.search(r'const IOS_SDK_VERSION := "([^"]+)"', file.read()).group(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", default=GODOT_TAG, help="Godot git tag (default %(default)s)")
    parser.add_argument("--cas", default=default_cas_version(), help="CAS-iOS git tag (default %(default)s)")
    parser.add_argument("--config", choices=["debug", "release", "all"], default="all")
    args = parser.parse_args()

    if sys.platform != "darwin":
        sys.exit("Build requires macOS with Xcode")

    os.makedirs(BUILD_DIR, exist_ok=True)
    os.makedirs(OUTPUT_DIR, exist_ok=True)
    godot_dir = prepare_godot(args.godot)
    cas_framework = prepare_cas(args.cas)

    configs = ["debug", "release"] if args.config == "all" else [args.config]
    for config in configs:
        build_config(config, godot_dir, cas_framework)
    log("Done")


if __name__ == "__main__":
    main()