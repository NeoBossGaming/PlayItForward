extends MiniGame
## Riverstrike -- clean the river.
##
## Rebuilt from nothing but its core. Neo asked for it back, "a complete rework
## of this. Like the only thing that should stay: fishing concept," and then,
## narrowing it: "not fishing but hook. the core mechanic stays the same as the
## last time. but maybe not avoiding plastic bottles cus that seems a lil
## weird." So what stays is the parked game's one good idea --
##
##   **she walks the bank and the hook flies STRAIGHT UP her column.** Standing
##   in the right place IS aiming: one stick, one button, no aim fighting the
##   walk, readable from across a room. The hook takes time to travel, so
##   anything moving has to be LED. And one throw through a row catches the
##   whole row, which is the moment worth chasing.
##
## -- and everything else is new. The trash is the target, because a river
## worth cleaning should not make its litter the thing to leave alone. The
## fish are what you aim around: a hook that reaches one stops there and has
## to be let go. Trash that drifts off the far side unhooked clouds the river
## a notch, and a river that clouds over entirely ends the run.
##
## That is the game's gift in the parked lore, "a river clear enough to look
## in", made into its fail state: the meter IS how clear the river is.
##
## Two decisions the rest falls out of:
##
## **The current carries the trash and never the player.** She walks the bank
## at a fixed pace and the river runs past her, faster as the run goes on, so
## the lead a throw needs grows with it -- and far lanes need far more than near
## ones. Early, with only the near lanes open and a slow current, "stand under
## it and throw" works for a stranger; late it does not.
##
## **No fish may escort a piece of trash off the river.** The director's
## promise (see "the director" below): every item keeps enough clear throws in
## its last stretch, and a fish or school that would take them away is not let
## in. Trash is never screened out of reach; it is only ever lost to a player
## who was somewhere else.

const Z_FISH := 2
const Z_SILT := 3
const Z_GLINTS := 4
const Z_TRASH := 8
const Z_MARK := 10
const Z_HOOK := 12
const Z_PLAYER := 20

## --- the field ---------------------------------------------------------------
## Five lanes of current, farthest first. Lane 4 is the near one.
const LANES: Array[float] = [56.0, 88.0, 120.0, 152.0, 184.0]
## Where her feet are, and how far along the bank she can go.
const BANK_Y := 250.0
const BANK_X := Vector2(24.0, 456.0)
## Off-centre, so the card's centred text does not run through her.
const START := Vector2(372.0, 250.0)
## Where the hook leaves her rod and how far up the river it can go.
const ROD_TIP_Y := 214.0
const HOOK_TOP_Y := 40.0
## Gone past this and it is lost downstream.
const ESCAPE_X := 486.0
## The game drives her: the bank is a line, so up and down do nothing and a
## diagonal walks at full speed. Crisp, because aiming IS standing still in
## the right place, and a slow stop overshoots the column.
const WALK := 140.0
const ACCEL := 2400.0
const STOP := 3000.0

## --- the hook ----------------------------------------------------------------
## A miss runs to the far lip and back in about 0.7s. Late, with the current at
## 92 px/s, the lead it needs is ~7px in the near lane and ~38px in the far
## one: the far lanes are the hard ones, and they open last.
const HOOK_SPEED := 380.0
const REEL_SPEED := 720.0
## How long a hook that reached a fish hangs there before it can be reeled in.
## With the reel, a snag in the near lane costs ~1.05s against a miss's 0.7s.
const FISH_LETGO := 0.9

## --- the curve ---------------------------------------------------------------
const LAUNCH_SECONDS := 2.5
const GENTLE_SECONDS := 30.0
const GENTLE_CEILING := 0.30
## 60 in the first draft, and the river never got busy enough to end a run
## that was played well: the bots were throwing twice a second less than the
## hook allows. 30 reaches nine-tenths of the late pace a minute and a half in.
const STEEP_TAU := 30.0
## Pixels per second the river runs, at the gun and late. Late was 78; 92
## makes the far lanes' lead a fifth longer, and the lead is this game's
## skill -- it is what a late run should ask more of.
const CURRENT := Vector2(24.0, 92.0)
## Seconds between arrivals. Late, with the lines, that brings 2.1 items a
## second: more than single throws can take (1.2) and less than lines can
## (2.25), which the suite holds as arithmetic.
const SPAWN_GAP := Vector2(3.2, 0.9)
## Lanes the trash uses, nearest first.
const LANES_IN_USE := Vector2(3.0, 5.0)
## Chance an arrival is a pre-slanted line -- one throw, if led right, takes
## all of it -- and how long the line is.
const FORMATION_CHANCE := Vector2(0.10, 0.45)
const FORMATION_SIZE := Vector2(2.0, 4.0)
## Tyres: none for the first twenty seconds, then up to this share.
const HEAVY_FROM := 20.0
const HEAVY_SHARE := 0.30
## Fish alive at once, and how fast they swim. Four at most in the first
## draft, and a player who never looked at them met one only twice a minute:
## the thing to aim around was hardly ever in the way.
const FISH_COUNT := Vector2(1.0, 5.0)
const FISH_SPEED := Vector2(26.0, 58.0)
## How strongly fish are drawn to the near lanes -- the ones in every throw's
## way -- from a little at the gun to most of them late.
const FISH_NEAR_BIAS := Vector2(0.2, 0.65)
## Schools: a moving wall of fish in one lane.
const SCHOOL_FROM := 60.0
const SCHOOL_GAP := Vector2(16.0, 8.0)
const SCHOOL_RAMP := 90.0
const SCHOOL_SIZE := Vector2i(4, 6)
const SCHOOL_SPACING := 18.0
## A golden message-bottle drifts at this fraction of the current.
const GOLD_SPEED := 0.6

