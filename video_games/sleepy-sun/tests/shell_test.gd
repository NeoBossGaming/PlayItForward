extends SoakBase
## Shell soak -- the cabinet's flow, walked with the mock backend. Run it with:
##
##     godot --headless --fixed-fps 60 --path . tests/shell_test.tscn
##
## What it holds in place:
##
##   * the state table (CabinetFlow) is total: every state is reachable, every
##     timeout lands somewhere, the idle limits are the ones in the plan;
##   * GameCatalog agrees with the backend's list of games, and with the games;
##   * the whole visit can be walked with only the stick and two buttons, from
##     boot to results, for one run and for several;
##   * timeouts, BACK, a refused name, a failed order and a lost connection
##     each end where the plan says;
##   * a game started by the shell hands its result over and draws nothing,
##     and a game started alone still shows its own card.
##
## The Cabinet is an autoload, so each scenario starts from `_fresh()`.

const State := CabinetFlow.State
## Frames to let the results screen's input guard (0.7 s) pass.
const RESULTS_WAIT := 60
const BACKEND_FILE := "../../back_end/functions/leaderboard.js"

var _host: Control = null
var _loaded: Array[String] = []
var _seen: Array[int] = []


func _ready() -> void:
	await _test_the_table_is_total()
	await _test_idle_limits_match_the_plan()
	await _test_the_catalog_matches_the_backend()
	await _test_pricing()
	await _test_the_mock_api()
	await _test_one_run_end_to_end()
	await _test_several_runs_on_one_order()
	await _test_back_and_idle_timeouts()
	await _test_the_payment_window_is_not_reset_by_input()
	await _test_a_paid_player_cannot_leave_pick_game()
	await _test_picking_a_game()
	await _test_results_continue_or_forfeit()
	await _test_a_refused_name_and_a_failed_order()
	await _test_losing_the_connection()
	await _test_games_hand_over_to_the_shell()
	_cleanup()
	get_tree().quit(report("SHELL"))


# --- the table ---------------------------------------------------------------

func _test_the_table_is_total() -> void:
	# Walk every outcome from BOOT and collect what can be reached.
	var reached := {State.BOOT: true}
	var queue: Array[int] = [State.BOOT]
	var outcomes: Array[StringName] = [CabinetFlow.DONE, CabinetFlow.BACK,
			CabinetFlow.TIMEOUT, CabinetFlow.REJECTED, CabinetFlow.FAILED,
			CabinetFlow.FORFEIT]
	var datas: Array[Dictionary] = [{}, {"online": false}, {"choice": "play"},
			{"choice": "boards"}, {"choice": "top_payers"}]
	var contexts: Array[Dictionary] = [{}, {"runs_left": 1}, {"runs_left": 1, "paid": true}]
	while not queue.is_empty():
		var from: int = queue.pop_front()
		for outcome in outcomes:
			for data in datas:
				for ctx in contexts:
					var to := CabinetFlow.next(from, outcome, data, ctx)
					if to == CabinetFlow.NONE or reached.has(to):
						continue
					_check(to >= 0 and to < State.size(),
							"%s on %s led to %d, which is not a state"
							% [CabinetFlow.state_name(from), outcome, to])
					reached[to] = true
					queue.append(to)
	for s in State.size():
		_check(reached.has(s), "%s cannot be reached from BOOT" % CabinetFlow.state_name(s))

	# Every state has a way forward on DONE.
	for s in State.size():
		var forward := CabinetFlow.next(s, CabinetFlow.DONE, {"choice": "play"}, {})
		_check(forward != CabinetFlow.NONE,
				"%s has no way forward on DONE" % CabinetFlow.state_name(s))

	# Anything with a clock must say where running out of time goes -- except
	# PICK_GAME, whose SCREEN picks RANDOM because the player has paid.
	for s in CabinetFlow.IDLE:
		if float(CabinetFlow.IDLE[s]["seconds"]) <= 0.0 or s == State.PICK_GAME:
			continue
		_check(CabinetFlow.next(s, CabinetFlow.TIMEOUT, {}, {}) != CabinetFlow.NONE,
				"%s has a time limit but TIMEOUT leads nowhere" % CabinetFlow.state_name(s))
	_check(CabinetFlow.next(State.PICK_GAME, CabinetFlow.BACK) == CabinetFlow.NONE
			and CabinetFlow.next(State.PICK_GAME, CabinetFlow.TIMEOUT) == CabinetFlow.NONE,
			"a player who has paid can leave PICK_GAME other than by playing")
	print("  table       %d states, all reachable from BOOT" % State.size())
	await _frames(1)


