extends SceneTree
## Run: godot --headless --path <repo> --script res://tests/test_gdscript_api.gd
## Tests the public GDScript API against a fake CASGodot singleton (the calls the native plugins must implement)
## and the fallback without a native plugin.

const CASScript := preload("res://addons/cas_ai/cas_mobile_ads.gd")


class FakeNative:
	extends Object
	signal initialized(status: Dictionary)
	signal consent_flow_dismissed(status: int)
	signal ad_event(format: int, event: int, data: Dictionary)

	var calls: Array = []
	var loaded := {}

	func initialize(cas_id: String, options: Dictionary) -> void:
		calls.append(["initialize", cas_id, options])

	func is_initialized() -> bool:
		return true

	func get_sdk_version() -> String:
		return "4.8.4-fake"

	func show_consent_flow() -> void:
		calls.append(["show_consent_flow"])

	func set_settings(values: Dictionary) -> void:
		for name in values:
			calls.append(["set_setting", name, values[name]])

	func load_ad(format: int) -> void:
		calls.append(["load_ad", format])

	func is_ad_loaded(format: int) -> bool:
		return loaded.get(format, false)

	func set_ad_buffer_size(format: int, size: int) -> void:
		calls.append(["set_ad_buffer_size", format, size])

	func get_loaded_ad_count(format: int) -> int:
		return 2 if loaded.get(format, false) else 0

	func get_ad_content_info(format: int) -> Dictionary:
		return {"source_name": "AdMob", "revenue": 0.2} if loaded.get(format, false) else {}

	func show_ad(format: int) -> void:
		calls.append(["show_ad", format])

	func hide_ad(format: int) -> void:
		calls.append(["hide_ad", format])

	func get_ad_rect(format: int) -> PackedInt32Array:
		return PackedInt32Array([0, 2400, 1170, 150]) if format == 4 else PackedInt32Array()

	func destroy_ad(format: int) -> void:
		calls.append(["destroy_ad", format])

	func set_ad_options(format: int, options: Dictionary) -> void:
		for name in options:
			calls.append(["set_ad_option", format, name, options[name]])

	func restart_interstitial_interval() -> void:
		calls.append(["restart_interstitial_interval"])


var _failures := 0
var _events: Array = []


func _init() -> void:
	_test_unsupported_platform.call_deferred()


func _test_unsupported_platform() -> void:
	print("Without native plugin:")
	var cas: Node = CASScript.new()
	_check(not cas.is_supported(), "not supported")
	cas.initialized.connect(func(status: CASInitStatus): _events.append(["initialized", status.error]))
	cas.interstitial.failed_to_load.connect(func(error: CASAdError): _events.append(["failed_to_load", error.code]))
	cas.rewarded.failed_to_show.connect(func(error: CASAdError): _events.append(["failed_to_show", error.code]))
	cas.initialize()
	cas.interstitial.load()
	cas.rewarded.show()
	cas.banner.failed_to_load.connect(func(error: CASAdError): _events.append(["b_failed_to_load", error.code]))
	cas.banner.load()
	cas.banner.show()
	cas.mrec.hide()
	_check(cas.banner.get_rect() == Rect2i(), "get_rect empty without native")
	cas.set_user_age(20) # no crash
	_check(not cas.interstitial.is_loaded(), "is_loaded false")
	cas.interstitial.set_preloaded_buffer_size(2) # no crash
	_check(cas.interstitial.get_loaded_count() == 0 and cas.interstitial.get_content_info() == null, "pool empty without native")
	_check(cas.get_sdk_version() == "", "empty sdk version")
	await process_frame
	_check(_has_event(["initialized", CASAd._UNSUPPORTED_MESSAGE]), "initialized with error")
	_check(_has_event(["failed_to_load", CASAdError.Code.NOT_INITIALIZED]), "load fails with NOT_INITIALIZED")
	_check(_has_event(["failed_to_show", CASAdError.Code.NOT_INITIALIZED]), "show fails with NOT_INITIALIZED")
	_check(_has_event(["b_failed_to_load", CASAdError.Code.NOT_INITIALIZED]), "banner load fails with NOT_INITIALIZED")
	cas.free()
	_test_native.call_deferred()


