extends SoakBase
## Backend client suite. Run it with:
##
##     godot --headless --fixed-fps 60 --path . tests/http_api_test.tscn
##
## Everything here runs against a fake transport, so it needs no server.
## `backend_roundtrip_test.tscn` is the same client against the real Cloud
## Functions in the Firebase emulator.
##
## What it holds in place:
##
##   * ApiConfig: defaults, the file, the launch argument, per-function URLs;
##   * what HttpApi sends (machine and adventure ids, no name when blank) and
##     how each answer is reshaped to look like MockApi's;
##   * every message the backend can send maps to one code;
##   * retries: reads retry, writes never do, ping asks once;
##   * the Journal: survives a reload, queues scores, flushes them, and
##     shrugs off a damaged file;
##   * the Api autoload: the monitor runs for the real backend only, and the
##     online flag follows the pings.

const SCRATCH := "user://test_journal.json"


## A transport that never touches the network: it answers from a script and
## remembers what it was asked.
class FakeTransport extends HttpTransport:
	## function name -> Array of answers, used first to last; the last repeats.
	var replies: Dictionary = {}
	var calls: Array[Dictionary] = []

	func post(url: String, body: Dictionary, timeout: float) -> Dictionary:
		var function_name := url.get_file()
		calls.append({"function": function_name, "body": body, "timeout": timeout})
		var queue: Array = replies.get(function_name, [])
		if queue.is_empty():
			return {"status": 0, "json": null, "error": "nothing scripted"}
		return queue.pop_front() if queue.size() > 1 else queue[0]

	func count(function_name: String) -> int:
		return calls.filter(func(c: Dictionary) -> bool: return c["function"] == function_name).size()

	func last_body() -> Dictionary:
		return calls[calls.size() - 1]["body"]


var _fake: FakeTransport = null
var _api: HttpApi = null


func _ready() -> void:
	_test_config()
	await _test_requests_and_reshaping()
	_test_error_codes()
	await _test_retries()
	await _test_dev_mark_paid()
	await _test_journal()
	await _test_the_api_autoload()
	_cleanup()
	get_tree().quit(report("HTTP API"))


# --- helpers -----------------------------------------------------------------

func _fresh_api() -> void:
	if _api != null:
		_api.queue_free()
	_fake = FakeTransport.new()
	_api = HttpApi.new(ApiConfig.new(), _fake)
	_api.backoff_scale = 0.0
	add_child(_api)


static func _answer(status: int, json: Variant) -> Dictionary:
	return {"status": status, "json": json, "error": ""}


static func _lost() -> Dictionary:
	return {"status": 0, "json": null, "error": "timeout"}


func _cleanup() -> void:
	DirAccess.remove_absolute(SCRATCH)
	DirAccess.remove_absolute(SCRATCH + ".tmp")


# --- config ------------------------------------------------------------------

func _test_config() -> void:
	var defaults := ApiConfig.load_config("user://does_not_exist.cfg", PackedStringArray())
	_check(defaults.machine_id == ApiConfig.DEFAULT_MACHINE_ID, "default machine id")
	_check(defaults.url_for("createOrder") == ApiConfig.DEFAULT_BASE_URL + "/createOrder",
			"default url points at the emulator: %s" % defaults.url_for("createOrder"))
	_check(defaults.resolved_mode() == "mock", "a debug build defaults to the mock")

	var path := "user://test_api.cfg"
	var file := ConfigFile.new()
	file.set_value("backend", "mode", "http")
	file.set_value("backend", "base_url", "https://example.test/fn/")
	file.set_value("backend", "machine_id", "cab-7")
	file.set_value("backend", "timeout", 3.5)
	file.set_value("urls", "markPaid", "https://elsewhere.test/mark")
	file.save(path)
	var loaded := ApiConfig.load_config(path, PackedStringArray())
	_check(loaded.resolved_mode() == "http", "mode from the file")
	_check(loaded.machine_id == "cab-7" and is_equal_approx(loaded.timeout, 3.5), "file values")
	_check(loaded.url_for("checkOrder") == "https://example.test/fn/checkOrder",
			"a trailing slash in base_url is not doubled")
	_check(loaded.url_for("markPaid") == "https://elsewhere.test/mark", "per-function url wins")
	var pointed := ApiConfig.load_config("user://does_not_exist.cfg",
			PackedStringArray(["--api=http", "--api-url=https://example.test/fns"]))
	_check(pointed.base_url == "https://example.test/fns" and pointed.mode == "http",
			"--api-url sets the backend address")
	var forced := ApiConfig.load_config(path, PackedStringArray(["--api=mock"]))
	_check(forced.resolved_mode() == "mock", "the launch argument beats the file")
	DirAccess.remove_absolute(path)


