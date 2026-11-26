#include "cas_godot_plugin.h"

#include "cas_godot_bridge.h"

#include "core/config/engine.h"
#include "core/os/os.h"

CASGodotPlugin *CASGodotPlugin::singleton = nullptr;

static String to_godot_string(const std::string &p_value) {
	return String::utf8(p_value.c_str());
}

static std::string to_std_string(const String &p_value) {
	return std::string(p_value.utf8().get_data());
}

/// Returns false for Variant types the contract does not use.
static bool to_bridge_value(const Variant &p_value, CASGodotValue &r_value) {
	switch (p_value.get_type()) {
		case Variant::NIL:
			r_value.type = CASGodotValue::NIL;
			return true;
		case Variant::BOOL:
			r_value.type = CASGodotValue::BOOL;
			r_value.bool_value = p_value;
			return true;
		case Variant::INT:
			r_value.type = CASGodotValue::INT;
			r_value.int_value = p_value;
			return true;
		case Variant::STRING:
		case Variant::STRING_NAME:
			r_value.type = CASGodotValue::STRING;
			r_value.string_value = to_std_string(p_value);
			return true;
		case Variant::PACKED_STRING_ARRAY:
		case Variant::ARRAY: {
			r_value.type = CASGodotValue::STRING_LIST;
			const PackedStringArray list = p_value;
			for (const String &item : list) {
				r_value.list_value.push_back(to_std_string(item));
			}
			return true;
		}
		default:
			return false;
	}
}

static Dictionary to_dictionary(const CASGodotAdInfo &p_info);

static bool check_format(int p_format) {
	ERR_FAIL_COND_V_MSG(!cas_godot_is_ad_format(p_format), false,
			vformat("[CAS.AI] Unsupported ad format %d.", p_format));
	return true;
}

void CASGodotPlugin::_bind_methods() {
	ClassDB::bind_method(D_METHOD("initialize", "cas_id", "options"), &CASGodotPlugin::initialize);
	ClassDB::bind_method(D_METHOD("is_initialized"), &CASGodotPlugin::is_initialized);
	ClassDB::bind_method(D_METHOD("get_sdk_version"), &CASGodotPlugin::get_sdk_version);
	ClassDB::bind_method(D_METHOD("show_consent_flow"), &CASGodotPlugin::show_consent_flow);
	ClassDB::bind_method(D_METHOD("set_settings", "values"), &CASGodotPlugin::set_settings);

	ClassDB::bind_method(D_METHOD("load_ad", "format"), &CASGodotPlugin::load_ad);
	ClassDB::bind_method(D_METHOD("set_ad_buffer_size", "format", "size"), &CASGodotPlugin::set_ad_buffer_size);
	ClassDB::bind_method(D_METHOD("get_loaded_ad_count", "format"), &CASGodotPlugin::get_loaded_ad_count);
	ClassDB::bind_method(D_METHOD("get_ad_content_info", "format"), &CASGodotPlugin::get_ad_content_info);
	ClassDB::bind_method(D_METHOD("is_ad_loaded", "format"), &CASGodotPlugin::is_ad_loaded);
	ClassDB::bind_method(D_METHOD("show_ad", "format"), &CASGodotPlugin::show_ad);
	ClassDB::bind_method(D_METHOD("hide_ad", "format"), &CASGodotPlugin::hide_ad);
	ClassDB::bind_method(D_METHOD("get_ad_rect", "format"), &CASGodotPlugin::get_ad_rect);
	ClassDB::bind_method(D_METHOD("destroy_ad", "format"), &CASGodotPlugin::destroy_ad);
	ClassDB::bind_method(D_METHOD("set_ad_options", "format", "options"), &CASGodotPlugin::set_ad_options);
	ClassDB::bind_method(D_METHOD("restart_interstitial_interval"), &CASGodotPlugin::restart_interstitial_interval);

	ADD_SIGNAL(MethodInfo("initialized", PropertyInfo(Variant::DICTIONARY, "status")));
	ADD_SIGNAL(MethodInfo("consent_flow_dismissed", PropertyInfo(Variant::INT, "status")));
	ADD_SIGNAL(MethodInfo("ad_event", PropertyInfo(Variant::INT, "format"), PropertyInfo(Variant::INT, "event"),
			PropertyInfo(Variant::DICTIONARY, "data")));
}

CASGodotPlugin *CASGodotPlugin::get_singleton() {
	return singleton;
}