func _test_idle_limits_match_the_plan() -> void:
	var plan := {State.MENU: 30.0, State.BOARDS: 30.0, State.TOP_PAYERS: 30.0,
			State.NAME_ENTRY: 45.0, State.TIER_SELECT: 30.0,
			State.AWAITING_PAYMENT: 120.0, State.PICK_GAME: 15.0, State.RESULTS: 30.0}
	for s in plan:
		_check(is_equal_approx(float(CabinetFlow.idle_for(s)["seconds"]), plan[s]),
				"%s idles for %.1f s, the plan says %.1f"
				% [CabinetFlow.state_name(s), CabinetFlow.idle_for(s)["seconds"], plan[s]])
	# A fixed window must not be stretched by the player fiddling.
	_check(not CabinetFlow.idle_for(State.AWAITING_PAYMENT)["resets"],
			"input resets the payment window")
	_check(CabinetFlow.idle_for(State.MENU)["resets"], "input does not reset the menu's idle clock")
	await _frames(1)


# --- catalog, pricing, mock ---------------------------------------------------

func _test_the_catalog_matches_the_backend() -> void:
	var path := ProjectSettings.globalize_path("res://").path_join(BACKEND_FILE).simplify_path()
	var source := FileAccess.get_file_as_string(path)
	_check(not source.is_empty(), "cannot read %s -- the catalog cannot be checked" % path)
	var listed := PackedStringArray()
	var found := RegEx.create_from_string("sleepy_sun:\\s*\\[([^\\]]*)\\]").search(source)
	_check(found != null, "no ADVENTURES.sleepy_sun in leaderboard.js")
	if found != null:
		for part in found.get_string(1).split(","):
			var id := part.strip_edges().trim_prefix("\"").trim_suffix("\"")
			if not id.is_empty():
				listed.append(id)
	var ids := PackedStringArray()
	for id in GameCatalog.ids():
		ids.append(String(id))
	_check(ids == listed, "GameCatalog %s != backend %s" % [ids, listed])

	# And with the games themselves: same scenes, same ids, same names.
	var scenes := PackedStringArray()
	for id in GameCatalog.ids():
		var scene := GameCatalog.scene_for(id)
		scenes.append(scene)
		var game := (load(scene) as PackedScene).instantiate() as MiniGame
		_check(game != null and game.id == id, "%s does not declare the id %s" % [scene, id])
		_check(scene == "res://src/minigames/%s/%s.tscn" % [id, id],
				"%s is not at the conventional path" % id)
		if game != null:
			_check(game.display_name() == GameCatalog.name_for(id),
					"%s names itself %s, the catalog says %s"
					% [id, game.display_name(), GameCatalog.name_for(id)])
			game.free()
	scenes.sort()
	var discovered := Dev.discover_games()
	discovered.sort()
	_check(scenes == discovered, "the catalog and the folder scan disagree: %s vs %s"
			% [scenes, discovered])

	# Random never repeats the previous game.
	var repeated := false
	for i in 200:
		if GameCatalog.random_id(&"wind_leaf") == &"wind_leaf":
			repeated = true
	_check(not repeated, "random_id handed back the previous game")
	_check(not GameCatalog.has(&"nothing") and GameCatalog.scene_for(&"nothing") == "",
			"an unknown game was accepted")
	print("  catalog     %s == backend" % ", ".join(ids))
	await _frames(1)


