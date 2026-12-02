extends SoakBase
## Riverstrike soak. Run it with:
##
##     godot --headless --fixed-fps 60 --path . tests/riverstrike_test.tscn
##
## The game rebuilt from its core: the hook flies straight up her column,
## moving trash has to be led, a row comes up on one throw, fish stop the
## hook, and trash that gets away clouds the river until it clouds over. Each
## of those is a check here, and so is the promise the director makes about
## them: no fish may escort a piece of trash off the river.
##
## Every check was verified by breaking the thing it checks; how is noted on
## each. Timing is GAME time throughout -- see the note in soak_base.gd.

const SCENE := "res://src/minigames/riverstrike/riverstrike.tscn"
const GAME := "res://src/minigames/riverstrike/riverstrike.gd"

## A beginner should get at least this long out of their credit.
const OPENING_FLOOR := 45.0
const MAX_SECONDS := 180.0
const REACTIONS := [133, 216, 300]
## How well each tier judges a lead: the standard deviation of where it stands,
## as a fraction of the lead the throw needs, plus a pixel and a half of plain
## unsteadiness. Here the skill is the lead, not the reaction -- everything is
## telegraphed seconds ahead -- and a bot that leads to the pixel plays a game
## no person does: the first suite's bots did, and lasted the full three
## minutes at every reaction time.
const JUDGEMENT := [0.12, 0.22, 0.32]
const TRIALS := 6
## Pixels either side of the column the bot counts as standing under it.
const DEAD := 2.5
## Pixels of room the aiming bot leaves a fish beyond its body.
const BERTH := 6.0

enum Mode {
	STILL,       ## never touches the controls
	AIM,         ## plans the most valuable throw it can see, lines included
	CARELESS,    ## AIM, but takes no notice of fish
}

var _last_run: String = ""
var _last_caught: int = 0
var _last_throws: int = 0
var _last_let_go: int = 0
var _runs: int = 0


## Read once. get_script_constant_map() builds a fresh dictionary of every
## constant on each call, and travel() sits in the innermost loop of both the
## bots' planning and the guarantee check: asked every time, it made one
## hundred-second run take over ten minutes.
static var _constants: Dictionary = {}
static var _travel: Array[float] = []


static func _const(name: String) -> Variant:
	if _constants.is_empty():
		_constants = (load(GAME) as GDScript).get_script_constant_map()
	return _constants[name]


static func lanes() -> Array:
	return _const("LANES")


static func travel(lane: int) -> float:
	if _travel.is_empty():
		for y in lanes():
			_travel.append((float(_const("ROD_TIP_Y")) - float(y)) / float(_const("HOOK_SPEED")))
	return _travel[lane]


func _ready() -> void:
	await _test_contract()
	await _test_the_curve()
	await _test_the_launch_is_quiet()
	await _test_the_water_carries_the_trash()
	await _test_draw_order()
	await _test_the_art_is_pixel_art()
	await _test_she_walks_the_bank()
	await _test_the_hook_goes_straight_up()
	await _test_leading_is_required()
	await _test_one_throw_takes_a_line()
	await _test_a_fish_stops_the_hook()
	await _test_bottles_are_never_the_hazard()
	await _test_a_tyre_takes_two()
	await _test_the_river_clouds_and_clears()
	await _test_the_river_can_be_kept_clear()
	await _test_no_fish_escorts_trash_off()
	await _test_a_run_must_end()
	await _test_the_opening_is_survivable()
	await _test_how_hard_it_is()
	await _test_every_line_comes_up_whole()
	await _test_aiming_round_fish_is_worth_it()
	await _test_the_golden_scores_nothing()
	await _test_the_golden_can_be_caught()
	await _test_the_opening_card()
	await _test_the_card_shows_what_it_says()
	await _test_every_slide_finishes_its_story()
	get_tree().quit(report("RIVERSTRIKE"))


# --- setting a scene up by hand ----------------------------------------------

func _start(seed_value: int = 0) -> Node:
	var game := (load(SCENE) as PackedScene).instantiate()
	if seed_value != 0:
		game.seed_override = seed_value
		seed(seed_value)
	add_child(game)
	await _frames(2)
	game.begin()
	await _frames(1)
	return game


func _play(game: Node, seconds: float) -> void:
	var played := 0.0
	while played < seconds and is_instance_valid(game):
		await _frames(1)
		played += get_process_delta_time()


func _drop(game: Node) -> void:
	_release_all()
	Engine.time_scale = 1.0
	if is_instance_valid(game):
		game.queue_free()
	await _frames(2)


## A quiet river at a chosen point on the curve: no arrivals, no fish, nothing
## on it, the launch over. The situation under test is then put on it by hand.
func _quiet(game: Node, play_seconds: float = 40.0) -> void:
	game.director_on = false
	game.elapsed = float(_const("LAUNCH_SECONDS")) + play_seconds
	await _frames(2)
	for item in game._drifters.duplicate():
		game._drifters.erase(item)
		item.queue_free()
	for fish in game._fishes.duplicate():
		game._fishes.erase(fish)
		fish.queue_free()
	game._murk = 0.0
	await _frames(1)


func _put(game: Node, kind: Drifter.Kind, lane: int, x: float, speed: float) -> Drifter:
	var item := Drifter.make(kind, lane, Vector2(x, float(lanes()[lane])), speed)
	game._add_drifter(item)
	return item


func _put_fish(game: Node, lane: int, x: float, speed: float) -> RiverFish:
	var fish := RiverFish.make(lane, Vector2(x, float(lanes()[lane])), speed)
	game._add_fish_node(fish, &"fish")
	return fish


## Stands her at `x`, still, ready to throw.
func _stand(game: Node, x: float) -> void:
	game._player.position = Vector2(x, float(_const("BANK_Y")))
	game._player.velocity = Vector2.ZERO


## Throws through real input and waits for the hook to come home.
func _throw_and_wait(game: Node) -> void:
	_hold(&"act")
	await _frames(1)
	_release(&"act")
	var clock := 0.0
	while not game.is_hook_ready() and clock < 4.0:
		await _frames(1)
		clock += get_process_delta_time()


# --- the shape of the game ---------------------------------------------------