void CASGodotPlugin::initialize(const String &p_cas_id, const Dictionary &p_options) {
	const String cas_id = p_cas_id.strip_edges();
	ERR_FAIL_COND_MSG(cas_id.is_empty(), "[CAS.AI] CAS ID is empty.");

	CASGodotInitOptions options;
	options.test_mode = p_options.get("test_mode", false);
	options.show_consent_form_if_required = p_options.get("show_consent_form_if_required", true);
	options.debug_geography = p_options.get("debug_geography", -1);
	options.target_audience = p_options.get("target_audience", -1);
	options.framework_version = to_std_string(p_options.get("framework_version", String()));
	const PackedStringArray test_devices = p_options.get("test_device_ids", PackedStringArray());
	for (const String &device : test_devices) {
		options.test_device_ids.push_back(to_std_string(device));
	}
	const Dictionary extras = p_options.get("mediation_extras", Dictionary());
	for (const KeyValue<Variant, Variant> &extra : extras) {
		options.mediation_extras.emplace_back(to_std_string(extra.key), to_std_string(extra.value));
	}
	cas_bridge_initialize(to_std_string(cas_id), options);
}

bool CASGodotPlugin::is_initialized() const {
	return cas_bridge_is_initialized();
}

String CASGodotPlugin::get_sdk_version() const {
	return to_godot_string(cas_bridge_get_sdk_version());
}

void CASGodotPlugin::show_consent_flow() {
	cas_bridge_show_consent_flow();
}

void CASGodotPlugin::set_settings(const Dictionary &p_values) {
	for (const KeyValue<Variant, Variant> &entry : p_values) {
		CASGodotValue value;
		ERR_CONTINUE_MSG(!to_bridge_value(entry.value, value) || !cas_bridge_set_setting(to_std_string(entry.key), value),
				vformat("[CAS.AI] Invalid setting '%s' = %s.", entry.key, entry.value));
	}
}

void CASGodotPlugin::load_ad(int p_format) {
	if (check_format(p_format)) {
		cas_bridge_load_ad((CASGodotAdFormat)p_format);
	}
}

void CASGodotPlugin::set_ad_buffer_size(int p_format, int p_size) {
	if (!check_format(p_format)) {
		return;
	}
	ERR_FAIL_COND_MSG(cas_godot_is_view_format(p_format),
			vformat("[CAS.AI] set_ad_buffer_size is not supported by banner formats (%d).", p_format));
	cas_bridge_set_ad_buffer_size((CASGodotAdFormat)p_format, p_size);
}

int CASGodotPlugin::get_loaded_ad_count(int p_format) const {
	return check_format(p_format) ? cas_bridge_get_loaded_ad_count((CASGodotAdFormat)p_format) : 0;
}

Dictionary CASGodotPlugin::get_ad_content_info(int p_format) const {
	CASGodotAdInfo info;
	if (check_format(p_format) && cas_bridge_get_ad_content_info((CASGodotAdFormat)p_format, &info)) {
		return to_dictionary(info);
	}
	return Dictionary();
}

bool CASGodotPlugin::is_ad_loaded(int p_format) const {
	return check_format(p_format) && cas_bridge_is_ad_loaded((CASGodotAdFormat)p_format);
}

void CASGodotPlugin::show_ad(int p_format) {
	if (check_format(p_format)) {
		cas_bridge_show_ad((CASGodotAdFormat)p_format);
	}
}

void CASGodotPlugin::hide_ad(int p_format) {
	if (!check_format(p_format)) {
		return;
	}
	ERR_FAIL_COND_MSG(!cas_godot_is_view_format(p_format),
			vformat("[CAS.AI] hide_ad is supported by banner formats only, not %d.", p_format));
	cas_bridge_hide_ad((CASGodotAdFormat)p_format);
}

PackedInt32Array CASGodotPlugin::get_ad_rect(int p_format) const {
	PackedInt32Array result;
	int rect[4];
	if (cas_godot_is_view_format(p_format) && cas_bridge_get_ad_rect((CASGodotAdFormat)p_format, rect)) {
		result = { rect[0], rect[1], rect[2], rect[3] };
	}
	return result;
}

void CASGodotPlugin::destroy_ad(int p_format) {
	if (check_format(p_format)) {
		cas_bridge_destroy_ad((CASGodotAdFormat)p_format);
	}
}

