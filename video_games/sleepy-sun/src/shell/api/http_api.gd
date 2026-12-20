class_name HttpApi
extends ApiClient
## The real backend: one HTTPS POST per Cloud Function.
##
## It speaks the backend's language (snake_case fields, HTTP statuses and
## upper-case error strings) and answers in ApiClient's: `{ok, code, error,
## data}`, with `data` shaped exactly like MockApi's so no screen needs to know
## which one it is talking to. Where the backend says more than the mock does
## (`runs_total`, `extensions_left`, `seconds_left`), the extra keys are kept.
##
## Retries. A read can be asked twice with no harm, so `check_order`,
## `get_leaderboard`, `get_shared_total` and `get_top_payers` retry transport
## failures and 5xx answers with a growing pause. Anything that changes
## something never retries silently: after a lost reply the first attempt may
## have worked (a second `create_order` would be a second order, a second
## `start_session` a second run), so the failure is handed up as NETWORK and
## the caller decides. `ping` is a single quick attempt on purpose: it is the
## measure of whether the cabinet is online.
##
## Error codes (`code`), besides NETWORK and SERVER_ERROR:
##   INVALID_AMOUNT   amount or runs refused        NAME_NOT_ALLOWED  rude name
##   INVALID_NAME     not 1-20 allowed characters   ORDER_NOT_FOUND
##   ORDER_NOT_PENDING  already paid, expired, cancelled
##   NO_EXTENSIONS_LEFT   ORDER_NOT_PAID (also: no runs left)
##   UNKNOWN_GAME   MACHINE_MISMATCH   SESSION_NOT_FOUND   ALREADY_SUBMITTED
##   NOT_AVAILABLE    dev_mark_paid outside a debug build or the emulator
##   INVALID_REQUEST  any other 400            REJECTED  any other 4xx

## Pause before each retry of a read, in seconds. Its length is the retry count.
const READ_BACKOFF: Array[float] = [0.4, 0.8]
const PING_TIMEOUT := 4.0

var config: ApiConfig = ApiConfig.new()
var transport: HttpTransport = null
## Multiplies the retry pauses. Tests set it to 0.
var backoff_scale: float = 1.0


func _init(new_config: ApiConfig = null, new_transport: HttpTransport = null) -> void:
	if new_config != null:
		config = new_config
	transport = new_transport


func _ready() -> void:
	if transport == null:
		transport = HttpTransport.new()
	if transport.get_parent() == null:
		add_child(transport)


# --- the orders --------------------------------------------------------------

func create_order(payer_name: String, amount: int, runs: int) -> Dictionary:
	var body := {"machine_id": config.machine_id, "amount": amount, "runs": runs}
	if not payer_name.strip_edges().is_empty():
		body["payer_name"] = payer_name
	var reply := await _call("createOrder", body, 0)
	if not reply["ok"]:
		return reply
	var data: Dictionary = reply["data"]
	return ok({"order_id": String(data.get("order_id", "")), "qr": String(data.get("qr", "")),
			"qr_image": String(data.get("qr_image", "")),
			"qr_url": String(data.get("qr_url", "")),
			"expires_at": _deadline(data), "seconds_left": int(data.get("seconds_left", 0)),
			"runs": int(data.get("runs", runs)), "amount": int(data.get("amount", amount)),
			"payer_name": String(data.get("payer_name", ""))})


func check_order(order_id: String) -> Dictionary:
	var reply := await _call("checkOrder", {"order_id": order_id}, READ_BACKOFF.size())
	if not reply["ok"]:
		return reply
	var data: Dictionary = reply["data"]
	return ok({"status": String(data.get("status", "")),
			"runs_left": int(data.get("runs_left", 0)),
			"runs_total": int(data.get("runs_total", 0)),
			"remaining": float(data.get("seconds_left", 0)),
			"seconds_left": int(data.get("seconds_left", 0)),
			"extensions_left": int(data.get("extensions_left", 0))})


func cancel_order(order_id: String) -> Dictionary:
	var reply := await _call("cancelOrder", {"order_id": order_id}, 0)
	if not reply["ok"]:
		return reply
	return ok({"status": String(reply["data"].get("status", "cancelled"))})


func extend_order(order_id: String) -> Dictionary:
	var reply := await _call("extendOrder", {"order_id": order_id}, 0)
	if not reply["ok"]:
		return reply
	var data: Dictionary = reply["data"]
	return ok({"expires_at": _deadline(data), "seconds_left": int(data.get("seconds_left", 0)),
			"extensions_left": int(data.get("extensions_left", 0))})


## Testing aid. The backend refuses it outside the emulator; the client does
## not even try outside a debug build.
func dev_mark_paid(order_id: String) -> Dictionary:
	if not OS.is_debug_build():
		return err("NOT_AVAILABLE", "dev_mark_paid is only available in debug builds")
	var reply := await _call("markPaid", {"order_id": order_id}, 0)
	if not reply["ok"]:
		return reply
	return ok({"status": String(reply["data"].get("status", "paid"))})


# --- the runs ----------------------------------------------------------------

func start_session(order_id: String, game_id: StringName) -> Dictionary:
	var reply := await _call("startSession", {"order_id": order_id,
			"machine_id": config.machine_id, "adventure_id": config.adventure_id,
			"game_id": String(game_id)}, 0)
	if not reply["ok"]:
		return reply
	var data: Dictionary = reply["data"]
	return ok({"session_id": String(data.get("session_id", "")),
			"runs_left": int(data.get("runs_left", 0))})


## The backend does not say where the score ranks, so `data` has no `rank`.
func submit_score(session_id: String, raw_score: int) -> Dictionary:
	var reply := await _call("submitScore", {"session_id": session_id, "raw_score": raw_score}, 0)
	if not reply["ok"]:
		return reply
	return ok({"session_id": session_id, "raw_score": raw_score})


