
@tool
extends RefCounted

const Settings = preload(
	"res://addons/cas_ai/cas_settings.gd"
)

const PLUGIN_ID := "com.cleveradssolutions.gradle-plugin"
const GRADLE_PATH := "res://android/build/build.gradle"

const AGP_CONFIG_PATH := "res://android/build/config.gradle"
const GRADLE_WRAPPER_PATH := "res://android/build/gradle/wrapper/gradle-wrapper.properties"

const MIN_AGP_VERSION := "8.10.1"
const MIN_GRADLE_VERSION := "8.11.1"


static func _error(message: String) -> Dictionary:
	return {
		"ok": false,
		"needs_write": false,
		"message": message
	}


static func _create_cas_config() -> Dictionary:
	var solution := Settings.get_android_solution()
	var adapters := Settings.get_android_adapters()

	if solution < 0 or solution >= Settings.ANDROID_SOLUTIONS.size():
		return _error("Invalid Android CAS solution.")

	var lines := PackedStringArray()

	var solution_property: String = Settings.ANDROID_SOLUTIONS[solution]

	if not solution_property.is_empty():
		lines.append("    " + solution_property + " = true")

	if not adapters.is_empty():
		lines.append("    adapters {")

		for adapter in adapters:
			if not Settings.ANDROID_SUPPORTED_ADAPTERS.has(adapter):
				return _error(
					"Unsupported CAS Android adapter: " + adapter
				)

			lines.append("        " + adapter + " = true")

		lines.append("    }")

	return {
		"ok": true,
		"content": "\n".join(lines)
	}


static func _update_cas_block(
	cas_text: String,
	generated: String
) -> Dictionary:
	var lines := cas_text.split("\n")
	var result := PackedStringArray()

	var solution_regex := RegEx.new()
	solution_regex.compile(
		"^(includeOptimalAds|includeFamiliesAds"
		+ "|includeVPNCompliantAds)[ \\t]*=[ \\t]*"
		+ "(true|false)(?:[ \\t]*//.*)?$"
	)

	var adapters_open_regex := RegEx.new()
	adapters_open_regex.compile(
		"^[ \\t]*adapters[ \\t]*\\{[ \\t]*(?://.*)?$"
	)

	var adapter_entry_regex := RegEx.new()
	adapter_entry_regex.compile(
		"^([A-Za-z][A-Za-z0-9_]*)[ \\t]*=[ \\t]*"
		+ "(true|false)(?:[ \\t]*//.*)?$"
	)

	var index := 0

	while index < lines.size():
		var line := lines[index]
		var trimmed := line.strip_edges()

		# Remove markers from the previous implementation.
		if (
			trimmed == "// CAS GODOT MANAGED BEGIN"
			or trimmed == "// CAS GODOT MANAGED END"
		):
			index += 1
			continue

		# Remove the previous solution.
		if solution_regex.search(trimmed) != null:
			index += 1
			continue

		# Reject unknown syntax for managed solution fields.
		if (
			trimmed.begins_with("includeOptimalAds")
			or trimmed.begins_with("includeFamiliesAds")
			or trimmed.begins_with("includeVPNCompliantAds")
		):
			return _error(
				"Unsupported CAS solution configuration syntax."
			)

		# Remove the previous adapters block.
		if adapters_open_regex.search(line) != null:
			index += 1
			var closed := false

			while index < lines.size():
				var entry := lines[index].strip_edges()

				if entry == "}":
					closed = true
					break

				if (
					not entry.is_empty()
					and not entry.begins_with("//")
				):
					var matched := adapter_entry_regex.search(entry)

					if matched == null:
						return _error(
							"Unsupported CAS adapters configuration."
						)

					var adapter_name := matched.get_string(1)

					if not Settings.ANDROID_SUPPORTED_ADAPTERS.has(
						adapter_name
					):
						return _error(
							"Unknown existing CAS adapter: "
							+ adapter_name
						)

				index += 1

			if not closed:
				return _error("Unclosed CAS adapters block.")

			index += 1
			continue

		if trimmed.begins_with("adapters"):
			return _error(
				"Unsupported custom CAS adapters block."
			)

		# Preserve unrelated Gradle settings and comments.
		result.append(line)
		index += 1

	if result.is_empty():
		return _error("Empty CAS Gradle block.")

	var last_index := result.size() - 1

	if result[last_index].strip_edges() != "}":
		return _error("Invalid CAS Gradle block closing brace.")

	var output := PackedStringArray()

	# Preserve the existing CAS block except the closing brace.
	for i in range(last_index):
		output.append(result[i])

	# Insert the current project configuration.
	if not generated.is_empty():
		for generated_line in generated.split("\n"):
			output.append(generated_line)

	# Restore the closing brace.
	output.append(result[last_index])

	return {
		"ok": true,
		"content": "\n".join(output)
	}


