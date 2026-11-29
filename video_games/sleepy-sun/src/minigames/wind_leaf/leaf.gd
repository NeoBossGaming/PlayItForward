class_name RiverLeaf
extends Node2D
## One lily pad in Riverleap.
##
## The shake is the whole game: it is the only warning the player gets, so it
## has to be unmistakable at a glance from across a room. Hence a rotation
## wobble AND a colour shift AND a widening ripple -- three redundant cues, so
## it still reads on a scuffed cabinet screen or to a colourblind player.

signal sank(lane: int)

enum State { STABLE, SHAKING, SINKING, GONE, RISING }

const SINK_TIME := 0.30
const RISE_TIME := 0.45

@export var lane: int = 0

## Where this pad sits in the swell. Set from the lane so the five pads bob in
## sequence and the eye reads one wave crossing the river, rather than five
## pads twitching on their own timers -- which is what a random phase gave.
var wave_phase: float = 0.0
## Radians per second of that swell. The game raises it with the current.
var wave_speed: float = 2.0

@onready var _sprite: AnimatedSprite2D = $Sprite
@onready var _ripple: Sprite2D = $Ripple

var state: State = State.STABLE
var _timer: float = 0.0
var _duration: float = 0.0
var _shake_seed: float = 0.0
var _respawn_delay: float = 2.2


## How much faster the float cycle runs while the pad is about to go under.
## The animation speeding up is a fourth warning cue alongside the wobble, the
## colour shift and the ripple -- redundant on purpose, because this is the
## only thing the game ever asks the player to read in a hurry.
const SHAKE_ANIM_SCALE := 3.2
## The pad's art is drawn at the size it appears: 64x52 at scale 1. It was
## 32x26 at scale 2, which made the pads the one thing in three games drawn
## with pixels twice the size of everyone else's. Every scale below is
## relative to this, so the shake, sink and rise keep their proportions.
const DRAWN_SCALE := 1.0
## How small a pad gets as it goes under, as a fraction of DRAWN_SCALE.
const SUNK_SCALE := 0.6


## How far through the swell this pad has ridden, in radians. See
## _ride_the_swell().
var _swell: float = 0.0


func _ready() -> void:
	_shake_seed = randf() * TAU
	_ripple.modulate.a = 0.0
	_sprite.scale = Vector2.ONE * DRAWN_SCALE
	# Pads all drawing the same frame at the same instant reads as one object
	# repeated five times; an offset start reads as five pads.
	_sprite.play(&"float")
	_sprite.frame = randi() % 4


func _process(delta: float) -> void:
	_timer += delta
	match state:
		State.SHAKING:
			_process_shaking(delta)
		State.SINKING:
			_process_sinking()
		State.GONE:
			if _timer >= _respawn_delay:
				_begin_rising()
		State.RISING:
			_process_rising()
		State.STABLE:
			_swell += delta * wave_speed
			_ride_the_swell()


## A pad afloat is never still. Vertical bob, a little sway and a slow roll,
## all on one phase -- so when the five lanes are given phases a fifth of a
## cycle apart, the swell visibly travels across the river.
func _ride_the_swell() -> void:
	# Accumulated in game time. It was wave_phase + wall clock x wave_speed,
	# which ran at full speed through the debug slow-motion and jumped every
	# time the game raised wave_speed -- a jump proportional to how long the
	# process had been running, since the clock was multiplied by the change.
	var t := wave_phase + _swell
	_sprite.position.y = sin(t) * 3.0
	_sprite.position.x = sin(t * 0.5) * 1.4
	_sprite.rotation = sin(t + 0.6) * 0.05


## Where the swell has carried the pad's art right now, so whoever is standing
## on it can ride the same few pixels. Zero once it is doing anything but
## floating -- the shake has its own, deliberately different, sympathy.
func float_offset() -> Vector2:
	return _sprite.position if state == State.STABLE else Vector2.ZERO