## Fills the murk after the launch: the run ends, once, and reports once.
## Verified by dropping the finish() call from _cloud_over(). (Reporting twice
## cannot be provoked from the game: MiniGame.finish() guards itself.)
func _test_contract() -> void:
	var game: Node = await _start()
	_check(game.id == &"riverstrike", "the game reports id %s" % game.id)
	_check(game.par_score > 0, "par_score must be positive")
	var results: Array = []
	game.finished.connect(func(r: MiniGameResult) -> void: results.append(r))
	await _play(game, float(_const("LAUNCH_SECONDS")) + 0.3)
	game._murk = 1.0
	game._tick_escapes()
	game._tick_escapes()
	await _play(game, 2.4)
	_check(results.size() == 1, "a clouded river reported %d times, expected one" % results.size())
	if results.size() == 1:
		var result: MiniGameResult = results[0]
		_check(result.normalised >= 0 and result.normalised <= 1000,
				"normalised %d outside 0-1000" % result.normalised)
	await _drop(game)


## Verified with STEEP_TAU = 1e6.
func _test_the_curve() -> void:
	var curve: Callable = (load(GAME) as GDScript).get("intensity_at")
	var gentle: float = _const("GENTLE_SECONDS")
	_check(curve.call(0.0) == 0.0, "the curve must start at zero")
	_check(is_equal_approx(curve.call(gentle), float(_const("GENTLE_CEILING"))),
			"the gentle stretch must land on its ceiling")
	_check(curve.call(900.0) < 1.0 and curve.call(900.0) > 0.9,
			"the curve should approach 1 without arriving (%.3f)" % curve.call(900.0))
	_check(curve.call(gentle + 60.0) > curve.call(gentle + 10.0),
			"the curve must keep climbing after the gentle stretch")


## Nothing arrives and nothing clouds while the river gets going. Verified by
## dropping the sequence_started() gate in _tick_director().
func _test_the_launch_is_quiet() -> void:
	var game: Node = await _start(4201)
	var seeded: int = game._drifters.size()
	await _play(game, float(_const("LAUNCH_SECONDS")) * 0.6)
	_check(game._drifters.size() <= seeded and game._fishes.is_empty(),
			"%d items and %d fish arrived during the launch"
			% [game._drifters.size() - seeded, game._fishes.size()])
	_check(game._murk == 0.0, "the river clouded during the launch")
	_check(game.current_speed() < float((_const("CURRENT") as Vector2).x),
			"the river was already at speed during the launch")
	_check(seeded >= 2, "the river opened with %d items on it -- nothing to catch at GO" % seeded)
	await _drop(game)


## The surface runs at the current's own speed, so the trash and the water keep
## step; the depth layer is a different size AND rate, so the grid cannot
## show. Verified by setting the depth rate to 1.0 and the surface to 0.45.
func _test_the_water_carries_the_trash() -> void:
	var game: Node = await _start(4202)
	await _play(game, 8.0)
	var water: ScrollingTexture = game._water
	var depth: ScrollingTexture = game._depth
	_check(water.texture.get_size() != depth.texture.get_size(),
			"the water and its depth are the same tile size -- the grid shows")
	_check(not is_equal_approx(water.scroll.x, depth.scroll.x),
			"the water and its depth run at the same rate -- the grid shows")
	_check(is_equal_approx(water.scroll.x, float(game.current_speed())),
			"the surface runs at %.1f, the current at %.1f -- the trash slides on it"
			% [water.scroll.x, game.current_speed()])
	await _drop(game)


## Fish under the silt, the silt under the glints, the trash over the water,
## the hook over the trash, her over everything. Resolved by walking the
## chain. Verified by giving the Fish container z_index 10.
func _test_draw_order() -> void:
	var game: Node = await _start(4203)
	await _quiet(game)
	var item := _put(game, Drifter.Kind.BOTTLE, 4, 200.0, 0.0)
	var fish := _put_fish(game, 3, 300.0, 0.0)
	await _frames(1)
	var order := [
		["fish", effective_z(fish)],
		["silt", effective_z(game._silt)],
		["glints", effective_z(game._glints)],
		["trash", effective_z(item)],
		["hook", effective_z(game._hook_sprite)],
		["player", effective_z(game._player)],
	]
	var ok := true
	for i in range(1, order.size()):
		if int(order[i][1]) <= int(order[i - 1][1]):
			ok = false
	var line := ""
	for pair in order:
		line += "%s %d < " % [pair[0], pair[1]]
	_check(ok, "draw order is wrong: " + line)
	print("  draw order  " + line.trim_suffix(" < "))
	await _drop(game)


## Verified by swapping a noise tile in.
func _test_the_art_is_pixel_art() -> void:
	for name in ["bank_ground", "silt"]:
		_check_grain("res://assets/game/riverstrike/%s.png" % name, 10.0)
	for name in ["bank_lip", "far_trees"]:
		_check_grain("res://assets/game/riverstrike/%s.png" % name, 6.0)
	for name in ["bottle", "can", "bag", "tyre", "fish_0"]:
		_check_grain("res://assets/game/riverstrike/%s.png" % name, 3.5)


# --- the bank and the hook ---------------------------------------------------

## Up and down do nothing on a bank; a diagonal walks at full pace; she stops at
## its ends. Verified by letting up and down walk her, and by taking the
## bank's end clamps out.
func _test_she_walks_the_bank() -> void:
	var game: Node = await _start(4204)
	await _quiet(game)
	_stand(game, 240.0)
	var y: float = game._player.position.y
	_hold(&"move_up")
	await _play(game, 0.5)
	_release_all()
	_check(absf(float(game._player.position.y) - y) < 0.01,
			"holding up moved her %.1fpx off the bank" % (float(game._player.position.y) - y))
	_hold(&"move_right")
	_hold(&"move_up")
	await _play(game, 0.3)
	var from: float = game._player.position.x
	await _play(game, 0.5)
	var speed := (float(game._player.position.x) - from) / 0.5
	_release_all()
	var walk: float = _const("WALK")
	_check(absf(speed - walk) < walk * 0.04,
			"a diagonal walked her at %.0f px/s against a %.0f walk" % [speed, walk])
	_hold(&"move_right")
	await _play(game, 4.0)
	_release_all()
	_check(float(game._player.position.x) <= float((_const("BANK_X") as Vector2).y) + 0.01,
			"she walked off the end of the bank to x %.0f" % game._player.position.x)
	await _drop(game)


