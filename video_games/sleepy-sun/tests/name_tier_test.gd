extends SoakBase
## Name entry and price tiers -- the two screens that gather what an order
## needs. Run it with:
##
##     godot --headless --fixed-fps 60 --path . tests/name_tier_test.tscn
##
## Everything is driven with synthesised input actions, the way the cabinet's
## stick and buttons arrive. What it holds in place:
##
##   * NameRules agrees with the backend's name shape;
##   * the keyboard types, deletes, switches case, skips and ends; stops at
##     20 characters; ignores a leading space; and scrolls when the stick is held;
##   * END with nothing typed is refused, SKIP is not;
##   * a refused name comes back with its message and the name still typed;
##   * the three tiles report the right amount and runs;
##   * CUSTOM: amount steps of Rp 1.000, clamped to 15.000 .. 500.000, faster
##     when held; "up to N runs" follows Pricing; the runs step defaults to N,
##     stays within 1..N, and BACK steps out one level at a time;
##   * the whole thing works inside the Cabinet, and an order made from a
##     custom choice is one the backend (mock) accepts.

const State := CabinetFlow.State

var _host: Control = null
var _outcomes: Array = []


func _ready() -> void:
	await _test_name_rules()
	await _test_typing()
	await _test_case_delete_skip_end()
	await _test_limits_and_empty_name()
	await _test_holding_the_stick()
	await _test_a_refused_name_comes_back()
	await _test_tiles()
	await _test_custom_amount()
	await _test_custom_runs_and_back()
	await _test_holding_speeds_the_amount_up()
	await _test_inside_the_cabinet()
	_cleanup()
	get_tree().quit(report("NAME + TIER"))


# --- the rules ---------------------------------------------------------------

func _test_name_rules() -> void:
	for ok in ["Ana", "a", "Neo Max", "x.y_z-1", "A".repeat(20), "  padded  "]:
		_check(NameRules.is_valid(ok), "'%s' should be a valid name" % ok)
	for bad in ["", "   ", "A".repeat(21), "caf\u00e9", "a@b", "tab\there", "emoji \ud83d\ude00"]:
		_check(not NameRules.is_valid(bad), "'%s' should not be a valid name" % bad)
	_check(NameRules.clean("  Neo    Max ") == "Neo Max", "clean: '%s'" % NameRules.clean("  Neo    Max "))
	# The keyboard offers nothing the rules refuse.
	var every := ""
	for row in NameRules.KEY_ROWS:
		every += row
	_check(every.length() == 40, "the keyboard has %d character keys, not 40" % every.length())
	for c in every:
		_check(NameRules.is_valid("a" + c.to_lower()) and NameRules.is_valid("A" + c),
				"the key '%s' types something the rules refuse" % c)
	print("  rules       names, cleaning, every key typeable")


# --- the keyboard ------------------------------------------------------------

func _test_typing() -> void:
	var screen := await _mount(NameEntryScreen.new(), State.NAME_ENTRY)
	_check(screen._text == "", "the keyboard did not start empty")
	await _press(&"act")  # A
	await _press(&"move_right")
	await _press(&"act")  # B
	await _press(&"move_down")
	await _press(&"act")  # L
	_check(screen._text == "ABL", "typed '%s', expected ABL" % screen._text)
	# The cursor wraps at the edges.
	await _press(&"move_left")
	await _press(&"move_left")
	await _press(&"move_left")
	_check(screen._col == 8, "wrapping left went to column %d" % screen._col)
	await _press(&"move_right")
	await _press(&"move_right")
	_check(screen._col == 0, "wrapping right went to column %d" % screen._col)
	_unmount(screen)
	print("  keyboard    moves, wraps and types")


