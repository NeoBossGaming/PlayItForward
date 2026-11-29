extends MiniGame
## Riverleap -- ride an endless river for as long as you can hold on.
##
## There is no far bank any more. The river never ends: it just gets angrier,
## and the run is over when it has taken all five of your lives. Score comes
## from chimes and from how long you lasted, and the per-second rate climbs
## with the danger, so the last thirty seconds of a good run are worth more
## than the first two minutes.
##
## **This breaks the cabinet's no-fail-state rule on purpose** (design doc #1),
## because without a way to lose there is nothing for a good player to chase.
## The compromise is the shape of the difficulty curve: the first minute is
## gentle enough that a stranger who has not worked out the controls still gets
## a real go for their credit, and only then does it turn steep.
##
## Three things to read, and they want three different reactions:
##   * a pad shaking  -- hop off it
##   * a log          -- jump; it passes underneath you
##   * a heron diving -- jumping will not save you, get out of the lane
##
## See docs/GAME_DESIGN.md #6.

const LANES := 5
const LANE_X: Array[float] = [106.0, 173.0, 240.0, 307.0, 374.0]
## Two thirds of the way down a 270-tall screen, and lower than it was. The
## river upstream of the player is the only place a hazard can be seen coming,
## so moving the row down buys reaction time -- a hornet at top airspeed is now
## on screen about 0.53s before it strikes rather than 0.44s. It costs the late
## game nothing, which is what makes it the cheapest kind of forgiveness.
##
## Anything that needs this number must READ it. It used to be copied into six
## other places, and a test carrying its own copy would have gone on passing
## while measuring a row the game no longer used.
const ROW_Y := 206.0

## --- the difficulty curve ----------------------------------------------------
##
## One number, `_intensity`, drives the current, the pads and the hazards. It
## is shaped to the decision above: shallow for the first minute, then steep,
## approaching but never reaching 1.
##
##   t=30s -> 0.15   t=60s -> 0.30   t=120s -> 0.64   t=180s -> 0.82
##
## Beginner 45-60s, a decent player 2-3 minutes, an expert longer.
## Stretched twice now. The shape is right -- shallow, then steep, approaching
## but never reaching 1 -- but it arrived too fast: a beginner got about 90
## seconds. Both numbers here lengthen the climb WITHOUT touching the ceiling,
## so the late game is exactly as nasty and simply takes longer to reach.
##
## That is the whole reason this is one curve rather than a dozen tuned
## constants: the shake interval, the telegraph, how many pads go at once and
## every hazard clock all read it, so stretching it eases all of them together
## and keeps their relationship intact.
## Stretched again, after "the difficulty curve is too steep". Measuring it
## properly for the first time showed the river was never especially LETHAL --
## a 216ms bot survived the whole 150s cap and a 300ms stranger lasted 108s,
## against 49s in Acorn Storm. What was wrong was the ramp: the pace, the
## shake interval and both hazards all climb together, so the middle of a run
## turned frantic long before it needed to.
##
## The ceiling is untouched. The same late game is still there; it now takes
## roughly a minute longer to arrive.
const GENTLE_SECONDS := 100.0
const GENTLE_CEILING := 0.30
const STEEP_TAU := 215.0

## The shore's speed. The opening is now THREE TIMES what it was last round
## (68) and six times the original crossing's 34: a river that is already
## trying to kill you when the game starts, rather than one that works up to
## it. 480 is close to the readable ceiling at this resolution -- past about
## 500 px/s the water strobes rather than flows, since nearest-neighbour
## sampling at 3x screen scale cannot show a tile moving ten pixels a frame.
const CURRENT_START := 204.0
const CURRENT_END := 480.0

## The river does not start at speed, it gets up to it. Three seconds from a
## standstill to CURRENT_START, because being dropped straight into 204 px/s on
## frame one reads as the game starting mid-sentence -- there is no sense of
## being taken by the current, only of already being in it.
##
## smoothstep rather than a straight ramp: a linear climb arrives at cruise
## with a corner on it, which is visible. This eases out of rest and settles
## into speed, which is what accelerating looks like.
const LAUNCH_SECONDS := 3.0

## Every scrolling layer is a fraction of the current, so the whole scene is
## one parallax stack driven by one number. Different speeds in the SAME
## direction is the oldest depth cue in 2D and it is what this scene never
## had: distance behind, the surface you float on in the middle, the shore
## you are passing at full speed.
const LAYER_SPEEDS := {
	"World/TreelineLeft": 0.35,
	"World/TreelineRight": 0.35,
	"World/WaterDepth": 0.38,
	"World/Water": 0.45,
	"World/WaterGlints": 0.60,
	"World/RiverLitter": 0.50,
	"World/Streaks": 1.25,
	"World/BankLeft": 1.0,
	"World/BankEdgeLeft": 1.0,
	"World/BankPropsLeft": 1.0,
	"World/BankRight": 1.0,
	"World/BankEdgeRight": 1.0,
	"World/BankPropsRight": 1.0,
}
const HOP_TIME := 0.26
## A jump that goes nowhere. Slightly longer than a hop so the hang time is
## usable as a dodge, which is the only reason it exists.
const JUMP_TIME := 0.32
## A short beat after landing before another hop can start, so the river cannot
## be crossed by drumming the stick. Small on purpose -- it should read as
## weight, not as the controls being sticky.
const HOP_COOLDOWN := 0.10
## The arc has to be tall enough to read as a jump in the quarter-second it
## lasts. At 11 it was a slide with a shadow.
const HOP_HEIGHT := 18.0
const INPUT_BUFFER := 0.16