# --- the boards --------------------------------------------------------------

## `period` is "daily", "weekly", "monthly" or "all_time". Entries come back
## best first as {"rank", "name", "score"}.
func get_leaderboard(game_id: StringName, period: String) -> Dictionary:
	var reply := await _call("getLeaderboard", {"adventure_id": config.adventure_id,
			"game_id": String(game_id), "period": period, "limit": 10}, READ_BACKOFF.size())
	if not reply["ok"]:
		return reply
	var entries: Array = []
	for entry in reply["data"].get("entries", []):
		entries.append({"rank": int(entry.get("rank", entries.size() + 1)),
				"name": String(entry.get("player_name", "")),
				"score": int(entry.get("raw_score", 0))})
	return ok({"entries": entries})


func get_shared_total() -> Dictionary:
	var reply := await _call("getSharedTotal", {}, READ_BACKOFF.size())
	if not reply["ok"]:
		return reply
	return ok({"total": int(reply["data"].get("shared", 0))})


## `all_time` is a list of {"rank", "name", "amount"}; `weekly` is one
## {"name", "amount"}, or {} when nobody has paid this week.
func get_top_payers() -> Dictionary:
	var reply := await _call("getTopPayers", {}, READ_BACKOFF.size())
	if not reply["ok"]:
		return reply
	var data: Dictionary = reply["data"]
	var rows: Array = []
	for entry in data.get("all_time", []):
		rows.append({"rank": int(entry.get("rank", rows.size() + 1)),
				"name": String(entry.get("name", "")),
				"amount": int(entry.get("total_paid", 0))})
	var weekly: Dictionary = {}
	if data.get("this_week") is Dictionary:
		weekly = {"name": String(data["this_week"].get("name", "")),
				"amount": int(data["this_week"].get("total_paid", 0))}
	return ok({"all_time": rows, "weekly": weekly})


## Online means "getSharedTotal answered with a 2xx", once, within a few seconds.
func ping() -> Dictionary:
	var reply := await _call("getSharedTotal", {}, 0, PING_TIMEOUT)
	return ok() if reply["ok"] else reply


# --- internals ---------------------------------------------------------------

## One backend call: POST, retry `retries` times on transport failures and 5xx
## answers, then turn the answer into the ApiClient result shape. `data` is the
## backend's JSON body (still in its own field names).
func _call(function_name: String, body: Dictionary, retries: int,
		timeout: float = -1.0) -> Dictionary:
	var url := config.url_for(function_name)
	var seconds := config.timeout if timeout < 0.0 else timeout
	var attempt := 0
	while true:
		var answer: Dictionary = await transport.post(url, body, seconds)
		var reply := _interpret(answer)
		var retryable: bool = reply["code"] in ["NETWORK", "SERVER_ERROR"]
		if reply["ok"] or not retryable or attempt >= retries:
			return reply
		var pause: float = READ_BACKOFF[mini(attempt, READ_BACKOFF.size() - 1)] * backoff_scale
		attempt += 1
		if pause > 0.0:
			await get_tree().create_timer(pause).timeout
	return err("NETWORK")  # unreachable; keeps the parser satisfied


## An answer from the transport as an ApiClient result.
static func _interpret(answer: Dictionary) -> Dictionary:
	var status: int = answer["status"]
	if status == 0:
		return err("NETWORK", String(answer.get("error", "no connection")))
	var json: Variant = answer.get("json")
	var data: Dictionary = json if json is Dictionary else {}
	if status >= 200 and status < 300:
		return ok(data)
	var message := String(data.get("error", "HTTP %d" % status))
	return err(code_for(status, message), message)


## The machine-readable code for a failed answer. The backend's messages are
## the contract (tests/http_api_test.gd pins them); the status is the fallback.
static func code_for(status: int, message: String) -> String:
	if status >= 500:
		return "SERVER_ERROR"
	var text := message.to_upper()
	if "NAME NOT ALLOWED" in text:
		return "NAME_NOT_ALLOWED"
	if "PAYER ERROR" in text:
		return "INVALID_NAME"
	if "PAYMENT ERROR" in text or "RUNS ERROR" in text:
		return "INVALID_AMOUNT"
	if "EXTENSION LIMIT" in text:
		return "NO_EXTENSIONS_LEFT"
	if "SESSION ALREADY SUBMITTED" in text:
		return "ALREADY_SUBMITTED"
	if "SESSION ID NOT FOUND" in text:
		return "SESSION_NOT_FOUND"
	if "ORDER ID NOT FOUND" in text or "ORDERID NOT FOUND" in text \
			or "ID DOES NOT EXIST" in text:
		return "ORDER_NOT_FOUND"
	if "MACHINE DOES NOT MATCH" in text:
		return "MACHINE_MISMATCH"
	if "INVALID GAME ID" in text or "INVALID ADVENTURE ID" in text:
		return "UNKNOWN_GAME"
	if "NOT RUN BY EMULATOR" in text:
		return "NOT_AVAILABLE"
	if "MUST BE PAID" in text or "NO RUNS LEFT" in text:
		return "ORDER_NOT_PAID"
	if "MUST BE PENDING" in text or "ORDER EXPIRED" in text:
		return "ORDER_NOT_PENDING"
	if status == 400:
		return "INVALID_REQUEST"
	return "REJECTED"


## Unix time at which an order's payment window closes, from the backend's
## `seconds_left` and this machine's clock. Only a hint for the countdown:
## the backend is the judge of expiry.
static func _deadline(data: Dictionary) -> float:
	return Time.get_unix_time_from_system() + float(data.get("seconds_left", 0))
