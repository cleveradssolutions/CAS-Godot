@tool
extends RefCounted
## Adds a remote Swift Package with products to the app target of a Godot-generated
## Xcode project (project.pbxproj, OpenStep plist format).
##
## Anchors are found by `isa`, not by object IDs, so the patch does not depend on
## the IDs of a specific Godot template version.

## Swift packages need objectVersion 52+ (Xcode 11). Godot 4.7 template uses 46.
const MIN_OBJECT_VERSION := 54

const SECTION_REMOTE := "XCRemoteSwiftPackageReference"
const SECTION_PRODUCT := "XCSwiftPackageProductDependency"


class Result:
	var ok := false
	var text := ""
	var error := ""
	## The project already had the package with this version and these products.
	var skipped := false


## Returns patched pbxproj text in `Result.text`.
## `version` is used as an exact version requirement. When the project already references the
## package (an export into an existing project), its version is updated and missing products
## are added.
static func add_swift_package(pbxproj: String, url: String, version: String,
		products: PackedStringArray) -> Result:
	var result := Result.new()
	if url.is_empty() or version.is_empty() or products.is_empty():
		result.error = "Swift package URL, version and products are required"
		return result

	var text := pbxproj
	var target_id := _find_app_target_id(text)
	if target_id.is_empty():
		result.error = "Application PBXNativeTarget not found"
		return result
	var frameworks_phase_id := _find_frameworks_phase_id(text, target_id)
	if frameworks_phase_id.is_empty():
		result.error = "PBXFrameworksBuildPhase of the application target not found"
		return result
	var project_id := _find_object_id_by_isa(text, "PBXProject")
	if project_id.is_empty():
		result.error = "PBXProject not found"
		return result

	var package_name := url.trim_suffix("/").trim_suffix(".git").get_file()
	var package_comment := "%s \"%s\"" % [SECTION_REMOTE, package_name]
	var package_id := _find_package_id(text, url)
	var is_new := package_id.is_empty()

	if is_new:
		package_id = _make_id(text, "package:" + url)
		var package_object := (
			"\t\t%s /* %s */ = {\n" +
			"\t\t\tisa = %s;\n" +
			"\t\t\trepositoryURL = %s;\n" +
			"\t\t\trequirement = {\n" +
			"\t\t\t\tkind = exactVersion;\n" +
			"\t\t\t\tversion = %s;\n" +
			"\t\t\t};\n" +
			"\t\t};\n") % [package_id, package_comment, SECTION_REMOTE, _quote(url), _quote(version)]
		text = _append_to_list(text, project_id, "packageReferences",
				"\t\t\t\t%s /* %s */,\n" % [package_id, package_comment])
		text = _insert_into_section(text, SECTION_REMOTE, package_object)
		if text.is_empty():
			result.error = "Failed to add the Swift package reference"
			return result
	else:
		text = _set_exact_version(text, package_id, version)
		if text.is_empty():
			result.error = "Failed to update the Swift package version"
			return result

	var existing_products := _find_package_products(text, package_id)
	var build_files := ""
	var phase_entries := ""
	var target_entries := ""
	var product_objects := ""
	for product in products:
		if existing_products.has(product):
			continue
		var product_id := _make_id(text, "product:%s:%s" % [url, product])
		var build_file_id := _make_id(text, "buildfile:%s:%s" % [url, product])
		build_files += "\t\t%s /* %s in Frameworks */ = {isa = PBXBuildFile; productRef = %s /* %s */; };\n" \
				% [build_file_id, product, product_id, product]
		phase_entries += "\t\t\t\t%s /* %s in Frameworks */,\n" % [build_file_id, product]
		target_entries += "\t\t\t\t%s /* %s */,\n" % [product_id, product]
		product_objects += (
			"\t\t%s /* %s */ = {\n" +
			"\t\t\tisa = %s;\n" +
			"\t\t\tpackage = %s /* %s */;\n" +
			"\t\t\tproductName = %s;\n" +
			"\t\t};\n") % [product_id, product, SECTION_PRODUCT, package_id, package_comment, _quote(product)]

	if not build_files.is_empty():
		# Order matters: every step re-reads positions from the current text.
		text = _insert_into_section(text, "PBXBuildFile", build_files)
		text = _append_to_list(text, frameworks_phase_id, "files", phase_entries)
		text = _append_to_list(text, target_id, "packageProductDependencies", target_entries)
		text = _insert_into_section(text, SECTION_PRODUCT, product_objects)
		if text.is_empty():
			result.error = "Failed to add Swift package products"
			return result

	text = _ensure_object_version(text, MIN_OBJECT_VERSION)

	result.ok = true
	result.skipped = text == pbxproj
	result.text = text
	return result