## --- the murk ----------------------------------------------------------------
## How clear the river is, 0 (clear) to 1 (clouded over: the run ends). In
## twelfths, so a notch is something a player can count.
const NOTCH := 1.0 / 12.0
const ESCAPE_LIGHT := 1.0
const ESCAPE_HEAVY := 2.0
## Notches cleared by each EXTRA item on one throw: a double clears a quarter
## notch, a quad three quarters, a single nothing. A single catch is keeping
## up; a line is getting ahead -- slowly. The first draft cleared a quarter
## notch for EVERY catch, and a bot that caught four in five sat in
## equilibrium for the full three minutes; half a notch per extra item did the
## same through lines alone.
const LINE_CLEAR := 0.25
const ALARM_FROM := 0.75
## How opaque the silt layer is when the river has clouded over entirely.
const SILT_ALPHA := 0.6

## --- the director ------------------------------------------------------------
## A slow human. Subtracted from every reachability answer.
const REACTION := 0.30
## The last stretch of an item's life, in seconds of throws, and how much of it
## must be clear of fish.
const LAST_STRETCH := 2.0
const LAST_STRETCH_HEAVY := 3.5
const CLEAR_FLOOR := 0.6
const CLEAR_FLOOR_HEAVY := 1.6
const SPAWN_ATTEMPTS := 8
## Items in one lane keep this far apart when placed.
const MIN_SPACING := 40.0
## Seconds an entry mark shows before an item comes on screen.
const ENTRY_WARN := 1.0
const SCHOOL_WARN := 1.5
const SAMPLE_STEP := 0.05

## --- scoring -----------------------------------------------------------------
const MULTI_LABELS := {2: "DOUBLE", 3: "TRIPLE", 4: "QUAD", 5: "CLEAN SWEEP"}
const SCORE_PER_SECOND := Vector2(4.0, 18.0)
## A good run. Endless, so this is a DURATION -- see normalised_score().
##
## Measured: 60 runs of the suite's aiming bot, twenty each at 133 / 216 /
## 300 ms with lead judgement 12% / 22% / 32%, lasted 128 / 121 / 109s on
## average (pooled mean 119, median 114). Par sits a little under them,
## because the bot plans every throw from perfect knowledge of where
## everything will be, and a person reading the river by eye does not.
const PAR_SECONDS := 110.0

const PLUME_TEXTURE := preload("res://assets/game/riverstrike/plume.png")
const HOOK_TEXTURE := preload("res://assets/game/riverstrike/hook.png")
const ROD_TEXTURE := preload("res://assets/game/riverstrike/rod.png")
const TICK_TEXTURE := preload("res://assets/game/riverstrike/lead_tick.png")
const MARKS := {
	&"trash": preload("res://assets/game/riverstrike/mark_trash.png"),
	&"heavy": preload("res://assets/game/riverstrike/mark_heavy.png"),
	&"school": preload("res://assets/game/riverstrike/mark_school.png"),
	&"fish": preload("res://assets/game/riverstrike/mark_fish.png"),
}

enum Hook { READY, OUT, SNAGGED, REEL }

@onready var _player: TopDownPlayer = $Player
@onready var _hud: HUD = $HUD
@onready var _camera: GameCamera = $Camera
@onready var _water: ScrollingTexture = $World/Water
@onready var _depth: ScrollingTexture = $World/WaterDepth
@onready var _silt: ScrollingTexture = $World/Silt
@onready var _glints: ScrollingTexture = $World/WaterGlints
@onready var _shimmer: Node2D = $World/Shimmer
@onready var _fish_root: Node2D = $Fish
@onready var _trash_root: Node2D = $Trash
@onready var _marks_root: Node2D = $Marks
@onready var _hook_root: Node2D = $Hook

## Non-zero fixes the river. Only the suite sets it, to compare two ways of
## playing on the same river.
var seed_override: int = 0
## Off stops new arrivals, fish and schools. Only the suite turns it off, to
## set up one situation by hand and look at it.
var director_on: bool = true
var _rng := RandomNumberGenerator.new()

var _intensity: float = 0.0
var _murk: float = 0.0
var _survived: float = 0.0
var _survival_score: float = 0.0
var _score: int = 0
var _ending: bool = false

var _hook: Hook = Hook.READY
var _hook_x: float = 0.0
var _hook_y: float = ROD_TIP_Y
var _snag_left: float = 0.0
var _haul: Array[Drifter] = []
var _hook_sprite: Sprite2D
var _line: Line2D
var _aim: Line2D
var _stop: Line2D
var _ticks: Array[Sprite2D] = []
var _rod: Sprite2D

var _drifters: Array[Drifter] = []
var _fishes: Array[RiverFish] = []
var _spawn_wait: float = 0.0
var _school_wait: float = 0.0
var _golden_at: float = -1.0
var _golden_live: Drifter = null
var _golden_done: bool = false

## Tallies for the results card and the suite.
var _caught: int = 0
var _heavy: int = 0
var _best_throw: int = 0
var _let_go: int = 0
var _escaped: int = 0
var _throws: int = 0
var _goldens: int = 0
var _held_spawns: int = 0
var _held_fish: int = 0
var _last_snag_at: float = -10.0