## Fixed where she stood at the press, however she walks after; at the top in
## the time its speed says; and only one at a time. Verified by having the
## hook follow her x.
func _test_the_hook_goes_straight_up() -> void:
	var game: Node = await _start(4205)
	await _quiet(game)
	_stand(game, 200.0)
	_hold(&"act")
	await _frames(1)
	_release(&"act")
	_check(not game.throw(), "a second throw went while the first was out")
	_hold(&"move_right")
	var clock := 0.0
	var top: float = _const("HOOK_TOP_Y")
	while float(game._hook_y) > top + 0.5 and clock < 2.0:
		await _frames(1)
		clock += get_process_delta_time()
	_release_all()
	_check(absf(float(game._hook_x) - 200.0) < 0.01,
			"the hook drifted to x %.0f as she walked" % game._hook_x)
	var expected := (float(_const("ROD_TIP_Y")) - top) / float(_const("HOOK_SPEED"))
	_check(absf(clock - expected) < 0.05,
			"the hook reached the top in %.2fs, its speed says %.2fs" % [clock, expected])
	await _drop(game)


## Late, in the far lane, a throw from under the item misses and a throw from
## where it will be catches it. Verified with HOOK_SPEED = 1e6.
func _test_leading_is_required() -> void:
	var v: float = (_const("CURRENT") as Vector2).y
	var t := travel(0)
	var results := []
	for led in [false, true]:
		var game: Node = await _start(4206)
		await _quiet(game, 300.0)
		var item := _put(game, Drifter.Kind.BOTTLE, 0, 150.0, v)
		await _frames(1)
		var x: float = item.position.x + (v * t if led else 0.0)
		_stand(game, x)
		await _throw_and_wait(game)
		results.append(game._caught)
		await _drop(game)
	_check(results[0] == 0, "a throw straight under a far, fast item caught it -- nothing to lead")
	_check(results[1] == 1, "a throw led by the hook's travel missed the item it was led for")
	print("  lead        far lane at %.0f px/s needs %.0fpx" % [v, v * t])


## A line slanted the way the game spawns it comes up whole on one throw, and
## scores each item times the line. Verified by not multiplying, and by
## sending the hook home after its first catch.
func _test_one_throw_takes_a_line() -> void:
	var game: Node = await _start(4207)
	await _quiet(game, 60.0)
	var v := 50.0
	var column := 240.0
	var lead := 1.0
	var items: Array = []
	for lane in [4, 3, 2]:
		# Where it must be now to be under the column when a throw made in
		# `lead` seconds reaches its lane -- the game's own slant.
		var x := column - v * (lead + travel(lane))
		items.append(_put(game, Drifter.Kind.BOTTLE, lane, x, v))
	_stand(game, column)
	await _play(game, lead)
	var score_before: int = game._score
	await _throw_and_wait(game)
	_check(game._caught == 3, "one throw through a slanted line of three caught %d" % game._caught)
	_check(game._best_throw == 3, "the best throw read x%d" % game._best_throw)
	_check(int(game._score) - score_before == 40 * 3 * 3,
			"a line of three scored %d, expected each x3 = %d"
			% [int(game._score) - score_before, 40 * 3 * 3])
	await _drop(game)


## The hook stops at the fish's lane: nearer trash comes up, farther trash
## does not, the fish swims on unharmed, nothing is lost but time -- and the
## time is real: a snag keeps the hook longer than a miss to the far lip does,
## timed here against an actual miss rather than the game's own constant.
## Verified by letting the hook through, and with FISH_LETGO = 0.
func _test_a_fish_stops_the_hook() -> void:
	var game: Node = await _start(4208)
	await _quiet(game)
	_stand(game, 240.0)
	var miss := 0.0
	_hold(&"act")
	await _frames(1)
	_release(&"act")
	while not game.is_hook_ready() and miss < 4.0:
		await _frames(1)
		miss += get_process_delta_time()
	var near := _put(game, Drifter.Kind.BOTTLE, 4, 240.0, 0.0)
	var far := _put(game, Drifter.Kind.BOTTLE, 2, 240.0, 0.0)
	var fish := _put_fish(game, 3, 240.0, 0.0)
	_stand(game, 240.0)
	var score_before: int = game._score
	var murk_before: float = game._murk
	_hold(&"act")
	await _frames(1)
	_release(&"act")
	var clock := 0.0
	while not game.is_hook_ready() and clock < 4.0:
		await _frames(1)
		clock += get_process_delta_time()
	_check(game._caught == 1 and is_instance_valid(far) and not far.hauled,
			"with a fish between, the hook took %d (the near one only expected)" % game._caught)
	_check(is_instance_valid(fish) and fish in game._fishes, "the fish did not survive the hook")
	_check(game._let_go == 1, "the snag was not counted as a fish let go")
	_check(int(game._score) - score_before == 40 and is_equal_approx(game._murk, murk_before),
			"a snag cost something besides time")
	_check(clock > miss + 0.3, "a snag in the middle lane had the hook home in %.2fs, "
			% clock + "a miss to the far lip in %.2fs -- letting a fish go costs nothing" % miss)
	print("  fish        snag in the middle lane: hook home after %.2fs (a miss %.2fs)"
			% [clock, miss])
	await _drop(game)


## Every kind of trash is caught by a pass and never stops the hook or costs a
## thing -- the old game's hazard is gone for good. Verified by making bottles
## stop the hook.
func _test_bottles_are_never_the_hazard() -> void:
	for kind in [Drifter.Kind.BOTTLE, Drifter.Kind.CAN, Drifter.Kind.BAG, Drifter.Kind.TYRE]:
		var game: Node = await _start(4209)
		await _quiet(game)
		_put(game, kind, 4, 240.0, 0.0)
		var beyond := _put(game, Drifter.Kind.BOTTLE, 1, 240.0, 0.0)
		_stand(game, 240.0)
		var snagged := false
		_hold(&"act")
		await _frames(1)
		_release(&"act")
		var clock := 0.0
		while not game.is_hook_ready() and clock < 4.0:
			await _frames(1)
			clock += get_process_delta_time()
			if game._hook == 2:
				snagged = true
		_check(not snagged, "kind %d stopped the hook" % kind)
		_check(game._score >= 0 and game._let_go == 0, "kind %d cost something" % kind)
		_check(not is_instance_valid(beyond) or beyond.hauled or game._caught >= 1,
				"kind %d kept the hook from what lay beyond it" % kind)
		await _drop(game)


