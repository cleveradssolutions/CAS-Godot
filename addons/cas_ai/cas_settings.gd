@tool
extends RefCounted
## CAS.AI project settings (Project > Project Settings > CAS AI, advanced mode).

const IOS_PACKAGE_URL := "https://github.com/cleveradssolutions/CAS-iOS"
const IOS_SDK_VERSION := "4.8.3"
const IOS_BASE_PRODUCT := "CleverAdsSolutionsSPM"
## Version of the CAS Gradle Plugin and the CAS Android SDK.
const ANDROID_SDK_VERSION := "4.8.3"

const KEY_IOS_CAS_ID := "cas_ai/ios/cas_id"
const KEY_ANDROID_CAS_ID := "cas_ai/android/cas_id"
const KEY_IOS_SDK_VERSION := "cas_ai/ios/sdk_version"
const KEY_IOS_SOLUTION := "cas_ai/ios/solution"
const KEY_IOS_ADAPTERS := "cas_ai/ios/adapters"
const KEY_IOS_ADMOB_APP_ID := "cas_ai/ios/admob_app_id"
const KEY_IOS_TRACKING_USAGE := "cas_ai/ios/tracking_usage_description"
const KEY_ANDROID_SDK_VERSION := "cas_ai/android/sdk_version"
const KEY_ANDROID_SOLUTION := "cas_ai/android/solution"
const KEY_ANDROID_ADAPTERS := "cas_ai/android/adapters"

const IOS_GOOGLE_ADS_PRODUCT := "CASMediationGoogleAds"
## Google sample App ID, used when no AdMob App ID is known. Test ads only.
const IOS_ADMOB_TEST_APP_ID := "ca-app-pub-3940256099942544~1458002511"
## Default text of the App Tracking Transparency prompt.
const IOS_TRACKING_USAGE := "Your data will remain confidential and will only be used to provide you a better and personalised ad experience"

## Index = value of `cas_ai/ios/solution`. Product names from CAS-iOS Package.swift.
const IOS_SOLUTIONS := [
	"",
	"AdsOptimalSolutions",
	"AdsFamiliesSolutions",
	"AdsPublishingSolutions",
	"AdsVPNCompliantSolutions",
]
const IOS_SOLUTION_HINT := "None,Optimal Ads,Families Ads,Publishing Ads,VPN Compliant Ads"

## Index = value of `cas_ai/android/solution`. Options of the CAS Gradle Plugin `cas { }` block.
const ANDROID_SOLUTIONS := [
	"",
	"includeOptimalAds",
	"includeFamiliesAds",
	"includeVPNCompliantAds",
]
const ANDROID_SOLUTION_HINT := "None,Optimal Ads,Families Ads,VPN Compliant Ads"
## Adapter names of the CAS Gradle Plugin `adapters { }` block.
const ANDROID_SUPPORTED_ADAPTERS := [
	"appLovin",
	"audienceNetwork",
	"bigoAds",
	"casExchange",
	"chartboost",
	"dtExchange",
	"googleAds",
	"hyprMX",
	"inMobi",
	"bidease",
	"bluesea",
	"moloco",
	"ironSource",
	"kidoz",
	"liftoffMonetize",
	"mintegral",
	"ogury",
	"pangle",
	"prado",
	"startIO",
	"superAwesome",
	"unityAds",
	"yangoAds",
	"ysoNetwork",
	"smaato",
	"verve",
	"maticoo",
	"monetrix",
	"crossPromo",
]