## --- fatigue -----------------------------------------------------------------
## Mashing the button used to be nearly a shield. A jump keeps her airborne for
## JUMP_TIME, a hornet only hits a player on the pad, and the input buffer
## honours a press made mid-air -- so drumming the button kept her off the pad
## 76% of the time, and alternating hops 72%. The jump exists to answer ONE
## hornet; held down it answered all of them.
##
## So each jump tires her legs and standing on a pad rests them. Below
## FATIGUE_FREE nothing changes at all: riverleap_test.gd runs the skilled bots
## through whole runs and asserts they never get there, because the point is to
## make mashing stop paying, not to tax a player who jumps when a hornet comes.
## Past it the jump gets lower and shorter and the beat before the next one
## lengthens, until at full fatigue a mashed jump is in the air about a quarter
## of the time. It never locks out: a tired jump is still a jump, because a
## button that does nothing while a hornet comes down reads as the game
## cheating rather than as being tired.
const FATIGUE_JUMP := 0.24
## A quarter of a jump. Hops cannot carry the weight, because busy honest play
## is hop-heavy: late in a run the skilled bots make eight hops in five seconds
## as pads go one after another, which is close to the rate of someone
## hammering left-right. Anything that taxed that would tax real play. Mashing
## hops is also a weak shield where mashing jumps was a strong one -- it lands
## her on a pad in one lane or the other half the time, and sinking pads and
## herons do not care how often she jumps.
const FATIGUE_HOP := 0.06
## Per second, while she is not in the air.
const FATIGUE_RECOVER := 0.45
## The free allowance. It has to cover what a careful player really does in a
## busy moment -- traced from the skilled bots' peaks, that is a jump, a second
## jump 0.4s later because the first went early, sometimes a third when two
## hornets come down one lane back to back, and a run of hops while pads go at
## once. Three quick jumps come to about 0.63, and a full suite run once
## measured 0.65 against an allowance of 0.6. Mashing is a different order of
## thing (2.4 jumps a second, barely touching the pad) and runs straight
## through 0.7 in under two seconds.
const FATIGUE_FREE := 0.7
## At full fatigue: the hang time and arc shrink to this fraction ...
const TIRED_HANG := 0.5
## ... and the beat after landing grows to this.
const TIRED_COOLDOWN := 0.45
## Seconds after the last hop before the character turns back upstream.
const FACE_UPSTREAM_AFTER := 0.5
const RECOVERY_TIME := 1.4
## How long a sunken pad stays gone. It was a flat 2.2s, which meant the row
## had a hole in it for the same stretch whether the river was ambling or
## tearing along -- and late on, with three pads going at once, that is most of
## the row missing most of the time.
##
## It now starts quicker and keeps getting quicker as the pace rises, with the
## gain shrinking until it stops mattering: fast improvement early, then a
## plateau. Exponential decay toward a floor gives exactly that shape, and
## unlike an actual logarithm it cannot run away toward zero.
##
##   intensity 0.0 -> 1.50s    0.3 -> 1.04s    0.6 -> 0.83s    1.0 -> 0.71s
##
## approaching REGEN_FLOOR without ever reaching it.
const REGEN_START := 1.5
const REGEN_FLOOR := 0.65
const REGEN_K := 2.6

## Pads, as continuous functions of intensity rather than three fixed bands.
const SHAKE_INTERVAL := Vector2(2.6, 0.40)
const SHAKE_TELEGRAPH := Vector2(1.15, 0.30)
const SHAKE_AT_ONCE := Vector2(1.0, 3.0)

## How often the pad going under is the one the player is standing on, at full
## intensity. It used to be whatever uniform chance five lanes gave it, which
## meant the river never really came for YOU -- most of a run was watching
## other pads sink somewhere else. By the end two sinks in three are now
## yours, so you are almost always being moved, while the rest of the row
## still goes often enough that the field stays alive around you.
##
## Ramped from the uniform share rather than toward a fixed number, so the
## opening is not merely close to unweighted but exactly it.
const OWN_LANE_SHARE := 0.66

## The least warning the player's OWN pad may give before it goes.
##
## SHAKE_TELEGRAPH bottoms out at 0.30s, which is fine for a pad across the
## row -- that is information, and you act on it at leisure. Under your own
## feet it is an eviction notice, and 0.30s does not cover a human reaction
## plus the 0.26s the hop itself takes. Uniform selection hid this, because
## your own pad came up one time in five; at two in three it would be the
## whole game, and an unreactable one.
const OWN_TELEGRAPH_FLOOR := 0.60

## --- hazards -----------------------------------------------------------------
##
## Both arrive late enough that the opening is purely pad-hopping: long enough
## to learn that jump moves you and jump-with-a-direction moves you sideways,
## before anything is thrown at you.
const HORNET_FROM_SECONDS := 35.0
const HORNET_INTERVAL := Vector2(4.5, 1.1)
## A hornet's airspeed, which has nothing to do with the river's. It flies, so
## it has no reason to care how fast the water is moving -- and tying it to the
## current was a real problem rather than a tidiness one: at 480 px/s a
## river-borne hazard arrives in about a third of a second, which is less
## warning than a person can act on. Decoupled, the warning stays inside human
## reaction time however fast the river gets.
## Capped at 360 because the suite measures the warning and rejected 420: at
## that airspeed it crosses the screen in 0.38s, under the 0.40s reaction
## floor. Being slower than the late river is correct rather than a
## compromise -- it is flying over the water, not being carried by it, so it
## should read as holding its own line while the current tears past beneath.
const HORNET_SPEED := Vector2(240.0, 360.0)
## Far enough above the row to be seen and read before it arrives. At the
## fastest this is still ~0.55s of approach.
const HORNET_FROM_Y := -60.0

## --- meeting a hazard for the first time -------------------------------------
##
## There are two different questions about a threat and they need two different
## guarantees, which is why this exists alongside the reaction floor the suite
## enforces and is NOT redundant with it:
##
##   "can this be dodged?"  -- the 0.40s floor. About a threat you already know.
##   "can this be learned?" -- this ramp. About the first one you ever see.
##
## A hornet on its debut used to fly at ~261 px/s, roughly 0.67s on screen.
## That clears the floor comfortably and is still far too quick the first time,
## because the clock does not start when the hazard appears -- it starts when
## you work out what it is.
##
## So each hazard eases in from ITS OWN debut rather than from the global
## curve: the first ones are slow and arrive alone, and they reach their real
## pace over the following stretch, by which point they are no longer new.
const HORNET_DEBUT_SPEED := 150.0       ## ~1.16s on screen, against 0.67s
const HORNET_DEBUT_SPACING := 1.7       ## first ones arrive this much further apart
const HORNET_RAMP_SECONDS := 40.0

const HERON_FROM_SECONDS := 100.0
const HERON_INTERVAL := Vector2(5.5, 2.4)
const HERON_TELEGRAPH := Vector2(0.95, 0.50)
## The heron's first dives get a longer ring than the curve would give them.
## This one matters more than the hornet's, not less: jumping does not save you
## from a dive, so the ring IS the dodge -- and the shortest warning in the
## game currently lands on the dive you have least idea how to read.
const HERON_DEBUT_TELEGRAPH := 1.45
const HERON_RAMP_SECONDS := 40.0

## --- lives -------------------------------------------------------------------
##
## Tracked in halves. A hazard takes a whole life; going in the water takes
## half, which keeps the original forgiveness for the mistake beginners make
## constantly and reserves the real cost for the things you are dodging.
## --- draw order --------------------------------------------------------------
##
## The whole reason both hazards fly is that this ordering can then simply BE
## the rule, rather than something to manage around a log ploughing through
## the lily pads. Jump and you pass over the hornet, so you are drawn over it.
## Stay down and it passes over you, so it is drawn over you -- which is also
## what hitting you looks like.
const Z_PLAYER := 20
const Z_HAZARD := 25        ## matches the Hazards node in the scene
const Z_PLAYER_AIRBORNE := 30

const MAX_LIFE_HALVES := 10
const DAMAGE_HAZARD := 2
const DAMAGE_WATER := 1
## Seconds of mercy after taking a hit, so one log cannot cost three lives.
const INVULNERABLE_TIME := 1.1

## A wake is the thing that makes an object holding its screen position read
## as moving THROUGH the water rather than anchored in it. The pads and the
## player keep their place on screen, so without this the river slides past
## them and they look moored. Spawn rate and reach both rise with the current.
const WAKE_INTERVAL := 0.16
const WAKE_LIFE := 0.5