void CASGodotPlugin::set_ad_options(int p_format, const Dictionary &p_options) {
	if (!check_format(p_format)) {
		return;
	}
	for (const KeyValue<Variant, Variant> &entry : p_options) {
		CASGodotValue value;
		ERR_CONTINUE_MSG(!to_bridge_value(entry.value, value) ||
						!cas_bridge_set_ad_option((CASGodotAdFormat)p_format, to_std_string(entry.key), value),
				vformat("[CAS.AI] Invalid option '%s' = %s for ad format %d.", entry.key, entry.value, p_format));
	}
}

void CASGodotPlugin::restart_interstitial_interval() {
	cas_bridge_restart_interstitial_interval();
}

CASGodotPlugin::CASGodotPlugin() {
	ERR_FAIL_COND(singleton != nullptr);
	singleton = this;
}

CASGodotPlugin::~CASGodotPlugin() {
	cas_bridge_shutdown();
	if (singleton == this) {
		singleton = nullptr;
	}
}

// MARK: Bridge callbacks (main thread)

static Dictionary to_dictionary(const CASGodotAdInfo &p_info) {
	Dictionary data;
	data["format"] = to_godot_string(p_info.format);
	data["source_name"] = to_godot_string(p_info.source_name);
	data["source_id"] = p_info.source_id;
	data["source_unit_id"] = to_godot_string(p_info.source_unit_id);
	data["creative_id"] = to_godot_string(p_info.creative_id);
	data["revenue"] = p_info.revenue;
	data["revenue_precision"] = p_info.revenue_precision;
	data["placement"] = to_godot_string(p_info.placement);
	data["impression_depth"] = p_info.impression_depth;
	data["revenue_total"] = p_info.revenue_total;
	return data;
}

void cas_godot_on_initialized(const CASGodotInitResult &p_result) {
	CASGodotPlugin *plugin = CASGodotPlugin::get_singleton();
	if (plugin == nullptr) {
		return;
	}
	Dictionary status;
	status["error"] = to_godot_string(p_result.error);
	status["country_code"] = to_godot_string(p_result.country_code);
	status["is_consent_required"] = p_result.is_consent_required;
	status["consent_flow_status"] = p_result.consent_flow_status;
	plugin->emit_signal(SNAME("initialized"), status);
}

void cas_godot_on_consent_flow_dismissed(int p_status) {
	CASGodotPlugin *plugin = CASGodotPlugin::get_singleton();
	if (plugin != nullptr) {
		plugin->emit_signal(SNAME("consent_flow_dismissed"), p_status);
	}
}

void cas_godot_on_ad_event(CASGodotAdFormat p_format, CASGodotAdEvent p_event,
		const CASGodotAdError *p_error, const CASGodotAdInfo *p_info) {
	CASGodotPlugin *plugin = CASGodotPlugin::get_singleton();
	if (plugin == nullptr) {
		return;
	}
	Dictionary data;
	if (p_info != nullptr) {
		data = to_dictionary(*p_info);
	}
	if (p_error != nullptr) {
		data["code"] = p_error->code;
		data["message"] = to_godot_string(p_error->message);
	}
	plugin->emit_signal(SNAME("ad_event"), (int)p_format, (int)p_event, data);
}

// OS singleton on iOS (drivers/apple_embedded/os_apple_embedded.h). Its header needs the engine's
// Objective-C build setup, so only the two public non-virtual methods used here are declared.
// They are what Godot calls when the app becomes inactive / active: the main loop, rendering and
// audio stop, scripts get NOTIFICATION_APPLICATION_FOCUS_OUT / FOCUS_IN.
class OS_AppleEmbedded {
public:
	void on_focus_out();
	void on_focus_in();
};

void cas_godot_set_game_paused(bool p_paused) {
	// OS_AppleEmbedded derives from OS through single inheritance: the same address.
	OS_AppleEmbedded *os = reinterpret_cast<OS_AppleEmbedded *>(OS::get_singleton());
	if (p_paused) {
		os->on_focus_out();
	} else {
		os->on_focus_in();
	}
}

// MARK: Godot plugin entry points (names are referenced by CASGodot.gdip)

static CASGodotPlugin *plugin_instance = nullptr;

void cas_godot_init() {
	plugin_instance = memnew(CASGodotPlugin);
	Engine::get_singleton()->add_singleton(Engine::Singleton(CASGodotPlugin::SINGLETON_NAME, plugin_instance));
}

void cas_godot_deinit() {
	if (plugin_instance != nullptr) {
		memdelete(plugin_instance);
		plugin_instance = nullptr;
	}
}