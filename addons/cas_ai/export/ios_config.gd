@tool
extends RefCounted
## iOS app configuration for CAS: CAS config file in the bundle, Info.plist keys,
## SKAdNetwork and AdAttributionKit identifiers.

const RemoteFileCache := preload("res://addons/cas_ai/export/remote_file_cache.gd")
const Settings := preload("res://addons/cas_ai/cas_settings.gd")

const CONFIG_URL := "https://promo.psvgamestudio.com/cas-settings.php?platform=1&apply=config&bundle="
const CONFIG_DIR := "res://.godot/cas_ai/ios"
const CONFIG_DEFAULT_NAME := "cas_settings.json"

const NETWORKS_URL := "https://raw.githubusercontent.com/cleveradssolutions/CAS-iOS/master/AdNetworkIdentifiers/"
## Snapshots shipped with the plugin, used when GitHub is not reachable.
const NETWORKS_FALLBACK_DIR := "res://addons/cas_ai/export/ios/"
const SKADNETWORK_LIST := "SKAdNetworkCompact.txt"
const ADATTRIBUTIONKIT_LIST := "AdNetworkCompact.txt"

const DEMO_CAS_ID := "demo"

## Package.swift of a CAS-iOS tag: Swift Package Manager resolves the exact tag.
const PACKAGE_MANIFEST_URL := "https://raw.githubusercontent.com/cleveradssolutions/CAS-iOS/%s/Package.swift"


class CASConfig:
	## res:// path of the downloaded config file to add to the app bundle. Empty when not available.
	var path := ""
	var admob_app_id := ""


## Downloads the CAS config for the CAS ID and stores it as res://.godot/cas_ai/ios/<name>.
## The file name comes from Content-Disposition (the SDK looks it up in the main bundle by that name).
static func prepare_cas_config(cas_id: String) -> CASConfig:
	var config := CASConfig.new()
	if cas_id.is_empty() or cas_id == DEMO_CAS_ID:
		return config

	var response := RemoteFileCache.fetch(CONFIG_URL + cas_id.uri_encode())
	if not response.ok:
		push_warning("[CAS.AI] Cannot download CAS config for %s: %s. The SDK loads it at runtime." % [cas_id, response.error])
		return config
	if response.status == 204 or response.body.is_empty():
		push_error("[CAS.AI] CAS ID %s is not registered for iOS. Check %s." % [cas_id, Settings.KEY_IOS_CAS_ID])
		return config

	var name := _file_name_from_disposition(str(response.headers.get("content-disposition", "")))
	if name.is_empty():
		name = CONFIG_DEFAULT_NAME
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CONFIG_DIR))
	# Remove configs of other CAS IDs, only one file goes to the bundle.
	for old in DirAccess.get_files_at(CONFIG_DIR):
		if old.ends_with(".json") and old != name:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(CONFIG_DIR.path_join(old)))
	var path := CONFIG_DIR.path_join(name)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("[CAS.AI] Cannot write %s: %s" % [path, error_string(FileAccess.get_open_error())])
		return config
	file.store_buffer(response.body)
	file.close()
	config.path = path

	var json = JSON.parse_string(response.body.get_string_from_utf8())
	if json is Dictionary:
		config.admob_app_id = str(json.get("admob_app_id", "")).strip_edges()
	return config


## Checks the SDK version and the package products before Xcode resolves them, where a wrong
## value fails only with "Missing package product". Returns an error message or "".
static func check_swift_package(version: String, products: PackedStringArray) -> String:
	if RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+(-[0-9A-Za-z]+(\\.[0-9A-Za-z]+)*)?$").search(version) == null:
		return "Invalid CAS iOS SDK version '%s' in %s" % [version, Settings.KEY_IOS_SDK_VERSION]
	var response := RemoteFileCache.fetch(PACKAGE_MANIFEST_URL % version)
	if response.status == 404:
		return "CAS-iOS has no release tag %s (%s), Xcode cannot download this version" % [version, Settings.KEY_IOS_SDK_VERSION]
	if not response.ok:
		push_warning("[CAS.AI] Cannot check CAS-iOS %s: %s" % [version, response.error])
		return ""
	var available := _package_products(response.body.get_string_from_utf8())
	var missing := PackedStringArray()
	for product in products:
		if not available.has(product):
			missing.append(product)
	if not missing.is_empty():
		return "CAS-iOS %s has no Swift package products: %s. Check %s and %s" % [
				version, ", ".join(missing), Settings.KEY_IOS_SOLUTION, Settings.KEY_IOS_ADAPTERS]
	return ""