func _test_pricing() -> void:
	_check(Pricing.is_valid(15000, 1) and Pricing.is_valid(25000, 2)
			and Pricing.is_valid(35000, 3), "a fixed tier was refused")
	_check(not Pricing.is_valid(25000, 3) and not Pricing.is_valid(15000, 2),
			"a tier was accepted with the wrong number of runs")
	# Neo's own example: custom Rp 55.000 gives 4 runs at most.
	_check(Pricing.max_custom_runs(55000) == 4, "55.000 allows %d runs, not 4"
			% Pricing.max_custom_runs(55000))
	_check(Pricing.is_valid(55000, 4) and not Pricing.is_valid(55000, 5)
			and not Pricing.is_valid(55000, 0), "the custom cap is not enforced")
	# The floor: never fewer runs than the best fixed tier reached.
	_check(Pricing.max_custom_runs(25000) == 2 and Pricing.max_custom_runs(35000) == 3
			and Pricing.max_custom_runs(45000) == 3 and Pricing.max_custom_runs(15000) == 1,
			"the custom floor is wrong: %d %d %d %d" % [Pricing.max_custom_runs(15000),
			Pricing.max_custom_runs(25000), Pricing.max_custom_runs(35000),
			Pricing.max_custom_runs(45000)])
	_check(Pricing.max_custom_runs(500000) == 48, "the largest order allows %d runs"
			% Pricing.max_custom_runs(500000))
	_check(not Pricing.is_valid(500001, 1) and not Pricing.is_valid(14000, 1),
			"an amount outside Rp 15.000 - 500.000 was accepted")
	_check(Pricing.format_rupiah(15000) == "Rp 15.000"
			and Pricing.format_rupiah(1250000) == "Rp 1.250.000"
			and Pricing.format_rupiah(0) == "Rp 0", "rupiah formatting is off: %s"
			% Pricing.format_rupiah(1250000))
	await _frames(1)


func _test_the_mock_api() -> void:
	await _fresh()
	var api: MockApi = Api.client
	var order: Dictionary = await Api.create_order("Ana", 25000, 2)
	_check(order["ok"] and order["data"]["order_id"] != "", "create_order failed")
	var id: String = order["data"]["order_id"]
	var started: Dictionary = await Api.start_session(id, &"wind_leaf")
	_check(not started["ok"] and started["code"] == "ORDER_NOT_PAID",
			"a session started on an unpaid order")
	await Api.dev_mark_paid(id)
	var first: Dictionary = await Api.start_session(id, &"wind_leaf")
	var second: Dictionary = await Api.start_session(id, &"acorn_storm")
	var third: Dictionary = await Api.start_session(id, &"hush_meadow")
	_check(first["ok"] and first["data"]["runs_left"] == 1, "first run: %s" % first)
	_check(second["ok"] and second["data"]["runs_left"] == 0, "second run: %s" % second)
	_check(not third["ok"], "a third run was sold on a two-run order")
	_check((await Api.check_order(id))["data"]["status"] == "consumed",
			"an order with no runs left is not consumed")

	var scored: Dictionary = await Api.submit_score(first["data"]["session_id"], 900)
	_check(scored["ok"] and scored["data"]["rank"] == 1, "submit_score: %s" % scored)
	_check(not (await Api.submit_score(first["data"]["session_id"], 900))["ok"],
			"a session's score was accepted twice")
	var board: Dictionary = await Api.get_leaderboard(&"wind_leaf", "daily")
	_check(board["data"]["entries"].size() == 1, "the board lost the score")

	# Rules the backend will also have.
	_check((await Api.create_order("x", 15000, 2))["code"] == "INVALID_AMOUNT", "bad runs accepted")
	_check((await Api.create_order("BadWord", 15000, 1))["code"] == "NAME_NOT_ALLOWED",
			"a rejected name was accepted")
	var cancel_me: String = (await Api.create_order("Bo", 15000, 1))["data"]["order_id"]
	_check((await Api.cancel_order(cancel_me))["ok"], "cancel failed")
	_check((await Api.check_order(cancel_me))["data"]["status"] == "cancelled", "not cancelled")
	var stretch: String = (await Api.create_order("Cy", 15000, 1))["data"]["order_id"]
	var allowed := 0
	for i in 5:
		if (await Api.extend_order(stretch))["ok"]:
			allowed += 1
	_check(allowed == MockApi.MAX_EXTENSIONS, "%d extensions allowed, not %d"
			% [allowed, MockApi.MAX_EXTENSIONS])

	# Failure injection: once, then back to normal. The delay is game time.
	api.fail_next("get_shared_total", "NETWORK")
	_check(not (await Api.get_shared_total())["ok"], "the injected failure did not fire")
	_check((await Api.get_shared_total())["ok"], "the failure fired twice")
	api.delay = 0.1
	var start := Engine.get_process_frames()
	await Api.ping()
	_check(Engine.get_process_frames() - start >= 4, "the configured delay was not applied")
	api.delay = 0.0
	api.offline = true
	_check((await Api.ping())["code"] == "NETWORK", "offline did not fail the call")
	api.offline = false
	print("  mock api    orders, runs, cancel, extend, failures and delay behave")
	await _frames(1)


