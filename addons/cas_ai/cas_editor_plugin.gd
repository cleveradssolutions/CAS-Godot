@tool
extends EditorPlugin

const IOSExportPlugin := preload("res://addons/cas_ai/export/ios_export_plugin.gd")
const AndroidExportPlugin := preload("res://addons/cas_ai/export/android/android_export_plugin.gd")
const GradleSetup := preload("res://addons/cas_ai/export/android/gradle_setup.gd")
const Settings := preload("res://addons/cas_ai/cas_settings.gd")

const AUTOLOAD_NAME := "CASMobileAds"
const AUTOLOAD_PATH := "res://addons/cas_ai/cas_mobile_ads.gd"
const ANDROID_SETUP_MENU := "CAS: Configure Android"
const ANDROID_VERIFY_MENU := "CAS: Verify Android Gradle"

var _ios_export_plugin: EditorExportPlugin
var _android_export_plugin: EditorExportPlugin
var _android_setup_dialog: ConfirmationDialog


func _enter_tree() -> void:
	Settings.register()
	# Also when the plugin was enabled by editing project.godot, not by the Plugins tab.
	if not ProjectSettings.has_setting("autoload/" + AUTOLOAD_NAME):
		add_autoload_singleton(AUTOLOAD_NAME, AUTOLOAD_PATH)
		ProjectSettings.save()
	_ios_export_plugin = IOSExportPlugin.new()
	add_export_plugin(_ios_export_plugin)
	_android_export_plugin = AndroidExportPlugin.new()
	add_export_plugin(_android_export_plugin)

	_android_setup_dialog = ConfirmationDialog.new()
	_android_setup_dialog.title = "CAS Android Setup"
	_android_setup_dialog.confirmed.connect(_apply_android_setup)
	add_child(_android_setup_dialog)
	add_tool_menu_item(ANDROID_SETUP_MENU, _configure_android)
	add_tool_menu_item(ANDROID_VERIFY_MENU, _verify_android)


func _exit_tree() -> void:
	remove_tool_menu_item(ANDROID_SETUP_MENU)
	remove_tool_menu_item(ANDROID_VERIFY_MENU)
	if _android_export_plugin:
		remove_export_plugin(_android_export_plugin)
		_android_export_plugin = null
	if _ios_export_plugin:
		remove_export_plugin(_ios_export_plugin)
		_ios_export_plugin = null
	if _android_setup_dialog:
		_android_setup_dialog.queue_free()
		_android_setup_dialog = null


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD_NAME)


## Shows the changes of the Android build template and applies them after confirmation.
func _configure_android() -> void:
	var state := GradleSetup.prepare_setup()
	if not state["ok"]:
		push_error("[CAS.AI] " + str(state["message"]))
		return
	if not state["needs_write"]:
		print("[CAS.AI] Android Gradle is already configured")
		return

	var changes := PackedStringArray()
	if state["agp"]["needs_write"]:
		changes.append("Android Gradle Plugin: %s -> %s" % [state["agp"]["current_version"], state["agp"]["target_version"]])
	if state["cas"]["needs_write"]:
		changes.append("CAS Gradle Plugin, solution and adapters")
	_android_setup_dialog.dialog_text = "Apply the Android Gradle configuration?\n\n%s" % "\n".join(changes)
	_android_setup_dialog.popup_centered()


func _apply_android_setup() -> void:
	var result := GradleSetup.configure()
	if result["ok"]:
		print("[CAS.AI] ", result["message"])
	else:
		push_error("[CAS.AI] " + str(result["message"]))


func _verify_android() -> void:
	var error := GradleSetup.verify()
	if error.is_empty():
		print("[CAS.AI] Android Gradle configuration verified")
	else:
		push_error("[CAS.AI] Android: " + error)