## --- wind --------------------------------------------------------------------
##
## The river tells you how fast you are going, but it is below you and the eye
## treats it as ground. Wind is the cue that works at the front of the frame:
## streaks tearing past IN THE AIR, between the camera and everything else.
##
## They arrive in gusts rather than continuously. A constant stream becomes
## wallpaper within seconds -- the eye adapts and stops reading it as speed at
## all -- where a gust that builds and passes keeps re-announcing it, and gives
## the camera something to punch against.
const GUST_INTERVAL := Vector2(2.2, 0.55)
const GUST_STREAKS := Vector2(5.0, 16.0)
const GUST_LIFE := 0.42

const CHIME_INTERVAL := 2.5
const SCORE_CHIME := 80
const SCORE_SPLASH := -150
## Survival pays per second, and the rate climbs with the danger. This is what
## gives a skilled player something to chase: the tail of a long run is worth
## far more than its opening.
const SCORE_PER_SECOND := Vector2(20.0, 85.0)
## Chimes collected back to back without a splash multiply. Going in the water
## therefore costs twice: the points, and the chain you were building.
const CHIME_CHAIN_STEP := 3
const CHIME_CHAIN_MAX := 5

@onready var _player: TopDownPlayer = $Player
@onready var _hud: HUD = $HUD
@onready var _leaves_root: Node2D = $Leaves
@onready var _chimes_root: Node2D = $Chimes
@onready var _hazards_root: Node2D = $Hazards

@onready var _camera: GameCamera = $Camera
@onready var _streaks: ScrollingProps = $World/Streaks

var _leaves: Array[RiverLeaf] = []
var _lane: int = 2
## 0 at the start, approaching 1. Everything difficulty- or speed-linked reads
## this and nothing else.
var _intensity: float = 0.0

var _hopping: bool = false
var _airborne: bool = false
var _in_water: bool = false
var _ending: bool = false
var _life_halves: int = MAX_LIFE_HALVES
## Seconds of play at which this run's golden chime appears, or -1 for a run
## that does not contain one. See src/core/golden.gd.
var _golden_at: float = -1.0
var _goldens: int = 0
var _invulnerable: float = 0.0
var _survived: float = 0.0
var _survival_score: float = 0.0
var _buffered_direction: int = 0
var _buffer_timer: float = 0.0
var _recovery_timer: float = 0.0

var _shake_timer: float = 0.0
var _chime_timer: float = 0.0
var _wake_timer: float = 0.0
var _hornet_timer: float = 0.0
var _heron_timer: float = 0.0
var _hazards: Array[RiverHazard] = []
## Which hazards this run has already introduced. Per run, not per process:
## a new player on the next credit deserves the same prompt.
var _taught: Dictionary = {}

var _chimes: int = 0
var _dodged: int = 0
var _splashes: int = 0
var _chain: int = 0
var _best_chain: int = 0
var _score: int = 0
var _hop_cooldown: float = 0.0
var _idle_facing_timer: float = 0.0
## 0 fresh, 1 spent. See FATIGUE_JUMP.
var _fatigue: float = 0.0

var _leaf_scene := preload("res://src/minigames/wind_leaf/leaf.tscn")
var _hazard_scene := preload("res://src/minigames/wind_leaf/hazard.tscn")
var _wake_texture := preload("res://assets/game/decor/foam.png")
var _wake_root: Node2D
var _wind_root: Node2D
var _gust_timer: float = 0.0
var _streak_texture := preload("res://assets/game/decor/streak.png")
var _chime_texture := preload("res://assets/game/wind_leaf/chime.png")
var _golden_texture := preload("res://assets/game/wind_leaf/chime_gold.png")


func _ready() -> void:
	for lane in LANES:
		var leaf: RiverLeaf = _leaf_scene.instantiate()
		leaf.lane = lane
		# A fifth of a cycle apart, so the bob reads as one swell crossing the
		# river rather than five pads on their own timers.
		leaf.wave_phase = float(lane) * TAU / float(LANES)
		leaf.position = Vector2(LANE_X[lane], ROW_Y)
		leaf.sank.connect(_on_leaf_sank)
		_leaves_root.add_child(leaf)
		_leaves.append(leaf)

	_player.freeze()
	_player.position = Vector2(LANE_X[_lane], ROW_Y)
	_player.set_facing(&"up")
	_player.z_index = Z_PLAYER

	_hud.reset_score(0)
	_hud.hide_meter()
	_hud.set_lives(_life_halves, MAX_LIFE_HALVES)

	# No shell in front of it for now, so the game starts itself and loops on
	# its own -- but only when it really is the scene being played. The soak
	# test instances it as a child and drives begin() itself, and must not get
	# a run card or a scene reload out of the bargain.
	if get_tree().current_scene == self:
		finished.connect(_on_run_finished)
		await get_tree().process_frame
		# The controls, then 3-2-1. Nothing moves until this returns -- the
		# river only scrolls once `running` is set, so the water sits still
		# behind the card while the shimmer and the glints carry on, which is
		# calm water rather than a frozen screenshot and sets up the launch.
		var card := RiverCard.new()
		add_child(card)
		await card.play()
		begin()


func begin() -> void:
	super.begin()
	_hud.toast("HOLD ON", Color(0.8, 0.95, 1.0), 1.4)
	_golden_at = Golden.roll()
	_hornet_timer = HORNET_FROM_SECONDS
	_heron_timer = HERON_FROM_SECONDS
	# Without this the director fires on its very first tick after the launch,
	# so the river comes up to speed and a pad is already going under. A beat
	# of calm water first is what makes the launch read as a beginning.
	_shake_timer = SHAKE_INTERVAL.x * 0.5


func _process(delta: float) -> void:
	super._process(delta)
	if not running:
		return

	_advance_river(delta)
	_tick_fatigue(delta)
	_tick_buffer(delta)
	_tick_director(delta)
	_tick_hazards(delta)
	_tick_chimes(delta)
	_tick_golden(delta)
	_tick_recovery(delta)
	_tick_aim(delta)
	_tick_facing(delta)
	_tick_sympathy()
	_tick_wakes(delta)
	_tick_wind(delta)
	_tick_survival(delta)
	_check_footing()


## One button. Pressed alone it jumps on the spot, which is how you let a log
## pass underneath; pressed while leaning on the stick it carries you to the
## next pad. A direction on its own no longer does anything -- moving costs two
## inputs now, which is most of why this is harder than it was.
func _unhandled_input(event: InputEvent) -> void:
	if not running or _in_water or _ending:
		return
	if not event.is_action_pressed(&"act"):
		return
	var direction := 0
	if Input.is_action_pressed(&"move_left"):
		direction -= 1
	if Input.is_action_pressed(&"move_right"):
		direction += 1
	_queue_hop(direction)


# --- river -------------------------------------------------------------------

## Shallow for the first minute, then steep, approaching but never reaching 1.
## Written out rather than tabled because it is the single number the whole
## game's difficulty hangs off, and it should be readable in one glance.
static func intensity_at(seconds: float) -> float:
	return MiniGame.curve(seconds, GENTLE_SECONDS, GENTLE_CEILING, STEEP_TAU)


