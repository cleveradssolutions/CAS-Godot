class_name CASAppOpen
extends CASFullscreenAd
## App open ads: `CASMobileAds.app_open`. Shown when the app starts or returns to the foreground.

## Show the loaded ad automatically when the user returns to the app.
var autoshow_enabled := false:
	set(value):
		autoshow_enabled = value
		_set_option("autoshow_enabled", value)


func _init(native: Object) -> void:
	super(_FORMAT_APP_OPEN, native)