## Verified with hits = 1 for tyres.
func _test_a_tyre_takes_two() -> void:
	var game: Node = await _start(4210)
	await _quiet(game)
	var tyre := _put(game, Drifter.Kind.TYRE, 4, 240.0, 0.0)
	_stand(game, 240.0)
	await _throw_and_wait(game)
	_check(is_instance_valid(tyre) and not tyre.hauled and tyre.hits_left == 1,
			"the first hook did not loosen the tyre")
	await _throw_and_wait(game)
	_check(game._caught == 1 and game._heavy == 1, "the second hook did not land the tyre")
	await _drop(game)


## Escapes cost notches -- a light item one, a tyre two, the golden none -- a
## single catch clears nothing, and a line clears half a notch for each item
## past the first. Verified with ESCAPE_LIGHT = 0 and with singles clearing.
func _test_the_river_clouds_and_clears() -> void:
	var game: Node = await _start(4211)
	await _quiet(game)
	var notch: float = _const("NOTCH")
	for spec in [[Drifter.Kind.BOTTLE, 1.0], [Drifter.Kind.TYRE, 2.0], [Drifter.Kind.GOLD, 0.0]]:
		var before: float = game._murk
		_put(game, spec[0], 3, float(_const("ESCAPE_X")) + 1.0, 0.0)
		await _frames(2)
		_check(is_equal_approx(float(game._murk) - before, notch * float(spec[1])),
				"an escaped kind %d clouded the river %.3f, expected %.3f"
				% [spec[0], float(game._murk) - before, notch * float(spec[1])])
	var clouded: float = game._murk
	_put(game, Drifter.Kind.BOTTLE, 4, 240.0, 0.0)
	_stand(game, 240.0)
	await _throw_and_wait(game)
	_check(is_equal_approx(float(game._murk), clouded),
			"a single catch cleared %.3f -- keeping up must not get ahead" % (clouded - float(game._murk)))
	var clear: float = _const("LINE_CLEAR")
	for lane in [4, 3, 2]:
		_put(game, Drifter.Kind.BOTTLE, lane, 240.0, 0.0)
	await _throw_and_wait(game)
	_check(is_equal_approx(clouded - float(game._murk), notch * clear * 2.0),
			"a line of three cleared %.3f, expected %.3f"
			% [clouded - float(game._murk), notch * clear * 2.0])
	game._murk = 0.8
	await _frames(2)
	_check(game._hud._alarm.modulate.a > 0.0, "no alarm with the river 80% clouded")
	await _drop(game)


## The pace makes sense as arithmetic before any bot plays it: early the river
## brings trash far slower than one throw at a time can clear it; late it
## brings more than single throws can keep up with but less than lines can.
## Verified with a late SPAWN_GAP of 0.3.
func _test_the_river_can_be_kept_clear() -> void:
	var cycle := 2.0 * travel(2) + 0.35
	var single := 1.0 / cycle
	var gap: Vector2 = _const("SPAWN_GAP")
	var chance: Vector2 = _const("FORMATION_CHANCE")
	var size: Vector2 = _const("FORMATION_SIZE")
	var early := (1.0 + chance.x * (size.x - 1.0)) / gap.x
	var late_mean_size := (2.0 + size.y) * 0.5
	var late := (1.0 + chance.y * (late_mean_size - 1.0)) / gap.y
	var per_throw_late := chance.y * late_mean_size + (1.0 - chance.y)
	var multi := per_throw_late / cycle
	_check(early < single * 0.6, "early arrivals %.2f/s against %.2f/s single throws" % [early, single])
	_check(late > single, "late arrivals %.2f/s never outpace single throws (%.2f/s)" % [late, single])
	_check(late < multi, "late arrivals %.2f/s outpace even lines (%.2f/s)" % [late, multi])
	print("  pace        early %.2f/s, late %.2f/s; single throws %.2f/s, lines %.2f/s"
			% [early, late, single, multi])


# --- the guarantee, computed here --------------------------------------------
#
# Deliberately NOT the game's clear_last_chance(). A test that asks the game
# whether the game is right cannot catch the game being wrong.

static func _last_throw(item: Drifter) -> float:
	if item.vx <= 0.0:
		return INF
	return (float((_const("BANK_X") as Vector2).y) - item.position.x) / item.vx - travel(item.lane)


static func _blocked(column: float, t: float, lane: int, fishes: Array) -> bool:
	for fish: RiverFish in fishes:
		if fish.lane < lane:
			continue
		var x := fish.position.x + fish.vx * (t + travel(fish.lane))
		if absf(x - column) < RiverFish.HALF:
			return true
	return false


## Sampled finely, where the game solves it exactly: two different methods, so
## agreement means something.
static func _clear_seconds(item: Drifter, fishes: Array) -> float:
	var end := _last_throw(item)
	var stretch: float = _const("LAST_STRETCH_HEAVY") if item.is_heavy() else _const("LAST_STRETCH")
	var clear := 0.0
	var step := 0.005
	var t := end - stretch + step * 0.5
	var bank_left: float = (_const("BANK_X") as Vector2).x
	while t <= end:
		var column := item.position.x + item.vx * (t + travel(item.lane))
		if column >= bank_left and not _blocked(column, t, item.lane, fishes):
			clear += step
		t += step
	return clear