# --- what is sent, what comes back -------------------------------------------

func _test_requests_and_reshaping() -> void:
	_fresh_api()
	_fake.replies["createOrder"] = [_answer(200, {"order_id": "o1", "machine_id": "cabinet-1",
			"amount": 35000, "payer_name": "Ana", "runs": 3, "qr": "QR_CODE_PLACEHOLDER",
			"status": "pending", "seconds_left": 120})]
	var before := Time.get_unix_time_from_system()
	var made := await _api.create_order("Ana", 35000, 3)
	_check(made["ok"], "create_order ok")
	_check(_fake.last_body() == {"machine_id": "cabinet-1", "amount": 35000, "runs": 3,
			"payer_name": "Ana"}, "create_order body: %s" % _fake.last_body())
	_check(made["data"]["order_id"] == "o1" and made["data"]["qr"] == "QR_CODE_PLACEHOLDER"
			and made["data"]["runs"] == 3, "create_order data: %s" % made["data"])
	_check(absf(made["data"]["expires_at"] - (before + 120.0)) < 3.0, "expires_at is now + 120 s")
	_check(_fake.calls[0]["timeout"] == ApiConfig.DEFAULT_TIMEOUT, "attempts time out at 8 s")

	await _api.create_order("   ", 15000, 1)
	_check(not _fake.last_body().has("payer_name"), "a blank name is not sent (backend: Anonymous)")

	_fake.replies["checkOrder"] = [_answer(200, {"order_id": "o1", "status": "paid",
			"seconds_left": 0, "extensions_left": 2, "runs_total": 3, "runs_left": 3})]
	var checked := await _api.check_order("o1")
	_check(checked["data"] == {"status": "paid", "runs_left": 3, "runs_total": 3, "remaining": 0.0,
			"seconds_left": 0, "extensions_left": 2}, "check_order data: %s" % checked["data"])

	_fake.replies["extendOrder"] = [_answer(200, {"order_id": "o1", "status": "pending",
			"seconds_left": 179, "extensions_left": 1})]
	var extended := await _api.extend_order("o1")
	_check(extended["data"]["extensions_left"] == 1 and extended["data"]["seconds_left"] == 179
			and extended["data"].has("expires_at"), "extend_order data: %s" % extended["data"])

	_fake.replies["cancelOrder"] = [_answer(200, {"order_id": "o1", "status": "cancelled"})]
	_check((await _api.cancel_order("o1"))["data"]["status"] == "cancelled", "cancel_order")

	_fake.replies["startSession"] = [_answer(200, {"session_id": "s1", "adventure_id": "sleepy_sun",
			"game_id": "wind_leaf", "status": "playing", "runs_left": 2})]
	var started := await _api.start_session("o1", &"wind_leaf")
	_check(_fake.last_body() == {"order_id": "o1", "machine_id": "cabinet-1",
			"adventure_id": "sleepy_sun", "game_id": "wind_leaf"}, "start_session body")
	_check(started["data"] == {"session_id": "s1", "runs_left": 2}, "start_session data")

	_fake.replies["submitScore"] = [_answer(200, {"session_id": "s1", "raw_score": 900})]
	var scored := await _api.submit_score("s1", 900)
	_check(_fake.last_body() == {"session_id": "s1", "raw_score": 900}, "submit_score body")
	_check(scored["ok"] and not scored["data"].has("rank"), "submit_score has no rank to give")

	_fake.replies["getLeaderboard"] = [_answer(200, {"adventure_id": "sleepy_sun",
			"game_id": "wind_leaf", "period": "weekly", "entries": [
				{"rank": 1, "player_name": "Ana", "raw_score": 900.0},
				{"rank": 2, "player_name": "Bo", "raw_score": 500}]})]
	var board := await _api.get_leaderboard(&"wind_leaf", "weekly")
	_check(_fake.last_body() == {"adventure_id": "sleepy_sun", "game_id": "wind_leaf",
			"period": "weekly", "limit": 10}, "get_leaderboard body")
	_check(board["data"]["entries"] == [{"rank": 1, "name": "Ana", "score": 900},
			{"rank": 2, "name": "Bo", "score": 500}], "leaderboard rows: %s" % board["data"])

	_fake.replies["getSharedTotal"] = [_answer(200, {"shared": 28000.0})]
	var total := await _api.get_shared_total()
	_check(total["data"]["total"] == 28000 and total["data"]["total"] is int, "shared total is an int")

	_fake.replies["getTopPayers"] = [_answer(200, {"all_time": [
			{"rank": 1, "name": "Ana", "total_paid": 70000}], "this_week": {"name": "Ana",
			"total_paid": 35000}})]
	var payers := await _api.get_top_payers()
	_check(payers["data"] == {"all_time": [{"rank": 1, "name": "Ana", "amount": 70000}],
			"weekly": {"name": "Ana", "amount": 35000}}, "top payers: %s" % payers["data"])
	_fake.replies["getTopPayers"] = [_answer(200, {"all_time": [], "this_week": null})]
	_check((await _api.get_top_payers())["data"] == {"all_time": [], "weekly": {}},
			"nobody has paid this week")