# --- walking the flow ----------------------------------------------------------

func _test_one_run_end_to_end() -> void:
	await _fresh()
	await _until(State.ATTRACT)
	await _press(&"start")
	_check(Cabinet.state == State.MENU, "start on ATTRACT led to %s" % _name())
	await _press(&"act")  # PLAY
	await _press(&"act")  # types "A"
	await _press(&"start")  # END
	_check(Cabinet.state == State.TIER_SELECT, "after the name: %s" % _name())
	_check(Cabinet.ctx.get("name", "?") == "A", "the name was not kept")
	await _press(&"act")  # Rp 15.000, 1 run
	await _until(State.AWAITING_PAYMENT)
	_check(Cabinet.ctx.get("amount", 0) == 15000 and Cabinet.ctx.get("runs", 0) == 1,
			"the chosen tier was lost: %s" % Cabinet.ctx)
	_check(String(Cabinet.ctx.get("order_id", "")) != "", "no order id after CREATING_ORDER")
	await Api.dev_mark_paid(String(Cabinet.ctx["order_id"]))  # the emulator pays
	await _until(State.PAID, 400)
	await _until(State.PICK_GAME, 400)
	await _press(&"act")  # ROULETTE
	await _until(State.GAME_INTRO, 900)
	_check(Cabinet.has_session(), "no session while the game is loading")
	_check(_loaded.size() > 0 and _loaded[-1] == GameCatalog.scene_for(Cabinet.ctx["game_id"]),
			"the game's scene was not loaded: %s" % [_loaded])

	# The game takes over. (Faked: the scene changer is only recording.)
	Cabinet.game_began()
	_check(Cabinet.state == State.PLAYING, "game_began did not reach PLAYING")
	Cabinet.run_finished(MiniGameResult.new(Cabinet.ctx["game_id"], 4200, 60.0, {}, 500))
	_check(Cabinet.state == State.SUBMITTING, "run_finished led to %s" % _name())
	_check(_loaded[-1] == Cabinet.SHELL_SCENE, "the shell was not loaded back after the run")
	_check(not Cabinet.has_session(), "the session outlived the run")
	Cabinet.attach(_host)  # what shell.gd does when it loads
	await _until(State.RESULTS)
	await _frames(RESULTS_WAIT)
	await _press(&"act")
	_check(Cabinet.state == State.ATTRACT, "after the only run: %s" % _name())
	_check(Cabinet.ctx.get("order_id", "") == "" and Cabinet.ctx.get("name", "") == "",
			"the visit left data behind: %s" % Cabinet.ctx)

	var expected: Array[int] = [State.ATTRACT, State.MENU, State.NAME_ENTRY,
			State.TIER_SELECT, State.CREATING_ORDER, State.AWAITING_PAYMENT, State.PAID,
			State.PICK_GAME, State.GAME_INTRO, State.PLAYING, State.SUBMITTING,
			State.RESULTS, State.ATTRACT]
	_check(_seen == expected, "walked %s, expected %s" % [_names(_seen), _names(expected)])
	print("  one run     %s" % " > ".join(_names(_seen)))


