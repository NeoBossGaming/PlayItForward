extends SoakBase
## Riverleap soak. Run it with:
##
##     godot --headless --fixed-fps 60 --path . tests/riverleap_test.tscn
##
## The harness it stands on -- check counting, input synthesis, frame pumping,
## reporting -- lives in soak_base.gd and is shared with every other game.
##
## It used to prove that the game could be *finished*. Riverleap is endless
## now, so that property no longer exists and three others took its place:
## **the opening is survivable**, **a run does end**, and **everything thrown
## at the player can be reacted to**. The last of those is the one that matters
## most: a hazard that cannot be dodged is the single worst thing this redesign
## could ship, and it is invisible in a screenshot.
##
## It also carries the regressions this game has already had, because a bug
## that got through once will get through again.

const SCENE := "res://src/minigames/wind_leaf/wind_leaf.tscn"
const HAZARD := "res://src/minigames/wind_leaf/hazard.tscn"

## A passive bot loses a half-life roughly every time its own pad goes, so the
## run has to be given real room to end.
const MAX_SECONDS := 240.0
## "Gentle first minute", turned into a number. A beginner should get about
## this long out of their credit even while still working the controls out.
const OPENING_FLOOR := 45.0
## The fastest a hornet ever flies: the top of HORNET_SPEED. It is an airspeed,
## not the river's, which is exactly why it stays reactable at any current.
const FASTEST_HORNET := 360.0
## The least warning it may give at that speed before it is on you.
const HORNET_LEAD_FLOOR := 0.40
## And the least its FIRST ones may give, which is a different promise: the
## floor above asks whether a known threat can be dodged, this asks whether an
## unknown one can be learned. The clock a player actually runs on does not
## start when the hazard appears, it starts when they work out what it is.
const HORNET_DEBUT_FLOOR := 0.90
## How long the river takes to get up to speed.
const LAUNCH_OVER := 3.0

## The player's row, read off the game rather than copied. A test carrying its
## own 174 kept passing after the row moved to 206, while quietly measuring a
## row the game no longer used -- passing for the wrong reason is worse than
## failing, because nothing tells you.
static func row_y() -> float:
	return _const("ROW_Y")


## Constants are READ from the game rather than copied, for the reason above.
static func _const(name: String) -> Variant:
	return (load("res://src/minigames/wind_leaf/wind_leaf.gd") as GDScript) \
			.get_script_constant_map()[name]


## What a slow human costs before they have moved at all. The same figure
## Acorn Storm measures its reach against, so the two games are forgiving to
## the same person rather than to two different imagined players.
const REACTION := 0.25

## Reaction times the difficulty is measured at, in milliseconds: a quick
## player, an average one, and somebody who has never seen the cabinet. The
## same three Acorn Storm uses, so the two games are described in the same
## terms.
const REACTIONS := [133, 216, 300]
const TRIALS := 4
## Cap on a single difficulty run. Deliberately shorter than MAX_SECONDS
## above -- twelve runs at that length is minutes of wall clock for a number
## that is already clear by two and a half.
const DIFFICULTY_CAP := 150.0

var _bot_lag: float = 0.0
var _bot_clock: float = 0.0
var _bot_queue: Array = []

func _ready() -> void:
	await _test_contract()
	await _test_scrollers_agree()
	await _test_parallax_order()
	await _test_pads_ride_one_swell()
	await _test_the_curve()
	await _test_the_river_launches()
	await _test_the_launch_is_quiet()
	await _test_the_opening_card()
	await _test_a_new_player_is_taught_again()
	await _test_pads_come_back_faster()
	await _test_hazards_are_dodgeable()
	await _test_jumping_puts_you_over_a_hornet()
	await _test_the_first_hornet_is_readable()
	await _test_a_hit_knocks_you_into_the_water()
	await _test_the_opening_is_survivable()
	await _test_a_run_must_end()
	await _test_drowning_is_not_escapable()
	await _test_mashing_tires_you()
	await _test_she_rides_her_pad()
	await _test_how_hard_it_is()
	await _test_the_river_comes_for_you()
	await _test_your_own_pad_is_always_leavable()
	await _test_the_art_matches_the_other_games()

	get_tree().quit(report("RIVERLEAP"))


# --- the contract ------------------------------------------------------------

## The scene loads, it reports once, and it cannot be made to report twice.
func _test_contract() -> void:
	_check(Audio != null, "Audio autoload missing")
	_check(Save != null, "Save autoload missing")

	var result := MiniGameResult.new(&"x", -500, 1.0, {})
	_check(result.score == 0, "MiniGameResult should clamp a negative score to 0")

	var packed: PackedScene = load(SCENE)
	_check(packed != null, "could not load %s" % SCENE)
	if packed == null:
		return

	var game := packed.instantiate() as MiniGame
	_check(game != null, "the Riverleap scene root is not a MiniGame")
	if game == null:
		return
	_check(game.id == &"wind_leaf", "Riverleap reports id %s" % game.id)

	var received: Array = []
	game.finished.connect(func(r: MiniGameResult) -> void: received.append(r))
	add_child(game)
	await _frames(3)
	game.begin()
	await _frames(2)
	_check(game.running, "begin() should start the game running")

	game.finish(123, {"forced": true})
	await _frames(2)
	_check(received.size() == 1, "finish() should emit exactly one result")

	# A race between "the river took you" and anything else must not be able to
	# report a score twice.
	game.finish(999, {})
	await _frames(1)
	_check(received.size() == 1, "a second finish() should be ignored")

	game.free()
	await _frames(2)


## The two scrollers have to mean the same thing by a positive number.
##
## They did not, for a whole round. ScrollingTexture advances a region offset,
## which slides content UP; ScrollingProps adds to position.y, which moves
## children DOWN. Set to the same +46 the grass crawled backwards past the
## trees standing on it. Nothing caught it: the soak passed, the screenshots
## looked fine, and it took a player to say the grass looked wrong.
func _test_scrollers_agree() -> void:
	var texture := ScrollingTexture.new()
	texture.texture = load("res://assets/game/village/ground_0.png")
	texture.area = Vector2i(64, 64)
	texture.scroll = Vector2(0, 60)
	add_child(texture)

	var props := ScrollingProps.new()
	props.scroll = Vector2(0, 60)
	props.span = Vector2(-500, 500)          # far enough not to wrap in the window
	var marker := Sprite2D.new()
	marker.position = Vector2.ZERO
	props.add_child(marker)
	add_child(props)

	await _frames(2)
	var region_before: float = texture.region_rect.position.y
	var prop_before: float = marker.position.y
	await _frames(20)

	# Content moves down when the region offset DEcreases, and when a child's
	# position.y INcreases. Both must read "down" for the same positive scroll.
	var texture_down := region_before - texture.region_rect.position.y
	var props_down := marker.position.y - prop_before

	_check(texture_down > 0.0,
			"a positive scroll should move ScrollingTexture content down, got %.1f"
			% texture_down)
	_check(props_down > 0.0,
			"a positive scroll should move ScrollingProps children down, got %.1f"
			% props_down)
	_check(absf(texture_down - props_down) < 2.0,
			"the two scrollers disagree: texture moved %.1f, props moved %.1f"
			% [texture_down, props_down])
	if texture_down > 0.0 and props_down > 0.0:
		print("  scrollers    agree: +scroll moves content down in both")
	texture.free()
	props.free()
	await _frames(2)


