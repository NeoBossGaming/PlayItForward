class_name MockApi
extends ApiClient
## In-memory backend, so the whole flow can be walked and tested with no
## server. It follows the real backend's rules where they matter to the shell
## (statuses, the 120 s window, one session per run) and nothing else.
##
## Knobs, all public so a test or a developer can set them:
##   delay           seconds every call takes (0 = instant)
##   offline         every call fails with NETWORK
##   rejected_names  lower-case names createOrder refuses
##   fail_next()     make the next matching call(s) fail with a given code

const PAYMENT_WINDOW := 120.0
const EXTEND_SECONDS := 60.0
const MAX_EXTENSIONS := 3
## Share of every payment that is shared with people in need.
const SHARE := 0.8

var delay: float = 0.3
var offline: bool = false
var rejected_names: Array[String] = ["badword"]
## Added to the shared counter so the first screen is not "Rp 0".
var seed_total: int = 1250000

var _orders: Dictionary = {}
var _sessions: Dictionary = {}
var _scores: Array[Dictionary] = []
var _failures: Array[Dictionary] = []
var _next_id: int = 1


## Make the next `count` calls to `method` fail with `code`. "" matches any.
func fail_next(method: String = "", code: String = "NETWORK", count: int = 1) -> void:
	for i in count:
		_failures.append({"method": method, "code": code})


func create_order(payer_name: String, amount: int, runs: int) -> Dictionary:
	var gate := await _gate("create_order")
	if not gate.is_empty():
		return gate
	if not Pricing.is_valid(amount, runs):
		return err("INVALID_AMOUNT", "%d for %d runs is not a valid order" % [amount, runs])
	if payer_name.strip_edges().to_lower() in rejected_names:
		return err("NAME_NOT_ALLOWED", "name not allowed")
	var order_id := "mock_order_%d" % _next_id
	_next_id += 1
	_orders[order_id] = {
		"name": payer_name if not payer_name.is_empty() else "Anonymous",
		"amount": amount, "runs": runs, "runs_left": runs,
		"status": "pending", "extensions": 0,
		"expires_at": _now() + PAYMENT_WINDOW,
	}
	return ok({"order_id": order_id, "qr": "MOCK-QR:%s" % order_id,
			"expires_at": _orders[order_id]["expires_at"], "runs": runs})


func check_order(order_id: String) -> Dictionary:
	var gate := await _gate("check_order")
	if not gate.is_empty():
		return gate
	if not _orders.has(order_id):
		return err("ORDER_NOT_FOUND")
	var order: Dictionary = _orders[order_id]
	# Lazily, like the real backend will: an overdue pending order is expired
	# the moment somebody looks at it.
	if order["status"] == "pending" and _now() > order["expires_at"]:
		order["status"] = "expired"
	return ok({"status": order["status"], "runs_left": order["runs_left"],
			"remaining": maxf(order["expires_at"] - _now(), 0.0)})


func cancel_order(order_id: String) -> Dictionary:
	var gate := await _gate("cancel_order")
	if not gate.is_empty():
		return gate
	if not _orders.has(order_id):
		return err("ORDER_NOT_FOUND")
	if _orders[order_id]["status"] != "pending":
		return err("ORDER_NOT_PENDING")
	_orders[order_id]["status"] = "cancelled"
	return ok()


func extend_order(order_id: String) -> Dictionary:
	var gate := await _gate("extend_order")
	if not gate.is_empty():
		return gate
	if not _orders.has(order_id):
		return err("ORDER_NOT_FOUND")
	var order: Dictionary = _orders[order_id]
	if order["status"] != "pending" or _now() > order["expires_at"]:
		return err("ORDER_NOT_PENDING")
	if order["extensions"] >= MAX_EXTENSIONS:
		return err("NO_EXTENSIONS_LEFT")
	order["extensions"] += 1
	order["expires_at"] += EXTEND_SECONDS
	return ok({"expires_at": order["expires_at"],
			"extensions_left": MAX_EXTENSIONS - order["extensions"]})