func _advance_river(_delta: float) -> void:
	if _ending:
		return
	_intensity = intensity_at(play_time())

	# One current, every layer a fraction of it. Nothing in the scene sets its
	# own speed any more -- two scrollers disagreeing is how the grass ended up
	# crawling backwards past the trees standing on it.
	var speed := current_speed()
	for path in LAYER_SPEEDS:
		var layer := get_node_or_null(NodePath(path))
		if layer != null:
			layer.scroll = Vector2(0.0, speed * float(LAYER_SPEEDS[path]))

	# Streaks stretch and multiply with the current. More of them, longer,
	# and moving faster is three cues for the price of one.
	var rush := _intensity
	# Weighted toward the banks: peripheral motion is where speed is read, and
	# the middle of the river is where the player is reading pads.
	for streak: Node2D in _streaks.get_children():
		var edge := clampf(absf(streak.position.x - 240.0) / 160.0, 0.0, 1.0)
		streak.scale = Vector2(lerpf(0.55, 1.9, rush) * lerpf(0.65, 1.25, edge), 1.0)
		streak.modulate.a = lerpf(0.10, 0.55, rush) * lerpf(0.55, 1.0, edge)

	_camera.set_intensity(rush)

	# The swell quickens with the river.
	var swell := lerpf(1.8, 3.4, rush)
	for leaf in _leaves:
		leaf.wave_speed = swell


## What the river is doing right now: the speed the curve asks for, scaled by
## how far into the launch we are.
##
## Kept separate from cruise_speed() on purpose. The two are different
## questions -- "how fast is the water moving" versus "where is the difficulty
## curve" -- and the soak suite asks the second one of a game whose clock has
## barely started, so folding the launch into one function would make the curve
## unmeasurable.
## Seconds a sunken pad stays gone, falling toward REGEN_FLOOR as the river
## speeds up. See the constants for the shape.
func regen_delay() -> float:
	return REGEN_FLOOR + (REGEN_START - REGEN_FLOOR) * exp(-REGEN_K * _intensity)


func current_speed() -> float:
	return cruise_speed() * launch_factor()


## The speed the difficulty curve asks for, ignoring the launch.
func cruise_speed() -> float:
	return lerpf(CURRENT_START, CURRENT_END, _intensity)


## 0 at the gun, 1 once the river is up to speed.
func launch_factor() -> float:
	return smoothstep(0.0, LAUNCH_SECONDS, elapsed)


## Seconds of actual play, which is not the same as seconds since begin().
## Nothing is thrown at the player while the river is still getting up to
## speed, so the difficulty curve and every hazard's debut clock measure from
## the moment the game really starts -- otherwise the "gentle first minute" is
## a gentle fifty-seven seconds.
func play_time() -> float:
	return maxf(elapsed - LAUNCH_SECONDS, 0.0)


## True once the river is up to speed and the game proper has begun. Until
## then the pads, the hazards, the chimes and the wind all stand down.
##
## This is not only about feel. Chimes drift at a fraction of the current, so
## one spawned at the gun visibly HANGS at the top of the screen until the
## water catches up with it.
func sequence_started() -> bool:
	return elapsed >= LAUNCH_SECONDS


## --- lives and the end ------------------------------------------------------

func _tick_survival(delta: float) -> void:
	if _ending:
		return
	_survived += delta
	_invulnerable = maxf(_invulnerable - delta, 0.0)
	# The rate climbs with the danger, so a long run's tail is where the score
	# actually comes from.
	_survival_score += lerpf(SCORE_PER_SECOND.x, SCORE_PER_SECOND.y,
			_intensity) * delta
	_refresh_score()
	_hud.set_timer(_survived)


## `halves` is 1 for going in the water, 2 for being hit. Returns true if it
## landed -- during the mercy window after a hit it does not.
func _take_damage(halves: int, reason: String) -> bool:
	if _ending or _invulnerable > 0.0:
		return false
	_life_halves = maxi(_life_halves - halves, 0)
	_invulnerable = INVULNERABLE_TIME
	_hud.set_lives(_life_halves, MAX_LIFE_HALVES)
	_hud.set_alarm(1.0 if _life_halves <= 2 else 0.0)
	_camera.kick(1.0 if halves >= DAMAGE_HAZARD else 0.6)
	if halves >= DAMAGE_HAZARD:
		Audio.sfx(&"hit")
	Juice.flash(_player.anim, Color(1, 0.5, 0.5), 0.22)

	var lost := _chain
	_chain = 0
	pop_on_player(SCORE_SPLASH, reason if lost < CHIME_CHAIN_STEP else "CHAIN LOST")
	_refresh_score()

	if _life_halves <= 0:
		_end_run()
	return true


## The river never runs out, so this is the only way a run ends.
func _end_run() -> void:
	if _ending:
		return
	_ending = true
	_hud.toast("THE RIVER TAKES YOU", Color(1, 0.55, 0.45), 1.6)
	Audio.sfx(&"complete", 0.6)
	_player.freeze()
	await Wait.on(self, 1.3)
	if _finished:
		return
	var total := _score + int(_survival_score)
	_hud.set_score(maxi(total, 0))
	finish(total, {
		"goldens": _goldens,
		"chimes": _chimes,
		"splashes": _splashes,
		"chain": _best_chain,
		"survived": int(_survived),
		"dodged": _dodged,
	})


## Stands in for the shell while it is parked: results, then straight back in.
## How long you lasted leads, because in an endless game that is the thing you
## are actually competing on and the number you will try to beat next credit.
## Endless, so the comparable number is how long you lasted. Two and a half
## minutes is a good run on the measured curve; see docs/GAME_DESIGN.md.
const PAR_SECONDS := 150.0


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
		# A cabinet runs all day. If the results card sat here long enough,
		# the last player has walked off and whoever presses now probably
		# needs the controls explained -- see StartCard.note_idle().
		StartCard.note_idle(Time.get_ticks_msec() - shown_at)
		get_tree().reload_current_scene())
	var held := int(result.stats.get("survived", 0))
	card.show_run("RIVERLEAP", result.score, [
		["held on", "%d:%02d" % [held / 60, held % 60]],
		["chimes", "%d" % int(result.stats.get("chimes", 0))],
		["best chain", "x%d" % maxi(int(result.stats.get("chain", 0)), 1)],
		["dodged", "%d" % int(result.stats.get("dodged", 0))],
		["splashes", "%d" % int(result.stats.get("splashes", 0))],
	] + _golden_row(result), best, result.normalised, best_rank)


## Only shown when there is one, because a row reading "golden 0" on every
## ordinary run would turn the rare thing into a thing you are missing.
func _golden_row(result: MiniGameResult) -> Array:
	var count := int(result.stats.get("goldens", 0))
	if count <= 0:
		return []
	return [["GOLDEN", "x%d" % count, Color(1, 0.86, 0.4)]]


# --- hopping -----------------------------------------------------------------

func _queue_hop(direction: int) -> void:
	_buffered_direction = direction
	_buffer_timer = INPUT_BUFFER
	if not _hopping:
		_consume_buffer()


func _tick_buffer(delta: float) -> void:
	_hop_cooldown = maxf(_hop_cooldown - delta, 0.0)
	if _buffer_timer <= 0.0:
		return
	_buffer_timer -= delta
	if not _hopping:
		_consume_buffer()