static func prepare() -> Dictionary:
	var path := ProjectSettings.globalize_path(GRADLE_PATH)

	if not FileAccess.file_exists(path):
		return _error(
			"Android Build Template not installed. "
			+ "Use Project > Install Android Build Template."
		)

	var original := FileAccess.get_file_as_string(path)

	if original.is_empty():
		return _error("Cannot read Android build.gradle.")

	var sdk_version := Settings.get_android_sdk_version()

	var version_regex := RegEx.new()
	version_regex.compile(
		"^[0-9]+\\.[0-9]+\\.[0-9]+"
		+ "(?:-[A-Za-z0-9.]+)?$"
	)

	if version_regex.search(sdk_version) == null:
		return _error("Invalid CAS Android SDK version.")

	var config := _create_cas_config()

	if not config["ok"]:
		return config

	var generated: String = config["content"]
	var updated := original

	# Find the Android application plugins block.
	var plugins_regex := RegEx.new()
	plugins_regex.compile("(?ms)^plugins\\s*\\{.*?^\\}")

	var plugins_match := plugins_regex.search(updated)

	if plugins_match == null:
		return _error("Gradle plugins block not found.")

	var plugins_text := plugins_match.get_string()

	if not plugins_text.contains("com.android.application"):
		return _error(
			"Android application plugin not found."
		)

	# Find the existing CAS Gradle Plugin declaration.
	var plugin_regex := RegEx.new()
	plugin_regex.compile(
		"\\bid\\s*\\(?\\s*['\"]"
		+ PLUGIN_ID.replace(".", "\\.")
		+ "['\"]\\s*\\)?\\s+version\\s+['\"]([^'\"]+)['\"]"
	)

	var declarations := plugin_regex.search_all(plugins_text)

	if declarations.size() > 1:
		return _error(
			"Duplicate CAS Gradle Plugin declarations."
		)

	if declarations.size() == 1:
		var existing_version := declarations[0].get_string(1)

		if existing_version != sdk_version:
			if not plugins_text.contains("// CAS Godot integration"):
				return _error(
					"CAS Gradle Plugin version conflict: "
					+ existing_version
					+ " (expected " + sdk_version + ")."
				)

			var version_start := (
				plugins_match.get_start()
				+ declarations[0].get_start(1)
			)

			updated = (
				updated.substr(0, version_start)
				+ sdk_version
				+ updated.substr(
					version_start + existing_version.length()
				)
			)
	else:
		if updated.contains(PLUGIN_ID):
			return _error(
				"CAS Gradle Plugin referenced outside "
				+ "the recognized plugins block."
			)

		var declaration := (
			"\n    // CAS Godot integration\n"
			+ "    id '" + PLUGIN_ID
			+ "' version '" + sdk_version + "'\n"
		)

		updated = updated.insert(
			plugins_match.get_end() - 1,
			declaration
		)

	# Find or create the CAS configuration block.
	var cas_regex := RegEx.new()
	cas_regex.compile("(?ms)^cas\\s*\\{.*?^\\}")

	var cas_matches := cas_regex.search_all(updated)

	if cas_matches.size() > 1:
		return _error("Multiple CAS Gradle blocks found.")

	if cas_matches.is_empty():
		if updated.contains("cas {"):
			return _error(
				"Unsupported custom CAS Gradle block."
			)

		updated += "\n\ncas {\n"

		if not generated.is_empty():
			updated += generated + "\n"

		updated += "}\n"
	else:
		var cas_match := cas_matches[0]

		var update_result := _update_cas_block(
			cas_match.get_string(),
			generated
		)

		if not update_result["ok"]:
			return update_result

		updated = (
			updated.substr(0, cas_match.get_start())
			+ str(update_result["content"])
			+ updated.substr(cas_match.get_end())
		)

	return {
		"ok": true,
		"needs_write": updated != original,
		"content": updated,
		"message": (
			"CAS Android Gradle configuration needs update."
			if updated != original
			else "CAS Android Gradle already configured."
		)
	}



static func _version_is_lower(current: String, minimum: String) -> bool:
	var current_parts := current.split(".")
	var minimum_parts := minimum.split(".")

	for i in range(3):
		var current_number := (
			int(current_parts[i]) if i < current_parts.size() else 0
		)
		var minimum_number := (
			int(minimum_parts[i]) if i < minimum_parts.size() else 0
		)

		if current_number < minimum_number:
			return true

		if current_number > minimum_number:
			return false

	return false