func _test_several_runs_on_one_order() -> void:
	await _fresh()
	await _until(State.ATTRACT)
	await _press(&"start")
	await _press(&"act")  # PLAY
	await _press(&"act")  # types "A"
	await _press(&"start")  # END
	await _press(&"move_right")  # Rp 25.000, 2 runs
	await _press(&"act")
	await _until(State.AWAITING_PAYMENT)
	_check(Cabinet.ctx.get("runs", 0) == 2, "two runs were not asked for")
	await Api.dev_mark_paid(String(Cabinet.ctx["order_id"]))
	await _until(State.PICK_GAME, 400)
	await _press(&"act")
	await _until(State.GAME_INTRO, 900)
	var first: StringName = Cabinet.ctx["game_id"]
	_check(Cabinet.ctx["runs_left"] == 1, "one run left expected, got %s" % Cabinet.ctx["runs_left"])
	Cabinet.game_began()
	Cabinet.run_finished(MiniGameResult.new(first, 100, 10.0, {}, 100))
	Cabinet.attach(_host)
	await _until(State.RESULTS)
	await _frames(RESULTS_WAIT)
	await _press(&"act")
	_check(Cabinet.state == State.PICK_GAME, "with a run left the visit went to %s" % _name())
	_check(String(Cabinet.ctx.get("order_id", "")) != "", "the order was dropped between runs")
	await _press(&"act")  # ROULETTE again
	await _until(State.GAME_INTRO, 900)
	_check(Cabinet.ctx["game_id"] != first, "the same game twice in a row")
	_check(Cabinet.ctx["runs_left"] == 0, "no runs should be left")
	Cabinet.game_began()
	Cabinet.run_finished(MiniGameResult.new(Cabinet.ctx["game_id"], 100, 10.0, {}, 100))
	Cabinet.attach(_host)
	await _until(State.RESULTS)
	await _frames(RESULTS_WAIT)
	await _press(&"act")
	_check(Cabinet.state == State.ATTRACT, "after the last run: %s" % _name())
	print("  two runs    one order, two games, then attract")


func _test_back_and_idle_timeouts() -> void:
	# BACK
	await _fresh()
	Cabinet.go(State.TIER_SELECT, {"name": "Ana"})
	await _frames(2)
	await _press(&"back")
	_check(Cabinet.state == State.NAME_ENTRY, "BACK on TIER_SELECT led to %s" % _name())
	await _press(&"back")
	_check(Cabinet.state == State.MENU and Cabinet.ctx.get("name", "") == "",
			"BACK on NAME_ENTRY led to %s with %s" % [_name(), Cabinet.ctx])
	await _press(&"back")
	_check(Cabinet.state == State.ATTRACT, "BACK on MENU led to %s" % _name())

	# Idle, with the clocks sped up 20x so the limits below are 1.5 s .. 2.25 s.
	await _fresh(0.05)
	Cabinet.go(State.MENU)
	await _frames(2)
	for i in 4:
		await _frames(30)  # 0.5 s of nothing, then a nudge
		await _press(&"move_down")
	_check(Cabinet.state == State.MENU, "the menu timed out while somebody was using it")
	await _until(State.ATTRACT, 300)
	_check(Cabinet.state == State.ATTRACT, "the menu never timed out")

	for pair in [[State.NAME_ENTRY, State.MENU], [State.TIER_SELECT, State.MENU],
			[State.BOARDS, State.ATTRACT], [State.TOP_PAYERS, State.ATTRACT]]:
		await _fresh(0.05)
		Cabinet.go(pair[0], {"name": "Ana", "amount": 15000})
		await _until(pair[1], 400)
		_check(Cabinet.state == pair[1], "%s timed out to %s, not %s"
				% [CabinetFlow.state_name(pair[0]), _name(), CabinetFlow.state_name(pair[1])])
		if pair[1] == State.MENU:
			_check(Cabinet.ctx.get("name", "") == "" and Cabinet.ctx.get("amount", 0) == 0,
					"the typed name or amount survived the timeout: %s" % Cabinet.ctx)

	# RESULTS with nothing left goes to ATTRACT by itself.
	await _fresh(0.05)
	Cabinet.go(State.RESULTS, {"runs_left": 0})
	await _until(State.ATTRACT, 400)
	_check(Cabinet.state == State.ATTRACT, "results never gave way: %s" % _name())
	print("  timeouts    back, idle, reset by input, typed data discarded")


