class_name CASAd
extends RefCounted
## Base of all ad objects of the `CASMobileAds` autoload.

## The ad is loaded and ready to show.
signal loaded
signal failed_to_load(error: CASAdError)
signal clicked
## The impression is recorded, `info.revenue` is the impression revenue in USD.
signal impression(info: CASAdContentInfo)

# Values of the native CASGodot contract, the same on iOS and Android.
const _FORMAT_INTERSTITIAL := 1
const _FORMAT_REWARDED := 2
const _FORMAT_APP_OPEN := 3
const _FORMAT_BANNER := 4
const _FORMAT_MREC := 5
const _EVENT_LOADED := 0
const _EVENT_FAILED_TO_LOAD := 1
const _EVENT_SHOWED := 2
const _EVENT_FAILED_TO_SHOW := 3
const _EVENT_CLICKED := 4
const _EVENT_DISMISSED := 5
const _EVENT_IMPRESSION := 6
const _EVENT_EARNED_REWARD := 7

const _UNSUPPORTED_MESSAGE := "CAS.AI ads work only on iOS and Android"

## Placement name for statistics in the CAS dashboard. Applied before the ad load.
var placement := "":
	set(value):
		placement = value
		_set_option("placement", value if not value.is_empty() else null)

var _format := 0
var _native: Object


func _init(format: int, native: Object) -> void:
	_format = format
	_native = native


## Loads an ad. Wait for `loaded` or `failed_to_load`.
func load() -> void:
	if _native != null:
		_native.load_ad(_format)
	else:
		failed_to_load.emit.call_deferred(_unsupported_error())


func is_loaded() -> bool:
	return _native != null and _native.is_ad_loaded(_format)


## Information about the loaded ad (the one `show()` presents), `null` when nothing is loaded.
func get_content_info() -> CASAdContentInfo:
	if _native == null:
		return null
	var data: Dictionary = _native.get_ad_content_info(_format)
	return CASAdContentInfo.from_dictionary(data) if not data.is_empty() else null


## Destroys the ad. Options are kept, the next `load()` creates a new ad.
func destroy() -> void:
	if _native != null:
		_native.destroy_ad(_format)


func _set_option(name: String, value: Variant) -> void:
	_set_options({name: value})


func _set_options(options: Dictionary) -> void:
	if _native != null:
		_native.set_ad_options(_format, options)


func _unsupported_error() -> CASAdError:
	return CASAdError.new(CASAdError.Code.NOT_INITIALIZED, _UNSUPPORTED_MESSAGE)


## Called by the `CASMobileAds` autoload for native `ad_event` of this format.
func _handle_event(event: int, data: Dictionary) -> void:
	match event:
		_EVENT_LOADED:
			loaded.emit()
		_EVENT_FAILED_TO_LOAD:
			failed_to_load.emit(CASAdError.from_dictionary(data))
		_EVENT_CLICKED:
			clicked.emit()
		_EVENT_IMPRESSION:
			impression.emit(CASAdContentInfo.from_dictionary(data))