## Every layer must ride the current in the SAME direction, ordered by
## distance. Measuring this from screenshots is hopeless -- the tiles repeat
## every 32 or 64px, so a correlation cannot tell a shift from its alias --
## but the speeds the game sets are exact, so assert those.
func _test_parallax_order() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)
	game.begin()
	# Past the launch before reading any speed: during the run-up every layer
	# is scaled toward zero, so the stack is ordered but the numbers are
	# meaningless and the absolute comparison below would be measuring nothing.
	game.set("elapsed", LAUNCH_OVER + 1.0)
	await _frames(4)

	var order := ["World/TreelineLeft", "World/WaterDepth", "World/Water",
			"World/BankLeft"]
	var speeds: Array[float] = []
	for path in order:
		var node := game.get_node_or_null(NodePath(path))
		_check(node != null, "parallax layer %s is missing" % path)
		if node == null:
			game.free()
			return
		speeds.append(node.scroll.y)

	for i in speeds.size():
		_check(speeds[i] > 0.0,
				"%s scrolls %.1f -- every layer must travel the same way as the "
				% [order[i], speeds[i]] + "rest, downstream toward the player")
	for i in speeds.size() - 1:
		_check(speeds[i] < speeds[i + 1],
				"parallax out of order: %s (%.1f) should be slower than %s (%.1f)"
				% [order[i], speeds[i], order[i + 1], speeds[i + 1]])
	# The surface and the depth beneath it must never share a rate. Different
	# tile sizes on different speeds is the entire reason the river stopped
	# looking tiled; set these equal and the visible grid comes straight back,
	# with nothing else in the suite to catch it.
	var surface: float = game.get_node("World/Water").scroll.y
	var depth: float = game.get_node("World/WaterDepth").scroll.y
	_check(absf(surface - depth) > 1.0,
			"the surface and depth layers both scroll at %.1f px/s -- they have "
			% surface + "to differ, or the two tile patterns lock together and "
			+ "the repeat becomes visible again")
	print("  parallax    %s" % [speeds])
	game.free()
	await _frames(2)


## The pads bob on one swell, a fifth of a cycle apart. If they ever share a
## phase they bob in unison and the river reads as five pads on one hinge; if
## the phases are random, as they were, it reads as five pads twitching. The
## wave only exists in the spacing.
func _test_pads_ride_one_swell() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)
	game.begin()
	await _frames(12)

	var pads: Array = game.get_node("Leaves").get_children()
	_check(pads.size() == 5, "expected 5 pads, found %d" % pads.size())

	var heights: Array[float] = []
	var phases: Array[float] = []
	for pad in pads:
		phases.append(pad.wave_phase)
		heights.append((pad.get_node("Sprite") as Node2D).position.y)

	for i in phases.size():
		for j in range(i + 1, phases.size()):
			_check(absf(phases[i] - phases[j]) > 0.4,
					"pads %d and %d share a swell phase (%.2f) -- they will bob "
					% [i, j, phases[i]] + "in unison instead of as a wave")

	# And the phases have to show up as actual spread in where the pads sit.
	var lo := heights[0]
	var hi := heights[0]
	for h in heights:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	_check(hi - lo > 1.5,
			"the pads are level (spread %.2f px) -- the swell is not moving them"
			% (hi - lo))
	print("  swell       pad heights spread %.1f px across the row" % (hi - lo))
	game.free()
	await _frames(2)


# --- the difficulty curve ----------------------------------------------------

## One number drives the current, the pads and the hazards, so its shape is the
## whole game's difficulty. Asserted rather than eyeballed because a tuning
## change that flattens the opening or lets the curve run away is invisible
## until someone plays it.
func _test_the_curve() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)

	var previous := -1.0
	for seconds in [0.0, 15.0, 30.0, 60.0, 120.0, 180.0, 600.0]:
		var value: float = game.intensity_at(seconds)
		_check(value > previous,
				"intensity must keep climbing: %.3f at %.0fs is not above %.3f"
				% [value, seconds, previous])
		_check(value < 1.0,
				"intensity reached %.3f at %.0fs -- it must approach 1 without "
				% [value, seconds] + "arriving, or the late game has no headroom")
		previous = value

	# The gentle phase, which is the whole compromise over having lives at all:
	# a stranger's first credit still buys a real go.
	#
	# Asserted as a SHAPE, not against a magic number. It used to pin
	# intensity_at(60) to 0.30, which meant every tuning pass had to edit the
	# test to say what the code now said -- a test that agrees with whatever it
	# is given is not checking anything.
	var gentle_for: float = game.get_script().get_script_constant_map()["GENTLE_SECONDS"]
	var ceiling: float = game.get_script().get_script_constant_map()["GENTLE_CEILING"]
	var at_minute: float = game.intensity_at(gentle_for)
	_check(absf(at_minute - ceiling) < 0.02,
			"the gentle phase should hand over at %.2f intensity, got %.3f"
			% [ceiling, at_minute])
	_check(game.intensity_at(gentle_for * 0.5) < ceiling * 0.65,
			"the opening is not gentle: %.3f intensity halfway through the "
			% game.intensity_at(gentle_for * 0.5) + "gentle phase")

	# "Twice as fast" was the literal ask. The old river opened at 34 px/s.
	# cruise_speed(), not current_speed(): the second one is scaled by how far
	# into the launch the run is, and this game's clock has barely started. The
	# launch gets its own test below.
	game.set("_intensity", 0.0)
	var opening: float = game.cruise_speed()
	game.set("_intensity", 1.0)
	var late: float = game.cruise_speed()
	_check(opening >= 204.0,
			"the river opens at %.0f px/s -- it should start at three times the "
			% opening + "68 it ran at before, which is the whole 'aggressive "
			+ "from the first second' change")
	# Measured as the speed ADDED, not as a ratio. The ratio fell when the
	# opening tripled, which says nothing about whether the river still builds
	# -- and a ratio test would have demanded an unreadable 600+ px/s ceiling
	# to keep itself happy.
	_check(late - opening >= 250.0,
			"the river only gains %.0f px/s across a run (%.0f to %.0f) -- it has "
			% [late - opening, opening, late] + "to keep climbing, not just "
			+ "start fast")
	_check(late <= 520.0,
			"the river reaches %.0f px/s, past the point where the water strobes "
			% late + "rather than flows at this resolution")
	print("  curve       %.0f -> %.0f px/s, intensity %.2f at %.0fs"
			% [opening, late, at_minute, gentle_for])
	game.free()
	await _frames(2)


