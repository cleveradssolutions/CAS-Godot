extends Node
## CAS.AI mobile ads for iOS and Android. Autoload `CASMobileAds`, registered by the CAS.AI editor plugin.
##
## [codeblock]
## CASMobileAds.initialized.connect(func(status: CASInitStatus): print(status))
## CASMobileAds.initialize()
##
## CASMobileAds.interstitial.loaded.connect(_on_interstitial_loaded)
## CASMobileAds.interstitial.load()
## if CASMobileAds.interstitial.is_loaded():
##     CASMobileAds.interstitial.show()
##
## CASMobileAds.banner.load()
## CASMobileAds.banner.show()
## [/codeblock]
##
## Ads work only on iOS and Android. On other platforms (editor, desktop, web, consoles)
## `is_supported()` is `false` and every call fails with `CASAdError.Code.NOT_INITIALIZED`,
## so the same game code runs everywhere.

## Initialization is complete. Ads can be loaded right after `initialize()`, without waiting for it.
signal initialized(status: CASInitStatus)
## The consent form from `show_consent_flow()` is closed.
signal consent_flow_dismissed(status: CASInitStatus.ConsentFlowStatus)

const Settings := preload("res://addons/cas_ai/cas_settings.gd")
const NATIVE_SINGLETON := "CASGodot"
## Methods of the native plugin that this GDScript API calls.
const _NATIVE_METHODS: PackedStringArray = [
	"initialize", "is_initialized", "get_sdk_version", "show_consent_flow", "set_settings",
	"load_ad", "set_ad_buffer_size", "get_loaded_ad_count", "get_ad_content_info", "is_ad_loaded",
	"show_ad", "hide_ad", "get_ad_rect", "destroy_ad", "set_ad_options", "restart_interstitial_interval",
]

enum Gender {
	UNKNOWN = 0,
	MALE = 1,
	FEMALE = 2,
}

var interstitial: CASInterstitial
var rewarded: CASRewarded
var app_open: CASAppOpen
## 320x50, adaptive or 728x90 banner.
var banner: CASBanner
## 300x250 banner, independent of `banner`.
var mrec: CASBanner
var _native: Object
var _ads := {}


func _init() -> void:
	if Engine.has_singleton(NATIVE_SINGLETON):
		_native = Engine.get_singleton(NATIVE_SINGLETON)
		_native.initialized.connect(_on_native_initialized)
		_native.consent_flow_dismissed.connect(_on_native_consent_flow_dismissed)
		_native.ad_event.connect(_on_native_ad_event)
		var missing := _missing_native_methods(_native)
		if not missing.is_empty():
			push_error("[CAS.AI] The native CAS.AI plugin does not match the GDScript API, missing: %s. Use addons/cas_ai and ios/plugins/cas_ai from the same release." \
					% ", ".join(missing))
	interstitial = CASInterstitial.new(_native)
	rewarded = CASRewarded.new(_native)
	app_open = CASAppOpen.new(_native)
	banner = CASBanner.new(CASAd._FORMAT_BANNER, _native)
	mrec = CASBanner.new(CASAd._FORMAT_MREC, _native)
	for ad: CASAd in [interstitial, rewarded, app_open, banner, mrec]:
		_ads[ad._format] = ad


## `true` on iOS and Android with the native CAS.AI plugin, `false` on other platforms.
func is_supported() -> bool:
	return _native != null


## Initializes the SDK. Emits `initialized`.
## The CAS ID comes from `options.cas_id` or Project Settings > CAS AI > <platform> > CAS ID.
func initialize(options: CASInitOptions = null) -> void:
	if options == null:
		options = CASInitOptions.new()
	var status := CASInitStatus.new()
	var cas_id := options.cas_id.strip_edges()
	if cas_id.is_empty():
		cas_id = _get_platform_cas_id()

	if _native == null:
		status.error = CASAd._UNSUPPORTED_MESSAGE
	elif cas_id.is_empty():
		status.error = "CAS ID is not set in Project Settings > CAS AI"
	else:
		_native.initialize(cas_id, options.to_dictionary())
		return
	push_warning("[CAS.AI] " + status.error)
	initialized.emit.call_deferred(status)


func is_initialized() -> bool:
	return _native != null and _native.is_initialized()


## Native CAS SDK version, empty when not supported.
func get_sdk_version() -> String:
	return _native.get_sdk_version() if _native != null else ""


## Shows the consent form, for example from a privacy button in the game settings.
## Emits `consent_flow_dismissed`.
func show_consent_flow() -> void:
	if _native != null:
		_native.show_consent_flow()
	else:
		consent_flow_dismissed.emit.call_deferred(CASInitStatus.ConsentFlowStatus.UNAVAILABLE)


## Logs of the SDK and mediated networks in the device console.
func set_debug_logging_enabled(enabled: bool) -> void:
	_set_setting("debug_logging_enabled", enabled)


func set_ad_sounds_muted(muted: bool) -> void:
	_set_setting("ad_sounds_muted", muted)


## No ads during the first `seconds` after the app install.
func set_trial_ad_free_interval(seconds: int) -> void:
	_set_setting("trial_ad_free_interval", seconds)


## User ID for server-side callbacks and analytics. Empty to clear.
func set_user_id(user_id: String) -> void:
	_set_setting("user_id", user_id if not user_id.is_empty() else null)


func set_user_age(age: int) -> void:
	_set_setting("user_age", age)


func set_user_gender(gender: Gender) -> void:
	_set_setting("user_gender", gender)


func set_app_keywords(keywords: PackedStringArray) -> void:
	_set_setting("app_keywords", keywords)


## URL of the content in the app relevant to targeting. Empty to clear.
func set_app_content_url(url: String) -> void:
	_set_setting("app_content_url", url if not url.is_empty() else null)


## Pause the game while a fullscreen ad is on screen (default `true`), the same as when the app
## becomes inactive: the main loop, rendering and game audio stop, nodes get
## `NOTIFICATION_APPLICATION_FOCUS_OUT` and `NOTIFICATION_APPLICATION_FOCUS_IN`. iOS only for now.
func set_pause_game_during_ads(enabled: bool) -> void:
	_set_setting("pause_game_during_ads", enabled)


## Allows networks to use the device location when the app has the permission.
func set_location_collection_enabled(enabled: bool) -> void:
	_set_setting("location_collection_enabled", enabled)


func _set_setting(name: String, value: Variant) -> void:
	if _native != null:
		_native.set_settings({name: value})


func _get_platform_cas_id() -> String:
	match OS.get_name():
		"iOS":
			return Settings.get_ios_cas_id()
		"Android":
			return Settings.get_android_cas_id()
	return ""


func _on_native_initialized(data: Dictionary) -> void:
	initialized.emit(CASInitStatus.from_dictionary(data))


func _on_native_consent_flow_dismissed(status: int) -> void:
	consent_flow_dismissed.emit(status)


func _on_native_ad_event(format: int, event: int, data: Dictionary) -> void:
	var ad: CASAd = _ads.get(format)
	if ad != null:
		ad._handle_event(event, data)


## Godot before 4.7 cannot list the methods of an Android plugin: nothing is reported there.
static func _missing_native_methods(native: Object) -> PackedStringArray:
	var missing := PackedStringArray()
	var is_java := native.get_class() == "JNISingleton"
	if is_java and not native.has_method("has_java_method"):
		return missing
	for method in _NATIVE_METHODS:
		var found: bool = native.call("has_java_method", method) if is_java else native.has_method(method)
		if not found:
			missing.append(method)
	return missing