func _test_case_delete_skip_end() -> void:
	# CASE, then a lower-case letter.
	var screen := await _mount(NameEntryScreen.new(), State.NAME_ENTRY)
	await _press(&"move_up")  # action row, CASE
	_check(screen._row == 4 and screen._col == 0, "up from the top went to %d,%d" % [screen._row, screen._col])
	await _press(&"act")
	_check(screen._lower, "CASE did not switch to lower case")
	await _press(&"move_down")  # back to the letters, under the cursor
	await _press(&"act")
	_check(screen._text == "b", "lower case typed '%s'" % screen._text)
	await _press(&"move_up")
	await _press(&"act")  # CASE again
	_check(not screen._lower, "CASE did not switch back")
	# DEL
	await _press(&"move_right")  # DEL
	await _press(&"act")
	_check(screen._text == "", "DEL left '%s'" % screen._text)
	await _press(&"act")  # DEL on empty is harmless
	_check(screen._text == "", "DEL on an empty name broke it")

	# END with a name: START is the shortcut, and so is the END key.
	await _press(&"move_down")
	await _press(&"act")  # types a letter
	var typed: String = screen._text
	await _press(&"start")
	_check(_last_outcome() == [CabinetFlow.DONE, {"name": typed, "message": ""}],
			"START reported %s" % [_last_outcome()])
	_unmount(screen)

	screen = await _mount(NameEntryScreen.new(), State.NAME_ENTRY)
	await _press(&"act")  # A
	await _press(&"move_up")  # CASE
	await _press(&"move_right")
	await _press(&"move_right")
	await _press(&"move_right")  # END
	await _press(&"act")
	_check(_last_outcome() == [CabinetFlow.DONE, {"name": "A", "message": ""}],
			"the END key reported %s" % [_last_outcome()])
	_unmount(screen)

	# SKIP sends no name at all.
	screen = await _mount(NameEntryScreen.new(), State.NAME_ENTRY)
	await _press(&"act")
	await _press(&"move_up")
	await _press(&"move_right")
	await _press(&"move_right")  # SKIP
	await _press(&"act")
	_check(_last_outcome() == [CabinetFlow.DONE, {"name": "", "message": ""}],
			"SKIP reported %s" % [_last_outcome()])
	_unmount(screen)

	# BACK leaves.
	screen = await _mount(NameEntryScreen.new(), State.NAME_ENTRY)
	await _press(&"back")
	_check(_last_outcome()[0] == CabinetFlow.BACK, "BACK reported %s" % [_last_outcome()])
	_unmount(screen)
	print("  keyboard    case, DEL, START/END, SKIP (no name), BACK")


func _test_limits_and_empty_name() -> void:
	var screen := await _mount(NameEntryScreen.new(), State.NAME_ENTRY)
	# END with nothing typed is refused and says why.
	await _press(&"start")
	_check(_outcomes.is_empty(), "an empty name was accepted")
	_check(screen._note != "", "refusing an empty name gave no reason")

	# A leading space and a double space are not typed.
	await _press(&"move_left")  # column 9
	await _press(&"move_down")
	await _press(&"move_down")
	await _press(&"move_down")  # row 3: the space key
	_check(screen.char_at(screen._row, screen._col) == " ", "the space key is not where expected")
	await _press(&"act")
	_check(screen._text == "", "a leading space was typed")
	await _press(&"move_left")
	await _press(&"move_left")  # '_'
	await _press(&"act")
	await _press(&"move_right")
	await _press(&"move_right")  # space again
	await _press(&"act")
	await _press(&"act")
	_check(screen._text == "_ ", "typed '%s', expected '_ '" % screen._text)
	_check(screen._text.length() == 2, "a double space was typed")

	# 20 characters at most.
	for i in 30:
		await _press(&"move_left")
		await _press(&"act")
		await _press(&"move_right")
		await _press(&"act")
	_check(screen._text.length() == NameRules.MAX_LENGTH,
			"the name grew to %d characters" % screen._text.length())
	_check(screen._note != "", "reaching the limit said nothing")
	await _press(&"start")
	_check(_last_outcome()[0] == CabinetFlow.DONE and NameRules.is_valid(_last_outcome()[1]["name"]),
			"a full name was not accepted: %s" % [_last_outcome()])
	_unmount(screen)
	print("  limits      empty refused, no stray spaces, 20 characters")