## The river is taken up to speed over the first few seconds rather than
## starting there. Asserted at the ends because the shape in between is a
## smoothstep and pinning its middle would just be writing the formula twice.
func _test_the_river_launches() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)

	game.set("elapsed", 0.0)
	var at_gun: float = game.launch_factor()
	_check(at_gun <= 0.01,
			"the river is already at %.0f%% speed on the first frame -- it is "
			% (at_gun * 100.0) + "meant to start from a standstill")

	game.set("elapsed", LAUNCH_OVER)
	# Explicitly typed: `game` is a MiniGame, so these Riverleap-only calls come
	# back as Variant and := has nothing to infer from.
	var half: float = game.launch_factor()
	_check(half >= 0.95,
			"the river is only at %.0f%% speed after the launch should be over"
			% (half * 100.0))

	# And the two speeds must actually differ during the launch, or the ramp is
	# wired up to nothing.
	game.set("elapsed", 0.6)
	game.set("_intensity", 0.0)
	var during: float = game.current_speed()
	var cruise: float = game.cruise_speed()
	_check(during < cruise * 0.6,
			"mid-launch the river runs at %.0f px/s against a cruise of %.0f -- "
			% [during, cruise] + "the ramp is not reaching the water")
	print("  launch      0%% -> %.0f%% over %.1fs, %.0f px/s at 0.6s"
			% [half * 100.0, LAUNCH_OVER, during])
	game.free()
	await _frames(2)


## Pads come back faster than they used to, faster still as the pace rises, and
## then stop improving. All three parts matter and each can break on its own:
## a flat curve is the old behaviour back, a runaway one eventually respawns
## pads instantly, and a curve going the wrong way would quietly make the late
## game impossible while every other test stayed green.
func _test_pads_come_back_faster() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)

	var samples: Array[float] = []
	for step in 6:
		game.set("_intensity", float(step) / 5.0)
		samples.append(game.regen_delay())

	# Quicker than the flat 2.2s it replaced, everywhere.
	for i in samples.size():
		_check(samples[i] < 2.2,
				"regen at intensity %.1f is %.2fs -- it has to beat the flat "
				% [float(i) / 5.0, samples[i]] + "2.2s it replaced")
	# Monotonic: faster pace, faster regen, never the other way.
	for i in samples.size() - 1:
		_check(samples[i + 1] < samples[i],
				"regen goes %.2fs -> %.2fs between intensity %.1f and %.1f -- "
				% [samples[i], samples[i + 1], float(i) / 5.0, float(i + 1) / 5.0]
				+ "it must only ever get quicker")
	# And it flattens: the last step must gain far less than the first.
	var first := samples[0] - samples[1]
	var last := samples[samples.size() - 2] - samples[samples.size() - 1]
	_check(last < first * 0.4,
			"regen improves by %.3fs at the end against %.3fs at the start -- "
			% [last, first] + "the gain is meant to shrink to nothing, not keep "
			+ "going")
	_check(samples[samples.size() - 1] > 0.3,
			"regen has fallen to %.2fs -- it must plateau above a floor, not "
			% samples[samples.size() - 1] + "approach zero")
	print("  regen       %.2fs -> %.2fs, flattening (%.3fs gain at the end)"
			% [samples[0], samples[samples.size() - 1], last])
	game.free()
	await _frames(2)


# --- hazards -----------------------------------------------------------------

## The assertion this whole round hangs on. Both hazards are measured
## standalone and **at the worst case the game can produce** -- a hornet at its
## top airspeed, a heron on its shortest telegraph -- because if
## they are reactable there they are reactable everywhere.
func _test_hazards_are_dodgeable() -> void:
	var hornet_hazard := (load(HAZARD) as PackedScene).instantiate() as RiverHazard
	hornet_hazard.kind = RiverHazard.Kind.HORNET
	hornet_hazard.lane = 2
	hornet_hazard.row_y = row_y()
	hornet_hazard.speed = FASTEST_HORNET
	hornet_hazard.position = Vector2(240.0, -60.0)
	add_child(hornet_hazard)

	var seen_at := -1.0
	var struck_at := -1.0
	var clock := 0.0
	while clock < 4.0:
		await _frames(1)
		clock += get_process_delta_time()
		if not is_instance_valid(hornet_hazard):
			break
		# On screen, rather than merely existing: it spawns above the viewport.
		if seen_at < 0.0 and hornet_hazard.position.y > 0.0:
			seen_at = clock
		if hornet_hazard.is_striking():
			struck_at = clock
			break

	_check(struck_at > 0.0 and seen_at > 0.0,
			"a hornet never reached the player's row within 4s")
	if struck_at > 0.0 and seen_at > 0.0:
		var lead := struck_at - seen_at
		_check(lead >= HORNET_LEAD_FLOOR,
				"a hornet at full speed is only on screen %.2fs before it hits -- "
				% lead + "under %.2fs there is nothing to react to" % HORNET_LEAD_FLOOR)
		print("  hornet      %.2fs of warning at %.0f px/s" % [lead, FASTEST_HORNET])
	if is_instance_valid(hornet_hazard):
		hornet_hazard.free()
	await _frames(2)

	# The heron's shortest telegraph, which is what it uses late on.
	var shortest := 0.50
	var heron := (load(HAZARD) as PackedScene).instantiate() as RiverHazard
	heron.kind = RiverHazard.Kind.HERON
	heron.lane = 2
	heron.row_y = row_y()
	heron.telegraph = shortest
	heron.position = Vector2(240.0, row_y())
	add_child(heron)

	var warned_at := -1.0
	var dived_at := -1.0
	clock = 0.0
	while clock < 4.0:
		await _frames(1)
		clock += get_process_delta_time()
		if not is_instance_valid(heron):
			break
		var warning := heron.get_node_or_null("Warning") as Sprite2D
		if warned_at < 0.0 and warning != null and warning.modulate.a > 0.2:
			warned_at = clock
		if heron.is_striking():
			dived_at = clock
			break

	_check(dived_at > 0.0 and warned_at > 0.0,
			"a heron never dived, or never showed a warning, within 4s")
	if dived_at > 0.0 and warned_at > 0.0:
		var lead := dived_at - warned_at
		# The ring has to be up for the full telegraph. Not "most of it": the
		# telegraph IS the dodge, since jumping does not help here.
		_check(lead >= shortest - 0.02,
				"a heron's warning only precedes the dive by %.2fs of its %.2fs "
				% [lead, shortest] + "telegraph -- jumping does not save you from "
				+ "this one, so the ring is the only way out")
		print("  heron       %.2fs of warning on a %.2fs telegraph" % [lead, shortest])
	if is_instance_valid(heron):
		heron.free()
	await _frames(2)


