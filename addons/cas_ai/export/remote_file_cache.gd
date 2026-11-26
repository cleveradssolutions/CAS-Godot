@tool
extends RefCounted
## Blocking HTTPS GET with a file cache, for use during export (export runs on the main thread).
## Cache: res://.godot/cas_ai/cache. Expiry: 12 hours.
## On a network error a stale cache entry is used.

const CACHE_DIR := "res://.godot/cas_ai/cache"
const EXPIRE_SECONDS := 12 * 60 * 60
const TIMEOUT_MSEC := 15000
const MAX_REDIRECTS := 3


class Response:
	var ok := false
	var status := 0
	var body := PackedByteArray()
	## Lower-case header names.
	var headers := {}
	var error := ""


## Returns the cached or downloaded response. Non-2xx responses are not cached.
static func fetch(url: String) -> Response:
	var cache_path := CACHE_DIR.path_join(url.md5_text())
	var cached := _read_cache(cache_path)
	if cached != null and not _is_expired(cache_path):
		return cached

	var response := _download(url)
	if response.ok:
		_write_cache(cache_path, response)
		return response
	if cached != null:
		push_warning("[CAS.AI] %s (%s), using cached data" % [response.error, url])
		return cached
	return response


static func _is_expired(cache_path: String) -> bool:
	var modified := FileAccess.get_modified_time(cache_path + ".body")
	return Time.get_unix_time_from_system() - modified > EXPIRE_SECONDS


static func _read_cache(cache_path: String) -> Response:
	if not FileAccess.file_exists(cache_path + ".body") or not FileAccess.file_exists(cache_path + ".json"):
		return null
	var meta = JSON.parse_string(FileAccess.get_file_as_string(cache_path + ".json"))
	if not meta is Dictionary:
		return null
	var response := Response.new()
	response.ok = true
	response.status = int(meta.get("status", 200))
	response.headers = meta.get("headers", {})
	response.body = FileAccess.get_file_as_bytes(cache_path + ".body")
	return response


static func _write_cache(cache_path: String, response: Response) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))
	var body := FileAccess.open(cache_path + ".body", FileAccess.WRITE)
	var meta := FileAccess.open(cache_path + ".json", FileAccess.WRITE)
	if body == null or meta == null:
		return
	body.store_buffer(response.body)
	meta.store_string(JSON.stringify({"status": response.status, "headers": response.headers}))


static func _download(url: String) -> Response:
	var response := Response.new()
	var current := url
	for redirect in MAX_REDIRECTS + 1:
		response = _request(current)
		if response.status in [301, 302, 303, 307, 308] and response.headers.has("location"):
			current = str(response.headers["location"])
			continue
		break
	if response.error.is_empty() and (response.status < 200 or response.status >= 300):
		response.error = "HTTP %d" % response.status
	response.ok = response.error.is_empty()
	return response


static func _request(url: String) -> Response:
	var response := Response.new()
	var regex := RegEx.create_from_string("^(https?)://([^/:]+)(?::(\\d+))?(/.*)?$")
	var parts := regex.search(url)
	if parts == null:
		response.error = "Invalid URL"
		return response
	var tls := parts.get_string(1) == "https"
	var host := parts.get_string(2)
	var port := parts.get_string(3).to_int() if not parts.get_string(3).is_empty() else (443 if tls else 80)
	var path := parts.get_string(4) if not parts.get_string(4).is_empty() else "/"

	var client := HTTPClient.new()
	_apply_editor_proxy(client)
	var error := client.connect_to_host(host, port, TLSOptions.client() if tls else null)
	if error != OK:
		response.error = "Connection failed: " + error_string(error)
		return response

	var deadline := Time.get_ticks_msec() + TIMEOUT_MSEC
	while client.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]:
		client.poll()
		if Time.get_ticks_msec() > deadline:
			response.error = "Connection timeout"
			return response
		OS.delay_msec(10)
	if client.get_status() != HTTPClient.STATUS_CONNECTED:
		response.error = "Cannot connect to " + host
		return response

	error = client.request(HTTPClient.METHOD_GET, path, ["User-Agent: CAS.AI-Godot", "Accept: */*"])
	if error != OK:
		response.error = "Request failed: " + error_string(error)
		return response
	while client.get_status() == HTTPClient.STATUS_REQUESTING:
		client.poll()
		if Time.get_ticks_msec() > deadline:
			response.error = "Request timeout"
			return response
		OS.delay_msec(10)

	if not client.has_response():
		response.error = "No response from " + host
		return response
	response.status = client.get_response_code()
	var headers := client.get_response_headers_as_dictionary()
	for key in headers:
		response.headers[str(key).to_lower()] = headers[key]

	var body := PackedByteArray()
	while client.get_status() == HTTPClient.STATUS_BODY:
		client.poll()
		var chunk := client.read_response_body_chunk()
		if chunk.is_empty():
			if Time.get_ticks_msec() > deadline:
				response.error = "Download timeout"
				return response
			OS.delay_msec(10)
		else:
			body.append_array(chunk)
	response.body = body
	client.close()
	return response


## Uses Editor Settings > Network > HTTP Proxy when it is set.
static func _apply_editor_proxy(client: HTTPClient) -> void:
	if not Engine.is_editor_hint():
		return
	var settings := EditorInterface.get_editor_settings()
	if settings == null:
		return
	var host := str(settings.get_setting("network/http_proxy/host")) if settings.has_setting("network/http_proxy/host") else ""
	var port := int(settings.get_setting("network/http_proxy/port")) if settings.has_setting("network/http_proxy/port") else 8080
	if not host.is_empty():
		client.set_http_proxy(host, port)
		client.set_https_proxy(host, port)