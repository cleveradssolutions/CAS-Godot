class_name CASInterstitial
extends CASFullscreenAd
## Interstitial ads: `CASMobileAds.interstitial`.

## Show the loaded ad automatically when the user returns to the app.
var autoshow_enabled := false:
	set(value):
		autoshow_enabled = value
		_set_option("autoshow_enabled", value)

## Minimum interval between interstitial impressions in seconds.
## A `show()` within the interval fails with `CASAdError.Code.NOT_PASSED_INTERVAL`.
var min_interval := 0:
	set(value):
		min_interval = value
		_set_option("min_interval", value)


func _init(native: Object) -> void:
	super(_FORMAT_INTERSTITIAL, native)


## Restarts the `min_interval` countdown, for example after a rewarded or app open ad.
func restart_interval() -> void:
	if _native != null:
		_native.restart_interstitial_interval()