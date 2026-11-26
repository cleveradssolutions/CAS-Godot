class_name CASAdContentInfo
extends RefCounted
## Information about an ad impression.

enum RevenuePrecision {
	UNKNOWN = 0,
	## Exact revenue reported by the network.
	PRECISE = 1,
	## Floor price of the network unit.
	FLOOR = 2,
	## Estimated revenue.
	ESTIMATED = 3,
}

## Ad format label of the SDK.
var format := ""
## Display name of the mediated network that purchased the impression.
var source_name := ""
var source_id := 0
## Ad unit ID of the mediated network.
var source_unit_id := ""
## Creative ID to report creative issues. Empty when unknown.
var creative_id := ""
## Revenue of the impression in USD.
var revenue := 0.0
var revenue_precision: RevenuePrecision = RevenuePrecision.UNKNOWN
## Placement name set on the ad object.
var placement := ""
## Number of impressions of all formats for the user across all sessions.
var impression_depth := 0
## Accumulated ad revenue of the user in USD.
var revenue_total := 0.0


static func from_dictionary(data: Dictionary) -> CASAdContentInfo:
	var info := CASAdContentInfo.new()
	info.format = str(data.get("format", ""))
	info.source_name = str(data.get("source_name", ""))
	info.source_id = int(data.get("source_id", 0))
	info.source_unit_id = str(data.get("source_unit_id", ""))
	info.creative_id = str(data.get("creative_id", ""))
	info.revenue = float(data.get("revenue", 0.0))
	info.revenue_precision = int(data.get("revenue_precision", 0)) as RevenuePrecision
	info.placement = str(data.get("placement", ""))
	info.impression_depth = int(data.get("impression_depth", 0))
	info.revenue_total = float(data.get("revenue_total", 0.0))
	return info


func _to_string() -> String:
	return "%s %s $%f" % [format, source_name, revenue]
