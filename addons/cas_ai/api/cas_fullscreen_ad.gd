class_name CASFullscreenAd
extends CASAd
## Base of `CASMobileAds.interstitial`, `CASMobileAds.rewarded` and `CASMobileAds.app_open`.

## The ad is presented on screen.
signal showed
signal failed_to_show(error: CASAdError)
## The ad is closed. Resume the game here.
signal dismissed

var _buffer_size := 0


## Number of ads kept loaded automatically, up to 4. A shown ad is replaced by a new one and
## failed loads are retried, `load()` is not needed. `show()` presents the loaded ad with the
## highest revenue. 0 (default): no automatic loading, call `load()` before each `show()`.
## Can be called before `CASMobileAds.initialize()`.
func set_preloaded_buffer_size(size: int) -> void:
	_buffer_size = clampi(size, 0, 4)
	if _native != null:
		_native.set_ad_buffer_size(_format, _buffer_size)


func get_preloaded_buffer_size() -> int:
	return _buffer_size


## Number of loaded ads ready to show.
func get_loaded_count() -> int:
	return _native.get_loaded_ad_count(_format) if _native != null else 0


## Shows the loaded ad. The game is paused until `dismissed` or `failed_to_show`
## (see `CASMobileAds.set_pause_game_during_ads()`).
func show() -> void:
	if _native != null:
		_native.show_ad(_format)
	else:
		failed_to_show.emit.call_deferred(_unsupported_error())


func _handle_event(event: int, data: Dictionary) -> void:
	match event:
		_EVENT_SHOWED:
			showed.emit()
		_EVENT_FAILED_TO_SHOW:
			failed_to_show.emit(CASAdError.from_dictionary(data))
		_EVENT_DISMISSED:
			dismissed.emit()
		_:
			super(event, data)