# --- error codes -------------------------------------------------------------

func _test_error_codes() -> void:
	# [HTTP status, the backend's message, the code]. The messages are copied
	# from back_end/functions: change one there and this table must follow.
	var table := [
		[400, "PAYMENT ERROR: INVALID TYPE OR AMOUNT", "INVALID_AMOUNT"],
		[400, "RUNS ERROR: INVALID NUMBER OF RUNS FOR THIS AMOUNT", "INVALID_AMOUNT"],
		[400, "PAYER ERROR: NAME MUST BE 1-20 LETTERS, DIGITS OR . _ -", "INVALID_NAME"],
		[400, "NAME NOT ALLOWED", "NAME_NOT_ALLOWED"],
		[400, "MACHINE ERROR: INVALID MACHINE ID", "INVALID_REQUEST"],
		[400, "INVALID ORDER ID", "INVALID_REQUEST"],
		[400, "INVALID SESSION ID", "INVALID_REQUEST"],
		[400, "INVALID RAW SCORE", "INVALID_REQUEST"],
		[400, "INVALID PERIOD", "INVALID_REQUEST"],
		[400, "INVALID ADVENTURE ID", "UNKNOWN_GAME"],
		[400, "INVALID GAME ID", "UNKNOWN_GAME"],
		[403, "MACHINE DOES NOT MATCH ORDER", "MACHINE_MISMATCH"],
		[403, "FORBIDDEN REQUEST: NOT RUN BY EMULATOR", "NOT_AVAILABLE"],
		[404, "ORDERID NOT FOUND", "ORDER_NOT_FOUND"],
		[404, "ORDER ID NOT FOUND", "ORDER_NOT_FOUND"],
		[404, "REQUEST ERROR: ORDER ID DOES NOT EXISTS", "ORDER_NOT_FOUND"],
		[404, "SESSION ID NOT FOUND", "SESSION_NOT_FOUND"],
		[409, "ORDER EXPIRED", "ORDER_NOT_PENDING"],
		[409, "STATUS ERROR: ORDER EXPIRED", "ORDER_NOT_PENDING"],
		[409, "STATUS ERROR: ORDER MUST BE PENDING", "ORDER_NOT_PENDING"],
		[409, "EXTENSION LIMIT REACHED", "NO_EXTENSIONS_LEFT"],
		[409, "NO RUNS LEFT", "ORDER_NOT_PAID"],
		[409, "ORDER MUST BE PAID", "ORDER_NOT_PAID"],
		[409, "SESSION ALREADY SUBMITTED", "ALREADY_SUBMITTED"],
		[500, "INTERNAL SERVER ERROR", "SERVER_ERROR"],
		[502, "", "SERVER_ERROR"],
		[418, "something new", "REJECTED"],
		[400, "something new", "INVALID_REQUEST"],
	]
	for row in table:
		var code := HttpApi.code_for(row[0], row[1])
		_check(code == row[2], "%d '%s' -> %s, expected %s" % [row[0], row[1], code, row[2]])
	# The messages themselves are read out of the backend source, so a reworded
	# one is caught here rather than by a player.
	var source := FileAccess.get_file_as_string("res://../../back_end/functions/orders.js") \
			+ FileAccess.get_file_as_string("res://../../back_end/functions/leaderboard.js")
	_check(not source.is_empty(), "backend source readable")
	for row in table:
		if row[0] < 500 and not row[1].is_empty() and row[1] != "something new":
			_check(source.contains('"%s"' % row[1]) or source.contains("`%s`" % row[1]),
					"backend no longer says '%s'" % row[1])

	# Whole answers, through the same path a call takes.
	var refused := HttpApi._interpret(_answer(400, {"error": "NAME NOT ALLOWED"}))
	_check(not refused["ok"] and refused["code"] == "NAME_NOT_ALLOWED"
			and refused["error"] == "NAME NOT ALLOWED", "an error answer keeps its message")
	var html := HttpApi._interpret(_answer(404, null))
	_check(html["code"] == "REJECTED" and html["error"] == "HTTP 404", "a body that is not JSON")
	_check(HttpApi._interpret(_lost())["code"] == "NETWORK", "no answer is NETWORK")
	_check(HttpApi._interpret(_answer(200, null))["ok"], "an empty 200 is still ok")