func _ready() -> void:
	if seed_override != 0:
		_rng.seed = seed_override
	else:
		_rng.randomize()
	_player.position = START
	_player.z_index = Z_PLAYER
	_player.input_enabled = false
	_player.set_facing(&"up")
	_player.freeze()
	_camera.max_zoom = 1.06
	_silt.z_index = Z_SILT
	_glints.z_index = Z_GLINTS
	_build_hook()

	_hud.reset_score(0)
	_hud.hide_lives()
	_hud.set_stamina(1.0, false)
	_refresh_meter()
	_seed_river()

	if get_tree().current_scene == self:
		finished.connect(_on_run_finished)
		await get_tree().process_frame
		var card := StrikeCard.new()
		add_child(card)
		await card.play()
		begin()


func control_hint() -> String:
	return "STICK  walk the bank      BUTTON  throw the hook"


func begin() -> void:
	super.begin()
	_golden_at = Golden.roll()
	_hud.toast("CLEAN THE RIVER", Color(0.72, 0.92, 1.0), 1.2)


## --- the curve and the launch ------------------------------------------------

static func intensity_at(seconds: float) -> float:
	return MiniGame.curve(seconds, GENTLE_SECONDS, GENTLE_CEILING, STEEP_TAU)


func launch_factor() -> float:
	return smoothstep(0.0, LAUNCH_SECONDS, elapsed)


func play_time() -> float:
	return maxf(elapsed - LAUNCH_SECONDS, 0.0)


func sequence_started() -> bool:
	return elapsed >= LAUNCH_SECONDS


## How fast the river is running now, launch included.
func current_speed() -> float:
	return lerpf(CURRENT.x, CURRENT.y, _intensity) * launch_factor()


func spawn_gap() -> float:
	return lerpf(SPAWN_GAP.x, SPAWN_GAP.y, _intensity)


func lanes_in_use() -> int:
	return int(round(lerpf(LANES_IN_USE.x, LANES_IN_USE.y, _intensity)))


## Seconds the hook takes to rise from the rod to a lane.
static func travel_to(lane: int) -> float:
	return (ROD_TIP_Y - LANES[lane]) / HOOK_SPEED


## --- the frame ---------------------------------------------------------------

func _physics_process(delta: float) -> void:
	# She walks; the game drives her, because the bank is a line.
	var direction := 0.0
	if running and not _ending:
		direction = Input.get_axis(&"move_left", &"move_right")
	var target := direction * WALK
	var rate := ACCEL if absf(direction) > 0.01 else STOP
	var vx := move_toward(_player.velocity.x, target, rate * delta)
	# The bank's ends, held here rather than by clamping after the move: she
	# stops AT the end instead of stepping past it for a frame.
	var x := _player.position.x
	vx = clampf(vx, (BANK_X.x - x) / delta, (BANK_X.y - x) / delta)
	_player.velocity = Vector2(vx, 0.0)
	if absf(_player.velocity.x) > 6.0:
		_player.set_facing(&"right" if _player.velocity.x > 0.0 else &"left")
	else:
		_player.set_facing(&"up")


func _process(delta: float) -> void:
	super._process(delta)
	_player.position = Vector2(clampf(_player.position.x, BANK_X.x, BANK_X.y), BANK_Y)
	if not running:
		_scroll_river()
		_draw_hook()
		_hide_under_lesson()
		return
	_trash_root.visible = true
	_fish_root.visible = true
	_marks_root.visible = true
	_advance(delta)
	_scroll_river()
	_tick_hook(delta)
	_move_things(delta)
	if _ending:
		_draw_hook()
		return
	_tick_escapes()
	_tick_director(delta)
	_draw_hook()
	_update_marks()
	_refresh_meter()


## The river shows through the card's backdrop, and its trash read as extra
## items on every slide -- a slide about one line of three showed five. Out of
## sight while slides are up; back for the countdown.
func _hide_under_lesson() -> void:
	var teaching := false
	for child in get_children():
		if child is StartCard and child.is_teaching():
			teaching = true
	_trash_root.visible = not teaching
	_fish_root.visible = not teaching
	_marks_root.visible = not teaching


func _advance(delta: float) -> void:
	_intensity = intensity_at(play_time())
	_camera.set_intensity(_intensity)
	if not sequence_started() or _ending:
		return
	_survived += delta
	_survival_score += lerpf(SCORE_PER_SECOND.x, SCORE_PER_SECOND.y, _intensity) * delta
	_hud.set_timer(_survived)
	_hud.set_score(_current_score())


## The water runs with the current; everything on it was spawned at the
## current's speed, so the surface and the trash keep step.
func _scroll_river() -> void:
	var speed := current_speed()
	_water.scroll = Vector2(speed, 0.0)
	_depth.scroll = Vector2(speed * 0.7, 0.0)
	_silt.scroll = Vector2(speed * 0.85, 0.0)
	_glints.scroll = Vector2(speed, 0.0)
	_shimmer.set(&"drift", Vector2(speed, 0.0))


func _move_things(delta: float) -> void:
	var factor := launch_factor()
	for item in _drifters:
		item.advance(delta, factor)
	for fish in _fishes:
		fish.advance(delta, factor)
	for i in range(_fishes.size() - 1, -1, -1):
		var fish := _fishes[i]
		if (fish.vx > 0.0 and fish.position.x > ESCAPE_X + 20.0) \
				or (fish.vx < 0.0 and fish.position.x < -40.0):
			_free_mark(fish.mark)
			fish.queue_free()
			_fishes.remove_at(i)
	if is_instance_valid(_golden_live) and not _golden_live.hauled \
			and Engine.get_process_frames() % 6 == 0:
		Golden.trail(_trash_root, _golden_live.position)


func _current_score() -> int:
	return maxi(_score + int(_survival_score), 0)


## --- the hook ----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"act"):
		throw()


