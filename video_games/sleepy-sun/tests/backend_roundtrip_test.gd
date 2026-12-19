extends SoakBase
## The real HttpApi against the real Cloud Functions, in the Firebase emulator.
##
##     (terminal 1)  cd back_end && npx firebase emulators:start --only functions,firestore
##     (terminal 2)  godot --headless --path video_games/sleepy-sun tests/backend_roundtrip_test.tscn
##
## No --fixed-fps here, unlike the other suites: HTTP timeouts count game time,
## and a fast-forwarded clock would time every request out before it answered.
##
## With no emulator listening the suite says so and passes: it is a check for
## whoever has the backend running, not a gate for everybody.
##
## One visit, end to end: a three-run order is created, paid (the emulator-only
## markPaid), played three times, scored, and read back from the board, the
## counter and the top payers. Then the refusals the cabinet has to understand.
##
## The suite counts what it adds to the shared totals, so it can be run again
## against the same emulator; names carry a random suffix for the same reason.

const EMULATOR_URL := "http://127.0.0.1:5001/playitforward-e61ce/us-central1"

var _api: HttpApi = null


func _ready() -> void:
	var config := ApiConfig.new()
	config.base_url = EMULATOR_URL
	config.machine_id = "roundtrip-%d" % (randi() % 100000)
	_api = HttpApi.new(config)
	_api.backoff_scale = 0.0
	add_child(_api)
	var reachable := await _api.ping()
	if not reachable["ok"]:
		print("backend round trip: no emulator at %s -- skipped (%s)" % [EMULATOR_URL, reachable["error"]])
		get_tree().quit(0)
		return
	await _test_a_three_run_order()
	await _test_refusals()
	get_tree().quit(report("BACKEND ROUND TRIP"))


func _test_a_three_run_order() -> void:
	var name_ := "Rt%d" % (randi() % 100000)
	var shared_before: int = (await _api.get_shared_total())["data"]["total"]

	var made := await _api.create_order(name_, 35000, 3)
	_check(made["ok"] and made["data"]["runs"] == 3, "create_order: %s" % made)
	var id: String = made["data"]["order_id"]
	_check(not id.is_empty() and not String(made["data"]["qr"]).is_empty(), "order id and qr")

	var pending := await _api.check_order(id)
	_check(pending["data"]["status"] == "pending" and pending["data"]["runs_left"] == 3
			and pending["data"]["seconds_left"] > 100, "pending with time left: %s" % pending["data"])

	var more := await _api.extend_order(id)
	_check(more["ok"] and more["data"]["extensions_left"] == 2 and more["data"]["seconds_left"] > 160,
			"extend_order: %s" % more)

	_check(not (await _api.start_session(id, &"wind_leaf"))["ok"], "no run before payment")
	_check((await _api.start_session(id, &"wind_leaf"))["code"] == "ORDER_NOT_PAID", "...and the code says why")

	_check((await _api.dev_mark_paid(id))["ok"], "dev_mark_paid")
	var paid := await _api.check_order(id)
	_check(paid["data"]["status"] == "paid" and paid["data"]["runs_left"] == 3, "paid, 3 runs left")

	var games: Array[StringName] = [&"wind_leaf", &"acorn_storm", &"hush_meadow"]
	var scores: Array[int] = [900, 800, 700]
	for i in 3:
		var started := await _api.start_session(id, games[i])
		_check(started["ok"] and started["data"]["runs_left"] == 2 - i,
				"run %d: %s" % [i + 1, started])
		var submitted := await _api.submit_score(started["data"]["session_id"], scores[i])
		_check(submitted["ok"], "score %d submitted: %s" % [i + 1, submitted])
		if i == 0:
			_check((await _api.submit_score(started["data"]["session_id"], 1))["code"]
					== "ALREADY_SUBMITTED", "a session is scored once")
	_check((await _api.start_session(id, &"riverstrike"))["code"] == "ORDER_NOT_PAID",
			"a fourth run is refused")
	_check((await _api.check_order(id))["data"]["status"] == "consumed", "the order is consumed")

	var board := await _api.get_leaderboard(&"wind_leaf", "daily")
	var found := false
	for entry in board["data"]["entries"]:
		found = found or (entry["name"] == name_ and entry["score"] == 900)
	_check(board["ok"] and found, "the score is on today's board: %s" % board["data"])
	_check((await _api.get_leaderboard(&"wind_leaf", "all_time"))["ok"], "all_time board")

	var shared_after: int = (await _api.get_shared_total())["data"]["total"]
	_check(shared_after - shared_before == 28000, "80%% of 35.000 reached the counter (%d)"
			% (shared_after - shared_before))
	var payers := await _api.get_top_payers()
	_check(payers["ok"] and payers["data"]["all_time"] is Array
			and payers["data"]["weekly"] is Dictionary, "top payers: %s" % payers["data"])


func _test_refusals() -> void:
	_check((await _api.create_order("x", 14000, 1))["code"] == "INVALID_AMOUNT", "amount below the minimum")
	_check((await _api.create_order("x", 15000, 2))["code"] == "INVALID_AMOUNT", "too many runs for the amount")
	_check((await _api.create_order("fuck", 15000, 1))["code"] == "NAME_NOT_ALLOWED", "a rude name")
	_check((await _api.create_order("bad/name", 15000, 1))["code"] == "INVALID_NAME", "a name with a slash")
	var anonymous := await _api.create_order("", 15000, 1)
	_check(anonymous["ok"] and anonymous["data"]["payer_name"] == "Anonymous", "no name is Anonymous")

	_check((await _api.check_order("no-such-order"))["code"] == "ORDER_NOT_FOUND", "unknown order")
	_check((await _api.submit_score("no-such-session", 5))["code"] == "SESSION_NOT_FOUND", "unknown session")
	_check((await _api.start_session("no-such-order", &"wind_leaf"))["code"] == "ORDER_NOT_FOUND",
			"start_session on an unknown order")

	var order: String = (await _api.create_order("Rt", 15000, 1))["data"]["order_id"]
	_check((await _api.start_session(order, &"not_a_game"))["code"] == "UNKNOWN_GAME", "unknown game")
	for i in 3:
		_check((await _api.extend_order(order))["ok"], "extension %d" % (i + 1))
	_check((await _api.extend_order(order))["code"] == "NO_EXTENSIONS_LEFT", "a fourth extension")
	_check((await _api.cancel_order(order))["ok"], "cancel_order")
	_check((await _api.check_order(order))["data"]["status"] == "cancelled", "cancelled")
	_check((await _api.cancel_order(order))["code"] == "ORDER_NOT_PENDING", "cancelled twice")
	_check((await _api.dev_mark_paid(order))["code"] == "ORDER_NOT_PENDING", "a cancelled order cannot be paid")

	# The same client at a function that does not exist: an answer, not a crash.
	var lost := ApiConfig.new()
	lost.base_url = "http://127.0.0.1:1"
	var stray := HttpApi.new(lost)
	stray.backoff_scale = 0.0
	add_child(stray)
	_check((await stray.get_shared_total())["code"] == "NETWORK", "a dead address is NETWORK")
	stray.queue_free()