## Both hazards fly so that the draw order can simply BE the rule: jump and you
## are drawn over the hornet, stay down and it is drawn over you. That rule
## shipped backwards once and the whole suite passed through it, because the
## constants in wind_leaf.gd were right -- it was the SCENE that broke them.
## Godot makes a child's z_index relative to its parent, and both the Hazards
## container and the hazard's own root set 25, so hazards resolved to 50 and
## sailed over the airborne player at 30.
##
## So this test resolves the real tree rather than reading the constants back.
## A constants check would have passed on the broken build.
func _test_jumping_puts_you_over_a_hornet() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)
	game.begin()
	await _frames(2)

	game.call("_spawn_hazard", RiverHazard.Kind.HORNET, int(game.get("_lane")))
	await _frames(2)
	var hazards: Array = game.get_node("Hazards").get_children()
	_check(hazards.size() > 0, "no hornet spawned to test the draw order against")
	if hazards.is_empty():
		game.free()
		return
	var hazard_z := effective_z(hazards[0])
	var player: Node2D = game.get_node("Player")

	game.call("_set_airborne", false)
	var grounded := effective_z(player)
	game.call("_set_airborne", true)
	var airborne := effective_z(player)

	_check(airborne > hazard_z,
			"a jumping player draws at z %d and the hornet at z %d -- jump over "
			% [airborne, hazard_z] + "something and you must be drawn ON TOP of "
			+ "it, or clearing it looks like being hit by it")
	_check(grounded < hazard_z,
			"a standing player draws at z %d and the hornet at z %d -- it has to "
			% [grounded, hazard_z] + "pass over you when you fail to jump, "
			+ "because that is what hitting you looks like")
	if airborne > hazard_z and grounded < hazard_z:
		print("  draw order  grounded %d < hornet %d < airborne %d"
				% [grounded, hazard_z, airborne])
	game.call("_set_airborne", false)
	game.free()
	await _frames(2)


## Getting hit is not just losing a life where you stand: it throws you off the
## pad and you go in the water as well. Asserted rather than eyeballed, because
## "did she actually get knocked off?" is a question about state over time and
## a screenshot of one frame cannot answer it.
##
## It must also cost exactly ONE life. The drowning that follows the hit would
## normally charge its own half, and the mercy window is the only thing
## stopping a single hornet taking two bites -- which is easy to break and
## invisible until someone counts their hearts.
func _test_a_hit_knocks_you_into_the_water() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)
	game.begin()
	# Hazards are ignored entirely until the river is up to speed, so the
	# collision this test is about cannot happen during the run-up.
	game.set("elapsed", LAUNCH_OVER + 1.0)
	await _frames(4)

	var before: int = game.get("_life_halves")
	var lane: int = game.get("_lane")
	# Drop a hornet right on the row, in the player's lane, while they are
	# standing on it -- the exact case the knockback exists for.
	game.call("_spawn_hazard", RiverHazard.Kind.HORNET, lane)
	var hazards: Array = game.get_node("Hazards").get_children()
	_check(hazards.size() > 0, "no hornet spawned for the knockback test")
	if hazards.is_empty():
		game.free()
		return
	hazards[0].position.y = row_y()

	var wet := false
	for i in 90:
		await _frames(1)
		if bool(game.get("_in_water")):
			wet = true
			break
	var after: int = game.get("_life_halves")

	_check(wet, "a hornet hit left the player standing on the pad -- being hit "
			+ "has to knock you off it and into the river")
	_check(before - after == 2,
			"a hornet hit cost %d half-lives, expected 2 -- the splash that "
			% (before - after) + "follows a hit must be free, or one hornet "
			+ "takes two bites out of the same mistake")
	if wet and before - after == 2:
		print("  knockback   hit -> thrown into the water, one life, not two")
	game.free()
	await _frames(2)


## The first hornet you ever see must be slow enough to read.
##
## This is NOT the same promise as HORNET_LEAD_FLOOR and the two must not be
## collapsed into one: a hornet on its debut used to clear that floor easily at
## 0.67s and was still too fast the first time, which is what Neo reported.
## Measured through the game's own spawner at the moment of introduction, so a
## change to the ramp, the interval or the spawn height all show up here.
func _test_the_first_hornet_is_readable() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)
	game.begin()
	# Stand the clock at the hornet's introduction and ask for one.
	# `elapsed` counts from the gun; the hazard clocks count from the end of
	# the launch, so the debut moment is LAUNCH_OVER later on this clock.
	game.set("elapsed", LAUNCH_OVER + 35.0)
	game.set("_intensity", game.intensity_at(35.0))
	game.call("_spawn_hazard", RiverHazard.Kind.HORNET, 2)
	await _frames(1)

	var hazards: Array = game.get_node("Hazards").get_children()
	_check(hazards.size() > 0, "no hornet spawned at its introduction")
	if hazards.is_empty():
		game.free()
		return
	var hornet: RiverHazard = hazards[0]
	# On screen is from y=0; above that it is not warning anybody.
	var lead: float = (hornet.row_y - RiverHazard.STRIKE_BAND) / hornet.speed

	_check(lead >= HORNET_DEBUT_FLOOR,
			"the first hornet gives %.2fs of warning at %.0f px/s -- the first "
			% [lead, hornet.speed] + "one a player ever sees needs %.2fs to be "
			% HORNET_DEBUT_FLOOR + "learned from, not just dodged")
	if lead >= HORNET_DEBUT_FLOOR:
		print("  debut       first hornet %.2fs of warning at %.0f px/s"
				% [lead, hornet.speed])
	game.free()
	await _frames(2)


## The river comes up to speed before the game starts throwing things. A pad
## used to begin shaking on the very first frame, and a chime spawned at the
## gun visibly hung at the top of the screen, because chimes drift at a
## fraction of a current that was still nearly zero.
func _test_the_launch_is_quiet() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)
	game.begin()

	var disturbed := 0
	var hazards := 0
	var chimes := 0
	while game.elapsed < LAUNCH_OVER - 0.1:
		await _frames(1)
		for pad in game.get_node("Leaves").get_children():
			if pad.state != RiverLeaf.State.STABLE:
				disturbed += 1
		hazards = maxi(hazards, game.get_node("Hazards").get_child_count())
		chimes = maxi(chimes, game.get_node("Chimes").get_child_count())

	_check(disturbed == 0,
			"a pad was already going under %d frames into the launch -- nothing "
			% disturbed + "should be thrown at the player before the river is "
			+ "even up to speed")
	_check(hazards == 0, "%d hazards spawned during the launch" % hazards)
	_check(chimes == 0,
			"%d chimes spawned during the launch -- they drift at a fraction of "
			% chimes + "the current, so one released now just hangs there")
	if disturbed == 0 and hazards == 0 and chimes == 0:
		print("  launch gate calm water for the whole %.1fs run-up" % LAUNCH_OVER)
	game.free()
	await _frames(2)