## One at a time, straight up her column, fixed where she stood at the press.
## Returns whether it went, so the suite can tell a refusal from a throw.
func throw() -> bool:
	if not running or _ending or _hook != Hook.READY:
		Audio.sfx(&"tick", 0.7)
		return false
	_hook = Hook.OUT
	_hook_x = _player.position.x
	_hook_y = ROD_TIP_Y
	_haul.clear()
	_throws += 1
	Audio.sfx(&"cast", 1.3)
	return true


func is_hook_ready() -> bool:
	return _hook == Hook.READY


## Seconds until the hook is back on the rod.
func hook_busy_for() -> float:
	match _hook:
		Hook.OUT:
			return (_hook_y - HOOK_TOP_Y) / HOOK_SPEED + (ROD_TIP_Y - HOOK_TOP_Y) / REEL_SPEED
		Hook.SNAGGED:
			return _snag_left + (ROD_TIP_Y - _hook_y) / REEL_SPEED
		Hook.REEL:
			return (ROD_TIP_Y - _hook_y) / REEL_SPEED
	return 0.0


func _tick_hook(delta: float) -> void:
	match _hook:
		Hook.OUT:
			var before := _hook_y
			_hook_y = maxf(_hook_y - HOOK_SPEED * delta, HOOK_TOP_Y)
			# Swept, nearest lane first: at 6px a frame a point test would let
			# the hook jump a lane, and it must meet them in the order it rises.
			# Half-open, [now, before): a lane the hook lands exactly on is met
			# this frame and not again the next.
			for lane in range(LANES.size() - 1, -1, -1):
				var y := LANES[lane]
				if y < _hook_y or y >= before:
					continue
				if _snag_in(lane):
					return
				_take_from(lane)
			if _hook_y <= HOOK_TOP_Y:
				_hook = Hook.REEL
		Hook.SNAGGED:
			_snag_left -= delta
			if _snag_left <= 0.0:
				_hook = Hook.REEL
		Hook.REEL:
			_hook_y = minf(_hook_y + REEL_SPEED * delta, ROD_TIP_Y)
			if _hook_y >= ROD_TIP_Y:
				_land_haul()
				_hook = Hook.READY
	for i in _haul.size():
		_haul[i].position = Vector2(_hook_x, _hook_y + 6.0 + float(i) * 4.0)


## A fish in this lane, in the hook's column: the hook stops at it, unharmed.
## Inside one lane a fish beats any trash -- it is the hook's way that is
## blocked, not the trash's.
func _snag_in(lane: int) -> bool:
	for fish in _fishes:
		if fish.lane == lane and absf(fish.position.x - _hook_x) < RiverFish.HALF:
			_hook = Hook.SNAGGED
			_hook_y = LANES[lane]
			_snag_left = FISH_LETGO
			fish.startle()
			_let_go += 1
			_last_snag_at = elapsed
			Audio.sfx(&"splash", 1.6)
			_puff(Vector2(_hook_x, LANES[lane]))
			return true
	return false


func _take_from(lane: int) -> void:
	for item in _drifters:
		if item.lane != lane or item.hauled:
			continue
		if absf(item.position.x - _hook_x) >= item.catch_half():
			continue
		if item.is_heavy() and item.hits_left > 1:
			item.loosen()
			Audio.sfx(&"shake", 1.2)
			continue
		item.haul()
		_haul.append(item)
		Audio.sfx(&"step", 1.4)


## The hook home. Each catch pops its own value where it landed, multiplied by
## how many came up on the one throw. The golden bottle is celebrated and
## counted, and neither scores nor counts toward the line: the prize scores
## nothing in any game, by rule (GAME_DESIGN, "The rare golden prize").
func _land_haul() -> void:
	if _haul.is_empty():
		return
	var n := 0
	for item in _haul:
		if not item.is_golden():
			n += 1
	var at := Vector2(_hook_x, ROD_TIP_Y - 12.0)
	var trash := 0
	for item in _haul:
		if item.is_golden():
			_goldens += 1
			Golden.celebrate(self, at, _camera)
			_hud.toast("GOLDEN BOTTLE", Color(1, 0.86, 0.4), 1.6)
		else:
			trash += 1
			if item.is_heavy():
				_heavy += 1
			_score += item.value() * n
			pop(at + Vector2(0.0, -10.0 * float(trash)), item.value() * n, n)
		_drifters.erase(item)
		_free_mark(item.mark)
		item.queue_free()
	_haul.clear()
	_caught += trash
	_best_throw = maxi(_best_throw, n)
	_murk = maxf(_murk - NOTCH * LINE_CLEAR * float(maxi(n - 1, 0)), 0.0)
	if n >= 2:
		_hud.toast(MULTI_LABELS.get(n, "x%d" % n), Color(1, 0.9, 0.45), 0.9)
		_hud.set_multiplier(n)
		Audio.sfx(&"complete", 1.2 + 0.1 * float(n))
		_camera.kick(0.4 + 0.15 * float(n))
		Juice.hit_stop(self, 0.05)
	elif n == 1:
		_hud.set_multiplier(1)
		Audio.sfx(&"catch")
	_hud.set_score(_current_score())