func _test_the_payment_window_is_not_reset_by_input() -> void:
	await _fresh(0.05)  # 6 s window
	var order: Dictionary = await Api.create_order("Ana", 15000, 1)
	var id: String = order["data"]["order_id"]
	Cabinet.go(State.AWAITING_PAYMENT, {"order_id": id, "runs": 1})
	var frames := 0
	while Cabinet.state == State.AWAITING_PAYMENT and frames < 600:
		await _frames(30)
		frames += 30
		if Cabinet.state == State.AWAITING_PAYMENT:
			await _press(&"move_down")
			frames += 4
	_check(Cabinet.state == State.MENU, "the payment window was stretched by input: %s" % _name())
	_check(frames < 500, "the window took %d frames, the table says 360" % frames)
	var status: String = (await Api.check_order(id))["data"]["status"]
	_check(status == "cancelled", "the abandoned order is %s, not cancelled" % status)
	print("  payment     window ends the order after %d frames of fiddling" % frames)


func _test_a_paid_player_cannot_leave_pick_game() -> void:
	await _fresh()
	var id := await _paid_order(1)
	Cabinet.go(State.PICK_GAME, {"order_id": id, "paid": true, "runs_left": 1})
	await _frames(2)
	await _press(&"back")
	_check(Cabinet.state == State.PICK_GAME, "BACK left PICK_GAME with paid runs unspent")

	# Doing nothing picks RANDOM for them.
	await _fresh(0.05)
	id = await _paid_order(1)
	Cabinet.go(State.PICK_GAME, {"order_id": id, "paid": true, "runs_left": 1,
			"last_game_id": &"wind_leaf"})
	await _until(State.GAME_INTRO, 900)
	_check(Cabinet.state == State.GAME_INTRO, "PICK_GAME never picked for the player")
	_check(Cabinet.ctx.get("game_id", &"") != &"wind_leaf", "the timeout repeated the last game")
	_check(Cabinet.has_session(), "the automatic pick started no session")

	# An error after payment returns to PICK_GAME, not to the menu.
	await _fresh()
	Cabinet.go(State.ERROR, {"order_id": id, "paid": true, "runs_left": 1})
	await _frames(2)
	await _press(&"act")
	_check(Cabinet.state == State.PICK_GAME, "an error after paying led to %s" % _name())
	print("  paid        cannot back out; idle picks random; errors return to the pick")


func _test_picking_a_game() -> void:
	# A manual pick starts exactly that game, at once.
	await _fresh()
	var id := await _paid_order(2)
	Cabinet.go(State.PICK_GAME, {"order_id": id, "paid": true, "runs": 2, "runs_left": 2,
			"last_game_id": &"acorn_storm"})
	await _frames(2)
	await _press(&"move_down")
	await _press(&"move_down")  # row 2 = the second game
	await _press(&"act")
	await _until(State.GAME_INTRO, 60)
	_check(Cabinet.state == State.GAME_INTRO, "a manual pick led to %s" % _name())
	_check(Cabinet.ctx.get("game_id", &"") == GameCatalog.ids()[1],
			"picked row 2 but got %s" % Cabinet.ctx.get("game_id", &""))
	_check(Cabinet.ctx.get("runs_left", -1) == 1, "the pick did not use up one run")

	# The roulette never repeats the game just played, over many spins.
	for last in GameCatalog.ids():
		for i in 40:
			_check(GameCatalog.random_id(last) != last, "the roulette repeated %s" % last)

	# A game that will not start three times in a row is an ERROR, not a stall.
	await _fresh()
	id = await _paid_order(1)
	Api.client.fail_next("start_session", "NETWORK", 3)
	Cabinet.go(State.PICK_GAME, {"order_id": id, "paid": true, "runs": 1, "runs_left": 1})
	await _frames(2)
	for i in 3:
		_check(Cabinet.state == State.PICK_GAME, "left PICK_GAME after %d failures" % i)
		await _press(&"move_down")  # a manual pick starts at once
		await _press(&"act")
		await _frames(10)
	_check(Cabinet.state == State.ERROR, "three failed starts led to %s" % _name())
	print("  pick game   manual pick, no repeats from the roulette, failures end in ERROR")