## The opening card: the controls, then 3-2-1-GO.
##
## The first check here is the load-bearing one. The suite instances the game
## as a CHILD and calls begin() itself, so it must never meet the card -- if
## that guard breaks, every game instance in this file starts waiting eight
## seconds and the suite quietly takes minutes longer while still passing.
func _test_the_opening_card() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(6)
	var cards := 0
	for child in game.get_children():
		if child is StartCard:
			cards += 1
	_check(cards == 0,
			"the suite built %d start cards -- the game must only show one when "
			% cards + "it IS the running scene, or every test in this file "
			+ "waits out a countdown it cannot see")
	game.free()
	await _frames(2)

	# A repeat player skips the lesson and gets only the countdown.
	#
	# Timed in GAME seconds, never with Time.get_ticks_msec(). Headless at
	# --fixed-fps 60 runs unthrottled: the countdown's 2.5s of game time goes
	# by in about 3ms of wall clock, so a wall-clock assertion here measured
	# nothing and "passed" by accident in both directions.
	StartCard.tutorial_seen = true
	var replay_s := await _time_card()
	# Three beats plus the release. Anything less and the game starts before GO.
	var floor_s := StartCard.BEAT * 3.0
	_check(replay_s >= floor_s,
			"the countdown ran %.2fs, under the %.2fs its own beats need -- the "
			% [replay_s, floor_s] + "game would start before GO")
	var lesson_s := float(RiverCard.new().slide_count()) * StartCard.SLIDE_SECONDS
	_check(replay_s < lesson_s,
			"a repeat player waited %.2fs against a %.2fs lesson -- the slides "
			% [replay_s, lesson_s] + "are not being skipped on replay")

	# And a first-timer gets markedly more than that.
	StartCard.tutorial_seen = false
	var first_s := await _time_card()
	# Four slides, so a first-timer should be waiting several seconds longer,
	# not merely a little.
	_check(first_s > replay_s + lesson_s * 0.6,
			"a first-timer waited %.2fs against a repeat player's %.2fs -- the "
			% [first_s, replay_s] + "slides are barely being shown")
	print("  start card  first run %.1fs, replay %.1fs" % [first_s, replay_s])
	StartCard.tutorial_seen = false
	await _frames(2)


## Runs one card through and returns how long it took in GAME seconds.
##
## play() is started and NOT awaited, so the frame loop below can run while it
## does; awaiting it directly would hand control back only at the end and
## leave nothing to count. The counter is an Array because GDScript lambdas
## capture locals by VALUE -- an `int` incremented inside the callback stays
## zero outside it, which looks exactly like a signal that never fired.
func _time_card() -> float:
	var card := RiverCard.new()
	add_child(card)
	var done: Array = []
	card.finished.connect(func() -> void: done.append(true))
	card.play()

	# Timed from the moment the card OPENS -- its first slide or its first
	# beat -- not from play(). Before that it is settling behind the loading
	# curtain, which runs on the wall clock (it is measuring the machine), and
	# under --fixed-fps a quarter of a wall second is dozens of game seconds:
	# timed from play(), every card here "took" thirty.
	var seconds := 0.0
	var wall := Time.get_ticks_msec()
	while done.is_empty() and seconds < 30.0 and Time.get_ticks_msec() - wall < 15000:
		await _frames(1)
		if is_instance_valid(card) and card.opened:
			seconds += get_process_delta_time()
	_check(done.size() == 1,
			"the card reported %d times, expected exactly one" % done.size())
	return seconds


## How long a run actually lasts, by reaction time.
##
## Riverleap had no such measurement for four rounds: its only bot reacted on
## the frame it saw something, so "is this too steep" could not be answered
## with a number and every tuning pass was a guess. Acorn Storm has had this
## since it shipped, which is why its curve could be argued about honestly.
func _test_how_hard_it_is() -> void:
	var line := ""
	# Fatigue is for mashing. A player who jumps when a hornet comes and hops
	# when a pad goes must never feel it, so every skilled run here is watched
	# for it -- otherwise a tuning pass on fatigue could quietly make the
	# ordinary game harder, and this table would be the only thing to notice.
	var most_tired := 0.0
	var free_at := 1.0
	for reaction: int in REACTIONS:
		var total := 0.0
		var worst := 9999.0
		for trial in TRIALS:
			var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
			free_at = game.get_script().get_script_constant_map()["FATIGUE_FREE"]
			var run := await _play(game, DIFFICULTY_CAP, true, false,
					float(reaction) / 1000.0)
			total += float(run["survived"])
			worst = minf(worst, float(run["survived"]))
			most_tired = maxf(most_tired, float(run["max_fatigue"]))
			game.free()
			await _frames(2)
		var mean := total / float(TRIALS)
		line += "%dms %.0fs (worst %.0fs)   " % [reaction, mean, worst]
		if reaction == REACTIONS[-1]:
			_check(mean >= OPENING_FLOOR,
					"a %dms player held on %.0fs on average, under the %.0fs "
					% [reaction, mean, OPENING_FLOOR] + "a stranger should "
					+ "get for their credit")
	print("  difficulty  " + line.strip_edges())
	print("  fatigue     skilled bots peaked at %.2f, bites at %.2f"
			% [most_tired, free_at])
	_check(most_tired < free_at,
			"a skilled bot reached fatigue %.2f, past the %.2f where jumps start "
			% [most_tired, free_at] + "to shrink -- fatigue is taxing ordinary "
			+ "play, not just mashing")


## The river has to come for YOU, and more so as it goes. Uniform selection
## meant most of a run was other pads sinking somewhere else, which is pretty
## and not very threatening.
##
## Drives the director directly rather than playing: the draw is the thing
## under test, and a real run would confound it with pads already sinking,
## herons claiming lanes, and the player moving.
func _test_the_river_comes_for_you() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(2)
	game.begin()
	await _frames(2)

	var share: Array[float] = []
	for intensity: float in [0.0, 1.0]:
		game._intensity = intensity
		var own := 0
		var draws := 4000
		for i in draws:
			# Every pad stable and the player in the middle, so the only
			# thing varying between the two measurements is the weighting.
			for leaf in game._leaves:
				leaf.state = RiverLeaf.State.STABLE
			game._lane = 2
			if game._pick_shake_lane() == 2:
				own += 1
		share.append(float(own) / float(draws))

	var lanes: int = _const("LANES")
	var uniform := 1.0 / float(lanes)
	_check(absf(share[0] - uniform) < 0.03,
			"at the start the player's own pad went %.0f%% of the time, not "
			% (share[0] * 100.0) + "the %.0f%% an unweighted draw over %d "
			% [uniform * 100.0, lanes] + "lanes gives -- the opening is "
			+ "supposed to be exactly the draw this replaced")
	var target: float = _const("OWN_LANE_SHARE")
	_check(absf(share[1] - target) < 0.04,
			"at full intensity the player's own pad went %.0f%% of the time "
			% (share[1] * 100.0) + "against the %.0f%% it declares"
			% (target * 100.0))
	print("  own pad     %.0f%% at the start, %.0f%% at full pressure"
			% [share[0] * 100.0, share[1] * 100.0])
	game.free()
	await _frames(2)