func _build_hook() -> void:
	_rod = Sprite2D.new()
	_rod.texture = ROD_TEXTURE
	_rod.position = Vector2(9.0, -27.0)
	_rod.z_index = 1
	_player.add_child(_rod)

	var dots := Image.create(4, 1, false, Image.FORMAT_RGBA8)
	dots.set_pixel(0, 0, Color(1, 0.95, 0.75, 1))
	dots.set_pixel(1, 0, Color(1, 0.95, 0.75, 1))
	_aim = Line2D.new()
	_aim.width = 1.0
	_aim.texture = ImageTexture.create_from_image(dots)
	_aim.texture_mode = Line2D.LINE_TEXTURE_TILE
	_aim.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_aim.z_index = Z_MARK
	_hook_root.add_child(_aim)
	_stop = Line2D.new()
	_stop.width = 2.0
	_stop.default_color = Color(1, 0.4, 0.3)
	_stop.z_index = Z_MARK
	_hook_root.add_child(_stop)

	_line = Line2D.new()
	_line.width = 1.0
	_line.default_color = Color(0.92, 0.95, 1.0, 0.9)
	_line.z_index = Z_HOOK
	_hook_root.add_child(_line)
	_hook_sprite = Sprite2D.new()
	_hook_sprite.texture = HOOK_TEXTURE
	_hook_sprite.z_index = Z_HOOK
	_hook_root.add_child(_hook_sprite)

	for lane in LANES.size():
		var tick := Sprite2D.new()
		tick.texture = TICK_TEXTURE
		tick.z_index = Z_MARK
		tick.visible = false
		_hook_root.add_child(tick)
		_ticks.append(tick)


## The hook and its line; the aim line up her column, stopping at the first
## fish a throw NOW would meet; and a lead tick on each lane in use, where an
## item has to be now for a throw now to catch it.
func _draw_hook() -> void:
	var tip := _player.position + Vector2(13.0, -36.0)
	if _hook == Hook.READY:
		_hook_sprite.position = tip + Vector2(0.0, 6.0)
		_line.points = PackedVector2Array([tip, tip + Vector2(0.0, 2.0)])
	else:
		_hook_sprite.position = Vector2(_hook_x, _hook_y)
		_line.points = PackedVector2Array([tip, Vector2(_hook_x, _hook_y - 4.0)])

	var x := _player.position.x
	var stop_y := HOOK_TOP_Y
	var stop_lane := blocking_lane(x)
	if stop_lane >= 0:
		stop_y = LANES[stop_lane]
	var ready := _hook == Hook.READY and running and not _ending
	_aim.points = PackedVector2Array([Vector2(x, ROD_TIP_Y), Vector2(x, stop_y)])
	_aim.modulate.a = 0.85 if ready else 0.3
	_stop.visible = stop_lane >= 0
	_stop.points = PackedVector2Array([Vector2(x - 6.0, stop_y), Vector2(x + 6.0, stop_y)])
	_stop.modulate.a = _aim.modulate.a

	var used := lanes_in_use()
	var v := current_speed()
	for lane in LANES.size():
		var tick := _ticks[lane]
		tick.visible = running and lane >= LANES.size() - used and stop_y <= LANES[lane]
		tick.position = Vector2(x - v * travel_to(lane), LANES[lane] - 11.0)
		tick.modulate.a = 0.75 if ready else 0.25
	_hud.set_stamina(1.0 - clampf(hook_busy_for() / 1.2, 0.0, 1.0), false)


## The first lane, nearest first, in which a throw made now from column `x`
## would meet a fish. -1 for none. What the aim line's stop mark shows.
func blocking_lane(x: float) -> int:
	for lane in range(LANES.size() - 1, -1, -1):
		var t := travel_to(lane)
		for fish in _fishes:
			if fish.lane == lane and absf(fish.position.x + fish.vx * t - x) < RiverFish.HALF:
				return lane
	return -1


## --- the murk ----------------------------------------------------------------

func _tick_escapes() -> void:
	for i in range(_drifters.size() - 1, -1, -1):
		var item := _drifters[i]
		if item.hauled or item.position.x < ESCAPE_X:
			continue
		_drifters.remove_at(i)
		_free_mark(item.mark)
		if item == _golden_live:
			_golden_live = null
		var cost := 0.0
		if item.is_heavy():
			cost = ESCAPE_HEAVY
		elif not item.is_golden():
			cost = ESCAPE_LIGHT
		if cost > 0.0:
			_escaped += 1
			_murk = minf(_murk + NOTCH * cost, 1.0)
			_plume(LANES[item.lane])
			Audio.sfx(&"trash")
		item.queue_free()
	if _murk >= 1.0 - 0.0001:
		_cloud_over()


func _plume(y: float) -> void:
	var plume := Sprite2D.new()
	plume.texture = PLUME_TEXTURE
	plume.position = Vector2(_right_edge() - 12.0, y)
	plume.z_index = Z_TRASH
	add_child(plume)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(plume, "scale", Vector2(1.8, 1.8), 0.8)
	tween.tween_property(plume, "modulate:a", 0.0, 0.8)
	tween.chain().tween_callback(plume.queue_free)


func _puff(at: Vector2) -> void:
	for i in 3:
		var bubble := Sprite2D.new()
		bubble.texture = MARKS[&"fish"]
		bubble.position = at + Vector2(_rng.randf_range(-6, 6), _rng.randf_range(-4, 4))
		bubble.scale = Vector2(0.6, 0.6)
		bubble.z_index = Z_HOOK
		add_child(bubble)
		var tween := create_tween()
		tween.tween_property(bubble, "position:y", bubble.position.y - 10.0, 0.5)
		tween.parallel().tween_property(bubble, "modulate:a", 0.0, 0.5)
		tween.tween_callback(bubble.queue_free)