func _test_native() -> void:
	print("With fake native plugin:")
	_events.clear()
	var native := FakeNative.new()
	Engine.register_singleton("CASGodot", native)
	var cas: Node = CASScript.new()
	_check(cas.is_supported(), "supported")
	_check(cas.get_sdk_version() == "4.8.4-fake", "sdk version")
	_check(CASScript._missing_native_methods(native).is_empty(), "native contract complete")
	var empty := Object.new()
	_check(CASScript._missing_native_methods(empty).has("set_ad_buffer_size"), "missing native methods reported")
	empty.free()

	var options := CASInitOptions.new()
	options.cas_id = "123"
	options.test_mode = true
	options.target_audience = CASInitOptions.Audience.NOT_CHILDREN
	cas.initialize(options)
	var init_call: Array = native.calls[0]
	_check(init_call[0] == "initialize" and init_call[1] == "123", "initialize with CAS ID")
	_check(init_call[2]["test_mode"] == true and init_call[2]["target_audience"] == 2, "options passed")
	_check(not init_call[2].has("debug_geography"), "unset options omitted")
	var geo_options := CASInitOptions.new()
	geo_options.debug_geography = CASInitOptions.DebugGeography.NOT_EEA
	_check(geo_options.to_dictionary()["debug_geography"] == 2, "debug geography matches the SDK (NOT_EEA = 2)")
	_check(RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+$").search(str(init_call[2]["framework_version"])) != null, "framework version x.y.z")

	cas.initialized.connect(func(status: CASInitStatus): _events.append(["initialized", status.is_success(), status.country_code]))
	native.initialized.emit({"error": "", "country_code": "UA", "is_consent_required": true, "consent_flow_status": 3})
	_check(_has_event(["initialized", true, "UA"]), "initialized signal")

	# Settings and options keep contract names and types.
	native.calls.clear()
	cas.set_user_id("")
	cas.set_app_keywords(PackedStringArray(["a", "b"]))
	cas.set_user_gender(CASScript.Gender.FEMALE)
	cas.set_pause_game_during_ads(false)
	cas.interstitial.min_interval = 30
	cas.interstitial.autoshow_enabled = true
	cas.rewarded.server_side_verification_data = "user-1"
	cas.app_open.placement = "start"
	cas.interstitial.restart_interval()
	_check(native.calls.has(["set_setting", "user_id", null]), "empty user_id -> null")
	_check(native.calls.has(["set_setting", "user_gender", 2]), "gender")
	_check(native.calls.has(["set_setting", "pause_game_during_ads", false]), "pause during ads")
	_check(native.calls.has(["set_ad_option", 1, "min_interval", 30]), "min_interval")
	_check(native.calls.has(["set_ad_option", 1, "autoshow_enabled", true]), "autoshow")
	_check(native.calls.has(["set_ad_option", 2, "server_side_verification_data", "user-1"]), "ssv data")
	_check(native.calls.has(["set_ad_option", 3, "placement", "start"]), "placement")
	_check(native.calls.has(["restart_interstitial_interval"]), "restart interval")

	# Formats and events routing.
	native.calls.clear()
	cas.rewarded.load()
	cas.app_open.show()
	_check(native.calls.has(["load_ad", 2]) and native.calls.has(["show_ad", 3]), "load/show by format")
	native.loaded[1] = true
	_check(cas.interstitial.is_loaded() and not cas.rewarded.is_loaded(), "is_loaded by format")
	cas.rewarded.set_preloaded_buffer_size(9)
	_check(native.calls.has(["set_ad_buffer_size", 2, 4]) and cas.rewarded.get_preloaded_buffer_size() == 4, "buffer size clamped to 4")
	_check(not "autoload_enabled" in cas.interstitial and "autoload_enabled" in cas.banner, "autoload_enabled for banners only")
	cas.banner.autoload_enabled = true
	_check(native.calls.has(["set_ad_option", 4, "autoload_enabled", true]), "banner autoload")
	_check(cas.interstitial.get_loaded_count() == 2 and cas.rewarded.get_loaded_count() == 0, "loaded count")
	var info: CASAdContentInfo = cas.interstitial.get_content_info()
	_check(info != null and info.source_name == "AdMob" and cas.rewarded.get_content_info() == null, "content info")

	cas.interstitial.loaded.connect(func(): _events.append(["i_loaded"]))
	cas.rewarded.loaded.connect(func(): _events.append(["r_loaded"]))
	cas.rewarded.earned_reward.connect(func(info: CASAdContentInfo): _events.append(["reward", info.source_name]))
	cas.rewarded.failed_to_load.connect(func(error: CASAdError): _events.append(["r_failed", error.code, error.message]))
	cas.app_open.impression.connect(func(info: CASAdContentInfo): _events.append(["impression", info.revenue, info.revenue_precision]))
	native.ad_event.emit(1, 0, {})
	native.ad_event.emit(2, 7, {"source_name": "AdMob"})
	native.ad_event.emit(2, 1, {"code": 3, "message": "No Fill"})
	native.ad_event.emit(3, 6, {"revenue": 0.5, "revenue_precision": 1})
	native.ad_event.emit(99, 0, {}) # unknown format is ignored
	_check(_has_event(["i_loaded"]) and not _has_event(["r_loaded"]), "loaded routed to interstitial only")
	_check(_has_event(["reward", "AdMob"]), "earned_reward")
	_check(_has_event(["r_failed", CASAdError.Code.NO_FILL, "No Fill"]), "error mapped")
	_check(_has_event(["impression", 0.5, CASAdContentInfo.RevenuePrecision.PRECISE]), "impression info")

	_test_native_banner(cas, native)

	cas.free()
	Engine.unregister_singleton("CASGodot")
	native.free()
	print("FAILED: %d" % _failures if _failures > 0 else "ALL PASSED")
	quit(1 if _failures > 0 else 0)


func _test_native_banner(cas: Node, native: FakeNative) -> void:
	native.calls.clear()
	cas.banner.size = CASBanner.Size.LEADERBOARD
	cas.banner.position = CASBanner.Position.TOP_LEFT
	cas.banner.offset = Vector2i(4, 8)
	cas.banner.refresh_interval = 0
	cas.banner.placement = "menu"
	cas.mrec.size = CASBanner.Size.BANNER # ignored with a warning
	cas.mrec.position = CASBanner.Position.MIDDLE_CENTER
	_check(native.calls.has(["set_ad_option", 4, "size", 4]), "banner size")
	_check(native.calls.has(["set_ad_option", 4, "position", 1]), "banner position")
	_check(native.calls.has(["set_ad_option", 4, "offset_x", 4]) and native.calls.has(["set_ad_option", 4, "offset_y", 8]), "banner offset")
	_check(native.calls.has(["set_ad_option", 4, "refresh_interval", 0]), "banner refresh interval")
	cas.banner.refresh_interval = -5
	_check(native.calls.has(["set_ad_option", 4, "refresh_interval", -1]) and cas.banner.refresh_interval == -1, "refresh interval back to the SDK default")
	_check(native.calls.has(["set_ad_option", 4, "placement", "menu"]), "banner placement")
	_check(not native.calls.has(["set_ad_option", 5, "size", 1]) and cas.mrec.size == CASBanner.Size.ADAPTIVE, "mrec size is fixed")
	_check(native.calls.has(["set_ad_option", 5, "position", 6]), "mrec position")

	native.calls.clear()
	cas.banner.load()
	cas.banner.show()
	cas.mrec.show()
	cas.mrec.hide()
	_check(native.calls == [["load_ad", 4], ["show_ad", 4], ["show_ad", 5], ["hide_ad", 5]], "banner load/show/hide by format")
	_check(cas.banner.is_visible() and not cas.mrec.is_visible(), "is_visible")
	_check(cas.banner.get_rect() == Rect2i(0, 2400, 1170, 150) and cas.mrec.get_rect() == Rect2i(), "get_rect")

	cas.banner.loaded.connect(func(): _events.append(["b_loaded"]))
	cas.mrec.clicked.connect(func(): _events.append(["m_clicked"]))
	cas.mrec.impression.connect(func(info: CASAdContentInfo): _events.append(["m_impression", info.source_name]))
	native.ad_event.emit(4, 0, {})
	native.ad_event.emit(5, 4, {})
	native.ad_event.emit(5, 6, {"source_name": "AdMob"})
	_check(_has_event(["b_loaded"]), "banner loaded")
	_check(_has_event(["m_clicked"]) and _has_event(["m_impression", "AdMob"]), "mrec clicked and impression")


func _has_event(event: Array) -> bool:
	return _events.has(event)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok   ", message)
	else:
		_failures += 1
		printerr("  FAIL ", message)