## ...and it must always be possible to get off it. Two separate promises: a
## pad next door that is actually safe, and enough WARNING to make the hop.
##
## The second is the one that only matters now. A 0.30s telegraph is fine on a
## pad across the row, because that is information; under your own feet it has
## to cover a human reaction plus the 0.26s the hop itself takes, and at two
## sinks in three it would otherwise be the whole late game and unsurvivable.
##
## Computed here from the row rather than by calling the game's own
## _leaves_escape_route(): a test that asks the game whether the game is right
## cannot catch the game being wrong.
func _test_your_own_pad_is_always_leavable() -> void:
	var hop: float = _const("HOP_TIME")
	var floor_s := REACTION + hop
	var seen := 0
	var no_exit := 0
	var too_short := 0
	var tightest := 99.0

	# Late in the curve, because own-pad shakes are what is being counted and
	# early on there are barely any: the interval is long AND the share is
	# low, so a sample at the start measures the weighting's absence.
	for offset: float in [80.0, 200.0, 320.0]:
		var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
		add_child(game)
		await _frames(2)
		game.begin()
		game.elapsed = LAUNCH_OVER + offset
		# Every lane's previous state, not just the player's. Watching only
		# `_leaves[_lane]` miscounts the moment the player moves: an
		# already-shaking pad they hop ONTO looks like a fresh shake under
		# them, and one they hop off and back to is missed.
		var was_shaking := [false, false, false, false, false]
		var played := 0.0
		while played < 35.0:
			await _frames(1)
			# Topped up by hand. Nothing is driving the player, so their pad
			# goes under and they drown -- five times, and then the run ends
			# a few seconds in. This is a measurement of the DIRECTOR.
			game._life_halves = game.MAX_LIFE_HALVES
			played += get_process_delta_time()
			var lane: int = game._lane
			var leaf = game._leaves[lane]
			var now_shaking: bool = leaf.state == RiverLeaf.State.SHAKING
			var started: bool = now_shaking and not bool(was_shaking[lane])
			for i in game.LANES:
				was_shaking[i] = game._leaves[i].state == RiverLeaf.State.SHAKING
			if started:
				seen += 1
				# Somewhere to go: a neighbour that is safe AND not already
				# claimed by a diving heron.
				var exit_found := false
				for step: int in [-1, 1]:
					var side := lane + step
					if side < 0 or side >= game.LANES:
						continue
					if game._leaves[side].is_safe() and not game._lane_dived_on(side):
						exit_found = true
				if not exit_found:
					no_exit += 1
				# And time to use it.
				var warning: float = leaf._duration
				tightest = minf(tightest, warning)
				if warning < floor_s:
					too_short += 1
		game.free()
		await _frames(2)

	# Twenty is about the ceiling three windows can produce, however the
	# weighting is set: once your pad goes you are in the water, and the lane
	# is not STABLE again -- so not a candidate -- for a couple of seconds.
	# The share can rise all it likes; the duty cycle is what caps it, which
	# is a mercy the design gets for free.
	_check(seen > 20,
			"the player's own pad only started shaking %d times -- not enough "
			% seen + "to claim anything about it")
	_check(no_exit == 0,
			"%d of %d own-pad shakes left no safe neighbour to hop to"
			% [no_exit, seen])
	_check(too_short == 0,
			"%d of %d own-pad shakes gave under %.2fs of warning, which does "
			% [too_short, seen, floor_s] + "not cover a %.2fs reaction plus "
			% REACTION + "the %.2fs the hop takes -- an eviction notice you "
			% hop + "cannot act on")
	print("  own pad     %d shakes under the player, tightest %.2fs warning "
			% [seen, tightest] + "(floor %.2fs)" % floor_s)


## The cabinet runs all day, so "has this player seen the tutorial" cannot just
## be a flag set once per process -- that would teach the first player of the
## morning and nobody else.
func _test_a_new_player_is_taught_again() -> void:
	StartCard.tutorial_seen = true
	StartCard.note_idle(1000)
	_check(StartCard.tutorial_seen,
			"a 1s gap between runs reset the tutorial -- that is the same "
			+ "player pressing again, not a new one")

	StartCard.note_idle(StartCard.STRANGER_AFTER_MS + 1)
	_check(not StartCard.tutorial_seen,
			"the results card sat untouched for over %ds and the next player "
			% int(StartCard.STRANGER_AFTER_MS / 1000) + "still got no "
			+ "tutorial -- on a cabinet only the first player of the day "
			+ "would ever be taught")
	if not StartCard.tutorial_seen:
		print("  new player  taught again after %ds idle"
				% int(StartCard.STRANGER_AFTER_MS / 1000))
	StartCard.tutorial_seen = false


# --- playing it --------------------------------------------------------------

## The playability floor. A competent bot must get through the opening; if a
## later tuning pass makes the first minute brutal, this is what says so.
##
## It also watches the cornering invariant on every frame, because the two
## directors -- pads and hazards -- used to check it independently and could
## close every lane between them.
func _test_the_opening_is_survivable() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	var run := await _play(game, OPENING_FLOOR + 25.0, true, true)

	_check(run["survived"] >= OPENING_FLOOR,
			"a competent bot lasted only %.1fs with %d half-lives left -- the "
			% [run["survived"], run["lives"]]
			+ "opening is meant to be survivable for at least %.0fs"
			% OPENING_FLOOR)
	_check(run["cornered"] == 0,
			"the player had no reachable lane to stand on for %d frames, and "
			% run["cornered"] + "not straight after a hop -- so the pad and "
			+ "hazard directors cornered them between them rather than the "
			+ "player hopping into it")
	print("  opening     bot held on %.1fs, %d/10 half-lives left, %d dodges"
			% [run["survived"], run["lives"], run["dodged"]])
	game.free()
	await _frames(2)


## The river never runs out, so losing the last life is the only way out. A bot
## that never touches the controls has to reach it -- and report exactly once.
func _test_a_run_must_end() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	var run := await _play(game, MAX_SECONDS, false)

	var result: MiniGameResult = run["result"]
	_checks += 1
	if result == null:
		_failures.append("a passive run never ended within %ds -- losing every "
				% int(MAX_SECONDS) + "life is the endless loop's only exit")
	else:
		_check(run["lives"] == 0,
				"the run ended with %d half-lives still in hand" % run["lives"])
		_check(result.score > 0,
				"the run ended with a score of %d -- surviving at all should pay"
				% result.score)
		_check(int(result.stats.get("survived", 0)) > 0,
				"the result carries no survival time, which is half the score")
		print("  ending      passive run died after %5.1fs  score %5d  %s"
				% [result.duration, result.score, result.stats])
	game.free()
	await _frames(2)


# --- regressions -------------------------------------------------------------

## The bug that made drowning optional: _unhandled_input refused to hop in the
## water, but the input buffer drained from _process and fired the queued hop
## anyway, lifting the player straight back out. Holding a direction meant
## never getting wet.
##
## Now that moving takes a direction AND a button, the test hammers both for
## the whole recovery, which covers the old path and the new one.
func _test_drowning_is_not_escapable() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)
	game.begin()
	await _frames(4)

	game.call("_fall_in")
	var lane_at_splash: int = game.get("_lane")

	# Lean on the stick and mash the button across the whole recovery, which is
	# the input that used to work.
	_hold(&"move_left")
	var escaped := false
	for i in 50:
		_send(&"act", i % 2 == 0)
		await _frames(1)
		if not bool(game.get("_in_water")):
			escaped = true
			break
	_send(&"act", false)
	_release_all()

	_check(not escaped, "drowning is escapable again: a held direction and act "
			+ "lifted the player out of the water (lane %d)" % lane_at_splash)
	if not escaped:
		print("  wind_leaf   drowning holds under a held direction and act")
	game.free()
	await _frames(2)