func _test_results_continue_or_forfeit() -> void:
	var result := MiniGameResult.new(&"wind_leaf", 1234, 30.0, {}, 400)
	# Runs left: CONTINUE is the default and leads back to picking.
	await _fresh()
	var id := await _paid_order(3)
	Cabinet.go(State.RESULTS, {"order_id": id, "paid": true, "runs": 3, "runs_left": 2,
			"game_id": &"wind_leaf", "result": result, "rank": 4})
	await _frames(RESULTS_WAIT)
	await _press(&"act")
	_check(Cabinet.state == State.PICK_GAME, "CONTINUE led to %s" % _name())

	# FORFEIT needs a second press, then ends the visit.
	await _fresh()
	id = await _paid_order(3)
	Cabinet.go(State.RESULTS, {"order_id": id, "paid": true, "runs": 3, "runs_left": 2,
			"game_id": &"wind_leaf", "result": result})
	await _frames(RESULTS_WAIT)
	await _press(&"move_down")
	await _press(&"act")
	_check(Cabinet.state == State.RESULTS, "FORFEIT needed no confirmation")
	await _press(&"act")
	_check(Cabinet.state == State.ATTRACT, "a confirmed FORFEIT led to %s" % _name())
	_check(Cabinet.ctx.get("order_id", "") == "", "the visit left data behind after forfeiting")

	# Walking away for 30 s forfeits too (scaled down here).
	await _fresh(0.05)
	id = await _paid_order(3)
	Cabinet.go(State.RESULTS, {"order_id": id, "paid": true, "runs": 3, "runs_left": 2,
			"game_id": &"wind_leaf", "result": result})
	await _until(State.ATTRACT, 400)
	_check(Cabinet.state == State.ATTRACT, "results with runs left never timed out: %s" % _name())

	# The last run: one button, straight to attract.
	await _fresh()
	Cabinet.go(State.RESULTS, {"runs": 3, "runs_left": 0, "game_id": &"wind_leaf",
			"result": result})
	await _frames(RESULTS_WAIT)
	await _press(&"act")
	_check(Cabinet.state == State.ATTRACT, "FINISH on the last run led to %s" % _name())
	print("  results     continue, confirmed forfeit, 30 s walk-away, finish")


func _test_a_refused_name_and_a_failed_order() -> void:
	await _fresh()
	Cabinet.go(State.CREATING_ORDER, {"name": "badword", "amount": 15000, "runs": 1})
	await _until(State.NAME_ENTRY)
	_check(Cabinet.state == State.NAME_ENTRY, "a refused name led to %s" % _name())
	_check(String(Cabinet.ctx.get("message", "")) != "", "the refusal came with no message")

	await _fresh()
	Api.client.fail_next("create_order", "NETWORK")
	Cabinet.go(State.CREATING_ORDER, {"name": "Ana", "amount": 15000, "runs": 1})
	await _until(State.ERROR)
	_check(Cabinet.state == State.ERROR, "a failed order led to %s" % _name())
	await _press(&"act")
	_check(Cabinet.state == State.MENU, "ERROR led to %s" % _name())
	print("  failures    refused name returns to entry; failed order to ERROR, then menu")


func _test_losing_the_connection() -> void:
	await _fresh()
	await _until(State.ATTRACT)
	Api.client.offline = true
	await Api.ping()
	_check(Cabinet.state == State.OFFLINE, "losing the connection on ATTRACT led to %s" % _name())
	await _press(&"start")
	_check(Cabinet.state == State.OFFLINE, "a button press got past OUT OF SERVICE")
	Api.client.offline = false
	await Api.ping()
	_check(Cabinet.state == State.ATTRACT, "the connection returning led to %s" % _name())

	# Booting with no connection goes straight to OFFLINE.
	await _fresh(1.0, true)
	await _until(State.OFFLINE)
	_check(Cabinet.state == State.OFFLINE, "booting offline led to %s" % _name())

	# Mid-payment it is the payment screen's business, not the shell's.
	await _fresh()
	var id := await _paid_order(1, false)
	Cabinet.go(State.AWAITING_PAYMENT, {"order_id": id, "runs": 1})
	await _frames(2)
	Api.client.offline = true
	await Api.ping()
	_check(Cabinet.state == State.AWAITING_PAYMENT, "an open payment was dropped for OFFLINE")
	print("  offline     attract goes out of service and back; payment is left alone")


