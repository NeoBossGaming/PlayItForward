extends SoakBase
## Screens soak -- the attract, menu and board screens, each driven alone with
## synthesised input and the mock backend. Run it with:
##
##     godot --headless --fixed-fps 60 --path . tests/screens_test.tscn
##
## What it holds in place:
##
##   * ATTRACT wakes on a press, not on a release, and loops its messages;
##   * MENU moves with the stick, reports the row's choice, and BACK leaves;
##   * BOARDS changes game and period, shows empty and failed boards in words,
##     and draws only the newest reply when requests overlap;
##   * TOP_PAYERS reads both the backend's field names and the mock's;
##   * the real screens are the ones the Cabinet shows for these states.

const State := CabinetFlow.State

var _host: Control = null
var _outcomes: Array = []


func _ready() -> void:
	await _test_attract()
	await _test_menu()
	await _test_boards()
	await _test_top_payers()
	await _test_the_cabinet_uses_them()
	_cleanup()
	get_tree().quit(report("SCREENS"))


# --- attract -------------------------------------------------------------------

func _test_attract() -> void:
	await _fresh()
	var screen: AttractScreen = await _show(AttractScreen.new(), State.ATTRACT)
	_send(&"start", false)
	await _frames(2)
	_check(_outcomes.is_empty(), "releasing a button woke the attract screen")
	await _press(&"start")
	_check(_outcomes.size() == 1 and _outcomes[0] == [CabinetFlow.DONE, {}],
			"a press on ATTRACT did not report DONE: %s" % [_outcomes])

	await _fresh()
	screen = await _show(AttractScreen.new(), State.ATTRACT)
	await _press(&"move_up")
	_check(_outcomes.size() == 1, "the stick did not wake the attract screen")

	# The messages rotate, and the shared total joins them once it is known.
	await _fresh()
	screen = await _show(AttractScreen.new(), State.ATTRACT)
	var first: String = screen._line.text
	screen._line_clock = AttractScreen.LINE_SECONDS
	await _frames(2)
	_check(screen._line.text != first, "the message did not change")
	_check(screen._lines.any(func(l: String) -> bool: return l.contains("SHARED SO FAR")),
			"the shared total never appeared among the messages: %s" % [screen._lines])
	_check(screen._lines[0].contains("PEOPLE IN NEED"), "the first message lost its point")
	for line in screen._lines:
		var lower: String = line.to_lower()
		_check(not (lower.contains("charity") or lower.contains("donat")
				or lower.contains("foundation")), "forbidden wording on attract: %s" % line)

	# No internet for the total: the screen still works.
	await _fresh()
	Api.client.fail_next("get_shared_total")
	screen = await _show(AttractScreen.new(), State.ATTRACT)
	await _frames(3)
	_check(screen._total == -1 and screen._lines.size() == 3,
			"a failed total broke the message list")
	print("  attract     wakes on a press, loops %d messages" % screen._lines.size())


# --- menu ----------------------------------------------------------------------

func _test_menu() -> void:
	await _fresh()
	await _show(MenuScreen.new(), State.MENU)
	await _press(&"act")
	_check(_last_data().get("choice", "") == "play", "the first row is not PLAY")

	await _fresh()
	await _show(MenuScreen.new(), State.MENU)
	await _press(&"move_down")
	await _press(&"act")
	_check(_last_data().get("choice", "") == "boards", "down + act did not pick BOARDS")

	await _fresh()
	await _show(MenuScreen.new(), State.MENU)
	await _press(&"move_up")  # wraps to the last row
	await _press(&"start")
	_check(_last_data().get("choice", "") == "top_payers", "up wrapped to %s" % _last_data())

	await _fresh()
	await _show(MenuScreen.new(), State.MENU)
	await _press(&"back")
	_check(_outcomes.size() == 1 and _outcomes[0][0] == CabinetFlow.BACK, "BACK did not leave")

	# Every row leads somewhere through the real table.
	for row in MenuScreen.ROWS:
		_check(CabinetFlow.next(State.MENU, CabinetFlow.DONE, {"choice": row["choice"]})
				!= CabinetFlow.NONE, "menu row %s leads nowhere" % row["label"])
	print("  menu        three rows, wrap, back")


# --- boards --------------------------------------------------------------------

func _test_boards() -> void:
	await _fresh()
	var api: MockApi = Api.client
	var order: String = (await Api.create_order("Ana", 15000, 1))["data"]["order_id"]
	await Api.dev_mark_paid(order)
	var session: String = (await Api.start_session(order, &"wind_leaf"))["data"]["session_id"]
	await Api.submit_score(session, 12345)

	var screen: BoardsScreen = await _show(BoardsScreen.new(), State.BOARDS)
	await _frames(3)
	var games := GameCatalog.ids()
	_check(screen._game_label.text.contains(GameCatalog.name_for(games[0])),
			"the first board is not the first game: %s" % screen._game_label.text)
	_check(screen._body.text.contains("Ana") and screen._scores.text == "12.345",
			"the score was not drawn: '%s' '%s'" % [screen._body.text, screen._scores.text])

	await _press(&"move_right")
	await _frames(3)
	_check(screen._game_label.text.contains(GameCatalog.name_for(games[1])),
			"right did not show the next game")
	_check(screen._body.text.contains("NO SCORES YET"), "an empty board said: %s" % screen._body.text)
	await _press(&"move_left")
	await _press(&"move_left")  # wraps to the last game
	_check(screen._game_label.text.contains(GameCatalog.name_for(games[games.size() - 1])),
			"left did not wrap")

	var before: int = screen._period_index
	await _press(&"move_down")
	_check(screen._period_index == (before + 1) % BoardsScreen.PERIODS.size(),
			"down did not move to the next period")

	api.fail_next("get_leaderboard")
	await _press(&"move_up")
	await _frames(3)
	_check(screen._body.text.contains("CAN'T LOAD"), "a failed board said: %s" % screen._body.text)

	# Two requests in flight: the slow first reply must not overwrite the newer one.
	api.delay = 0.2
	screen._game_index = 0
	screen._load_board()
	screen._game_index = 1
	screen._load_board()
	await get_tree().create_timer(0.6).timeout
	api.delay = 0.0
	_check(screen._body.text.contains("NO SCORES YET"),
			"an old reply was drawn over the new one: %s" % screen._body.text)

	await _press(&"act")
	_check(_last_kind() == CabinetFlow.DONE, "ACT did not leave the boards")
	await _fresh()
	await _show(BoardsScreen.new(), State.BOARDS)
	await _press(&"back")
	_check(_last_kind() == CabinetFlow.DONE or _last_kind() == CabinetFlow.BACK,
			"BACK did not leave the boards")
	for outcome in [CabinetFlow.DONE, CabinetFlow.BACK]:
		_check(CabinetFlow.next(State.BOARDS, outcome) == State.MENU,
				"%s on BOARDS does not lead to the menu" % outcome)
	print("  boards      game, period, empty, failed and out-of-order replies")


