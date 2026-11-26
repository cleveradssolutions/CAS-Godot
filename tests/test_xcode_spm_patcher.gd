extends SceneTree
## Run: godot --headless --path <repo> --script res://tests/test_xcode_spm_patcher.gd
## Optional: -- --out=<path> writes the patched pbxproj for inspection.

const SpmPatcher := preload("res://addons/cas_ai/export/xcode_spm_patcher.gd")

const URL := "https://github.com/cleveradssolutions/CAS-iOS"
const VERSION := "4.8.3"
const PRODUCTS := ["CleverAdsSolutionsSPM", "AdsOptimalSolutions"]

var _failures := 0


func _init() -> void:
	var template := FileAccess.get_file_as_string("res://tests/fixtures/godot-4.7.2-template.pbxproj")
	_check(not template.is_empty(), "fixture loaded")
	var exported := _simulate_godot_export(template)

	var result := SpmPatcher.add_swift_package(exported, URL, VERSION, PackedStringArray(PRODUCTS))
	_check(result.ok, "patch ok: " + result.error)
	var text := result.text

	_check(text.contains("objectVersion = 54;"), "objectVersion bumped")
	_check(_count(text, "isa = XCRemoteSwiftPackageReference;") == 1, "one package reference")
	_check(_count(text, "isa = XCSwiftPackageProductDependency;") == 2, "two product dependencies")
	_check(_count(text, "productRef = ") == 2, "two build files with productRef")
	_check(text.contains("repositoryURL = \"%s\";" % URL), "repository URL")
	_check(text.contains("kind = exactVersion;") and text.contains("version = \"%s\";" % VERSION), "exact version")
	_check(_braces_balanced(text), "braces balanced")
	_check(_parens_balanced(text), "parentheses balanced")
	_check(_lists_separated(text), "list items separated by commas")

	# Every product is listed in the app target, the Frameworks phase and the project.
	var target_body := SpmPatcher._get_object_body(text, SpmPatcher._find_app_target_id(text))
	_check(SpmPatcher._get_list_items(target_body, "packageProductDependencies").size() == 2, "target packageProductDependencies")
	var phase_id := SpmPatcher._find_frameworks_phase_id(text, SpmPatcher._find_app_target_id(text))
	var phase_files := SpmPatcher._get_list_items(SpmPatcher._get_object_body(text, phase_id), "files")
	_check(phase_files.size() >= 3, "frameworks phase keeps Godot entries and adds products: %d" % phase_files.size())
	var project_body := SpmPatcher._get_object_body(text, SpmPatcher._find_object_id_by_isa(text, "PBXProject"))
	_check(SpmPatcher._get_list_items(project_body, "packageReferences").size() == 1, "project packageReferences")

	# Second run is a no-op.
	var again := SpmPatcher.add_swift_package(text, URL, VERSION, PackedStringArray(PRODUCTS))
	_check(again.ok and again.skipped and again.text == text, "idempotent")

	# Deterministic IDs.
	var other := SpmPatcher.add_swift_package(exported, URL, VERSION, PackedStringArray(PRODUCTS))
	_check(other.text == text, "deterministic output")

	# Errors.
	_check(not SpmPatcher.add_swift_package("// empty", URL, VERSION, PackedStringArray(PRODUCTS)).ok, "fails without target")
	_check(not SpmPatcher.add_swift_package(exported, URL, VERSION, PackedStringArray()).ok, "fails without products")

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			var file := FileAccess.open(arg.trim_prefix("--out="), FileAccess.WRITE)
			file.store_string(text)
			print("Written ", arg.trim_prefix("--out="))

	print("FAILED: %d" % _failures if _failures > 0 else "ALL PASSED")
	quit(1 if _failures > 0 else 0)