func _refresh_meter() -> void:
	var clear := 1.0 - _murk
	var tint := Color(0.55, 0.88, 0.95)
	if _murk > 0.5:
		tint = Color(0.95, 0.78, 0.38).lerp(Color(1.0, 0.42, 0.38),
				clampf((_murk - 0.5) / 0.4, 0.0, 1.0))
	_hud.set_meter(clear, &"clarity", tint)
	_hud.set_alarm(1.0 if _murk >= ALARM_FROM else 0.0)
	# The silt shows a notch at a time, so it says the same thing as the meter.
	_silt.modulate.a = SILT_ALPHA * ceilf(_murk / NOTCH - 0.001) * NOTCH


## --- the director ------------------------------------------------------------
##
## The promise: **no fish may escort a piece of trash off the river.** For every
## item, the last LAST_STRETCH seconds of throws that could still catch it --
## ending when its catching column passes the downstream end of the bank --
## must include at least CLEAR_FLOOR seconds not screened by a fish (a fish in
## its lane or a nearer one, in that column when the hook gets there). Arrivals
## that cannot keep it are held; fish and schools that would break it for an
## item already on the river are not let in.
##
## Instantaneous, like every director here: items and fish move in straight
## lines, so the promise only changes when something is added, and the suite
## can check it every frame by its own sums without predicting the player.

func _tick_director(delta: float) -> void:
	if not sequence_started() or not director_on:
		return
	_spawn_wait -= delta
	if _spawn_wait <= 0.0:
		if _spawn():
			_spawn_wait = spawn_gap() * _rng.randf_range(0.8, 1.2)
		else:
			_held_spawns += 1
			_spawn_wait = 0.25
	var want := int(round(lerpf(FISH_COUNT.x, FISH_COUNT.y, _intensity)))
	var tries := 0
	while _fishes.size() < want and tries < 4:
		tries += 1
		if not _add_fish():
			_held_fish += 1
	if play_time() >= SCHOOL_FROM:
		_school_wait -= delta
		if _school_wait <= 0.0:
			_school_wait = 1.0 if not _add_school() else lerpf(SCHOOL_GAP.x, SCHOOL_GAP.y,
					clampf((play_time() - SCHOOL_FROM) / SCHOOL_RAMP, 0.0, 1.0))
	if _golden_at >= 0.0 and not _golden_done and play_time() >= _golden_at:
		_add_golden()


## Where the screen starts and ends, from the camera's zoom -- it pushes in as
## the river speeds up, and a fixed line would be offscreen early and in view
## late.
func _left_edge() -> float:
	return _camera.position.x - get_viewport_rect().size.x * 0.5 / _camera.zoom.x


func _right_edge() -> float:
	return _camera.position.x + get_viewport_rect().size.x * 0.5 / _camera.zoom.x


func _pick_kind() -> Drifter.Kind:
	var heavy := 0.0
	if play_time() >= HEAVY_FROM:
		heavy = HEAVY_SHARE * _intensity
	if _rng.randf() < heavy:
		return Drifter.Kind.TYRE
	return [Drifter.Kind.BOTTLE, Drifter.Kind.CAN, Drifter.Kind.BAG][_rng.randi() % 3]


## One arrival: a single item, or a pre-slanted line that one well-led throw
## takes whole. False if nothing could be placed without breaking a promise.
func _spawn() -> bool:
	var used := lanes_in_use()
	var v := current_speed()
	var line := _rng.randf() < lerpf(FORMATION_CHANCE.x, FORMATION_CHANCE.y, _intensity)
	var size := 1
	if line:
		var longest := int(round(lerpf(FORMATION_SIZE.x, FORMATION_SIZE.y, _intensity)))
		size = clampi(_rng.randi_range(2, longest), 2, used)
	for attempt in SPAWN_ATTEMPTS:
		var nearest := LANES.size() - 1
		var farthest := LANES.size() - used
		var lanes: Array[int] = []
		if size == 1:
			lanes.append(_rng.randi_range(farthest, nearest))
		else:
			var start := _rng.randi_range(farthest + size - 1, nearest)
			for k in size:
				lanes.append(start - k)
		var kinds: Array[Drifter.Kind] = []
		for k in lanes.size():
			kinds.append(_pick_kind() if size == 1 else [Drifter.Kind.BOTTLE,
					Drifter.Kind.CAN, Drifter.Kind.BAG][_rng.randi() % 3])
		# The line is slanted so one column catches all of it: a farther lane's
		# item sits further upstream by the extra time the hook needs to reach it.
		var base := lanes[0]
		# One offscreen margin for the whole line, the widest of its kinds: a
		# margin per kind set a can 2px off a bottle's column.
		var half := 0.0
		for kind in kinds:
			half = maxf(half, Drifter.HALF[kind])
		var items: Array[Drifter] = []
		for k in lanes.size():
			var x := _left_edge() - half - v * ENTRY_WARN \
					- v * (travel_to(lanes[k]) - travel_to(base))
			items.append(Drifter.make(kinds[k], lanes[k], Vector2(x, LANES[lanes[k]]), v))
		if _placeable(items):
			for item in items:
				_add_drifter(item)
			return true
	return false


func _add_drifter(item: Drifter) -> void:
	item.z_index = Z_TRASH
	_trash_root.add_child(item)
	_drifters.append(item)
	item.mark = _make_mark(&"heavy" if item.is_heavy() else &"trash")


## Spaced from its lane's neighbours, catchable from where she is standing,
## and keeping the last-chance floor against the fish already here.
func _placeable(items: Array[Drifter]) -> bool:
	for item in items:
		for other in _drifters:
			if other.lane == item.lane and absf(other.position.x - item.position.x) < MIN_SPACING:
				return false
		if not catchable_now(item):
			return false
		if clear_last_chance(item, _fishes) < floor_for(item):
			return false
	return true


