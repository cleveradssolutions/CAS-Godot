@tool
extends EditorExportPlugin
## iOS export: native plugin, -ObjC, CAS config and Info.plist keys (ios_config.gd),
## CAS Swift Package in the generated Xcode project.
##
## The package is added in `_end_generate_apple_embedded_project` (Godot 4.7+ on macOS, before
## `xcodebuild`), otherwise in `_export_end`: then use "Export Project Only" and build in Xcode.

const SpmPatcher := preload("res://addons/cas_ai/export/xcode_spm_patcher.gd")
const Settings := preload("res://addons/cas_ai/cas_settings.gd")
const IOSConfig := preload("res://addons/cas_ai/export/ios_config.gd")

const PLUGIN_NAME := "CAS.AI"
## `name` in ios/plugins/cas_ai/CASGodot.gdip.
const NATIVE_PLUGIN_NAME := "CASGodot"
## Not needed in the game .pck.
const EDITOR_ONLY_FILES := [
	"res://addons/cas_ai/cas_editor_plugin.gd",
	"res://addons/cas_ai/export/",
]

var _export_path := ""
var _is_patched := false


func _get_name() -> String:
	return PLUGIN_NAME


func _supports_platform(platform: EditorExportPlatform) -> bool:
	return platform is EditorExportPlatformIOS


## Enables the native plugin in every iOS preset and hides its checkbox.
func _get_export_options_overrides(platform: EditorExportPlatform) -> Dictionary:
	return {"plugins/" + NATIVE_PLUGIN_NAME: true}


func _export_begin(features: PackedStringArray, is_debug: bool, path: String, flags: int) -> void:
	_export_path = _to_absolute_path(path)
	_is_patched = false
	_ignore_export_dir_in_project(_export_path.get_base_dir())
	# MaticooSDK (static, from SPM) calls an ObjC category before main(): without -ObjC the app crashes.
	add_apple_embedded_platform_linker_flags("-ObjC")

	var package_error := IOSConfig.check_swift_package(Settings.get_ios_sdk_version(), Settings.get_ios_package_products())
	if not package_error.is_empty():
		push_error("[CAS.AI] " + package_error)

	var cas_id := Settings.get_ios_cas_id()
	if cas_id.is_empty():
		push_warning("[CAS.AI] %s is empty: set the CAS ID in Project Settings > CAS AI > iOS" % Settings.KEY_IOS_CAS_ID)
	var config := IOSConfig.prepare_cas_config(cas_id)
	if not config.path.is_empty():
		add_apple_embedded_platform_bundle_file(config.path)

	var admob_app_id := Settings.get_ios_admob_app_id()
	if admob_app_id.is_empty():
		admob_app_id = config.admob_app_id
	var existing_plist := ""
	var preset := get_export_preset()
	if preset != null:
		existing_plist = str(preset.get_or_env("application/additional_plist_content", ""))
	add_apple_embedded_platform_plist_content(IOSConfig.build_plist_content(cas_id, admob_app_id, is_debug, existing_plist))


func _export_file(path: String, type: String, features: PackedStringArray) -> void:
	for editor_path in EDITOR_ONLY_FILES:
		if path == editor_path or (editor_path.ends_with("/") and path.begins_with(editor_path)):
			skip()
			return


## Without `.gdignore` the editor imports an Xcode project exported inside the Godot project
## and fails on its PNG files ("CgBI: unhandled critical chunk").
func _ignore_export_dir_in_project(export_dir: String) -> void:
	var project_dir := ProjectSettings.globalize_path("res://").simplify_path()
	var dir := export_dir.simplify_path()
	if dir == project_dir or not dir.begins_with(project_dir + "/"):
		return
	var marker := dir.path_join(".gdignore")
	if FileAccess.file_exists(marker):
		return
	DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(marker, FileAccess.WRITE)
	if file == null:
		push_warning("[CAS.AI] Cannot create %s: %s" % [marker, error_string(FileAccess.get_open_error())])
		return
	file.store_string("")
	print("[CAS.AI] Created ", marker, " to hide the exported Xcode project from the editor")


func _end_generate_apple_embedded_project(path: String, will_build_archive: bool) -> void:
	_add_swift_package(_to_absolute_path(path))


## Export paths may be relative (command line export): Godot resolves them against the project.
func _to_absolute_path(path: String) -> String:
	var result := ProjectSettings.globalize_path(path)
	if result.is_relative_path():
		result = ProjectSettings.globalize_path("res://").path_join(result)
	return result.simplify_path()


func _export_end() -> void:
	if not _is_patched and not _export_path.is_empty():
		_add_swift_package(_export_path)
	_export_path = ""


func _add_swift_package(export_path: String) -> void:
	_is_patched = true
	# Godot writes `<dir>/<name>.xcodeproj` for the export path `<dir>/<name>.ipa`.
	var xcodeproj := export_path.get_base_dir().path_join(export_path.get_file().get_basename() + ".xcodeproj")
	if not DirAccess.dir_exists_absolute(xcodeproj):
		push_warning("[CAS.AI] Xcode project not found, CAS Swift Package is not added: " + xcodeproj)
		return

	# Godot replaces this placeholder at the end of a successful generation.
	var pbxproj := FileAccess.get_file_as_string(xcodeproj.path_join("project.pbxproj"))
	if pbxproj.contains("$additional_pbx_files"):
		push_warning("[CAS.AI] Xcode project generation did not finish, CAS Swift Package is not added")
		return

	var result := SpmPatcher.patch_project_file(xcodeproj,
			Settings.IOS_PACKAGE_URL,
			Settings.get_ios_sdk_version(),
			Settings.get_ios_package_products())
	if not result.ok:
		push_error("[CAS.AI] Failed to add CAS Swift Package: " + result.error)
	elif result.skipped:
		print("[CAS.AI] CAS Swift Package %s is already in %s" % [Settings.get_ios_sdk_version(), xcodeproj])
	else:
		print("[CAS.AI] CAS Swift Package %s set in %s" % [Settings.get_ios_sdk_version(), xcodeproj])
