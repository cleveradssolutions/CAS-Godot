class_name CASInitStatus
extends RefCounted
## Result of `CASMobileAds.initialize()`.

enum ConsentFlowStatus {
	UNKNOWN = 0,
	## The user made a choice in the consent form.
	OBTAINED = 3,
	## Consent is not required in the user's region.
	NOT_REQUIRED = 4,
	## The consent form is not available (for example, disabled for the app).
	UNAVAILABLE = 5,
	INTERNAL_ERROR = 10,
	NETWORK_ERROR = 11,
	INVALID_CONTEXT = 12,
	STILL_PRESENTING = 13,
}

## Empty on success. Otherwise, for example, "Not registered ID", "No connection".
var error := ""
## ISO 3166-1 alpha-2 country code of the user. Empty when unknown.
var country_code := ""
var is_consent_required := false
var consent_flow_status: ConsentFlowStatus = ConsentFlowStatus.UNKNOWN


func is_success() -> bool:
	return error.is_empty()


static func from_dictionary(data: Dictionary) -> CASInitStatus:
	var status := CASInitStatus.new()
	status.error = str(data.get("error", ""))
	status.country_code = str(data.get("country_code", ""))
	status.is_consent_required = bool(data.get("is_consent_required", false))
	status.consent_flow_status = int(data.get("consent_flow_status", 0)) as ConsentFlowStatus
	return status


func _to_string() -> String:
	return "success, country %s" % country_code if is_success() else "error: " + error