## The assertion this file exists for, every frame of a driven run with no
## exemptions:
##
##   - every item still before its last stretch keeps its floor of clear throws;
##   - every arrival could be caught from where she stood when it arrived;
##   - every fish and every piece of trash is exactly where its straight line
##     says, because the whole promise is made from those lines.
##
## Driven CARELESSLY, so the hook meets fish often: a snag is no exemption --
## the dart is the fish's sprite, and the fish stays on its line. Verified by
## admitting every fish unchecked, by giving the startle a real burst of
## speed, and by spawning late in the bank's reach with no catchability check.
func _test_no_fish_escorts_trash_off() -> void:
	var game: Node = await _start(4212)
	var clock := 0.0
	var frames := 0
	var worst := INF
	var seen := {}
	var primed := false
	var arrivals := 0
	var uncatchable := 0
	var lines := {}
	var processed := 0.0
	var off_line := 0.0
	var reaction: float = _const("REACTION")
	var walk: float = _const("WALK")
	var bank: Vector2 = _const("BANK_X")
	var drive := _new_aimer(game, Mode.CARELESS, 0.216)
	# Long enough for schools, which start a minute in.
	while clock < 110.0 and is_instance_valid(game) and not game._ending:
		await _frames(1)
		# The game has not yet run this frame: positions hold every frame up to
		# the last, so they are checked against `processed`, and this frame's
		# delta is added after.
		var dt := get_process_delta_time()
		clock += dt
		game._murk = minf(float(game._murk), 0.5)
		if game.sequence_started():
			frames += 1
			# Untyped: _fishes.duplicate() stays Array[RiverFish] and refuses trash.
			var movers: Array = []
			movers.append_array(game._fishes)
			for item: Drifter in game._drifters:
				if not item.hauled:
					movers.append(item)
			for node: Node2D in movers:
				var id := node.get_instance_id()
				if not lines.has(id):
					lines[id] = Vector2(node.position.x, processed)
					continue
				var start: Vector2 = lines[id]
				var vx: float = node.get("vx")
				off_line = maxf(off_line, absf(node.position.x - (start.x + vx * (processed - start.y))))
			for item: Drifter in game._drifters:
				if item.hauled or item.is_golden():
					continue
				var id := item.get_instance_id()
				var arrived := primed and not seen.has(id)
				seen[id] = true
				var stretch: float = _const("LAST_STRETCH_HEAVY") if item.is_heavy() else _const("LAST_STRETCH")
				var floor_s: float = _const("CLEAR_FLOOR_HEAVY") if item.is_heavy() else _const("CLEAR_FLOOR")
				if _last_throw(item) - stretch > 0.0:
					worst = minf(worst, _clear_seconds(item, game._fishes) - floor_s)
				if not arrived:
					continue
				arrivals += 1
				# Catchable from where she stands, now, by her own walking.
				var ok := false
				var t := maxf(reaction, float(game.hook_busy_for()))
				while t <= _last_throw(item):
					var column := item.position.x + item.vx * (t + travel(item.lane))
					# A frame's slack: her physics step has run since the spawn.
					if column >= bank.x and column <= bank.y \
							and absf(column - float(game._player.position.x)) / walk <= t + 1.0 / 60.0 \
							and not _blocked(column, t, item.lane, game._fishes):
						ok = true
						break
					t += 0.02
				if not ok:
					uncatchable += 1
			primed = true
		processed += dt
		_aim_step(drive)
	_release_all()
	_check(worst >= -0.02,
			"an item's last stretch had %.2fs less clear than its floor -- a fish is "
			% -worst + "escorting trash off the river")
	_check(off_line < 0.01, "something left its straight line by %.2fpx -- the director's "
			% off_line + "promise is made from those lines")
	_check(arrivals >= 40, "only %d arrivals were checked" % arrivals)
	_check(uncatchable == 0, "%d items arrived that she could not have caught" % uncatchable)
	_check(int(game._let_go) >= 3, "the careless drive met only %d fish -- the snags went untested"
			% game._let_go)
	_check(int(game._held_fish) < 40 and int(game._held_spawns) < 40,
			"the director held %d fish and %d arrivals -- it is fighting itself"
			% [game._held_fish, game._held_spawns])
	print("  director    %d frames, worst floor margin %.2fs, %d arrivals, %d snags, held %d/%d"
			% [frames, worst, arrivals, game._let_go, game._held_spawns, game._held_fish])
	await _drop(game)


# --- the bots ----------------------------------------------------------------

## One bot's state, so the guarantee test can drive one alongside its checks.
func _new_aimer(game: Node, mode: Mode, lag: float, judgement: float = 0.0,
		seed_value: int = 1) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return {"game": game, "mode": mode, "lag": lag, "judgement": judgement, "rng": rng,
			"clock": 0.0, "seen": {}, "plan": {}, "pressed": false}


## One frame of a bot: notice what has been on screen for a reaction time,
## plan the best throw it can see, walk to it, throw on time.
func _aim_step(bot: Dictionary) -> void:
	var game: Node = bot["game"]
	if bot["pressed"]:
		_release(&"act")
		bot["pressed"] = false
	bot["clock"] = float(bot["clock"]) + get_process_delta_time()
	if int(bot["mode"]) == Mode.STILL or not game.running or game._ending:
		_release_all()
		return
	var now: float = bot["clock"]
	var seen: Dictionary = bot["seen"]
	var left: float = game._left_edge()
	for item: Drifter in game._drifters:
		if item.position.x > left and not seen.has(item.get_instance_id()):
			seen[item.get_instance_id()] = now
	for fish: RiverFish in game._fishes:
		var on: bool = fish.position.x > left and fish.position.x < float(game._right_edge())
		if on and not seen.has(fish.get_instance_id()):
			seen[fish.get_instance_id()] = now
	var plan: Dictionary = bot["plan"]
	var stale: bool = plan.is_empty() or float(game.elapsed) > float(plan["at"]) + 0.3 \
			or not is_instance_valid(plan.get("item"))
	if stale and game.is_hook_ready():
		plan = _plan(bot)
		if not plan.is_empty() and float(bot["judgement"]) > 0.0:
			# Misjudges the lead -- in proportion to how much lead it needs.
			var rng: RandomNumberGenerator = bot["rng"]
			var target: Drifter = plan["item"]
			var lead := absf(target.vx) * travel(target.lane)
			plan["x"] = float(plan["x"]) + rng.randfn(0.0, float(bot["judgement"]) * lead + 1.5)
		bot["plan"] = plan
	var me: float = game._player.position.x
	if plan.is_empty():
		_release(&"move_left")
		_release(&"move_right")
		return
	var x: float = plan["x"]
	# Where she would come to rest if she let go now: the stop is crisp but
	# not instant, and steering on her position alone overshoots and dithers.
	var v: float = game._player.velocity.x
	var rest := me + v * absf(v) / (2.0 * float(_const("STOP")))
	if x > rest + DEAD:
		_hold(&"move_right"); _release(&"move_left")
	elif x < rest - DEAD:
		_hold(&"move_left"); _release(&"move_right")
	else:
		_release(&"move_left"); _release(&"move_right")
	if absf(x - me) <= DEAD:
		if float(game.elapsed) >= float(plan["at"]) - 0.01 and game.is_hook_ready():
			_hold(&"act")
			bot["pressed"] = true
			bot["plan"] = {}


func _known(bot: Dictionary, node: Node) -> bool:
	var seen: Dictionary = bot["seen"]
	var id := node.get_instance_id()
	return seen.has(id) and float(bot["clock"]) - float(seen[id]) >= float(bot["lag"])