# --- retries -----------------------------------------------------------------

func _test_retries() -> void:
	_fresh_api()
	# A read that fails twice and then works: three attempts, success.
	_fake.replies["checkOrder"] = [_lost(), _answer(503, {"error": "x"}),
			_answer(200, {"status": "pending", "seconds_left": 90})]
	var flaky := await _api.check_order("o1")
	_check(flaky["ok"] and _fake.count("checkOrder") == 3, "check_order retried until it worked (%d calls)"
			% _fake.count("checkOrder"))

	# A read that never works: first try plus two retries, then NETWORK.
	_fake.calls.clear()
	_fake.replies["getSharedTotal"] = [_lost()]
	var dead := await _api.get_shared_total()
	_check(dead["code"] == "NETWORK" and _fake.count("getSharedTotal") == 3,
			"a dead read gives up after 3 attempts (%d)" % _fake.count("getSharedTotal"))

	# A refusal is an answer, not a failure: no retry.
	_fake.calls.clear()
	_fake.replies["checkOrder"] = [_answer(404, {"error": "ORDERID NOT FOUND"})]
	var missing := await _api.check_order("nope")
	_check(missing["code"] == "ORDER_NOT_FOUND" and _fake.count("checkOrder") == 1, "404 is not retried")

	# Writes never retry silently.
	_fake.calls.clear()
	_fake.replies["createOrder"] = [_lost(), _answer(200, {"order_id": "o9", "seconds_left": 120})]
	_check((await _api.create_order("Ana", 15000, 1))["code"] == "NETWORK"
			and _fake.count("createOrder") == 1, "create_order is never retried")
	_fake.replies["startSession"] = [_answer(502, null), _answer(200, {"session_id": "s", "runs_left": 0})]
	_check((await _api.start_session("o1", &"wind_leaf"))["code"] == "SERVER_ERROR"
			and _fake.count("startSession") == 1, "start_session is never retried")
	_fake.replies["submitScore"] = [_lost()]
	await _api.submit_score("s1", 5)
	_check(_fake.count("submitScore") == 1, "submit_score is left to the Journal")
	_fake.replies["extendOrder"] = [_lost()]
	await _api.extend_order("o1")
	_check(_fake.count("extendOrder") == 1, "extend_order is never retried")

	# Ping: once, quickly.
	_fake.calls.clear()
	_fake.replies["getSharedTotal"] = [_lost()]
	var pinged := await _api.ping()
	_check(not pinged["ok"] and _fake.count("getSharedTotal") == 1, "ping asks once")
	_check(_fake.calls[0]["timeout"] == HttpApi.PING_TIMEOUT, "ping has its own short timeout")
	_fake.replies["getSharedTotal"] = [_answer(200, {"shared": 0})]
	_check((await _api.ping())["ok"], "ping ok on a 200")
	_fake.replies["getSharedTotal"] = [_answer(500, {"error": "INTERNAL SERVER ERROR"})]
	_check(not (await _api.ping())["ok"], "a failing server is not online")


func _test_dev_mark_paid() -> void:
	_fresh_api()
	_fake.replies["markPaid"] = [_answer(200, {"order_id": "o1", "status": "paid"})]
	var paid := await _api.dev_mark_paid("o1")
	_check(OS.is_debug_build() and paid["ok"] and _fake.last_body() == {"order_id": "o1"},
			"dev_mark_paid calls markPaid in a debug build")
	_fake.replies["markPaid"] = [_answer(403, {"error": "FORBIDDEN REQUEST: NOT RUN BY EMULATOR"})]
	_check((await _api.dev_mark_paid("o1"))["code"] == "NOT_AVAILABLE", "markPaid refused outside the emulator")


# --- journal -----------------------------------------------------------------

func _new_journal() -> Node:
	var journal: Node = load("res://src/shell/journal.gd").new()
	journal.path = SCRATCH
	add_child(journal)
	return journal


