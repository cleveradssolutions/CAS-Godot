class_name CASRewarded
extends CASFullscreenAd
## Rewarded ads: `CASMobileAds.rewarded`.

## The user watched the ad: give the reward. Comes before `dismissed`.
signal earned_reward(info: CASAdContentInfo)

## Custom data for server-side reward verification callbacks.
var server_side_verification_data := "":
	set(value):
		server_side_verification_data = value
		_set_option("server_side_verification_data", value if not value.is_empty() else null)


func _init(native: Object) -> void:
	super(_FORMAT_REWARDED, native)


func _handle_event(event: int, data: Dictionary) -> void:
	if event == _EVENT_EARNED_REWARD:
		earned_reward.emit(CASAdContentInfo.from_dictionary(data))
	else:
		super(event, data)