func _consume_buffer() -> void:
	# _unhandled_input already refuses to act in the water, but the buffer
	# drains from _process, so a press in the 0.16s before falling used to fire
	# anyway and lift the player straight back out. That made drowning optional
	# as long as you were holding a direction.
	if _in_water or _ending or _hop_cooldown > 0.0:
		return
	if _buffer_timer <= 0.0:
		return
	var direction := _buffered_direction
	_buffered_direction = 0
	_buffer_timer = 0.0

	# A jump with no direction, or into the bank, goes straight up. It still
	# gets you off the water for a moment, which is the point of it.
	var target := _lane + direction
	if direction == 0 or target < 0 or target >= LANES:
		_jump_in_place()
		return
	_hop_to(target)


## --- fatigue -----------------------------------------------------------------

## How tired her legs are past the free allowance: 0 until FATIGUE_FREE, 1 at
## full fatigue. Everything fatigue does reads this one number.
func tiredness() -> float:
	return clampf((_fatigue - FATIGUE_FREE) / (1.0 - FATIGUE_FREE), 0.0, 1.0)


## Legs rest whenever she is not in the air -- on a pad or in the water.
func _tick_fatigue(delta: float) -> void:
	if not _airborne:
		_fatigue = maxf(_fatigue - FATIGUE_RECOVER * delta, 0.0)
	# No bar. Fatigue is a just-in-case against mashing, not a resource to
	# manage -- Neo: "keep the fatigue thingy hidden, that's just a just in
	# case". An honest player never reaches the point where it does anything,
	# so a meter would only teach them to worry about something that is not
	# there. A masher finds out from the jump itself, which visibly shrinks.


func _tire(amount: float) -> void:
	_fatigue = minf(_fatigue + amount, 1.0)


## The jump's length and arc, scaled by how tired she is. The arc shrinking is
## the cue as much as the bar is: a jump that visibly barely leaves the pad is
## what being tired looks like.
func _tired_factor() -> float:
	return lerpf(1.0, TIRED_HANG, tiredness())


## Straight up and down. The only reason this exists is the hang time: a log
## passes underneath you, and nothing else in the game gives you that.
func _jump_in_place() -> void:
	# Read before tiring her, so the jump that crosses the line is still a
	# full one and the change starts on the next.
	var hang := _tired_factor()
	_tire(FATIGUE_JUMP)
	_hopping = true
	_set_airborne(true)
	_idle_facing_timer = FACE_UPSTREAM_AFTER
	Audio.sfx(&"hop", randf_range(1.15, 1.3))
	_player.start_jump(0)

	var from := _player.position
	var tween := create_tween()
	tween.tween_method(
		func(t: float) -> void:
			_player.position = from + Vector2(0, -sin(t * PI) * HOP_HEIGHT * 1.15 * hang)
			_player.set_jump_progress(t, 0),
		0.0, 1.0, JUMP_TIME * hang)
	tween.tween_callback(_on_hop_landed)


func _hop_to(target_lane: int) -> void:
	# A hop keeps its length -- it is travel, and a shorter one would only land
	# her sooner -- but its arc drops with the rest of her.
	var lift := _tired_factor()
	_tire(FATIGUE_HOP)
	var direction := 1 if target_lane > _lane else -1
	_player.set_facing(&"left" if direction < 0 else &"right")
	_hopping = true
	_set_airborne(true)
	_lane = target_lane
	_idle_facing_timer = FACE_UPSTREAM_AFTER
	Audio.sfx(&"hop", randf_range(0.95, 1.1))

	# The arc is this game's; the pose is the player controller's, so any game
	# that jumps gets the same weight out of it.
	_player.start_jump(direction)

	var from := _player.position
	var to := Vector2(LANE_X[target_lane], ROW_Y)
	var tween := create_tween()
	tween.tween_method(
		func(t: float) -> void:
			_player.position = from.lerp(to, t) + Vector2(0, -sin(t * PI) * HOP_HEIGHT * lift)
			_player.set_jump_progress(t, direction),
		0.0, 1.0, HOP_TIME)
	tween.tween_callback(_on_hop_landed)


## Being off the ground is two facts at once: hazards can pass under you, and
## you are drawn above them. Keeping them in one function means they can never
## disagree -- a player drawn over a hornet that still hit them would read as
## the game cheating.
func _set_airborne(value: bool) -> void:
	_airborne = value
	_player.z_index = Z_PLAYER_AIRBORNE if value else Z_PLAYER


func _on_hop_landed() -> void:
	_hopping = false
	_set_airborne(false)
	_hop_cooldown = lerpf(HOP_COOLDOWN, TIRED_COOLDOWN, tiredness())
	_player.land()
	_camera.kick(0.28)
	_check_footing()


## Ride the pad you are standing on. A pad thrashing under a character standing
## perfectly still reads as two unrelated objects sharing a screen, and it robs
## the shake of exactly the urgency it exists to create.
##
## Deliberately written to `anim.position` -- the sprite's offset inside the
## player -- and never to the player's own position, which the hop tween and
## the recovery bob both drive. Two things writing one property is how a hop
## ends up landing somewhere nobody asked for.
func _tick_sympathy() -> void:
	if _in_water or _ending:
		return
	if _hopping or _airborne:
		_player.anim.position = Vector2.ZERO
		return
	var pad := _leaves[_lane]
	var amount := pad.shake_amount()
	if amount <= 0.0:
		# Afloat, the pad bobs on the swell -- three pixels up and down, one
		# and a half side to side -- and she is standing on it, so she rides
		# exactly that. Left still, the pad moved under a girl hanging in the
		# air above it; Neo: "the player should follow the subtle movement of
		# the pads too".
		_player.anim.position = pad.float_offset()
		return
	# Her own footing, not a copy of the pad's motion: smaller, and lagging it,
	# because she is being moved BY the thing rather than moving with it.
	var t := Time.get_ticks_msec() / 1000.0
	# Down by the same third as the pad itself, or she out-wobbles the thing
	# she is standing on.
	_player.anim.position = Vector2(
		sin(t * 36.0) * 0.73 * amount,
		sin(t * 23.0 + 0.9) * 0.43 * amount)


## Point the stick and the character looks that way, whether or not you then
## press the button. Since the controls changed, a direction on its own does
## nothing mechanically -- which left the character staring upstream while the
## player was clearly asking to go left, and made the controls feel unhooked
## from the character even though they were working.
func _tick_aim(_delta: float) -> void:
	if _hopping or _in_water or _ending:
		return
	var axis := Input.get_axis(&"move_left", &"move_right")
	if is_zero_approx(axis):
		return
	_player.set_facing(&"left" if axis < 0.0 else &"right")
	# Hold them facing that way while the stick is held, then let the usual
	# beat pass before they turn back upstream.
	_idle_facing_timer = FACE_UPSTREAM_AFTER


## Left after a hop, the character stays side-on indefinitely, which reads as
## the player having stopped paying attention to the far bank. A beat after the
## last hop they turn back upstream, which is where they are actually going.
func _tick_facing(delta: float) -> void:
	if _hopping or _in_water or _ending:
		return
	if _idle_facing_timer <= 0.0:
		return
	_idle_facing_timer -= delta
	if _idle_facing_timer <= 0.0:
		_player.set_facing(&"up")