## Replaces template placeholders the way EditorExportPlatformAppleEmbedded does,
## including one .gdip plugin framework, so lists are not empty.
func _simulate_godot_export(template: String) -> String:
	var values := {
		"$binary": "CASExample",
		"$name": "CAS Example",
		"$bundle_identifier": "com.cas.godot.example",
		"$team_id": "ABCDE12345",
		"$targeted_device_family": "1,2",
		"$short_version": "1.0",
		"$version": "1",
		"$linker_flags": "-ObjC",
		"$os_deployment_target": "IPHONEOS_DEPLOYMENT_TARGET = 15.0;",
		"$valid_archs": "arm64 x86_64",
		"$godot_archs": "arm64",
		"$sdkroot": "iphoneos",
		"$code_sign_identity_debug": "Apple Development",
		"$code_sign_identity_release": "Apple Distribution",
		"$code_sign_style_debug": "Automatic",
		"$code_sign_style_release": "Automatic",
		"$moltenvk_buildfile": "9039D3BE24C093AC0020482C /* MoltenVK.xcframework in Frameworks */ = {isa = PBXBuildFile; fileRef = 9039D3BD24C093AC0020482C /* MoltenVK.xcframework */; };",
		"$moltenvk_fileref": "9039D3BD24C093AC0020482C /* MoltenVK.xcframework */ = {isa = PBXFileReference; lastKnownFileType = wrapper.xcframework; name = MoltenVK; path = MoltenVK.xcframework; sourceTree = \"<group>\"; };",
		"$moltenvk_buildphase": "9039D3BE24C093AC0020482C /* MoltenVK.xcframework in Frameworks */,",
		"$moltenvk_buildgrp": "9039D3BD24C093AC0020482C /* MoltenVK.xcframework */,",
		"$pbx_launch_screen_file_reference": "90DD2D9D24B36E8000717FE1 = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = file.storyboard; path = \"Launch Screen.storyboard\"; sourceTree = \"<group>\"; };",
		"$pbx_launch_screen_copy_files": "90DD2D9D24B36E8000717FE1 /* Launch Screen.storyboard */,",
		"$pbx_launch_screen_build_phase": "90DD2D9E24B36E8000717FE1 /* Launch Screen.storyboard in Resources */,",
		"$pbx_launch_screen_build_reference": "90DD2D9E24B36E8000717FE1 /* Launch Screen.storyboard in Resources */ = {isa = PBXBuildFile; fileRef = 90DD2D9D24B36E8000717FE1 /* Launch Screen.storyboard */; };",
		"$additional_pbx_files": "\t\tAAAAAAAAAAAAAAAAAAAAAAAA /* CASGodot.xcframework in Frameworks */ = {isa = PBXBuildFile; fileRef = BBBBBBBBBBBBBBBBBBBBBBBB /* CASGodot.xcframework */; };\n",
		# Same format as EditorExportPlatformAppleEmbedded::_add_assets_to_project:
		# entries joined with ",\n", no comma after the last one.
		"$additional_pbx_frameworks_build": "AAAAAAAAAAAAAAAAAAAAAAAA",
		"$additional_pbx_frameworks_refs": "BBBBBBBBBBBBBBBBBBBBBBBB",
	}
	var keys := values.keys()
	# Longer keys first: `$binary` must not break `$binary_something`.
	keys.sort_custom(func(a, b): return a.length() > b.length())
	var result := template
	for key in keys:
		result = result.replace(key, values[key])
	# Remaining placeholders are empty in a minimal export.
	return RegEx.create_from_string("\\$[a-z_]+").sub(result, "", true)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok   ", message)
	else:
		_failures += 1
		printerr("  FAIL ", message)


func _count(text: String, what: String) -> int:
	return text.count(what)


func _braces_balanced(text: String) -> bool:
	return _strip_strings(text).count("{") == _strip_strings(text).count("}")


func _parens_balanced(text: String) -> bool:
	return _strip_strings(text).count("(") == _strip_strings(text).count(")")


## Two object IDs in a row without a comma make the project unreadable for Xcode.
func _lists_separated(text: String) -> bool:
	var clean := _strip_strings(text)
	var regex := RegEx.create_from_string("\\b[0-9A-F]{24}\\s+[0-9A-F]{24}\\b")
	var found := regex.search(clean)
	if found != null:
		printerr("    not separated: ", found.get_string().replace("\n", " "))
	return found == null


func _strip_strings(text: String) -> String:
	var no_strings := RegEx.create_from_string("\"(?:[^\"\\\\]|\\\\.)*\"").sub(text, "\"\"", true)
	return RegEx.create_from_string("/\\*.*?\\*/").sub(no_strings, "", true)