## Patches the file in place. `xcodeproj_path` is the `.xcodeproj` directory.
static func patch_project_file(xcodeproj_path: String, url: String, version: String,
		products: PackedStringArray) -> Result:
	var file_path := xcodeproj_path.path_join("project.pbxproj")
	var source := FileAccess.get_file_as_string(file_path)
	if source.is_empty():
		var failure := Result.new()
		failure.error = "Cannot read %s (%s)" % [file_path, error_string(FileAccess.get_open_error())]
		return failure
	var result := add_swift_package(source, url, version, products)
	if not result.ok or result.skipped:
		return result
	var file := FileAccess.open(file_path, FileAccess.WRITE)
	if file == null:
		result.ok = false
		result.error = "Cannot write %s (%s)" % [file_path, error_string(FileAccess.get_open_error())]
		return result
	file.store_string(result.text)
	return result


# MARK: Object lookup

static func _find_object_id_by_isa(text: String, isa: String) -> String:
	var ids := _find_object_ids_by_isa(text, isa)
	return ids[0] if not ids.is_empty() else ""


static func _find_object_ids_by_isa(text: String, isa: String) -> PackedStringArray:
	var ids := PackedStringArray()
	var regex := RegEx.create_from_string(
			"(?m)^\\s*([0-9A-Fa-f]{24})\\s*(?:/\\*.*?\\*/)?\\s*=\\s*\\{\\s*isa\\s*=\\s*" + isa + "\\s*;")
	for found in regex.search_all(text):
		ids.append(found.get_string(1))
	return ids


static func _find_package_id(text: String, url: String) -> String:
	var url_regex := RegEx.create_from_string("repositoryURL\\s*=\\s*\"?" + _escape_regex(url) + "\"?\\s*;")
	for id in _find_object_ids_by_isa(text, SECTION_REMOTE):
		if url_regex.search(_get_object_body(text, id)) != null:
			return id
	return ""


## Product names of the package, quoted or not in the file.
static func _find_package_products(text: String, package_id: String) -> PackedStringArray:
	var names := PackedStringArray()
	var name_regex := RegEx.create_from_string("productName\\s*=\\s*\"?([^\";]+)\"?\\s*;")
	for id in _find_object_ids_by_isa(text, SECTION_PRODUCT):
		var body := _get_object_body(text, id)
		if body.contains(package_id):
			var found := name_regex.search(body)
			if found != null:
				names.append(found.get_string(1).strip_edges())
	return names


static func _find_app_target_id(text: String) -> String:
	for id in _find_object_ids_by_isa(text, "PBXNativeTarget"):
		var body := _get_object_body(text, id)
		if body.contains("\"com.apple.product-type.application\""):
			return id
	return ""


static func _find_frameworks_phase_id(text: String, target_id: String) -> String:
	var phases := _get_list_items(_get_object_body(text, target_id), "buildPhases")
	var frameworks := _find_object_ids_by_isa(text, "PBXFrameworksBuildPhase")
	for phase in phases:
		if frameworks.has(phase):
			return phase
	return ""


## Returns [body_start, body_end) of the object dictionary: the text between `{` and `}`.
static func _get_object_range(text: String, id: String) -> Vector2i:
	var regex := RegEx.create_from_string(
			"(?m)^\\s*" + id + "\\s*(?:/\\*.*?\\*/)?\\s*=\\s*\\{")
	var found := regex.search(text)
	if found == null:
		return Vector2i(-1, -1)
	var start := found.get_end()
	var end := _find_matching_brace(text, start)
	return Vector2i(start, end)


static func _get_object_body(text: String, id: String) -> String:
	var bounds := _get_object_range(text, id)
	if bounds.x < 0 or bounds.y < 0:
		return ""
	return text.substr(bounds.x, bounds.y - bounds.x)


## `from` points right after an opening `{`. Returns the index of the matching `}`.
## Skips quoted strings and comments.
static func _find_matching_brace(text: String, from: int) -> int:
	var depth := 1
	var i := from
	var length := text.length()
	while i < length:
		var c := text[i]
		if c == "\"":
			i += 1
			while i < length and text[i] != "\"":
				if text[i] == "\\":
					i += 1
				i += 1
		elif c == "/" and i + 1 < length and text[i + 1] == "*":
			var close := text.find("*/", i + 2)
			if close < 0:
				return -1
			i = close + 1
		elif c == "{":
			depth += 1
		elif c == "}":
			depth -= 1
			if depth == 0:
				return i
		i += 1
	return -1


static func _get_list_items(body: String, key: String) -> PackedStringArray:
	var items := PackedStringArray()
	var regex := RegEx.create_from_string("\\b" + key + "\\s*=\\s*\\(([^)]*)\\)")
	var found := regex.search(body)
	if found == null:
		return items
	var id_regex := RegEx.create_from_string("\\b([0-9A-Fa-f]{24})\\b")
	for id in id_regex.search_all(found.get_string(1)):
		items.append(id.get_string(1))
	return items