func _test_journal() -> void:
	_cleanup()
	var journal := _new_journal()
	_check(journal.order().is_empty() and journal.pending_scores().is_empty(), "a new journal is empty")
	journal.set_order("o1", 3)
	journal.set_runs_left(2)
	journal.queue_score("s1", 700)
	journal.queue_score("s1", 999)
	journal.queue_score("s2", 800)
	_check(journal.pending_scores().size() == 2, "a session is queued once")
	journal.free()

	# "Reboot": a new journal reading the same file.
	journal = _new_journal()
	_check(journal.order() == {"order_id": "o1", "runs_left": 2}, "the order survives a reload: %s"
			% journal.order())
	_check(journal.pending_scores() == [{"session_id": "s1", "score": 700},
			{"session_id": "s2", "score": 800}], "the scores survive a reload")
	_check(not FileAccess.file_exists(SCRATCH + ".tmp"), "no temporary file is left behind")
	journal.clear_order()
	_check(journal.order().is_empty(), "clear_order")
	journal.free()
	journal = _new_journal()
	_check(journal.order().is_empty() and journal.pending_scores().size() == 2, "clearing was saved")

	# Flushing: one score goes through, one is already scored, one cannot be sent.
	var mock: MockApi = Api.client
	var saved_delay := mock.delay
	mock.delay = 0.0
	var order_id: String = (await mock.create_order("Ana", 25000, 2))["data"]["order_id"]
	await mock.dev_mark_paid(order_id)
	var first: String = (await mock.start_session(order_id, &"wind_leaf"))["data"]["session_id"]
	var second: String = (await mock.start_session(order_id, &"acorn_storm"))["data"]["session_id"]
	await mock.submit_score(second, 1)  # scored before the power cut, unknown to the journal
	for entry in journal.pending_scores():
		journal.queue_score(entry["session_id"], entry["score"])  # no-ops, still two
	journal._remove_score("s1")
	journal._remove_score("s2")
	journal.queue_score(first, 640)
	journal.queue_score(second, 650)
	mock.fail_next("submit_score", "NETWORK", 1)
	var left: int = await journal.flush_scores()
	_check(left == 2, "a network failure keeps every score queued (%d left)" % left)
	left = await journal.flush_scores()
	_check(left == 0, "when the connection is back, the queue empties; an already-scored session is dropped (%d left)" % left)
	var board: Dictionary = await mock.get_leaderboard(&"wind_leaf", "daily")
	_check(board["data"]["entries"].size() == 1 and board["data"]["entries"][0]["score"] == 640,
			"the queued score reached the board")
	mock.delay = saved_delay
	journal.free()

	# A damaged file is an empty journal, not a crash.
	var file := FileAccess.open(SCRATCH, FileAccess.WRITE)
	file.store_string("{ not json")
	file.close()
	journal = _new_journal()
	_check(journal.order().is_empty() and journal.pending_scores().is_empty(), "a damaged file reads as empty")
	journal.set_order("o2", 1)
	journal.free()
	journal = _new_journal()
	_check(journal.order()["order_id"] == "o2", "and is replaced by the next write")
	journal.free()


# --- the Api autoload with the real client -----------------------------------

func _test_the_api_autoload() -> void:
	# A private copy of the autoload, so the cabinet's own Api is not disturbed.
	var api: Node = load("res://src/autoload/api.gd").new()
	add_child(api)
	_check(api.client is MockApi and api._monitor.is_stopped(), "the mock needs no monitor")

	_fresh_api()
	remove_child(_api)
	api.set_client(_api)  # takes ownership of the HttpApi
	_api = null
	_check(not api._monitor.is_stopped() and is_equal_approx(api._monitor.wait_time, 120.0),
			"the real client is pinged every 120 s")
	var changes: Array[bool] = []
	api.online_changed.connect(func(now: bool) -> void: changes.append(now))
	var transport: FakeTransport = api.client.transport
	transport.replies["getSharedTotal"] = [_answer(200, {"shared": 1})]
	await api.ping()
	_check(api.online and changes.is_empty(), "online and well: no signal")
	transport.replies["getSharedTotal"] = [_lost()]
	await api.ping()
	await api.ping()
	_check(not api.online and changes == [false], "going offline signals once: %s" % [changes])
	transport.replies["getSharedTotal"] = [_answer(200, {"shared": 1})]
	await api.ping()
	_check(api.online and changes == [false, true], "and coming back signals once: %s" % [changes])
	api.set_client(MockApi.new())
	_check(api._monitor.is_stopped(), "swapping back to the mock stops the monitor")
	api.queue_free()
