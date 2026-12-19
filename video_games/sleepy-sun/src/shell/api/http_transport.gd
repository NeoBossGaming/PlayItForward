class_name HttpTransport
extends Node
## One JSON POST, awaited. The only place in the project that touches
## Godot's HTTPRequest, so HttpApi can be tested with a fake that extends this.
##
## Returns:
##
##     {"status": int, "json": Variant, "error": String}
##
## `status` is the HTTP status, or 0 when no answer arrived. `error` is ""
## when an answer arrived (even a 4xx or 5xx one) and a short reason
## ("timeout", "cannot connect", ...) when none did. `json` is the parsed
## body, or null when the body was empty or not JSON.


func post(url: String, body: Dictionary, timeout: float) -> Dictionary:
	var request := HTTPRequest.new()
	request.timeout = timeout
	add_child(request)
	var started := request.request(url, PackedStringArray(["Content-Type: application/json"]),
			HTTPClient.METHOD_POST, JSON.stringify(body))
	if started != OK:
		request.queue_free()
		return {"status": 0, "json": null, "error": "cannot start request (%s)"
				% error_string(started)}
	var answer: Array = await request.request_completed
	request.queue_free()
	var result: int = answer[0]
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"status": 0, "json": null, "error": _describe(result)}
	var text := (answer[3] as PackedByteArray).get_string_from_utf8()
	return {"status": int(answer[1]), "json": JSON.parse_string(text) if not text.is_empty()
			else null, "error": ""}


static func _describe(result: int) -> String:
	match result:
		HTTPRequest.RESULT_TIMEOUT:
			return "timeout"
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, \
		HTTPRequest.RESULT_CONNECTION_ERROR:
			return "cannot connect"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "TLS handshake failed"
		_:
			return "request failed (result %d)" % result