## Mashing the button used to be a shield. A jump keeps her in the air, a
## hornet only hits a player on the pad, and a press made mid-air is buffered
## for the landing -- so drumming it kept her off the pad about 76% of the time.
## Fatigue exists to end that.
##
## Measured as the share of time in the air while mashing, fresh against after
## several seconds of it, counted here from what the player is doing rather
## than read off the game's own tiredness(). And it must never LOCK her out: a
## spent jump is still a jump, or a button that does nothing while a hornet
## comes down reads as the game cheating.
func _test_mashing_tires_you() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)
	game.begin()
	var free_at: float = game.get_script().get_script_constant_map()["FATIGUE_FREE"]

	var fresh := Vector2.ZERO        # x: frames in the air, y: frames counted
	var tired := Vector2.ZERO
	var spent := 0.0
	var wet := 0
	var clock := 0.0
	var i := 0
	while clock < 7.0:
		# The river is held in its launch, where _test_the_launch_is_quiet
		# proves nothing sinks and nothing is thrown. The jump is under test,
		# not the river: let a pad go under her and the water rests her legs,
		# and a run on 4.6 measured fatigue 0.38 at the end for exactly that
		# reason while mashing had worked perfectly.
		game.elapsed = minf(game.elapsed, LAUNCH_OVER * 0.5)
		_send(&"act", i % 2 == 0)
		i += 1
		await _frames(1)
		clock += get_process_delta_time()
		if bool(game.get("_in_water")):
			wet += 1
		spent = maxf(spent, float(game.get("_fatigue")))
		var up := 1.0 if bool(game.get("_airborne")) else 0.0
		if clock < 0.8:
			fresh += Vector2(up, 1.0)
		elif clock > 4.0:
			tired += Vector2(up, 1.0)
	_send(&"act", false)
	var bar := game.get_node("HUD/Root/Stamina") as CanvasItem
	_check(not bar.visible,
			"a fatigue bar is showing -- fatigue is a hidden just-in-case")
	game.free()
	await _frames(2)

	_check(wet == 0, "she was in the water for %d frames while the river was " % wet
			+ "held in its launch -- the measurement is not of jumping alone")
	var fresh_share := fresh.x / maxf(fresh.y, 1.0)
	var tired_share := tired.x / maxf(tired.y, 1.0)
	print("  fatigue     mashing: airborne %.0f%% fresh, %.0f%% after 4s  (fatigue %.2f)"
			% [fresh_share * 100.0, tired_share * 100.0, spent])
	_check(tired.y > 60.0, "only %d tired frames on a pad to measure" % int(tired.y))
	_check(fresh_share > 0.6,
			"a fresh player mashing was airborne only %.0f%% of the time -- the "
			% (fresh_share * 100.0) + "jump itself has been weakened, not just spam")
	_check(tired_share < 0.45,
			"after four seconds of mashing she was still airborne %.0f%% of the "
			% (tired_share * 100.0) + "time -- mashing is still a shield against hornets")
	_check(tired_share > 0.1,
			"a spent player mashing was airborne %.0f%% of the time -- fatigue has "
			% (tired_share * 100.0) + "become a lockout, and a dead button reads as cheating")
	_check(spent > free_at,
			"seven seconds of mashing never took fatigue past %.2f, under the "
			% spent + "%.2f where it starts to bite" % free_at)


## Riverleap was the reference the other two games were redrawn against, and
## by the time they had been it was the one out of step: an airbrushed depth
## layer, a bank of single-pixel speckle, and pads and chimes drawn at 2x --
## the only things in three games whose pixels were twice everyone else's.
## Neo saw it at a glance. These hold the redraw: the same grain floors as the
## other suites, and one texel per game pixel for what floats on the river.
func _test_the_art_matches_the_other_games() -> void:
	_check_grain("res://assets/game/shared/water.png", 10.0)
	_check_grain("res://assets/game/shared/water_depth.png", 10.0)
	_check_grain("res://assets/game/village/ground_0.png", 10.0)
	_check_grain("res://assets/game/wind_leaf/leaf_0.png", 6.0)
	# The speckled bank scraped past its grain floor at 10.1 -- grain was not
	# what was wrong with it. Its height was: a 32px tile scrolling down the
	# bank repeats eight times on screen, a grid however good the tile.
	var bank: Vector2 = (load("res://assets/game/village/ground_0.png")
			as Texture2D).get_size()
	_check(bank.y >= 96.0,
			"the bank tile is %d px tall, so it repeats %d times on screen as "
			% [int(bank.y), int(ceil(270.0 / bank.y))] + "it scrolls")

	var leaf := (load("res://src/minigames/wind_leaf/leaf.tscn") as PackedScene) \
			.instantiate() as Node2D
	add_child(leaf)
	await _frames(1)
	var sprite := leaf.get_node("Sprite") as Node2D
	_check(sprite.scale == Vector2.ONE,
			"a pad is drawn at scale %s -- its pixels are not the size of "
			% sprite.scale + "everyone else's, which is the mismatch Neo saw")
	leaf.free()

	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(2)
	game.call("_spawn_chime")
	var chimes: Array = game.get_node("Chimes").get_children()
	_check(not chimes.is_empty(), "no chime spawned to measure")
	if not chimes.is_empty():
		_check((chimes[-1] as Node2D).scale == Vector2.ONE,
				"a chime is drawn at scale %s, not one texel per game pixel"
				% (chimes[-1] as Node2D).scale)
	game.free()
	await _frames(2)


## A pad afloat bobs on the swell, and she is standing on it. She used to stay
## still while it moved under her, so she hung in the air above a pad that was
## bobbing on its own. Sampled over a second on a calm pad: she must move by as
## much as it does, frame for frame.
func _test_she_rides_her_pad() -> void:
	var game := (load(SCENE) as PackedScene).instantiate() as MiniGame
	add_child(game)
	await _frames(3)
	game.begin()
	var pad: RiverLeaf = (game.get("_leaves") as Array)[int(game.get("_lane"))]
	var player: TopDownPlayer = game.get("_player")
	var worst := 0.0
	var low := INF
	var high := -INF
	var clock := 0.0
	while clock < 1.2:
		# Held in the launch, where nothing sinks, so the pad stays afloat.
		game.elapsed = minf(game.elapsed, LAUNCH_OVER * 0.5)
		await _frames(1)
		clock += get_process_delta_time()
		var bob := pad.float_offset()
		# From the fifth of a second on: the first frames are before she has
		# been put on the swell even once.
		if clock < 0.2:
			continue
		low = minf(low, bob.y)
		high = maxf(high, bob.y)
		worst = maxf(worst, player.anim.position.distance_to(bob))
	print("  riding      pad bobbed %.1fpx, she was never more than %.2fpx off it"
			% [high - low, worst])
	_check(high - low > 1.0, "the pad never bobbed, so there was nothing to ride")
	_check(worst < 0.6,
			"she was %.1fpx off the pad she was standing on -- it is bobbing "
			% worst + "under her while she hangs still")
	game.free()
	await _frames(2)