# MARK: Edits

## Appends entries to the list `key = ( ... );` of the object, creates the list when missing.
## Returns an empty string on failure.
static func _append_to_list(text: String, object_id: String, key: String, entries: String) -> String:
	if text.is_empty():
		return ""
	var bounds := _get_object_range(text, object_id)
	if bounds.x < 0 or bounds.y < 0:
		return ""
	var body := text.substr(bounds.x, bounds.y - bounds.x)
	var regex := RegEx.create_from_string("\\b" + key + "\\s*=\\s*\\(")
	var found := regex.search(body)
	if found != null:
		var list_close := body.find(")", found.get_end())
		if list_close < 0:
			return ""
		# The last item may have no trailing comma: Godot joins plugin entries with ",\n"
		# (`$additional_pbx_frameworks_build`). Add it before appending.
		var last := list_close - 1
		while last >= found.get_end() and body[last] in [" ", "\t", "\n", "\r"]:
			last -= 1
		if last >= found.get_end() and body[last] != "," and body[last] != "(":
			body = body.insert(last + 1, ",")
			text = text.substr(0, bounds.x) + body + text.substr(bounds.y)
			list_close += 1
		# Keep the indentation of the closing parenthesis.
		var line_start := body.rfind("\n", list_close) + 1
		var insert_at := bounds.x + line_start
		if body.substr(line_start, list_close - line_start).strip_edges() != "":
			insert_at = bounds.x + list_close
			entries = "\n" + entries
		return text.insert(insert_at, entries)
	var list := "\t\t\t%s = (\n%s\t\t\t);\n" % [key, entries]
	var close_line := text.rfind("\n", bounds.y) + 1
	return text.insert(close_line, list)


## Inserts objects before `/* End <name> section */`, creates the section when missing.
## Returns an empty string on failure.
static func _insert_into_section(text: String, name: String, objects: String) -> String:
	if text.is_empty():
		return ""
	var end_marker := "/* End %s section */" % name
	var end_index := text.find(end_marker)
	if end_index >= 0:
		return text.insert(end_index, objects)
	var section := "\n/* Begin %s section */\n%s%s\n" % [name, objects, end_marker]
	# Sections are sorted by name; put the new one before the first section with a greater name.
	var regex := RegEx.create_from_string("\\n/\\* Begin (\\w+) section \\*/")
	for found in regex.search_all(text):
		if found.get_string(1) > name:
			return text.insert(found.get_start(), section)
	# After the last section, still inside `objects = { ... }`.
	var last_end := text.rfind(" section */")
	if last_end < 0:
		return ""
	var line_end := text.find("\n", last_end)
	if line_end < 0:
		return ""
	return text.insert(line_end + 1, section)


## Sets `requirement = { kind = exactVersion; version = ...; }` of the package object.
static func _set_exact_version(text: String, package_id: String, version: String) -> String:
	var bounds := _get_object_range(text, package_id)
	if bounds.x < 0 or bounds.y < 0:
		return ""
	var body := text.substr(bounds.x, bounds.y - bounds.x)
	var regex := RegEx.create_from_string("requirement\\s*=\\s*\\{[^}]*\\};")
	var requirement := "requirement = {\n\t\t\t\tkind = exactVersion;\n\t\t\t\tversion = %s;\n\t\t\t};" % _quote(version)
	var found := regex.search(body)
	if found == null:
		return ""
	if found.get_string() == requirement:
		return text
	body = body.substr(0, found.get_start()) + requirement + body.substr(found.get_end())
	return text.substr(0, bounds.x) + body + text.substr(bounds.y)


static func _ensure_object_version(text: String, minimum: int) -> String:
	var regex := RegEx.create_from_string("objectVersion\\s*=\\s*(\\d+)\\s*;")
	var found := regex.search(text)
	if found == null or found.get_string(1).to_int() >= minimum:
		return text
	return text.substr(0, found.get_start()) + "objectVersion = %d;" % minimum + text.substr(found.get_end())


# MARK: Helpers

## Deterministic 24-hex ID: the same package gives the same IDs on every export.
static func _make_id(text: String, key: String) -> String:
	var id := key.sha256_text().substr(0, 24).to_upper()
	var salt := 0
	while text.contains(id):
		salt += 1
		id = (key + str(salt)).sha256_text().substr(0, 24).to_upper()
	return id


static func _escape_regex(value: String) -> String:
	var escaped := ""
	for c in value:
		escaped += ("\\" + c) if ".^$*+?()[]{}|\\/".contains(c) else c
	return escaped


static func _quote(value: String) -> String:
	return "\"%s\"" % value.replace("\\", "\\\\").replace("\"", "\\\"")