## The player is only ever unsupported for the instant a leaf goes out from
## under them, or when they land where a leaf used to be.
func _check_footing() -> void:
	if _in_water or _hopping or _ending or not running:
		return
	if not _leaves[_lane].is_standable():
		_fall_in()


func _fall_in() -> void:
	_in_water = true
	_player.anim.position = Vector2.ZERO
	_splashes += 1
	_recovery_timer = RECOVERY_TIME
	# Anything queued is void the moment you are in the water.
	_buffered_direction = 0
	_buffer_timer = 0.0
	Audio.sfx(&"splash")
	if not _take_damage(DAMAGE_WATER, "SPLASH"):
		# Inside the mercy window after a hit: still a splash, still costs the
		# points, just not another slice of the health bar.
		_chain = 0
		_refresh_score()
		pop_on_player(SCORE_SPLASH, "SPLASH")
	_player.cancel_jump()
	_player.anim.modulate = Color(0.7, 0.85, 1.0, 0.85)
	_player.anim.play(&"idle_down")


## Thrown off the pad and into the river. `push` is which way the hit came
## from, so the player is flung away from it rather than in a fixed direction.
func _knock_into_water(push: float) -> void:
	if _in_water or _ending:
		return
	var away := -1.0 if push > 0.0 else 1.0
	_hopping = false
	_set_airborne(false)
	_player.cancel_jump()
	# Any hop in flight would fight the knockback and put the player neatly
	# back on a pad, which would read as the hit not having landed.
	_buffered_direction = 0
	_buffer_timer = 0.0

	var from := _player.position
	var to := from + Vector2(away * 26.0, 14.0)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(_player, "position", to, 0.22) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(_player.anim, "rotation", away * 1.1, 0.22)
	tween.chain().tween_callback(func() -> void:
		_player.anim.rotation = 0.0
		if not _ending:
			_fall_in())


func _tick_recovery(delta: float) -> void:
	if not _in_water:
		return
	# Bobbing in the current while a leaf comes back around.
	_player.position.y = ROW_Y + sin(Time.get_ticks_msec() / 160.0) * 2.0
	_recovery_timer -= delta
	if _recovery_timer > 0.0:
		return

	var rescue := _nearest_safe_lane(_lane)
	if rescue < 0:
		# Nothing safe yet -- keep bobbing and try again next frame.
		_recovery_timer = 0.15
		return

	_in_water = false
	_lane = rescue
	_player.anim.modulate = Color.WHITE
	_player.set_facing(&"up")
	Audio.sfx(&"hop", 0.8)
	create_tween().tween_property(_player, "position",
			Vector2(LANE_X[rescue], ROW_Y), 0.3).set_trans(Tween.TRANS_SINE)


func _nearest_safe_lane(from_lane: int) -> int:
	if _leaves[from_lane].is_safe():
		return from_lane
	for distance in range(1, LANES):
		for direction in [-1, 1]:
			var lane: int = from_lane + direction * distance
			if lane >= 0 and lane < LANES and _leaves[lane].is_safe():
				return lane
	return -1


# --- hazards -----------------------------------------------------------------

func _tick_hazards(delta: float) -> void:
	if _ending or not sequence_started():
		return

	_hornet_timer -= delta
	if play_time() >= HORNET_FROM_SECONDS and _hornet_timer <= 0.0:
		# Stretched while they are still new, so the first few arrive one at a
		# time. A stream of them is impossible to learn from however slow each
		# one is.
		_hornet_timer = lerpf(HORNET_INTERVAL.x, HORNET_INTERVAL.y, _intensity) \
				* lerpf(HORNET_DEBUT_SPACING, 1.0,
						_debut(HORNET_FROM_SECONDS, HORNET_RAMP_SECONDS)) \
				* randf_range(0.8, 1.2)
		_spawn_hornet()

	_heron_timer -= delta
	if play_time() >= HERON_FROM_SECONDS and _heron_timer <= 0.0:
		_heron_timer = lerpf(HERON_INTERVAL.x, HERON_INTERVAL.y, _intensity) \
				* lerpf(HORNET_DEBUT_SPACING, 1.0,
						_debut(HERON_FROM_SECONDS, HERON_RAMP_SECONDS)) \
				* randf_range(0.8, 1.2)
		_spawn_heron()

	for hazard in _hazards.duplicate():
		if not is_instance_valid(hazard):
			_hazards.erase(hazard)
			continue
		if not hazard.is_striking():
			continue
		hazard.mark_resolved()
		if hazard.lane != _lane:
			_dodged += 1
			continue
		# A hornet passes under a jump. A dive does not -- that is the whole
		# reason the two exist, and why one button has two meanings.
		if hazard.is_dodgeable_by_jumping() and _airborne:
			_dodged += 1
			Audio.sfx(&"hop", 1.4)
			continue
		_take_damage(DAMAGE_HAZARD,
				"HORNET" if hazard.kind == RiverHazard.Kind.HORNET else "HERON")
		# Being hit throws you off the pad. It is the expensive mistake, so it
		# should look like one: you do not simply lose a life standing still,
		# you go in the water as well. The splash itself is free -- the mercy
		# window means _fall_in cannot charge a second time for the same hit.
		_knock_into_water(hazard.position.x - _player.position.x)


## Riverleap's oldest guarantee is that the director never corners you. There
## are two directors placing things now -- pads and hazards -- and each one
## checking the rule on its own is not enough: a heron on one lane plus two
## pads shaking on the others leaves the player choosing between drowning and
## being hit. So both ask the same question, and this is it.
##
## A lane is available if the pad holds AND nothing is diving on it. A log does
## NOT disqualify a lane: a lane with a log sweeping down it is still somewhere
## you can stand, because you can jump a log. That is the entire reason jumping
## in place is a verb.
func _lane_available(lane: int) -> bool:
	if lane < 0 or lane >= LANES:
		return false
	return _leaves[lane].is_safe() and not _lane_dived_on(lane)


## Only the hazards that jumping does not save you from take a lane away.
func _lane_dived_on(lane: int) -> bool:
	for hazard in _hazards:
		if is_instance_valid(hazard) and hazard.lane == lane \
				and not hazard.is_dodgeable_by_jumping():
			return true
	return false


## Any hazard at all, jumpable or not. This one exists to stop two hazards
## stacking in a single lane, which reads as one unfair hazard rather than two
## fair ones.
func _lane_threatened(lane: int) -> bool:
	for hazard in _hazards:
		if is_instance_valid(hazard) and hazard.lane == lane:
			return true
	return false


## 0 the moment this hazard first appears in a run, 1 once it is no longer new.
func _debut(from_seconds: float, over: float) -> float:
	return clampf((play_time() - from_seconds) / maxf(over, 0.01), 0.0, 1.0)


