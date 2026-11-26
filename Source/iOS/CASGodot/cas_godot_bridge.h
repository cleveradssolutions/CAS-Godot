#pragma once

#include <cstdint>
#include <string>
#include <utility>
#include <vector>

enum class CASGodotAdFormat : int {
	INTERSTITIAL = 1,
	REWARDED = 2,
	APP_OPEN = 3,
	BANNER = 4,
	MREC = 5,
};

inline bool cas_godot_is_ad_format(int format) {
	return format >= (int)CASGodotAdFormat::INTERSTITIAL && format <= (int)CASGodotAdFormat::MREC;
}

inline bool cas_godot_is_view_format(int format) {
	return format == (int)CASGodotAdFormat::BANNER || format == (int)CASGodotAdFormat::MREC;
}

enum class CASGodotAdEvent : int {
	LOADED = 0,
	FAILED_TO_LOAD,
	SHOWED,
	FAILED_TO_SHOW,
	CLICKED,
	DISMISSED,
	IMPRESSION,
	EARNED_REWARD,
};

/// Value of a setting or an ad option, converted from a Godot Variant.
struct CASGodotValue {
	enum Type {
		NIL,
		BOOL,
		INT,
		STRING,
		STRING_LIST,
	};
	Type type = NIL;
	bool bool_value = false;
	int64_t int_value = 0;
	std::string string_value;
	std::vector<std::string> list_value;
};

struct CASGodotInitOptions {
	bool test_mode = false;
	bool show_consent_form_if_required = true;
	int debug_geography = -1; // -1: not set.
	int target_audience = -1; // -1: not set.
	std::vector<std::string> test_device_ids;
	std::vector<std::pair<std::string, std::string>> mediation_extras;
	std::string framework_version;
};

struct CASGodotInitResult {
	std::string error; // Empty on success. Values: CASInitializationError constants.
	std::string country_code;
	bool is_consent_required = false;
	int consent_flow_status = 0; // CASConsentFlowStatus raw value.
};

struct CASGodotAdError {
	int code = 0; // CASErrorCode raw value.
	std::string message;
};

struct CASGodotAdInfo {
	std::string format;
	std::string source_name;
	int source_id = 0;
	std::string source_unit_id;
	std::string creative_id;
	double revenue = 0.0;
	int revenue_precision = 0;
	std::string placement;
	int64_t impression_depth = 0;
	double revenue_total = 0.0;
};

// MARK: Plugin -> CAS (cas_godot_bridge.mm)

void cas_bridge_initialize(const std::string &cas_id, const CASGodotInitOptions &options);
bool cas_bridge_is_initialized();
std::string cas_bridge_get_sdk_version();
void cas_bridge_show_consent_flow();

/// False for an unknown name or a wrong value type.
bool cas_bridge_set_setting(const std::string &name, const CASGodotValue &value);

void cas_bridge_load_ad(CASGodotAdFormat format);
/// Screen formats only: keeps up to 4 ads loaded with autoload, 0: one ad loaded by `load` only.
void cas_bridge_set_ad_buffer_size(CASGodotAdFormat format, int size);
bool cas_bridge_is_ad_loaded(CASGodotAdFormat format);
int cas_bridge_get_loaded_ad_count(CASGodotAdFormat format);
/// Info of the ad that `show` would present now (the highest revenue), false when nothing is loaded.
bool cas_bridge_get_ad_content_info(CASGodotAdFormat format, CASGodotAdInfo *r_info);
/// Screen formats: presents the ad. View formats: makes the ad view visible.
void cas_bridge_show_ad(CASGodotAdFormat format);
/// View formats only: hides the ad view, the ad stays loaded.
void cas_bridge_hide_ad(CASGodotAdFormat format);
/// View formats only: frame of the visible loaded ad in Godot window pixels, false otherwise.
bool cas_bridge_get_ad_rect(CASGodotAdFormat format, int r_rect[4]);
void cas_bridge_destroy_ad(CASGodotAdFormat format);
/// False for an unknown name, a wrong value type or an option the format does not support.
bool cas_bridge_set_ad_option(CASGodotAdFormat format, const std::string &name, const CASGodotValue &value);
void cas_bridge_restart_interstitial_interval();

void cas_bridge_shutdown();

// MARK: CAS -> Plugin (cas_godot_plugin.mm)

void cas_godot_on_initialized(const CASGodotInitResult &result);
void cas_godot_on_consent_flow_dismissed(int status);
/// Pauses / resumes the game while a fullscreen ad is on screen, like Godot does when the app is inactive.
void cas_godot_set_game_paused(bool paused);
void cas_godot_on_ad_event(CASGodotAdFormat format, CASGodotAdEvent event,
		const CASGodotAdError *error, const CASGodotAdInfo *info);