func floor_for(item: Drifter) -> float:
	return CLEAR_FLOOR_HEAVY if item.is_heavy() else CLEAR_FLOOR


func stretch_for(item: Drifter) -> float:
	return LAST_STRETCH_HEAVY if item.is_heavy() else LAST_STRETCH


## Seconds from now until the last throw that could catch `item`: when the
## column under it reaches the downstream end of the bank.
func last_throw_in(item: Drifter) -> float:
	if item.vx <= 0.0:
		return INF
	return (BANK_X.y - item.position.x) / item.vx - travel_to(item.lane)


## Where she would have to stand to catch `item` with a throw `t` seconds from now.
func column_for(item: Drifter, t: float) -> float:
	return item.position.x + item.vx * (t + travel_to(item.lane))


## Would a throw `t` seconds from now, from `column`, meet a fish before it
## reaches `lane`? `fishes` lets the director ask about fish not yet added.
static func screened(column: float, t: float, lane: int, fishes: Array) -> bool:
	for fish: RiverFish in fishes:
		if fish.lane < lane:
			continue
		var at := fish.position.x + fish.vx * (t + travel_to(fish.lane))
		if absf(at - column) < RiverFish.HALF:
			return true
	return false


## Seconds of the item's last stretch not screened by `fishes` -- exactly, not
## sampled. The item and every fish move in straight lines, so the gap between
## a fish and the item's catching column is linear in the throw time, and the
## throws a fish screens are one interval. The answer is then the same on every
## frame of the item's life, which is what lets the suite hold the director to
## it every frame with no slack for sampling.
func clear_last_chance(item: Drifter, fishes: Array) -> float:
	var end := last_throw_in(item)
	if not is_finite(end):
		return INF
	var start := end - stretch_for(item)
	# Throws whose column is still upstream of the bank cannot be made.
	start = maxf(start, (BANK_X.x - item.position.x) / item.vx - travel_to(item.lane))
	if start >= end:
		return 0.0
	var spans: Array[Vector2] = []
	for fish: RiverFish in fishes:
		if fish.lane < item.lane:
			continue
		var span := screen_span(item, fish)
		span = Vector2(maxf(span.x, start), minf(span.y, end))
		if span.y > span.x:
			spans.append(span)
	spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var covered := 0.0
	var reach := start
	for span in spans:
		if span.y <= reach:
			continue
		covered += span.y - maxf(span.x, reach)
		reach = span.y
	return (end - start) - covered


## The throw times, from now, at which `fish` is in the way of a throw at
## `item`: where |fish's x when the hook reaches its lane - the item's catching
## column| < the fish's half width. Empty is (INF, -INF).
static func screen_span(item: Drifter, fish: RiverFish) -> Vector2:
	var gap := fish.position.x + fish.vx * travel_to(fish.lane) \
			- item.position.x - item.vx * travel_to(item.lane)
	var slope := fish.vx - item.vx
	if absf(slope) < 0.0001:
		return Vector2(-INF, INF) if absf(gap) < RiverFish.HALF else Vector2(INF, -INF)
	var a := (-RiverFish.HALF - gap) / slope
	var b := (RiverFish.HALF - gap) / slope
	return Vector2(minf(a, b), maxf(a, b))


## Can she still catch it from where she stands: walk under its column by the
## time of a throw no sooner than her reaction and the hook allow, before its
## last chance, with no fish in the way.
func catchable_now(item: Drifter) -> bool:
	var end := last_throw_in(item)
	var t := maxf(REACTION, hook_busy_for())
	while t <= end:
		var column := column_for(item, t)
		if column >= BANK_X.x and column <= BANK_X.y \
				and absf(column - _player.position.x) / WALK <= t \
				and not screened(column, t, item.lane, _fishes):
			return true
		t += SAMPLE_STEP
	return false


## Would adding `incoming` take any item below its floor (or, for one placed
## without the check -- the golden -- below where it already is)?
func _keeps_floors(incoming: Array) -> bool:
	var with_them: Array = _fishes.duplicate()
	with_them.append_array(incoming)
	for item in _drifters:
		if item.hauled:
			continue
		var before := clear_last_chance(item, _fishes)
		var after := clear_last_chance(item, with_them)
		if after < minf(before, floor_for(item)) - 0.0001:
			return false
	return true


func _fish_lane() -> int:
	var used := lanes_in_use()
	var bias := lerpf(FISH_NEAR_BIAS.x, FISH_NEAR_BIAS.y, _intensity)
	if _rng.randf() < bias:
		return LANES.size() - 1 - _rng.randi_range(0, 1)
	return _rng.randi_range(LANES.size() - used, LANES.size() - 1)


func _add_fish() -> bool:
	var lane := _fish_lane()
	var speed := lerpf(FISH_SPEED.x, FISH_SPEED.y, _intensity) * _rng.randf_range(0.85, 1.15)
	var upstream := _rng.randf() < 0.5
	var x := _left_edge() - 20.0 - speed * ENTRY_WARN if not upstream \
			else _right_edge() + 20.0 + speed * ENTRY_WARN
	var fish := RiverFish.make(lane, Vector2(x, LANES[lane]), -speed if upstream else speed)
	if not _keeps_floors([fish]):
		fish.free()
		return false
	_add_fish_node(fish, &"fish")
	return true


