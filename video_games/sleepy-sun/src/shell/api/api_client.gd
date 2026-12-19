class_name ApiClient
extends Node
## The cabinet's whole view of the backend: one method per Cloud Function.
##
## This is the interface. MockApi implements it in memory (thread 1); the real
## HTTP client replaces it in thread 2 by extending this class and being
## assigned to `Api.client`. Screens never talk to a client directly -- they
## call the `Api` autoload, which forwards here.
##
## Every method is awaited and returns the same shape:
##
##     {"ok": bool, "code": String, "error": String, "data": Dictionary}
##
## `code` is "" on success, otherwise a short machine-readable reason such as
## NETWORK, NAME_NOT_ALLOWED or INVALID_AMOUNT.
##
## One order buys N runs (see Pricing). `create_order` therefore takes `runs`,
## and `start_session` is called once per run and reports `runs_left`. The
## real backend does not do this yet: it consumes an order on the first
## startSession, so back_end needs the same change (thread 7).

const NOT_IMPLEMENTED := "NOT_IMPLEMENTED"


func create_order(_payer_name: String, _amount: int, _runs: int) -> Dictionary:
	return _unimplemented("create_order")


func check_order(_order_id: String) -> Dictionary:
	return _unimplemented("check_order")


func cancel_order(_order_id: String) -> Dictionary:
	return _unimplemented("cancel_order")


func extend_order(_order_id: String) -> Dictionary:
	return _unimplemented("extend_order")


func start_session(_order_id: String, _game_id: StringName) -> Dictionary:
	return _unimplemented("start_session")


func submit_score(_session_id: String, _raw_score: int) -> Dictionary:
	return _unimplemented("submit_score")


func get_leaderboard(_game_id: StringName, _period: String) -> Dictionary:
	return _unimplemented("get_leaderboard")


func get_shared_total() -> Dictionary:
	return _unimplemented("get_shared_total")


func get_top_payers() -> Dictionary:
	return _unimplemented("get_top_payers")


func ping() -> Dictionary:
	return _unimplemented("ping")


## Testing aid: stands in for the payment gateway. The real client compiles
## this to a no-op outside debug builds.
func dev_mark_paid(_order_id: String) -> Dictionary:
	return _unimplemented("dev_mark_paid")


# --- result helpers ----------------------------------------------------------

static func ok(data: Dictionary = {}) -> Dictionary:
	return {"ok": true, "code": "", "error": "", "data": data}


static func err(code: String, message: String = "") -> Dictionary:
	return {"ok": false, "code": code, "error": message if not message.is_empty() else code,
			"data": {}}


static func _unimplemented(method: String) -> Dictionary:
	return err(NOT_IMPLEMENTED, "%s is not implemented by this client" % method)