func _test_holding_the_stick() -> void:
	var screen := await _mount(NameEntryScreen.new(), State.NAME_ENTRY)
	_hold(&"move_right")
	await _frames(12)  # 0.2 s: still just the first step
	_check(screen._col == 1, "after 0.2 s the cursor was at column %d" % screen._col)
	await _frames(40)  # two thirds of a second more: about five repeats
	_release_all()
	await _frames(3)
	_check(screen._col != 1, "holding the stick never repeated")
	var at: int = screen._col
	await _frames(30)
	_check(screen._col == at, "the cursor kept moving after the stick was released")
	_unmount(screen)
	print("  keyboard    a held stick repeats, a released one stops")


func _test_a_refused_name_comes_back() -> void:
	var screen := await _mount(NameEntryScreen.new(), State.NAME_ENTRY,
			{"name": "badword", "message": "That name is not allowed."})
	_check(screen._text == "badword", "the refused name was not kept for editing")
	_check(screen._note == "That name is not allowed.", "the refusal message was not shown")
	await _press(&"move_up")
	await _press(&"move_right")  # DEL
	await _press(&"act")
	_check(screen._text == "badwor" and screen._note == "", "editing left '%s' / '%s'"
			% [screen._text, screen._note])
	_unmount(screen)
	print("  refusal     the refused name returns with its message, editable")


# --- price -------------------------------------------------------------------

func _test_tiles() -> void:
	var expected := [[15000, 1], [25000, 2], [35000, 3]]
	for i in expected.size():
		var screen := await _mount(TierSelectScreen.new(), State.TIER_SELECT)
		_check(screen.mode_name() == "tiles", "the screen did not start on the tiles")
		for k in i:
			await _press(&"move_right")
		await _press(&"act")
		_check(_last_outcome() == [CabinetFlow.DONE, {"amount": expected[i][0], "runs": expected[i][1]}],
				"tile %d reported %s" % [i, [_last_outcome()]])
		_unmount(screen)
	# Left from the first tile wraps to CUSTOM.
	var screen := await _mount(TierSelectScreen.new(), State.TIER_SELECT)
	await _press(&"move_left")
	await _press(&"act")
	_check(screen.mode_name() == "amount" and _outcomes.is_empty(),
			"CUSTOM did not open the amount step (%s)" % screen.mode_name())
	_unmount(screen)
	screen = await _mount(TierSelectScreen.new(), State.TIER_SELECT)
	await _press(&"back")
	_check(_last_outcome()[0] == CabinetFlow.BACK, "BACK on the tiles reported %s" % [_last_outcome()])
	_unmount(screen)
	print("  tiles       15.000/1, 25.000/2, 35.000/3, CUSTOM, BACK")


func _test_custom_amount() -> void:
	var screen := await _custom_screen()
	_check(screen.current_amount() == 15000, "CUSTOM started at %d" % screen.current_amount())
	await _press(&"move_down")
	_check(screen.current_amount() == 15000, "the amount went below Rp 15.000")
	await _press(&"move_up")
	_check(screen.current_amount() == 16000, "one step was %d" % (screen.current_amount() - 15000))
	_check(Pricing.max_custom_runs(16000) == 1, "16.000 allows %d runs" % Pricing.max_custom_runs(16000))
	for i in 9:
		await _press(&"move_up")
	_check(screen.current_amount() == 25000, "ten steps reached %d" % screen.current_amount())
	await _press(&"move_down")
	_check(screen.current_amount() == 24000, "down went to %d" % screen.current_amount())
	_unmount(screen)

	# Rp 55.000 allows 4 runs: the example from the plan.
	screen = await _custom_screen()
	for i in 40:
		await _press(&"move_up")
	_check(screen.current_amount() == 55000, "40 steps reached %d" % screen.current_amount())
	_check(Pricing.max_custom_runs(55000) == 4, "55.000 allows %d runs" % Pricing.max_custom_runs(55000))
	await _press(&"act")
	_check(screen.mode_name() == "runs", "ACT on the amount did not open the runs step")
	_check(screen.current_runs() == 4, "the runs step defaulted to %d, not 4" % screen.current_runs())
	_unmount(screen)
	print("  custom      Rp 1.000 steps, floor 15.000, 55.000 -> up to 4 runs")