## A moving wall in one lane. Admitted on the same promise as one fish.
func _add_school() -> bool:
	var lane := _fish_lane()
	var speed := lerpf(FISH_SPEED.x, FISH_SPEED.y, _intensity) * 0.8
	var upstream := _rng.randf() < 0.5
	var count := _rng.randi_range(SCHOOL_SIZE.x, SCHOOL_SIZE.y)
	var school: Array = []
	for k in count:
		var lead := 20.0 + speed * SCHOOL_WARN + float(k) * SCHOOL_SPACING
		var x := _left_edge() - lead if not upstream else _right_edge() + lead
		school.append(RiverFish.make(lane, Vector2(x, LANES[lane]), -speed if upstream else speed))
	if not _keeps_floors(school):
		for fish in school:
			fish.free()
		_held_fish += 1
		return false
	for k in school.size():
		_add_fish_node(school[k], &"school" if k == 0 else &"")
	return true


func _add_fish_node(fish: RiverFish, mark: StringName) -> void:
	fish.z_index = Z_FISH
	_fish_root.add_child(fish)
	_fishes.append(fish)
	if mark != &"":
		fish.mark = _make_mark(mark)


## The prize: a message in a bottle, slow, in the nearest lane with no fish in
## it -- and it waits if there is none.
func _add_golden() -> void:
	for lane in range(LANES.size() - 1, -1, -1):
		var clear := true
		for fish in _fishes:
			if fish.lane == lane:
				clear = false
		if not clear:
			continue
		var v := current_speed() * GOLD_SPEED
		var item := Drifter.make(Drifter.Kind.GOLD, lane,
				Vector2(_left_edge() - 16.0 - v * ENTRY_WARN, LANES[lane]), v)
		_add_drifter(item)
		_golden_live = item
		_golden_done = true
		_hud.toast("SOMETHING BRIGHT", Color(1, 0.9, 0.5), 1.1)
		Audio.sfx(&"chime", 0.8)
		return


## --- telegraphs --------------------------------------------------------------

func _make_mark(kind: StringName) -> Sprite2D:
	var mark := Sprite2D.new()
	mark.texture = MARKS[kind]
	mark.z_index = Z_MARK
	mark.visible = false
	_marks_root.add_child(mark)
	return mark


func _free_mark(mark: Sprite2D) -> void:
	if mark != null and is_instance_valid(mark):
		mark.queue_free()


## An entry mark sits at the edge an item or a fish will come in from, for as
## long as it is still offscreen and due within its warning.
func _update_marks() -> void:
	var left := _left_edge()
	var right := _right_edge()
	for item in _drifters:
		if item.mark == null or not is_instance_valid(item.mark):
			continue
		var off := item.position.x < left - item.catch_half() * 0.5
		item.mark.visible = off and not item.hauled
		item.mark.position = Vector2(left + 8.0, LANES[item.lane])
	for fish in _fishes:
		if fish.mark == null or not is_instance_valid(fish.mark):
			continue
		var off := fish.position.x < left - 8.0 if fish.vx > 0.0 else fish.position.x > right + 8.0
		fish.mark.visible = off
		fish.mark.position = Vector2(left + 8.0 if fish.vx > 0.0 else right - 8.0, LANES[fish.lane])
		fish.mark.flip_h = fish.vx < 0.0


## --- the river at the gun ----------------------------------------------------

## Two light items already drifting in the near lanes, so there is something
## to catch within seconds of GO -- an empty river filling up is a slow start.
func _seed_river() -> void:
	for spec in [[4, 200.0], [3, 260.0]]:
		var item := Drifter.make(Drifter.Kind.BOTTLE if spec[0] == 4 else Drifter.Kind.CAN,
				spec[0], Vector2(spec[1], LANES[spec[0]]), CURRENT.x)
		_add_drifter(item)


## --- the end -----------------------------------------------------------------

func _cloud_over() -> void:
	if _ending:
		return
	_ending = true
	_murk = 1.0
	_refresh_meter()
	_hud.set_multiplier(1)
	_hud.toast("THE RIVER CLOUDS OVER", Color(1, 0.55, 0.45), 1.6)
	Audio.sfx(&"complete", 0.6)
	_camera.kick(1.0)
	_player.freeze()
	await Wait.on(self, 1.3)
	if is_finished():
		return
	var total := _current_score()
	_hud.set_score(total)
	finish(total, {
		"goldens": _goldens,
		"trash": _caught,
		"heavy": _heavy,
		"best_throw": _best_throw,
		"let_go": _let_go,
		"escaped": _escaped,
		"survived": int(_survived),
		"held_spawns": _held_spawns,
		"held_fish": _held_fish,
	})


func normalised_score(_raw: int) -> int:
	return normalised_from_duration(_survived, PAR_SECONDS)


func _on_run_finished(result: MiniGameResult) -> void:
	var best := Save.best(id)
	var best_rank := Save.best_normalised(id)
	Save.submit(id, result.score, result.normalised,
			int(result.stats.get("goldens", 0)))
	var card := RunCard.new()
	add_child(card)
	var shown_at := Time.get_ticks_msec()
	card.replay.connect(func() -> void:
		StartCard.note_idle(Time.get_ticks_msec() - shown_at)
		Loader.reload())
	var held := int(result.stats.get("survived", 0))
	card.show_run("RIVERSTRIKE", result.score, [
		["kept clear", "%d:%02d" % [held / 60, held % 60]],
		["trash", "%d" % int(result.stats.get("trash", 0))],
		["best throw", "x%d" % maxi(int(result.stats.get("best_throw", 0)), 1)],
		["fish let go", "%d" % int(result.stats.get("let_go", 0))],
	] + _golden_row(result), best, result.normalised, best_rank)


func _golden_row(result: MiniGameResult) -> Array:
	var count := int(result.stats.get("goldens", 0))
	if count <= 0:
		return []
	return [["GOLDEN", "x%d" % count, Color(1, 0.86, 0.4)]]