static func register() -> void:
	# Usually the App Store ID of the app, registered at cas.ai.
	_add(KEY_IOS_CAS_ID, "", TYPE_STRING)
	# Usually the package name of the app, registered at cas.ai.
	_add(KEY_ANDROID_CAS_ID, "", TYPE_STRING)
	_add(KEY_IOS_SDK_VERSION, IOS_SDK_VERSION, TYPE_STRING)
	_add(KEY_IOS_SOLUTION, 1, TYPE_INT, PROPERTY_HINT_ENUM, IOS_SOLUTION_HINT)
	# Extra products, e.g. "CASMediationChartboost".
	_add(KEY_IOS_ADAPTERS, PackedStringArray(), TYPE_PACKED_STRING_ARRAY)
	# Empty: Google sample App ID (test ads only).
	_add(KEY_IOS_ADMOB_APP_ID, "", TYPE_STRING, PROPERTY_HINT_PLACEHOLDER_TEXT, IOS_ADMOB_TEST_APP_ID)
	_add(KEY_IOS_TRACKING_USAGE, IOS_TRACKING_USAGE, TYPE_STRING, PROPERTY_HINT_MULTILINE_TEXT)
	_add(KEY_ANDROID_SDK_VERSION, ANDROID_SDK_VERSION, TYPE_STRING)
	_add(KEY_ANDROID_SOLUTION, 1, TYPE_INT, PROPERTY_HINT_ENUM, ANDROID_SOLUTION_HINT)
	# Extra adapters, e.g. "chartboost". Apply with Project > Tools > CAS: Configure Android.
	_add(KEY_ANDROID_ADAPTERS, PackedStringArray(), TYPE_PACKED_STRING_ARRAY)


static func get_ios_cas_id() -> String:
	return str(ProjectSettings.get_setting(KEY_IOS_CAS_ID, "")).strip_edges()


static func get_android_cas_id() -> String:
	return str(ProjectSettings.get_setting(KEY_ANDROID_CAS_ID, "")).strip_edges()


static func get_ios_sdk_version() -> String:
	var version := str(ProjectSettings.get_setting(KEY_IOS_SDK_VERSION, IOS_SDK_VERSION)).strip_edges()
	return version if not version.is_empty() else IOS_SDK_VERSION


static func get_ios_package_products() -> PackedStringArray:
	var products := PackedStringArray([IOS_BASE_PRODUCT])
	var solution := int(ProjectSettings.get_setting(KEY_IOS_SOLUTION, 1))
	if solution > 0 and solution < IOS_SOLUTIONS.size():
		products.append(IOS_SOLUTIONS[solution])
	for adapter in ProjectSettings.get_setting(KEY_IOS_ADAPTERS, PackedStringArray()):
		var name := str(adapter).strip_edges()
		if not name.is_empty() and not products.has(name):
			products.append(name)
	return products


## Every CAS solution includes Google Ads.
static func is_ios_google_ads_included() -> bool:
	var solution := int(ProjectSettings.get_setting(KEY_IOS_SOLUTION, 1))
	return solution > 0 or get_ios_package_products().has(IOS_GOOGLE_ADS_PRODUCT)


## Empty when not set.
static func get_ios_admob_app_id() -> String:
	return str(ProjectSettings.get_setting(KEY_IOS_ADMOB_APP_ID, "")).strip_edges()


static func get_ios_tracking_usage_description() -> String:
	var text := str(ProjectSettings.get_setting(KEY_IOS_TRACKING_USAGE, IOS_TRACKING_USAGE)).strip_edges()
	return text if not text.is_empty() else IOS_TRACKING_USAGE


static func get_android_sdk_version() -> String:
	var version := str(ProjectSettings.get_setting(KEY_ANDROID_SDK_VERSION, ANDROID_SDK_VERSION)).strip_edges()
	return version if not version.is_empty() else ANDROID_SDK_VERSION


static func get_android_solution() -> int:
	return int(ProjectSettings.get_setting(KEY_ANDROID_SOLUTION, 1))


static func get_android_adapters() -> PackedStringArray:
	var result := PackedStringArray()
	for adapter in ProjectSettings.get_setting(KEY_ANDROID_ADAPTERS, PackedStringArray()):
		var name := str(adapter).strip_edges()
		if not name.is_empty() and not result.has(name):
			result.append(name)
	return result

static func _add(key: String, default_value: Variant, type: int,
		hint: int = PROPERTY_HINT_NONE, hint_string: String = "") -> void:
	if not ProjectSettings.has_setting(key):
		ProjectSettings.set_setting(key, default_value)
	ProjectSettings.set_initial_value(key, default_value)
	ProjectSettings.add_property_info({
		"name": key,
		"type": type,
		"hint": hint,
		"hint_string": hint_string,
	})