# --- the bot -----------------------------------------------------------------
#
# The control change makes this a state machine where it used to be one tap.
# A direction on its own does nothing now; moving means holding the stick AND
# pressing act, and _unhandled_input reads the stick with
# Input.is_action_pressed at the instant the act event arrives -- so the hold
# has to land a frame BEFORE the press, or every hop comes out as a jump in
# place and the bot never leaves its lane. Three frames per action: hold,
# press, release.

## Returned by _bot_decide when there is nothing worth doing this frame.
const BOT_WAIT := 9

var _bot_phase: int = 0
## Seconds since the player last landed, or -1 before the first hop.
var _since_landing: float = -1.0


func _bot_step(game: MiniGame) -> void:
	if _bot_phase == 1:
		_send(&"act", true)
		_bot_phase = 2
		return
	if _bot_phase == 2:
		_send(&"act", false)
		_release_all()
		_bot_phase = 0
		return
	if bool(game.get("_hopping")) or bool(game.get("_in_water")) \
			or bool(game.get("_ending")):
		return

	# Decided now, acted on `_bot_lag` later. With no lag the queue pops on
	# the same frame, so a zero-lag run is exactly the bot this replaced.
	_bot_queue.append([_bot_clock + _bot_lag, _bot_decide(game)])
	var direction := BOT_WAIT
	while not _bot_queue.is_empty() and float(_bot_queue[0][0]) <= _bot_clock:
		direction = _bot_queue.pop_front()[1]
	if direction == BOT_WAIT:
		return
	if direction != 0:
		_hold(&"move_left" if direction < 0 else &"move_right")
	_bot_phase = 1


## What a decent player does, in priority order: leave a lane something is
## diving on or whose pad is going, then deal with a hornet -- step around it if
## there is room, jump it if there is not.
##
## Deliberately not optimal. It only has to show that the opening is clearable
## by someone paying attention; if it had to be perfect to pass, the test would
## be measuring the bot instead of the game.
func _bot_decide(game: MiniGame) -> int:
	var lane: int = game.get("_lane")
	var pads: Array = game.get_node("Leaves").get_children()
	var hazards: Array = game.get_node("Hazards").get_children()

	if not _usable(pads, hazards, lane):
		for offset: int in [-1, 1]:
			if _usable(pads, hazards, lane + offset):
				return offset
		# Cornered. Leaving the water for a moment beats standing in it.
		return 0

	if _hornet_closing(hazards, lane):
		for offset: int in [-1, 1]:
			if _usable(pads, hazards, lane + offset) \
					and not _lane_has_hornet(hazards, lane + offset):
				return offset
		return 0

	return BOT_WAIT


## The cornering invariant, computed here from the pads and hazards rather than
## asked of the game, so that a bug in the game's own version of this question
## cannot hide behind it.
func _usable(pads: Array, hazards: Array, lane: int) -> bool:
	if lane < 0 or lane >= pads.size():
		return false
	if not (pads[lane] as RiverLeaf).is_safe():
		return false
	for hazard in hazards:
		if not is_instance_valid(hazard):
			continue
		# A hornet does not make a lane unusable -- you can jump it. A dive does.
		if hazard.lane == lane and not hazard.is_dodgeable_by_jumping():
			return false
	return true


## True when a hornet in this lane is close enough to act on. The window is
## sized off its own airspeed, so it means the same thing at 260 and at 420.
func _hornet_closing(hazards: Array, lane: int) -> bool:
	for hazard in hazards:
		if not is_instance_valid(hazard) or hazard.lane != lane:
			continue
		if not hazard.is_dodgeable_by_jumping():
			continue
		var lead: float = hazard.speed * 0.30 + 6.0
		if hazard.position.y > hazard.row_y - lead \
				and hazard.position.y < hazard.row_y + 8.0:
			return true
	return false


func _lane_has_hornet(hazards: Array, lane: int) -> bool:
	for hazard in hazards:
		if is_instance_valid(hazard) and hazard.lane == lane \
				and hazard.is_dodgeable_by_jumping():
			return true
	return false


## Drives a real run to its end or to `limit`. With `skilled` false nothing
## touches the controls, which is how the ending gets tested.
## `lag` is the bot's reaction time in seconds. At 0 it decides on the same
## frame it sees something, which measures a game a machine plays rather than
## the one a person does -- and until now that was the only Riverleap bot
## there was, so this game's difficulty had never actually been measured.
func _play(game: MiniGame, limit: float, skilled: bool,
		watch_corners := false, lag := 0.0) -> Dictionary:
	var received: Array = []
	game.finished.connect(func(r: MiniGameResult) -> void: received.append(r))
	add_child(game)
	await _frames(3)
	game.begin()

	_bot_phase = 0
	_bot_lag = lag
	_bot_queue.clear()
	_bot_clock = 0.0
	var cornered := 0
	var clock := 0.0
	var tired := 0.0
	var was_hopping := false
	_since_landing = -1.0
	while received.is_empty() and clock < limit:
		_bot_clock = clock
		if skilled:
			_bot_step(game)
		var hopping := bool(game.get("_hopping"))
		if was_hopping and not hopping:
			_since_landing = 0.0
		elif _since_landing >= 0.0:
			_since_landing += get_process_delta_time()
		was_hopping = hopping
		if watch_corners and _is_cornered(game):
			cornered += 1
		tired = maxf(tired, float(game.get("_fatigue")))
		await _frames(1)
		clock += get_process_delta_time()
	_release_all()

	return {
		"result": received[0] if not received.is_empty() else null,
		"survived": float(game.get("_survived")),
		"lives": int(game.get("_life_halves")),
		"dodged": int(game.get("_dodged")),
		"cornered": cornered,
		"max_fatigue": tired,
	}


## How long after landing a corner is treated as the player's own doing rather
## than the director's. One hop plus a beat.
const JUST_LANDED := 0.35

## True when every lane the player could reach in one hop, their own included,
## is either sinking or being dived on.
##
## **The directors must never CREATE this, but a player can still hop into
## it**, and the difference matters. The guarantee in `_leaves_escape_route()`
## is evaluated against where the player is standing at the moment a pad is
## chosen; it cannot be evaluated against where they might go next. Measured
## over long runs, the only corners that occur are ones the bot hopped into
## within a frame or two of landing -- diagnosed as
## `lane=0, pads=[SHAKING, SHAKING, STABLE, GONE, GONE], landed 0.00s ago`,
## with a safe lane two hops away that it had moved away from.
##
## So this ignores the moments just after a landing. Asserting a flat zero
## would be asserting something the code does not promise, and the first time
## a bot made a bad hop the suite would blame the director.
func _is_cornered(game: MiniGame) -> bool:
	if bool(game.get("_in_water")) or bool(game.get("_ending")) \
			or bool(game.get("_hopping")):
		return false
	if _since_landing >= 0.0 and _since_landing < JUST_LANDED:
		return false
	var lane: int = game.get("_lane")
	var pads: Array = game.get_node("Leaves").get_children()
	var hazards: Array = game.get_node("Hazards").get_children()
	for offset: int in [-1, 0, 1]:
		if _usable(pads, hazards, lane + offset):
			return false
	return true
