class_name CASBanner
extends CASAd
## Banner drawn by the native SDK over the game: `CASMobileAds.banner` (320x50, adaptive or 728x90)
## and `CASMobileAds.mrec` (300x250).
##
## [codeblock]
## var banner := CASMobileAds.banner
## banner.position = CASBanner.Position.BOTTOM_CENTER
## banner.load()
## banner.show()
## [/codeblock]
##
## The ad is hidden until `show()` and stays inside the safe area. The SDK refreshes the ad
## periodically: `loaded` and `impression` come again for every new ad.

## Size of `CASMobileAds.banner`. `CASMobileAds.mrec` is always 300x250.
enum Size {
	## 320x50.
	BANNER = 1,
	## Safe area width up to 728, height 50 to 90. Updated on rotation.
	ADAPTIVE = 2,
	## 728x90, for tablets.
	LEADERBOARD = 4,
}

enum Position {
	TOP_CENTER = 0,
	TOP_LEFT = 1,
	TOP_RIGHT = 2,
	BOTTOM_CENTER = 3,
	BOTTOM_LEFT = 4,
	BOTTOM_RIGHT = 5,
	MIDDLE_CENTER = 6,
	MIDDLE_LEFT = 7,
	MIDDLE_RIGHT = 8,
}

## Retry failed loads automatically. `show()` also loads the first ad.
var autoload_enabled := false:
	set(value):
		autoload_enabled = value
		_set_option("autoload_enabled", value)

## `CASMobileAds.banner` only.
var size := Size.ADAPTIVE:
	set(value):
		if _format == _FORMAT_MREC:
			push_warning("[CAS.AI] CASMobileAds.mrec size is always 300x250.")
			return
		size = value
		_set_option("size", value)

var position := Position.BOTTOM_CENTER:
	set(value):
		position = value
		_set_option("position", value)

## Offset from the `position` edges in points (iOS) or dp (Android), not in game pixels.
## Ignored on centered axes.
var offset := Vector2i.ZERO:
	set(value):
		offset = value
		_set_options({"offset_x": value.x, "offset_y": value.y})

## Seconds between ad refreshes, 0 disables refresh.
## -1 (default): the global SDK interval for all banners, 30 seconds by default.
var refresh_interval := -1:
	set(value):
		refresh_interval = maxi(value, -1)
		_set_option("refresh_interval", refresh_interval)

var _visible := false


## Shows the ad. Before `load()` the ad appears once loaded.
func show() -> void:
	_visible = true
	if _native != null:
		_native.show_ad(_format)


## Hides the ad. The loaded ad is kept.
func hide() -> void:
	_visible = false
	if _native != null:
		_native.hide_ad(_format)


## `true` after `show()` until `hide()`, even if the ad is not loaded yet.
func is_visible() -> bool:
	return _visible


## Area of the visible loaded ad in window pixels, the same space as touch events and
## `DisplayServer.get_display_safe_area()`. Empty when the ad is hidden or not loaded.
## Check it again on `loaded`: an adaptive ad can change its size.
func get_rect() -> Rect2i:
	if _native == null:
		return Rect2i()
	var rect: PackedInt32Array = _native.get_ad_rect(_format)
	return Rect2i(rect[0], rect[1], rect[2], rect[3]) if rect.size() == 4 else Rect2i()