# --- the games ----------------------------------------------------------------

func _test_games_hand_over_to_the_shell() -> void:
	for id in GameCatalog.ids():
		var scene := GameCatalog.scene_for(id)
		var game := (load(scene) as PackedScene).instantiate() as MiniGame
		var result := MiniGameResult.new(id, 1234, 61.0, {}, 600)

		var rows := game.result_lines(result)
		_check(rows.size() >= 3, "%s lists %d result rows" % [id, rows.size()])
		for row in rows:
			_check(row is Array and row.size() >= 2 and row[0] is String and row[1] is String,
					"%s has a malformed result row %s" % [id, row])
		game.free()

		# With a session: handed over, nothing drawn.
		await _fresh()
		Cabinet.go(State.PLAYING, {"session_id": "s1", "game_id": id})
		_check(Cabinet.has_session(), "the test could not start a session")
		# Added to the tree but not the current scene, so _ready() does not
		# start the game: this is about what it does when a run ends.
		game = (load(scene) as PackedScene).instantiate() as MiniGame
		_host.add_child(game)
		game._on_run_finished(result)
		# (The placeholder submits at once against the instant mock, so the
		# state has already moved past SUBMITTING by now.)
		_check(State.SUBMITTING in _seen and Cabinet.ctx.get("result") == result,
				"%s did not hand its result to the Cabinet (state %s)" % [id, _name()])
		var card_drawn := false
		for child in game.get_children():
			if child is RunCard:
				card_drawn = true
		_check(not card_drawn, "%s drew its own results card inside a shell session" % id)

		# Alone: its own card.
		await _fresh()
		_check(not Cabinet.has_session(), "a session leaked between tests")
		game = (load(scene) as PackedScene).instantiate() as MiniGame
		_host.add_child(game)
		game._on_run_finished(result)
		await _frames(1)
		card_drawn = false
		for child in game.get_children():
			if child is RunCard:
				card_drawn = true
		_check(card_drawn, "%s showed no results card when played alone" % id)
	print("  games       all %d hand over inside a session and keep their card alone"
			% GameCatalog.ids().size())


# --- helpers -----------------------------------------------------------------

## A clean cabinet and a clean mock, attached to a fresh host. `offline` makes
## the backend unreachable from the start.
func _fresh(scale: float = 1.0, offline: bool = false) -> void:
	if _host != null:
		_host.queue_free()
		await _frames(1)
	Cabinet.reset()
	Cabinet.idle_scale = scale
	Cabinet.scene_changer = func(path: String) -> void: _loaded.append(path)
	if not Cabinet.state_changed.is_connected(_on_state_changed):
		Cabinet.state_changed.connect(_on_state_changed)
	_loaded.clear()
	_seen.clear()
	Api.set_client(MockApi.new())
	await _frames(1)
	Api.client.delay = 0.0
	Api.client.offline = offline
	Api.online = not offline
	_host = Control.new()
	add_child(_host)
	Cabinet.attach(_host)


func _on_state_changed(_old: int, new_state: int) -> void:
	_seen.append(new_state)


func _paid_order(runs: int, pay: bool = true) -> String:
	var amount: int = 15000 + 10000 * (runs - 1)
	var order: Dictionary = await Api.create_order("Ana", amount, runs)
	_check(order["ok"], "_paid_order(%d): %s" % [runs, order])
	var id: String = order["data"].get("order_id", "")
	if pay:
		await Api.dev_mark_paid(id)
	return id


func _press(action: StringName) -> void:
	_send(action, true)
	await _frames(2)
	_send(action, false)
	await _frames(2)


func _until(target: int, max_frames: int = 240) -> void:
	var waited := 0
	while Cabinet.state != target and waited < max_frames:
		await _frames(1)
		waited += 1


func _name() -> String:
	return CabinetFlow.state_name(Cabinet.state)


static func _names(states: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for s in states:
		out.append(CabinetFlow.state_name(s))
	return out


func _cleanup() -> void:
	Cabinet.reset()
	Cabinet.idle_scale = 1.0
	Cabinet.scene_changer = Loader.change_to
	Api.set_client(MockApi.new())