## The throw worth making: for each item it knows of, a few moments it could
## throw at it from a reachable column, each judged by everything that throw
## would bring up -- the whole line if there is one -- weighted toward what is
## about to escape, per second of the hook's time.
func _plan(bot: Dictionary) -> Dictionary:
	var game: Node = bot["game"]
	var mode: int = bot["mode"]
	var me: float = game._player.position.x
	var walk: float = _const("WALK")
	var bank: Vector2 = _const("BANK_X")
	var fishes: Array = []
	if mode != Mode.CARELESS:
		for fish: RiverFish in game._fishes:
			if _known(bot, fish):
				fishes.append(fish)
	var items: Array = []
	for item: Drifter in game._drifters:
		if not item.hauled and _known(bot, item):
			items.append(item)
	var best: Dictionary = {}
	var best_score := -INF
	for target: Drifter in items:
		var end := _last_throw(target)
		for k in 10:
			var t: float = maxf(0.05, float(game.hook_busy_for())) + float(k) * 0.12
			if t > end:
				break
			var column := target.position.x + target.vx * (t + travel(target.lane))
			if column < bank.x or column > bank.y or absf(column - me) / walk > t:
				continue
			var caught := 0
			var value := 0.0
			for lane in range(lanes().size() - 1, -1, -1):
				# The hook stops at the first fish; a fish beats trash in its lane.
				if _fish_in_lane(column, t, lane, fishes):
					break
				for item: Drifter in items:
					if item.lane != lane:
						continue
					var x := item.position.x + item.vx * (t + travel(lane))
					if absf(x - column) >= item.catch_half():
						continue
					if item.is_heavy() and item.hits_left > 1:
						value += 20.0
						continue
					caught += 1
					var urgency := 1.0 + 3.0 / (1.0 + maxf(_last_throw(item), 0.0))
					value += (300.0 if item.is_golden() else float(item.value())) * urgency
			if caught == 0 and value <= 0.0:
				continue
			var score := value * float(maxi(caught, 1)) / (t + 0.7)
			if score > best_score:
				best_score = score
				best = {"x": column, "at": float(game.elapsed) + t, "item": target}
	return best


## A fish in this lane near the column when the hook gets there -- with a
## few pixels' berth, because a person aims AROUND a fish, not at its edge.
static func _fish_in_lane(column: float, t: float, lane: int, fishes: Array) -> bool:
	for fish: RiverFish in fishes:
		if fish.lane != lane:
			continue
		if absf(fish.position.x + fish.vx * (t + travel(lane)) - column) < RiverFish.HALF + BERTH:
			return true
	return false


## `judgement` below zero takes the tier's own; see JUDGEMENT.
func _bot(reaction_ms: int, mode: Mode, limit: float, seed_value: int = 0,
		judgement: float = -1.0) -> float:
	var game: Node = await _start(seed_value)
	var ended: Array = []
	game.finished.connect(func(_r: MiniGameResult) -> void: ended.append(true))
	var tier := REACTIONS.find(reaction_ms)
	if judgement < 0.0:
		judgement = JUDGEMENT[tier] if tier >= 0 else 0.0
	var bot := _new_aimer(game, mode, float(reaction_ms) / 1000.0, judgement,
			seed_value if seed_value != 0 else 9000 + _runs)
	var clock := 0.0
	while ended.is_empty() and clock < limit and is_instance_valid(game) and not game._ending:
		await _frames(1)
		clock += get_process_delta_time()
		_aim_step(bot)
	_release_all()
	var held: float = game._survived
	_last_caught = game._caught
	_last_throws = game._throws
	_last_let_go = game._let_go
	_last_run = "%d trash, %d throws, best x%d, %d fish let go, %d escaped" % [
			game._caught, game._throws, game._best_throw, game._let_go, game._escaped]
	_runs += 1
	await _drop(game)
	return held


## Verified with ESCAPE_LIGHT = 0.
func _test_a_run_must_end() -> void:
	var held := await _bot(0, Mode.STILL, MAX_SECONDS)
	_check(held < MAX_SECONDS and held > 30.0,
			"a bot that never touched the controls lasted %.0fs" % held)
	print("  ending      a motionless run lasted %5.1fs" % held)


## A BEGINNER gets the opening: slow, misjudging every lead by half of it,
## and blind to fish. A competent bot cannot carry this check -- it outlasts
## the floor even on a river that starts at full pace, which is how the first
## version of it passed with the gentle stretch removed. Verified with
## GENTLE_SECONDS = 1 and a ceiling of 0.95.
func _test_the_opening_is_survivable() -> void:
	var best := 0.0
	for trial in 5:
		best = maxf(best, await _bot(300, Mode.CARELESS, OPENING_FLOOR + 6.0, 6101 + trial, 0.5))
	_check(best >= OPENING_FLOOR,
			"the best of five beginners lasted %.1fs, under %.0fs" % [best, OPENING_FLOOR])
	print("  opening     the best of five beginners lasted %.1fs" % best)


## The table PAR_SECONDS is set from, and a check that par still matches it.
## Verified with PAR_SECONDS = 30.
func _test_how_hard_it_is() -> void:
	var line := "  difficulty "
	var total_all := 0.0
	for reaction_ms in REACTIONS:
		var total := 0.0
		var worst := MAX_SECONDS
		for trial in TRIALS:
			var held := await _bot(reaction_ms, Mode.AIM, MAX_SECONDS)
			total += held
			worst = minf(worst, held)
		var mean := total / float(TRIALS)
		total_all += total
		line += " %dms %.0fs (worst %.0fs)  " % [reaction_ms, mean, worst]
		print("    %dms: %s" % [reaction_ms, _last_run])
		_check(mean > 18.0, "a %dms player averaged %.1fs" % [reaction_ms, mean])
	print(line)
	var pooled := total_all / float(TRIALS * REACTIONS.size())
	var par: float = _const("PAR_SECONDS")
	_check(pooled > par * 0.6 and pooled < par * 1.6,
			"runs average %.0fs against a par of %.0fs -- par needs re-measuring" % [pooled, par])