func _spawn_hazard(kind: RiverHazard.Kind, lane: int) -> void:
	var hazard: RiverHazard = _hazard_scene.instantiate()
	hazard.kind = kind
	hazard.lane = lane
	hazard.row_y = ROW_Y
	hazard.speed = lerpf(HORNET_DEBUT_SPEED,
			lerpf(HORNET_SPEED.x, HORNET_SPEED.y, _intensity),
			_debut(HORNET_FROM_SECONDS, HORNET_RAMP_SECONDS))
	hazard.telegraph = lerpf(HERON_DEBUT_TELEGRAPH,
			lerpf(HERON_TELEGRAPH.x, HERON_TELEGRAPH.y, _intensity),
			_debut(HERON_FROM_SECONDS, HERON_RAMP_SECONDS))
	hazard.position = Vector2(LANE_X[lane],
			HORNET_FROM_Y if kind == RiverHazard.Kind.HORNET else ROW_Y)
	hazard.spent.connect(func(h: RiverHazard) -> void: _hazards.erase(h))
	_hazards_root.add_child(hazard)
	_hazards.append(hazard)


func _spawn_hornet() -> void:
	var lane := _pick_hazard_lane(true)
	if lane < 0:
		return
	_spawn_hazard(RiverHazard.Kind.HORNET, lane)
	_teach_once(&"hornet", "hornet -- JUMP it")


func _spawn_heron() -> void:
	var lane := _pick_hazard_lane(false)
	if lane < 0:
		return
	_spawn_hazard(RiverHazard.Kind.HERON, lane)
	_teach_once(&"heron", "heron -- jumping will not help, MOVE")


## The one moment a hazard can actually be taught: when the player first meets
## it. The opening card cannot do this -- hornets arrive 35s in and herons
## 100s in, long after anything it said would be remembered.
##
## Shown on the small bottom line rather than as a centre toast, because this
## fires at the exact instant the player needs to be looking at the river.
func _teach_once(key: StringName, text: String) -> void:
	if _taught.has(key):
		return
	_taught[key] = true
	_hud.prompt(text)
	await Wait.on(self, 2.6)
	if is_instance_valid(_hud):
		_hud.clear_prompt()


## `dodgeable` is the whole of the difference between the two hazards here.
##
## A log may go anywhere unoccupied, the player's own lane included: it is
## always fair, because jumping clears it. A dive takes its lane away from
## everyone, so it is only allowed if the player is still left with a lane they
## can reach in one hop and actually stand on -- wherever the dive goes, not
## just when it goes on top of them. Getting that wrong is how the game becomes
## unwinnable by luck, which is worse than it being hard.
func _pick_hazard_lane(dodgeable: bool) -> int:
	var options: Array[int] = []
	for lane in LANES:
		options.append(lane)
	options.shuffle()
	for lane in options:
		if _lane_threatened(lane):
			continue
		if dodgeable:
			return lane
		var escapes := 0
		for neighbour in [_lane - 1, _lane, _lane + 1]:
			if neighbour == lane:
				continue
			if _lane_available(neighbour):
				escapes += 1
		if escapes > 0:
			return lane
	return -1


# --- the director ------------------------------------------------------------

func _tick_director(delta: float) -> void:
	if _ending or not sequence_started():
		return
	_shake_timer -= delta
	if _shake_timer > 0.0:
		return

	_shake_timer = lerpf(SHAKE_INTERVAL.x, SHAKE_INTERVAL.y, _intensity) \
			* randf_range(0.85, 1.15)
	var telegraph := lerpf(SHAKE_TELEGRAPH.x, SHAKE_TELEGRAPH.y, _intensity)
	var ceiling := int(round(lerpf(SHAKE_AT_ONCE.x, SHAKE_AT_ONCE.y, _intensity)))

	for i in randi_range(1, maxi(ceiling, 1)):
		var lane := _pick_shake_lane()
		if lane < 0:
			return
		# Your own pad always gives you time to leave it. See
		# OWN_TELEGRAPH_FLOOR.
		var warning := telegraph
		if lane == _lane:
			warning = maxf(warning, OWN_TELEGRAPH_FLOOR)
		_leaves[lane].start_shake(warning, regen_delay())


## Picks a leaf to shake without ever cornering the player: after this leaf
## starts shaking, at least one lane they can reach in one hop must still be
## safe. Without this rule the game becomes unwinnable by luck alone.
##
## Among the lanes that pass that test, the player's own is increasingly the
## one chosen -- see OWN_LANE_SHARE. The eligibility rule is untouched by the
## weighting: a lane the player could not escape from is never a candidate in
## the first place, so making their own lane likelier cannot make it unfair,
## only relentless.
func _pick_shake_lane() -> int:
	var candidates: Array[int] = []
	for lane in LANES:
		if _leaves[lane].state != RiverLeaf.State.STABLE:
			continue
		if _leaves_escape_route(lane):
			candidates.append(lane)
	if candidates.is_empty():
		return -1

	if _lane in candidates:
		# Starts at exactly the uniform share and climbs, so the opening is
		# the draw this replaced rather than an approximation of it.
		var own := lerpf(1.0 / float(candidates.size()), OWN_LANE_SHARE, _intensity)
		if randf() < own:
			return _lane
		var others := candidates.duplicate()
		others.erase(_lane)
		if not others.is_empty():
			return others[randi() % others.size()]
	return candidates[randi() % candidates.size()]


## Asks _lane_available rather than is_safe, so a lane a heron has claimed does
## not count as an escape. Checking only the pad is how the two directors used
## to corner the player between them.
func _leaves_escape_route(shaking_lane: int) -> bool:
	for offset: int in [-1, 0, 1]:
		var lane := _lane + offset
		if lane == shaking_lane:
			continue
		if _lane_available(lane):
			return true
	return false


func _on_leaf_sank(lane: int) -> void:
	if lane == _lane and not _in_water and not _hopping and not _ending:
		_fall_in()


# --- chimes ------------------------------------------------------------------

func _tick_chimes(delta: float) -> void:
	# Existing chimes keep drifting whatever happens; only new ones wait.
	if not _ending and sequence_started():
		_chime_timer -= delta
		if _chime_timer <= 0.0:
			# Up to twice as often by the end of the crossing.
			var rate := lerpf(1.0, 0.5, _intensity)
			_chime_timer = CHIME_INTERVAL * rate * randf_range(0.8, 1.3)
			_spawn_chime()

	for chime: Sprite2D in _chimes_root.get_children():
		if chime.has_meta(&"collected"):
			continue
		chime.position.y += _chime_speed() * delta
		chime.rotation = sin(chime.position.y / 18.0) * 0.3
		if chime.has_meta(&"golden"):
			# Seen before it is reached, not only after it is caught.
			chime.scale = Vector2.ONE * (1.0 + sin(elapsed * 9.0) * 0.11)
			if randf() < 0.35:
				Golden.trail(_chimes_root, chime.position)
		if chime.position.y > 300.0:
			chime.queue_free()
		elif not _in_water and chime.position.distance_to(_player.position) < 18.0:
			_collect(chime)