## The pad coming apart under you. This is the only thing the game ever asks
## the player to read in a hurry, so it is deliberately over-played: the old
## version topped out at about 15 degrees of roll and four pixels of sway,
## which read as a loose floor tile rather than as something being taken by the
## river.
##
## The vertical judder is the addition that changes its character. Without it
## the pad only ever moved side to side, and side-to-side is what *rattling*
## looks like; a thing being pulled under moves down as well, and fights it.
func _process_shaking(delta: float) -> void:
	var progress := clampf(_timer / _duration, 0.0, 1.0)
	# Wobble accelerates as the leaf runs out of time.
	var intensity := lerpf(0.6, 3.1, progress)
	# A third of what this was. The previous pass reached about 30 degrees of
	# roll, which Neo called too much, and he is right -- at that amplitude the
	# pad stops reading as a pad and becomes a visual effect.
	#
	# This lands slightly BELOW the version he called too weak two rounds ago,
	# and that is deliberate rather than an oversight: the shake no longer has
	# to carry the warning on its own. The vertical judder, the scale dip, the
	# warmer red and the wider ripple are all newer than that version and all
	# still here. If it ever reads too subtle, raise these three numbers --
	# do not quietly re-add amplitude somewhere else.
	_sprite.rotation = sin(_timer * 30.0 + _shake_seed) * 0.057 * intensity
	_sprite.position.x = sin(_timer * 38.0) * 1.03 * intensity
	# Detuned against the sway so the two never lock into a tidy circle, and
	# biased downward -- it is being dragged under, not bounced.
	_sprite.position.y = sin(_timer * 25.0 + 1.3) * 0.63 * intensity \
			+ progress * 0.53
	# Dipping and recovering, losing the fight by degrees.
	var dip := 1.0 - 0.03 * progress * (0.5 + 0.5 * sin(_timer * 21.0))
	_sprite.scale = Vector2.ONE * DRAWN_SCALE * dip
	# Red above 1.0 on purpose. modulate MULTIPLIES, and the pad is green -- so
	# a tint of (1.0, 0.4, 0.3) cannot make it red, it can only make it dark
	# olive. Pushing the red channel past 1 actually lifts what little red the
	# pad has, so it goes warm rather than merely dim. "Shifts toward red" is
	# one of the four warning cues and it should be true.
	_sprite.modulate = Color(1, 1, 1).lerp(Color(1.45, 0.45, 0.34), progress)

	_ripple.modulate.a = 0.3 + 0.6 * progress
	_ripple.scale = Vector2.ONE * lerpf(1.4, 3.4, progress)
	_ripple.rotation += delta * 2.0
	_sprite.speed_scale = lerpf(1.0, SHAKE_ANIM_SCALE, progress)

	if progress >= 1.0:
		_begin_sinking()


## How hard this pad is shaking right now, 0 when it is not. The player reads
## this to sway with it -- a pad thrashing under a character standing perfectly
## still reads as two unrelated objects sharing a screen.
func shake_amount() -> float:
	if state != State.SHAKING:
		return 0.0
	return clampf(_timer / _duration, 0.0, 1.0)


func _process_sinking() -> void:
	var progress := clampf(_timer / SINK_TIME, 0.0, 1.0)
	if _sprite.animation != &"sink":
		_sprite.speed_scale = 1.0
		_sprite.play(&"sink")
	_sprite.scale = Vector2.ONE * DRAWN_SCALE * lerpf(1.0, SUNK_SCALE, progress)
	_sprite.modulate.a = 1.0 - progress
	_ripple.modulate.a = (1.0 - progress) * 0.5
	if progress >= 1.0:
		_enter(State.GONE)
		_sprite.visible = false
		_ripple.modulate.a = 0.0


func _process_rising() -> void:
	var progress := clampf(_timer / RISE_TIME, 0.0, 1.0)
	_sprite.scale = Vector2.ONE * DRAWN_SCALE * lerpf(SUNK_SCALE, 1.0, progress)
	_sprite.modulate = Color(1, 1, 1, progress)
	if progress >= 1.0:
		_enter(State.STABLE)
		_sprite.scale = Vector2.ONE * DRAWN_SCALE
		_sprite.modulate = Color.WHITE


func _begin_sinking() -> void:
	_sprite.scale = Vector2.ONE * DRAWN_SCALE
	_sprite.position = Vector2.ZERO
	_enter(State.SINKING)
	Audio.sfx(&"splash", 1.35)
	sank.emit(lane)


func _begin_rising() -> void:
	_enter(State.RISING)
	_sprite.visible = true
	_sprite.rotation = 0.0
	_sprite.position = Vector2.ZERO
	_sprite.modulate = Color(1, 1, 1, 0.0)
	_sprite.speed_scale = 1.0
	_sprite.play(&"float")


func _enter(new_state: State) -> void:
	state = new_state
	_timer = 0.0


## Begins the warning. `telegraph` is how long the player has to get clear.
func start_shake(telegraph: float, respawn_delay: float) -> void:
	if state != State.STABLE:
		return
	_duration = maxf(telegraph, 0.15)
	_respawn_delay = respawn_delay
	_enter(State.SHAKING)
	Audio.sfx(&"shake", randf_range(0.9, 1.1))


## True while the leaf can still be stood on. A shaking leaf still holds you --
## that is the tension. Once it starts sinking it does not.
func is_standable() -> bool:
	return state == State.STABLE or state == State.SHAKING or state == State.RISING


## True if landing here is not about to drop you in the water.
func is_safe() -> bool:
	return state == State.STABLE or state == State.RISING


func is_available() -> bool:
	return state != State.SINKING and state != State.GONE