## Every line the director sends shares ONE catching column at every moment
## -- a farther lane's item sits upstream by exactly the extra time the hook
## takes to reach it -- in neighbouring lanes, so any throw that takes one of
## its items takes the whole row. Watched over a driven run, not asked of the
## spawner. Verified by spawning lines unslanted.
func _test_every_line_comes_up_whole() -> void:
	var game: Node = await _start(4213)
	var seen := {}
	# The two items seeded at the gun are not a line.
	for item: Drifter in game._drifters:
		seen[item.get_instance_id()] = true
	var lines := 0
	var longest := 0
	var worst := 0.0
	var adjacent := true
	var clock := 0.0
	while clock < 150.0 and is_instance_valid(game) and not game._ending:
		await _frames(1)
		clock += get_process_delta_time()
		game._murk = 0.0
		var fresh: Array = []
		for item: Drifter in game._drifters:
			if not seen.has(item.get_instance_id()):
				seen[item.get_instance_id()] = true
				if not item.is_golden():
					fresh.append(item)
		if fresh.size() < 2:
			continue
		lines += 1
		longest = maxi(longest, fresh.size())
		var lanes_hit: Array = []
		var first: Drifter = fresh[0]
		for item: Drifter in fresh:
			lanes_hit.append(item.lane)
			for t in [0.0, 1.5, 3.0]:
				var a: float = first.position.x + first.vx * (t + travel(first.lane))
				var b: float = item.position.x + item.vx * (t + travel(item.lane))
				worst = maxf(worst, absf(a - b))
		lanes_hit.sort()
		if lanes_hit.back() - lanes_hit.front() != lanes_hit.size() - 1:
			adjacent = false
	_check(lines >= 8, "only %d lines arrived in two and a half minutes" % lines)
	_check(longest >= 3, "no line longer than %d arrived" % longest)
	_check(worst < 1.0, "a line's items were %.1fpx apart in their catching columns" % worst)
	_check(adjacent, "a line skipped a lane")
	print("  lines       %d lines, longest %d, columns within %.2fpx" % [lines, longest, worst])
	await _drop(game)


## Paired seeds: the same river aimed round the fish and not. Verified by
## letting fish not block.
func _test_aiming_round_fish_is_worth_it() -> void:
	const PAIRS := 6
	var aim := 0.0
	var careless := 0.0
	for trial in PAIRS:
		var held := await _bot(216, Mode.AIM, 60.0, 8201 + trial)
		aim += float(_last_let_go) / maxf(held, 1.0) * 60.0
		held = await _bot(216, Mode.CARELESS, 60.0, 8201 + trial)
		careless += float(_last_let_go) / maxf(held, 1.0) * 60.0
	aim /= float(PAIRS)
	careless /= float(PAIRS)
	print("  fish        %.1f snags a minute aiming round them, %.1f not" % [aim, careless])
	_check(careless > 0.5, "careless throwing hardly ever met a fish (%.1f a minute)" % careless)
	_check(aim <= careless * 0.5, "aiming round fish only cut snags from %.1f to %.1f a minute"
			% [careless, aim])


## The prize scores nothing in any game, by rule, so a golden bottle hooked
## along with a bottle of trash leaves the trash worth exactly what it would
## be alone -- not doubled, as it would be if the golden counted toward the
## line. Verified by giving it 500 points, and by counting it in the line.
func _test_the_golden_scores_nothing() -> void:
	var game: Node = await _start(4214)
	await _quiet(game)
	_put(game, Drifter.Kind.GOLD, 3, 240.0, 0.0)
	_put(game, Drifter.Kind.BOTTLE, 4, 240.0, 0.0)
	_stand(game, 240.0)
	var before: int = game._score
	await _throw_and_wait(game)
	_check(game._goldens == 1 and game._caught == 1, "the golden and the bottle did not both land")
	_check(int(game._score) - before == 40, "a bottle hooked with the golden scored %d, alone 40"
			% (int(game._score) - before))
	_check(game._best_throw == 1, "the golden counted toward the line (best throw x%d)"
			% game._best_throw)
	await _drop(game)


## Offered early on four seeds, and the aiming bot lands it. Verified with a
## golden that cannot be hooked.
func _test_the_golden_can_be_caught() -> void:
	var offered := 0
	var caught := 0
	for trial in 4:
		var game: Node = await _start(8301 + trial)
		game._golden_at = 3.0
		var ended: Array = []
		game.finished.connect(func(_r: MiniGameResult) -> void: ended.append(true))
		var bot := _new_aimer(game, Mode.AIM, 0.216)
		var clock := 0.0
		while clock < 40.0 and ended.is_empty() and not game._ending:
			await _frames(1)
			clock += get_process_delta_time()
			_aim_step(bot)
		_release_all()
		offered += 1 if game._golden_done else 0
		caught += game._goldens
		await _drop(game)
	_check(offered >= 3, "the golden was offered %d times in 4" % offered)
	_check(caught >= offered - 1, "the golden was caught %d times of %d offered" % [caught, offered])
	print("  golden      offered %d of 4, caught %d" % [offered, caught])


# --- the card ----------------------------------------------------------------

## No card when the game is a child rather than the scene; a lesson for a
## first-timer that a repeat skips. Verified by building the card regardless,
## and with no slides.
func _test_the_opening_card() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(6)
	var cards := 0
	for child in game.get_children():
		if child is StartCard:
			cards += 1
	_check(cards == 0, "the suite built %d start cards" % cards)
	game.free()
	await _frames(2)
	StartCard.tutorial_seen = true
	var replay_s := await _time_card()
	_check(replay_s >= StartCard.BEAT * 3.0, "the countdown ran %.2fs" % replay_s)
	StartCard.tutorial_seen = false
	var first_s := await _time_card()
	var lesson_s := float(StrikeCard.new().slide_count()) * StartCard.SLIDE_SECONDS
	_check(first_s > replay_s + lesson_s * 0.6,
			"a first-timer waited %.2fs against a repeat's %.2fs" % [first_s, replay_s])
	print("  start card  first run %.1fs, replay %.1fs" % [first_s, replay_s])
	StartCard.tutorial_seen = false


## Timed from the moment the card OPENS, in game seconds -- see riverleap_test.
func _time_card() -> float:
	var card := StrikeCard.new()
	add_child(card)
	var done: Array = []
	card.finished.connect(func() -> void: done.append(true))
	card.play()
	var seconds := 0.0
	var wall := Time.get_ticks_msec()
	while done.is_empty() and seconds < 30.0 and Time.get_ticks_msec() - wall < 15000:
		await _frames(1)
		if is_instance_valid(card) and card.opened:
			seconds += get_process_delta_time()
	_check(done.size() == 1, "the card reported %d times" % done.size())
	return seconds