func dev_mark_paid(order_id: String) -> Dictionary:
	var gate := await _gate("dev_mark_paid")
	if not gate.is_empty():
		return gate
	if not _orders.has(order_id):
		return err("ORDER_NOT_FOUND")
	if _orders[order_id]["status"] != "pending" or _now() > _orders[order_id]["expires_at"]:
		return err("ORDER_NOT_PENDING")
	_orders[order_id]["status"] = "paid"
	return ok()


func start_session(order_id: String, game_id: StringName) -> Dictionary:
	var gate := await _gate("start_session")
	if not gate.is_empty():
		return gate
	if not _orders.has(order_id):
		return err("ORDER_NOT_FOUND")
	if not GameCatalog.has(game_id):
		return err("UNKNOWN_GAME", "no game called %s" % game_id)
	var order: Dictionary = _orders[order_id]
	if order["status"] != "paid" or order["runs_left"] <= 0:
		return err("ORDER_NOT_PAID")
	order["runs_left"] -= 1
	if order["runs_left"] == 0:
		order["status"] = "consumed"
	var session_id := "mock_session_%d" % _next_id
	_next_id += 1
	_sessions[session_id] = {"order_id": order_id, "game_id": game_id, "submitted": false}
	return ok({"session_id": session_id, "runs_left": order["runs_left"]})


func submit_score(session_id: String, raw_score: int) -> Dictionary:
	var gate := await _gate("submit_score")
	if not gate.is_empty():
		return gate
	if not _sessions.has(session_id):
		return err("SESSION_NOT_FOUND")
	var session: Dictionary = _sessions[session_id]
	if session["submitted"]:
		return err("ALREADY_SUBMITTED")
	session["submitted"] = true
	var payer: String = _orders[session["order_id"]]["name"]
	_scores.append({"game_id": session["game_id"], "name": payer, "score": raw_score})
	var rank := 1
	for entry in _scores:
		if entry["game_id"] == session["game_id"] and entry["score"] > raw_score:
			rank += 1
	return ok({"rank": rank})


func get_leaderboard(game_id: StringName, _period: String) -> Dictionary:
	var gate := await _gate("get_leaderboard")
	if not gate.is_empty():
		return gate
	var entries: Array = _scores.filter(func(e: Dictionary) -> bool:
		return e["game_id"] == game_id)
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["score"] > b["score"])
	return ok({"entries": entries.slice(0, 10)})


func get_shared_total() -> Dictionary:
	var gate := await _gate("get_shared_total")
	if not gate.is_empty():
		return gate
	var total := seed_total
	for order in _orders.values():
		if order["status"] == "paid" or order["status"] == "consumed":
			total += int(order["amount"] * SHARE)
	return ok({"total": total})


func get_top_payers() -> Dictionary:
	var gate := await _gate("get_top_payers")
	if not gate.is_empty():
		return gate
	var paid: Array = _orders.values().filter(func(o: Dictionary) -> bool:
		return o["status"] == "paid" or o["status"] == "consumed")
	paid.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["amount"] > b["amount"])
	var rows: Array = paid.slice(0, 10).map(func(o: Dictionary) -> Dictionary:
		return {"name": o["name"], "amount": o["amount"]})
	return ok({"all_time": rows, "weekly": rows[0] if not rows.is_empty() else {}})


func ping() -> Dictionary:
	var gate := await _gate("ping")
	if not gate.is_empty():
		return gate
	return ok()


# --- internals ---------------------------------------------------------------

## Runs first in every call: the delay, then any failure that was asked for.
## An empty result means "carry on".
func _gate(method: String) -> Dictionary:
	if delay > 0.0 and is_inside_tree():
		await get_tree().create_timer(delay).timeout
	if offline:
		return err("NETWORK", "no connection")
	for i in _failures.size():
		var failure: Dictionary = _failures[i]
		if failure["method"] == "" or failure["method"] == method:
			_failures.remove_at(i)
			return err(failure["code"], "%s failed (injected)" % method)
	return {}


static func _now() -> float:
	return Time.get_unix_time_from_system()