## Foam shed behind every pad and behind the player, streaming downstream and
## fading. Cheap -- a handful alive at once -- and it is what tells the eye
## that these things are travelling rather than moored in a river sliding past.
func _tick_wakes(delta: float) -> void:
	if _ending:
		return
	var rush := _rush()
	_wake_timer -= delta
	if _wake_timer > 0.0:
		return
	_wake_timer = WAKE_INTERVAL / lerpf(1.0, 2.1, rush)

	if _wake_root == null or not is_instance_valid(_wake_root):
		_wake_root = Node2D.new()
		_wake_root.name = "Wakes"
		_wake_root.z_index = 3
		add_child(_wake_root)

	for leaf in _leaves:
		if leaf.is_standable():
			_shed_wake(leaf.position + Vector2(randf_range(-14.0, 14.0), 20.0), rush, 0.5)
	if not _in_water:
		_shed_wake(_player.position + Vector2(randf_range(-5.0, 5.0), 4.0), rush, 0.85)


func _shed_wake(at: Vector2, rush: float, strength: float) -> void:
	var wake := Sprite2D.new()
	wake.texture = _wake_texture
	wake.position = at
	wake.scale = Vector2(lerpf(0.5, 1.1, rush), 0.8)
	wake.modulate = Color(1, 1, 1, 0.42 * strength)
	_wake_root.add_child(wake)

	# A wake is the pad moving through water. During the launch there is barely
	# any movement to leave one.
	var travel := lerpf(22.0, 54.0, rush) * launch_factor()
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(wake, "position:y", at.y + travel, WAKE_LIFE)
	tween.tween_property(wake, "modulate:a", 0.0, WAKE_LIFE)
	tween.tween_property(wake, "scale:x", wake.scale.x * 1.6, WAKE_LIFE)
	tween.chain().tween_callback(wake.queue_free)


## A gust: a handful of streaks torn across the frame at once, in front of
## everything, with the camera pushing in as it passes. Built on the same
## spawn-a-sprite-and-tween pattern as the wake, which is cheap and already
## proven in this scene.
func _tick_wind(delta: float) -> void:
	if _ending or not sequence_started():
		return
	_gust_timer -= delta
	if _gust_timer > 0.0:
		return
	_gust_timer = lerpf(GUST_INTERVAL.x, GUST_INTERVAL.y, _intensity) \
			* randf_range(0.7, 1.3)

	if _wind_root == null or not is_instance_valid(_wind_root):
		_wind_root = Node2D.new()
		_wind_root.name = "Wind"
		# In front of the player and the hazards: this is air between the
		# camera and the scene, and it only reads as that if it occludes.
		_wind_root.z_index = 40
		add_child(_wind_root)

	var count := int(lerpf(GUST_STREAKS.x, GUST_STREAKS.y, _intensity))
	# A gust blows one way at a time, so they shear together rather than
	# crossing each other, which reads as snow.
	var shear := randf_range(-0.5, 0.5)
	for i in count:
		_shed_gust(shear, float(i) / float(maxi(count, 1)))
	_camera.gust(lerpf(0.25, 0.75, _intensity))
	Audio.sfx(&"shake", randf_range(0.35, 0.5))


func _shed_gust(shear: float, stagger: float) -> void:
	var streak := Sprite2D.new()
	streak.texture = _streak_texture
	streak.position = Vector2(randf_range(-20.0, 500.0), randf_range(-30.0, 300.0))
	# Long, thin and nearly transparent. Anything solid enough to look at is
	# something the player tries to read as a hazard.
	streak.rotation = PI * 0.5 + shear
	streak.scale = Vector2(lerpf(1.4, 3.6, _intensity), 0.7)
	streak.modulate = Color(0.88, 0.95, 1.0, 0.0)
	_wind_root.add_child(streak)

	var travel := Vector2(sin(shear), cos(shear)) * lerpf(180.0, 460.0, _intensity)
	var tween := create_tween()
	tween.tween_interval(stagger * GUST_LIFE * 0.5)
	tween.set_parallel(true)
	tween.tween_property(streak, "modulate:a", randf_range(0.25, 0.5), GUST_LIFE * 0.3)
	tween.tween_property(streak, "position", streak.position + travel, GUST_LIFE)
	tween.chain().tween_property(streak, "modulate:a", 0.0, GUST_LIFE * 0.4)
	tween.chain().tween_callback(streak.queue_free)


## 0 at the start of the crossing, 1 at the end. Everything speed-linked reads
## this rather than recomputing the lerp.
func _rush() -> float:
	return clampf(_intensity, 0.0, 1.0)


## Chimes drift with the river, a shade faster than the surface so they still
## close on the player rather than hanging alongside.
func _chime_speed() -> float:
	return current_speed() * 0.85


func _spawn_chime(golden: bool = false) -> void:
	var chime := Sprite2D.new()
	chime.texture = _golden_texture if golden else _chime_texture
	# The 16px art is nearly invisible against moving water at this resolution.
	# Drawn at the size it appears, like the pads. Both chimes were 2x once --
	# the only things in the river besides the pads whose pixels were twice
	# the size of everyone else's.
	chime.scale = Vector2.ONE
	chime.position = Vector2(LANE_X[randi() % LANES], -16.0)
	if golden:
		chime.set_meta(&"golden", true)
		chime.z_index = 2
	_chimes_root.add_child(chime)


## The rare one, once per run at most. It rides the river exactly like any
## other chime -- same lane, same drift, same collection radius -- so it is
## caught the way everything else is and the only thing that differs is what
## it is worth and how hard it is to miss seeing.
func _tick_golden(delta: float) -> void:
	if _golden_at < 0.0 or _ending or not sequence_started():
		return
	if play_time() < _golden_at:
		return
	_golden_at = -1.0
	_spawn_chime(true)
	_hud.toast("SOMETHING BRIGHT", Color(1, 0.9, 0.5), 1.1)


func _collect(chime: Sprite2D) -> void:
	if chime.has_meta(&"golden"):
		_collect_golden(chime)
		return
	_chimes += 1
	_chain += 1
	_best_chain = maxi(_best_chain, _chain)
	var multiplier := chain_multiplier()
	_score += SCORE_CHIME * multiplier
	_refresh_score()

	Audio.sfx(&"chime", 1.0 + 0.08 * multiplier)
	# The number rises off the chime itself, so it is obvious what scored.
	pop(chime.position, SCORE_CHIME * multiplier, multiplier)

	var pop := create_tween()
	pop.tween_property(chime, "scale", Vector2(1.6, 1.6), 0.12)
	pop.parallel().tween_property(chime, "modulate:a", 0.0, 0.12)
	pop.tween_callback(chime.queue_free)
	chime.set_meta(&"collected", true)


## The prize. Deliberately scores nothing: what it is for has not been decided
## yet, and quietly making it worth points would be deciding.
func _collect_golden(chime: Sprite2D) -> void:
	_goldens += 1
	chime.set_meta(&"collected", true)
	chime.queue_free()
	Golden.celebrate(self, chime.position, _camera)
	_hud.toast("GOLDEN CHIME", Color(1, 0.86, 0.4), 1.6)


## 1 to CHIME_CHAIN_MAX, stepping up every CHIME_CHAIN_STEP chimes.
func chain_multiplier() -> int:
	return clampi(1 + _chain / CHIME_CHAIN_STEP, 1, CHIME_CHAIN_MAX)


func _refresh_score() -> void:
	_score = maxi(_score, 0)
	_hud.set_score(maxi(_score + _splashes * SCORE_SPLASH, 0))
	_hud.set_multiplier(chain_multiplier())