func _test_custom_runs_and_back() -> void:
	var screen := await _custom_screen()
	for i in 40:
		await _press(&"move_up")
	await _press(&"act")  # runs step, 4
	await _press(&"move_right")
	_check(screen.current_runs() == 4, "runs went past the maximum: %d" % screen.current_runs())
	await _press(&"move_left")
	await _press(&"move_left")
	await _press(&"move_left")
	await _press(&"move_left")
	_check(screen.current_runs() == 1, "runs went to %d, not 1" % screen.current_runs())
	await _press(&"move_right")
	_check(screen.current_runs() == 2, "runs went to %d, not 2" % screen.current_runs())

	# BACK steps out one level at a time and keeps the amount.
	await _press(&"back")
	_check(screen.mode_name() == "amount" and screen.current_amount() == 55000,
			"BACK from the runs step went to %s at %d" % [screen.mode_name(), screen.current_amount()])
	await _press(&"act")
	_check(screen.current_runs() == 4, "the runs step did not reset to its maximum")
	await _press(&"move_left")
	await _press(&"act")  # 3 runs for Rp 55.000, paid in full
	_check(_last_outcome() == [CabinetFlow.DONE, {"amount": 55000, "runs": 3}],
			"custom reported %s" % [_last_outcome()])
	_unmount(screen)

	screen = await _custom_screen()
	await _press(&"back")
	_check(screen.mode_name() == "tiles" and _outcomes.is_empty(),
			"BACK from the amount went to %s" % screen.mode_name())
	await _press(&"back")
	_check(_last_outcome()[0] == CabinetFlow.BACK, "BACK from the tiles reported %s" % [_last_outcome()])
	_unmount(screen)
	print("  custom      runs 1..N, default N, back one level at a time, amount charged in full")


func _test_holding_speeds_the_amount_up() -> void:
	var screen := await _custom_screen()
	_hold(&"move_up")
	await _frames(180)  # 3 s. Without acceleration: about 30 steps, Rp 45.000.
	_release_all()
	await _frames(3)
	var held: int = screen.current_amount()
	_check(held > 60000, "three seconds of holding only reached Rp %d" % held)
	_check(held % 1000 == 0, "the amount %d is not a whole thousand" % held)
	_hold(&"move_up")
	await _frames(60 * 30)
	_release_all()
	await _frames(3)
	_check(screen.current_amount() == Pricing.MAX_AMOUNT,
			"holding never stopped at the maximum: %d" % screen.current_amount())
	_check(Pricing.max_custom_runs(screen.current_amount()) == 48, "the maximum allows %d runs"
			% Pricing.max_custom_runs(screen.current_amount()))
	_hold(&"move_down")
	await _frames(60 * 30)
	_release_all()
	await _frames(3)
	_check(screen.current_amount() == Pricing.MIN_AMOUNT,
			"holding down stopped at %d" % screen.current_amount())
	_unmount(screen)
	print("  custom      a held stick speeds up and stops at 15.000 / 500.000")


# --- inside the cabinet ------------------------------------------------------