## Products of CAS-iOS Package.swift: the base product, `CASMediation<case>` for every case of
## `enum CAS` and the solutions.
static func _package_products(manifest: String) -> PackedStringArray:
	var products := PackedStringArray()
	for found in RegEx.create_from_string("Product\\.library\\(\\s*name:\\s*\"(\\w+)\"").search_all(manifest):
		products.append(found.get_string(1))
	for found in RegEx.create_from_string("\\(\\s*\"(\\w+Solutions)\"\\s*,\\s*\\[").search_all(manifest):
		products.append(found.get_string(1))
	var enum_start := manifest.find("enum CAS:")
	if enum_start >= 0:
		var enum_body := manifest.substr(enum_start, manifest.find("}", enum_start) - enum_start)
		for found in RegEx.create_from_string("(?m)^\\s*case\\s+(\\w+)").search_all(enum_body):
			products.append("CASMediation" + found.get_string(1))
	return products


static func _file_name_from_disposition(value: String) -> String:
	var found := RegEx.create_from_string("filename=\"?([^\";]+)\"?").search(value)
	if found == null:
		return ""
	# Only a plain file name: the value comes from the network.
	var name := found.get_string(1).strip_edges().get_file()
	return name if name.is_valid_filename() else ""


## Identifiers from CAS-iOS/AdNetworkIdentifiers/<list>, one per line, with the suffix added.
static func load_network_ids(list_name: String, suffix: String) -> PackedStringArray:
	var text := ""
	var response := RemoteFileCache.fetch(NETWORKS_URL + list_name)
	if response.ok:
		text = response.body.get_string_from_utf8()
	else:
		push_warning("[CAS.AI] Cannot download %s: %s. Using the list shipped with the plugin." % [list_name, response.error])
		text = FileAccess.get_file_as_string(NETWORKS_FALLBACK_DIR + list_name)
	var ids := PackedStringArray()
	for line in text.split("\n", false):
		var id := line.strip_edges().to_lower()
		if not id.is_empty() and not ids.has(id + suffix):
			ids.append(id + suffix)
	return ids


## Info.plist content for `add_apple_embedded_platform_plist_content`.
## Keys already present in `existing_plist` (preset "Additional Plist Content") are skipped:
## duplicate keys make the Info.plist invalid.
static func build_plist_content(cas_id: String, admob_app_id: String, is_debug: bool, existing_plist: String) -> String:
	var content := ""
	var has_key := func(key: String) -> bool:
		return existing_plist.contains("<key>%s</key>" % key)

	if not cas_id.is_empty() and cas_id != DEMO_CAS_ID and not has_key.call("CASAIAppIdentifier"):
		content += _string("CASAIAppIdentifier", cas_id)

	if has_key.call("GADApplicationIdentifier"):
		push_error("[CAS.AI] Remove GADApplicationIdentifier from Additional Plist Content of the iOS export preset: the AdMob App ID comes from the CAS config of the CAS ID")
	elif Settings.is_ios_google_ads_included():
		# Google Mobile Ads SDK terminates the app at launch without an App ID.
		# The App ID comes only from the CAS config; without it the Google sample App ID (test ads only).
		var app_id := admob_app_id
		if app_id.is_empty():
			app_id = Settings.IOS_ADMOB_TEST_APP_ID
			if not is_debug:
				push_warning("[CAS.AI] AdMob App ID is not found in the CAS config of %s: the release build uses the Google sample App ID (test ads only)" \
						% cas_id)
		content += _string("GADApplicationIdentifier", app_id)
		content += _bool("GADDelayAppMeasurementInit", true)
		content += _bool("GADNativeAdValidatorEnabled", false)

	if not has_key.call("NSUserTrackingUsageDescription"):
		content += _string("NSUserTrackingUsageDescription", Settings.get_ios_tracking_usage_description())

	if not has_key.call("NSAppTransportSecurity"):
		# Required by IronSource: cleartext HTTP loads.
		content += "<key>NSAppTransportSecurity</key>\n<dict>\n" + _bool("NSAllowsArbitraryLoads", true) + "</dict>\n"

	if not has_key.call("SKAdNetworkItems"):
		var items := ""
		for id in load_network_ids(SKADNETWORK_LIST, ".skadnetwork"):
			items += "<dict>\n" + _string("SKAdNetworkIdentifier", id) + "</dict>\n"
		content += "<key>SKAdNetworkItems</key>\n<array>\n" + items + "</array>\n"

	if not has_key.call("AdNetworkIdentifiers"):
		var items := ""
		for id in load_network_ids(ADATTRIBUTIONKIT_LIST, ".adattributionkit"):
			items += "<string>%s</string>\n" % id.xml_escape()
		content += "<key>AdNetworkIdentifiers</key>\n<array>\n" + items + "</array>\n"

	return content


static func _string(key: String, value: String) -> String:
	return "<key>%s</key>\n<string>%s</string>\n" % [key, value.xml_escape()]


static func _bool(key: String, value: bool) -> String:
	return "<key>%s</key>\n<%s/>\n" % [key, "true" if value else "false"]