## Each slide tells its whole story while it is up, from the moment it
## appears: the line comes up and its "x3" shows; the snagged hook is let go
## and comes home; the escaped bag clouds the river. The first draft's stories
## ran 3.2s on 2.2s slides, off the card's running clock, so every slide was
## cut before its point -- caught by the pictures, not by a check, which is
## why there is one now. Verified with the first draft's timings (THROW_AT 1.4,
## CYCLE 3.2, the bag from x 120 at 80 px/s), and by telling the stories off
## the running clock again.
func _test_every_slide_finishes_its_story() -> void:
	var was_seen := StartCard.tutorial_seen
	StartCard.tutorial_seen = false
	var card := StrikeCard.new()
	add_child(card)
	await _frames(1)
	card._build()
	var slide := StartCard.SLIDE_SECONDS
	var step := 0.02

	# Opened with the card's clock well into a cycle, as every slide after
	# the first really is: a story told off the running clock starts midway.
	card._clock = 1.37 + 2.2 * 1.0
	card._show_slide(1)
	await _frames(1)
	card._slide_tick.call(card.slide_start)
	_check(not card.line_count.visible and card.slide_hook.position.y >= StrikeCard.ROD_Y - 0.5,
			"the line slide opened midway through its story")
	var shown_at := INF
	var t := 0.0
	while t < slide:
		card._slide_tick.call(card.slide_start + t)
		if card.line_count.visible:
			shown_at = minf(shown_at, t)
		t += step
	_check(shown_at < slide - 0.6, "the line slide's x3 shows %.2fs in, on a %.1fs slide"
			% [shown_at, slide])

	# Opened with the card's clock well into a cycle, as every slide after
	# the first really is: a story told off the running clock starts midway.
	card._clock = 1.37 + 2.2 * 2.0
	card._show_slide(2)
	await _frames(1)
	card._slide_tick.call(card.slide_start)
	_check(card.slide_hook.position.y >= StrikeCard.ROD_Y - 0.5,
			"the fish slide opened midway through its story")
	var snagged := false
	var home_at := INF
	t = 0.0
	while t < slide:
		card._slide_tick.call(card.slide_start + t)
		var y: float = card.slide_hook.position.y
		if y <= StrikeCard.SLIDE_LANES[2] + 0.5:
			snagged = true
		elif snagged and y >= StrikeCard.ROD_Y - 0.5:
			home_at = minf(home_at, t)
		t += step
	_check(home_at < slide - 0.2, "the fish slide's hook was let go and home %.2fs in, on a "
			% home_at + "%.1fs slide" % slide)

	# Opened with the card's clock well into a cycle, as every slide after
	# the first really is: a story told off the running clock starts midway.
	card._clock = 1.37 + 2.2 * 3.0
	card._show_slide(3)
	await _frames(1)
	card._slide_tick.call(card.slide_start)
	_check(card.slide_murk.modulate.a == 0.0 and card.line_items[0].visible,
			"the escape slide opened midway through its story")
	var clouded_at := INF
	t = 0.0
	while t < slide:
		card._slide_tick.call(card.slide_start + t)
		if card.slide_murk.modulate.a >= 0.3:
			clouded_at = minf(clouded_at, t)
		t += step
	_check(clouded_at < slide - 0.3, "the escape slide's river clouds %.2fs in, on a %.1fs slide"
			% [clouded_at, slide])
	print("  slides      x3 at %.2fs, hook home at %.2fs, river clouded at %.2fs of %.1fs"
			% [shown_at, home_at, clouded_at, slide])
	card.queue_free()
	StartCard.tutorial_seen = was_seen
	await _frames(2)


## Built in a live tree, where the ready-signal trap lives. The line slide's
## three items are each under the column as the hook passes their lane -- by
## the slant arithmetic, not by eye; the fish slide's hook never goes past the
## fish; and no caption runs through her where she stands behind the card.
## Verified by unslanting the line, letting the slide hook through, and putting
## the "x3" over her.
func _test_the_card_shows_what_it_says() -> void:
	var was_seen := StartCard.tutorial_seen
	StartCard.tutorial_seen = false
	var card := StrikeCard.new()
	add_child(card)
	await _frames(1)
	card._build()
	card._show_slide(1)
	await _frames(1)
	# Step the slide and watch the HOOK SPRITE: where each item is on the frame
	# before the hook reaches its lane. Not line_x() asked about itself.
	var worst := 0.0
	var met := 0
	for i in card.line_items.size():
		var item: Drifter = card.line_items[i]
		var y: float = StrikeCard.SLIDE_LANES[i]
		var t := StrikeCard.THROW_AT
		var item_x := INF
		while t < StrikeCard.CYCLE:
			card._slide_tick.call(card.slide_start + t)
			if card.slide_hook.position.y <= y:
				met += 1
				break
			item_x = item.position.x
			t += 0.002
		worst = maxf(worst, absf(item_x - StrikeCard.COLUMN))
		_check(item._sprite != null and item._sprite.texture == Drifter.TEXTURES[item.kind],
				"a slide item is not wearing its own sprite")
	_check(met == card.line_items.size(), "the line slide's hook met %d of its lanes" % met)
	_check(worst < 2.0, "on the line slide an item was %.1fpx off the column as the hook "
			% worst + "reached it -- the slide teaches a lead that does not work")

	card._show_slide(2)
	await _frames(1)
	var highest := INF
	var t := 0.0
	while t < StrikeCard.CYCLE:
		card._slide_tick.call(card.slide_start + t)
		highest = minf(highest, card.slide_hook.position.y)
		t += 0.02
	_check(highest >= StrikeCard.SLIDE_LANES[2] - 0.5,
			"the fish slide's hook went up to y %.0f, past the fish at %.0f"
			% [highest, StrikeCard.SLIDE_LANES[2]])

	var start: Vector2 = _const("START")
	var her := Rect2(start.x - 14.0, start.y - 44.0, 28.0, 44.0)
	for index in card.slide_count():
		card._show_slide(index)
		await _frames(1)
		for node in card._slide.get_children():
			var text := node as Label
			if text == null or text.text.is_empty():
				continue
			var width := text.get_minimum_size().x
			var x0 := text.position.x
			if text.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
				x0 = text.position.x + (text.size.x - width) * 0.5
			var rect := Rect2(x0, text.position.y, width, maxf(text.size.y, 12.0))
			_check(not rect.intersects(her), "slide %d's '%s' runs through her" % [index, text.text])
	card.queue_free()
	StartCard.tutorial_seen = was_seen
	await _frames(2)
