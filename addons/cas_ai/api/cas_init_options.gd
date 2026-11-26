class_name CASInitOptions
extends RefCounted
## Options of `CASMobileAds.initialize()`.

enum Audience {
	UNDEFINED = 0,
	## The app is for children (COPPA, Families policy).
	CHILDREN = 1,
	NOT_CHILDREN = 2,
}

## Debug region for the consent form. Works with test devices / test mode only.
enum DebugGeography {
	DISABLED = 0,
	## European Economic Area.
	EEA = 1,
	NOT_EEA = 2,
	REGULATED_US_STATE = 3,
	## A region without privacy regulations.
	OTHER = 4,
}

## CAS ID. Empty: Project Settings > CAS AI > <platform> > CAS ID.
var cas_id := ""
## Always request test ads. Disable before publishing.
var test_mode := false
## Show the consent form during initialization when the region requires it.
var show_consent_form_if_required := true
var target_audience: Audience = Audience.UNDEFINED
var debug_geography: DebugGeography = DebugGeography.DISABLED
## Devices that receive test ads in release builds. The ID is printed in the device log.
var test_device_ids := PackedStringArray()
## Additional mediation settings, String keys and values.
var mediation_extras := {}


func to_dictionary() -> Dictionary:
	var version := Engine.get_version_info()
	var options := {
		"test_mode": test_mode,
		"show_consent_form_if_required": show_consent_form_if_required,
		"test_device_ids": test_device_ids,
		"mediation_extras": mediation_extras,
		# "4.7.2", not `string` ("4.7.2-stable (official)"): CAS logs it as "Godot_<version>".
		"framework_version": "%d.%d.%d" % [version.major, version.minor, version.patch],
	}
	if target_audience != Audience.UNDEFINED:
		options["target_audience"] = target_audience
	if debug_geography != DebugGeography.DISABLED:
		options["debug_geography"] = debug_geography
	return options