static func _prepare_agp() -> Dictionary:
	var config_path := ProjectSettings.globalize_path(
		AGP_CONFIG_PATH
	)

	if not FileAccess.file_exists(config_path):
		return _error(
			"Godot Android config.gradle not found. "
			+ "Install the Android Build Template first."
		)

	var original := FileAccess.get_file_as_string(config_path)

	if original.is_empty():
		return _error("Cannot read Android config.gradle.")

	var agp_regex := RegEx.new()
	agp_regex.compile(
		"(?m)^[ \t]*androidGradlePlugin[ \t]*:[ \t]*"
		+ "['\"]([0-9]+\\.[0-9]+\\.[0-9]+)['\"]"
	)

	var matches := agp_regex.search_all(original)

	if matches.size() != 1:
		return _error(
			"Unsupported Android Gradle Plugin configuration."
		)

	var match_result := matches[0]
	var current_version := match_result.get_string(1)

	# Verify Gradle Wrapper compatibility.
	var wrapper_path := ProjectSettings.globalize_path(
		GRADLE_WRAPPER_PATH
	)

	if not FileAccess.file_exists(wrapper_path):
		return _error("Android Gradle Wrapper not found.")

	var wrapper_text := FileAccess.get_file_as_string(
		wrapper_path
	)

	var wrapper_regex := RegEx.new()
	wrapper_regex.compile(
		"gradle-([0-9]+(?:\\.[0-9]+){1,2})-(?:bin|all)\\.zip"
	)

	var wrapper_match := wrapper_regex.search(wrapper_text)

	if wrapper_match == null:
		return _error(
			"Cannot determine Android Gradle Wrapper version."
		)

	var gradle_version := wrapper_match.get_string(1)

	if _version_is_lower(gradle_version, MIN_GRADLE_VERSION):
		return _error(
			"Gradle " + gradle_version
			+ " is too old for AGP " + MIN_AGP_VERSION
			+ ". Gradle " + MIN_GRADLE_VERSION
			+ " or newer is required."
		)

	var updated := original

	# Upgrade only. Never downgrade an existing newer AGP.
	if _version_is_lower(current_version, MIN_AGP_VERSION):
		updated = (
			original.substr(0, match_result.get_start(1))
			+ MIN_AGP_VERSION
			+ original.substr(match_result.get_end(1))
		)

	return {
		"ok": true,
		"needs_write": updated != original,
		"content": updated,
		"current_version": current_version,
		"target_version": (
			MIN_AGP_VERSION
			if updated != original
			else current_version
		),
		"message": "Android Gradle Plugin checked."
	}


static func prepare_setup() -> Dictionary:
	# Existing CAS Gradle configuration.
	var cas_state := prepare()

	if not cas_state["ok"]:
		return cas_state

	# Android Gradle Plugin configuration.
	var agp_state := _prepare_agp()

	if not agp_state["ok"]:
		return agp_state

	var needs_write := (
		bool(cas_state["needs_write"])
		or bool(agp_state["needs_write"])
	)

	return {
		"ok": true,
		"needs_write": needs_write,
		"cas": cas_state,
		"agp": agp_state,
		"message": (
			"Android Gradle configuration needs update."
			if needs_write
			else "Android Gradle already configured."
		)
	}



static func verify() -> String:
	var state := prepare_setup()

	if not state["ok"]:
		return str(state["message"])

	if state["needs_write"]:
		return ("Android Gradle configuration is incomplete. Run CAS: Configure Android.")

	return ""


static func _write_verified(path: String, content: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)

	if file == null:
		return false

	file.store_string(content)
	file.close()

	return FileAccess.get_file_as_string(path) == content


static func _restore_changes(changes: Array[Dictionary]) -> bool:
	var restored := true

	for change in changes:
		if not _write_verified(
			str(change["path"]),
			str(change["before"])
		):
			restored = false

	return restored


static func configure() -> Dictionary:
	var state := prepare_setup()

	if not state["ok"] or not state["needs_write"]:
		return state

	var changes: Array[Dictionary] = []
	var changed_files := PackedStringArray()

	# AGP configuration.
	var agp: Dictionary = state["agp"]

	if agp["needs_write"]:
		var path := ProjectSettings.globalize_path(
			AGP_CONFIG_PATH
		)

		changes.append({"path": path,
			"before": FileAccess.get_file_as_string(path),
			"after": str(agp["content"])
		})

		changed_files.append("config.gradle: AGP " + str(agp["current_version"]) + " -> "
			+ str(agp["target_version"]))

	var cas: Dictionary = state["cas"]

	if cas["needs_write"]:
		var path := ProjectSettings.globalize_path(GRADLE_PATH)

		changes.append({"path": path,
			"before": FileAccess.get_file_as_string(path),
			"after": str(cas["content"])
		})

		changed_files.append("build.gradle: CAS configuration updated")

	var attempted: Array[Dictionary] = []

	for change in changes:
		attempted.append(change)

		if not _write_verified(
			str(change["path"]),
			str(change["after"])
		):
			var restored := _restore_changes(attempted)

			return _error("Failed to write Gradle configuration. Previous content restored."
					if restored
					else "Automatic restoration failed. Check files manually.")

	var validation := verify()

	if not validation.is_empty():
		var restored := _restore_changes(changes)

		return _error("Gradle verification failed: " + validation
			+ (" Previous content restored." if restored
				else " Automatic restoration failed. Check files manually."))

	return {
		"ok": true,
		"needs_write": false,
		"message": (
			"CAS Android Gradle configured successfully.\n"
			+ "\n".join(changed_files)
		)
	}