# --- top payers ----------------------------------------------------------------

func _test_top_payers() -> void:
	var backend := {"all_time": [{"rank": 1, "name": "Budi", "total_paid": 250000},
			{"rank": 2, "name": "Sari", "total_paid": 90000}],
			"this_week": {"name": "Sari", "total_paid": 40000}}
	var text := TopPayersScreen.compose(backend)
	_check(text.contains("Budi  Rp 250.000") and text.contains("Sari  Rp 40.000")
			and text.contains("2  Sari  Rp 90.000"), "the backend's shape was misread:\n%s" % text)
	var mock := {"all_time": [{"name": "Ana", "amount": 25000}],
			"weekly": {"name": "Ana", "amount": 25000}}
	_check(TopPayersScreen.compose(mock).contains("Ana  Rp 25.000"), "the mock's shape was misread")
	var empty := TopPayersScreen.compose({"all_time": [], "this_week": null})
	_check(empty.count("NOBODY YET") == 2, "an empty list said: %s" % empty)

	await _fresh()
	var screen: TopPayersScreen = await _show(TopPayersScreen.new(), State.TOP_PAYERS)
	await _frames(3)
	_check(screen._body.text.contains("ALL TIME"), "the screen drew nothing: %s" % screen._body.text)
	await _press(&"act")
	_check(_last_kind() == CabinetFlow.DONE, "ACT did not leave the list")
	print("  top payers  both field shapes, empty list")


# --- through the cabinet -------------------------------------------------------

func _test_the_cabinet_uses_them() -> void:
	await _fresh()
	Cabinet.go(State.ATTRACT)
	await _frames(2)
	_check(Cabinet._screen is AttractScreen, "ATTRACT is not the real attract screen")
	await _press(&"start")
	_check(Cabinet.state == State.MENU and Cabinet._screen is MenuScreen,
			"start did not reach the real menu: %s" % CabinetFlow.state_name(Cabinet.state))
	await _press(&"move_down")
	await _press(&"act")
	_check(Cabinet.state == State.BOARDS and Cabinet._screen is BoardsScreen, "menu > boards failed")
	await _press(&"back")
	_check(Cabinet.state == State.MENU, "BACK from boards did not return to the menu")
	await _press(&"move_down")
	await _press(&"move_down")
	await _press(&"act")
	_check(Cabinet.state == State.TOP_PAYERS and Cabinet._screen is TopPayersScreen,
			"menu > top payers failed")
	await _press(&"act")
	await _press(&"back")
	_check(Cabinet.state == State.ATTRACT, "BACK from the menu did not return to attract")
	print("  cabinet     attract > menu > boards > menu > top payers > menu > attract")


# --- helpers -------------------------------------------------------------------

func _fresh() -> void:
	if _host != null:
		_host.queue_free()
		await _frames(1)
	Cabinet.reset()
	Cabinet.idle_scale = 1.0
	Cabinet.scene_changer = func(_path: String) -> void: pass
	Api.set_client(MockApi.new())
	await _frames(1)
	Api.client.delay = 0.0
	_outcomes.clear()
	_host = Control.new()
	add_child(_host)
	Cabinet.attach(_host)
	# Let the boot finish, then take the Cabinet's own attract screen away so
	# the screen under test is the only one listening.
	var waited := 0
	while Cabinet.state != State.ATTRACT and waited < 120:
		await _frames(1)
		waited += 1
	Cabinet._clear_screen()


## Puts `screen` into the host as if the Cabinet had, and records what it
## reports. The Cabinet's own screen is cleared so two do not listen at once.
func _show(screen: Screen, for_state: int) -> Screen:
	Cabinet._clear_screen()
	var idle := CabinetFlow.idle_for(for_state)
	screen.setup(for_state, {}, float(idle["seconds"]), bool(idle["resets"]))
	screen.outcome.connect(func(kind: StringName, data: Dictionary) -> void:
		_outcomes.append([kind, data]))
	_host.add_child(screen)
	await _frames(2)
	return screen


func _last_kind() -> StringName:
	return _outcomes[-1][0] if not _outcomes.is_empty() else &""


func _last_data() -> Dictionary:
	return _outcomes[-1][1] if not _outcomes.is_empty() else {}


func _press(action: StringName) -> void:
	_send(action, true)
	await _frames(2)
	_send(action, false)
	await _frames(2)


func _cleanup() -> void:
	Cabinet.reset()
	Cabinet.idle_scale = 1.0
	Cabinet.scene_changer = Loader.change_to
	Api.set_client(MockApi.new())
