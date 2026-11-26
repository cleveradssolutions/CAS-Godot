#pragma once

#include "core/object/class_db.h"
#include "core/object/object.h"

class CASGodotPlugin : public Object {
	GDCLASS(CASGodotPlugin, Object);

	static CASGodotPlugin *singleton;

protected:
	static void _bind_methods();

public:
	static constexpr const char *SINGLETON_NAME = "CASGodot";

	static CASGodotPlugin *get_singleton();

	void initialize(const String &p_cas_id, const Dictionary &p_options);
	bool is_initialized() const;
	String get_sdk_version() const;
	void show_consent_flow();
	void set_settings(const Dictionary &p_values);

	void load_ad(int p_format);
	void set_ad_buffer_size(int p_format, int p_size);
	int get_loaded_ad_count(int p_format) const;
	Dictionary get_ad_content_info(int p_format) const;
	bool is_ad_loaded(int p_format) const;
	void show_ad(int p_format);
	void hide_ad(int p_format);
	PackedInt32Array get_ad_rect(int p_format) const;
	void destroy_ad(int p_format);
	void set_ad_options(int p_format, const Dictionary &p_options);
	void restart_interstitial_interval();

	CASGodotPlugin();
	~CASGodotPlugin();
};

void cas_godot_init();
void cas_godot_deinit();