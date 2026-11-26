class_name CASAdError
extends RefCounted
## Error of an ad load or show.

## CAS SDK error codes (same values on iOS and Android).
enum Code {
	INTERNAL_ERROR = 0,
	## Call `load()` first, or wait a little longer when autoload is enabled.
	NOT_READY = 1,
	## The device is rejected for services (country, OS version...).
	REJECTED = 2,
	## No ads to serve. If ads are visible in test mode, the integration is correct.
	NO_FILL = 3,
	## The ad creative has reached its daily cap for the user.
	REACHED_CAP = 6,
	## Call `CASMobileAds.initialize()` first.
	NOT_INITIALIZED = 7,
	TIMEOUT = 8,
	NO_CONNECTION = 9,
	## Configuration error in a mediation source. Report it to your support manager.
	CONFIGURATION_ERROR = 10,
	## The interval between interstitial impressions has not passed yet.
	NOT_PASSED_INTERVAL = 11,
	## Another fullscreen ad is on screen.
	ALREADY_DISPLAYED = 12,
	## The app is not in the foreground.
	NOT_FOREGROUND = 13,
}

var code: Code = Code.INTERNAL_ERROR
var message := ""


func _init(error_code: int = Code.INTERNAL_ERROR, error_message := "") -> void:
	code = error_code as Code
	message = error_message


static func from_dictionary(data: Dictionary) -> CASAdError:
	return CASAdError.new(int(data.get("code", Code.INTERNAL_ERROR)), str(data.get("message", "")))


func _to_string() -> String:
	return "%s (%d)" % [message, code]