func _test_inside_the_cabinet() -> void:
	# Name "Ana" -> custom Rp 55.000, 3 runs -> an order the backend takes.
	await _fresh()
	Cabinet.go(State.NAME_ENTRY, {"message": "stale"})
	await _frames(3)
	_check(Cabinet._screen is NameEntryScreen, "NAME_ENTRY did not show the real screen")
	await _press(&"act")  # A
	await _press(&"start")
	_check(Cabinet.state == State.TIER_SELECT, "the name led to %s" % _name())
	_check(Cabinet.ctx["name"] == "A" and Cabinet.ctx["message"] == "",
			"the name or a stale message was wrong: %s" % Cabinet.ctx)
	_check(Cabinet._screen is TierSelectScreen, "TIER_SELECT did not show the real screen")
	await _press(&"move_left")
	await _press(&"act")  # CUSTOM
	for i in 40:
		await _press(&"move_up")
	await _press(&"act")
	await _press(&"move_left")
	await _press(&"act")
	await _until(State.AWAITING_PAYMENT)
	_check(Cabinet.ctx.get("amount", 0) == 55000 and Cabinet.ctx.get("runs", 0) == 3,
			"the order was not made as chosen: %s" % Cabinet.ctx)
	_check(Cabinet.ctx.get("runs_left", 0) == 3, "runs_left was %s" % Cabinet.ctx.get("runs_left"))

	# SKIP: the order carries no name and the mock files it as Anonymous.
	await _fresh()
	Cabinet.go(State.NAME_ENTRY)
	await _frames(3)
	await _press(&"move_up")
	await _press(&"move_right")
	await _press(&"move_right")
	await _press(&"act")
	_check(Cabinet.state == State.TIER_SELECT and Cabinet.ctx["name"] == "",
			"SKIP led to %s with %s" % [_name(), Cabinet.ctx])
	await _press(&"act")
	await _until(State.AWAITING_PAYMENT)
	_check(Cabinet.state == State.AWAITING_PAYMENT, "an anonymous order led to %s" % _name())

	# A refused name returns to the keyboard with the name still typed.
	await _fresh()
	Cabinet.go(State.CREATING_ORDER, {"name": "badword", "amount": 15000, "runs": 1})
	await _until(State.NAME_ENTRY)
	await _frames(3)
	_check(Cabinet._screen is NameEntryScreen and Cabinet._screen._text == "badword",
			"the refused name was not on the keyboard")
	_check(Cabinet._screen._note != "", "the keyboard showed no refusal")
	print("  cabinet     name -> custom 55.000/3 runs -> order; SKIP; a refused name returns")


# --- helpers -----------------------------------------------------------------

## A tier screen already on the CUSTOM amount step.
func _custom_screen() -> TierSelectScreen:
	var screen := await _mount(TierSelectScreen.new(), State.TIER_SELECT)
	await _press(&"move_left")
	await _press(&"act")
	return screen


## Put a screen in the tree the way the Cabinet would, and record its outcomes.
func _mount(screen: Screen, state: int, ctx: Dictionary = {}) -> Screen:
	if _host == null or not is_instance_valid(_host):
		_host = Control.new()
		add_child(_host)
	_outcomes.clear()
	screen.setup(state, ctx, 0.0, true)
	screen.outcome.connect(func(kind: StringName, data: Dictionary) -> void:
		_outcomes.append([kind, data]))
	_host.add_child(screen)
	await _frames(2)
	return screen


func _unmount(screen: Screen) -> void:
	_release_all()
	screen.queue_free()


func _last_outcome() -> Array:
	return _outcomes[-1] if not _outcomes.is_empty() else [&"none", {}]


func _fresh() -> void:
	Cabinet.reset()
	Cabinet.idle_scale = 1.0
	Cabinet.scene_changer = func(_path: String) -> void: pass
	Api.set_client(MockApi.new())
	await _frames(1)
	Api.client.delay = 0.0
	Api.online = true
	if _host != null and is_instance_valid(_host):
		_host.queue_free()
		await _frames(1)
	_host = Control.new()
	add_child(_host)
	Cabinet.attach(_host)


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


func _cleanup() -> void:
	Cabinet.reset()
	Cabinet.idle_scale = 1.0
	Cabinet.scene_changer = Loader.change_to
	Api.set_client(MockApi.new())
