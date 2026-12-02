class_name RiverFish
extends Node2D
## A fish -- what the hook is aimed AROUND.
##
## A hook that reaches a fish stops there and has to be let go, which costs a
## second of the hook's time and nothing else: no points, no murk, and the
## fish darts and swims on, unharmed. It is never caught and never
## scored. The whole of what fish do is take a column away for a moment, which
## is what turns "throw under the trash" into "throw under the trash, there".
##
## Drawn UNDER the water -- muted slate, a navy line, below the silt -- so it
## reads as something in the river rather than on it. When the river clouds
## over the fish are the first thing to disappear; the aim line's stop mark is
## what still tells you one is there.
##
## Straight line, one speed, either direction, for its whole life -- the snag
## included. The dart after a snag is the SPRITE's: a flick ahead and back
## while the fish itself carries on along its line. The director's promise is
## made from that line, and a fish that really changed speed when hooked would
## break it for every item whose last stretch it crossed.

const FRAMES := [
	preload("res://assets/game/riverstrike/fish_0.png"),
	preload("res://assets/game/riverstrike/fish_1.png"),
]
const STARTLE_SECONDS := 0.5
## How far ahead the sprite flicks when the hook bumps it.
const DART := 9.0
const HALF := 11.0

var lane: int = 0
## Pixels per second; negative swims upstream.
var vx: float = 0.0
var mark: Sprite2D = null

var _sprite: Sprite2D
var _startle: float = 0.0
var _phase: float = 0.0


static func make(lane_index: int, at: Vector2, speed: float) -> RiverFish:
	var fish := RiverFish.new()
	fish.lane = lane_index
	fish.position = at
	fish.vx = speed
	return fish


func _ready() -> void:
	_sprite = Sprite2D.new()
	_sprite.texture = FRAMES[0]
	_sprite.flip_h = vx < 0.0
	_sprite.modulate = Color(1, 1, 1, 0.85)
	add_child(_sprite)
	_phase = fmod(position.x * 0.21, TAU)


func is_startled() -> bool:
	return _startle > 0.0


func advance(delta: float, factor: float) -> void:
	position.x += vx * factor * delta
	_startle = maxf(_startle - delta, 0.0)
	_phase += delta * (9.0 if _startle > 0.0 else 4.0)
	_sprite.texture = FRAMES[int(_phase) % FRAMES.size()]
	_sprite.position = Vector2(
			round(signf(vx if vx != 0.0 else 1.0) * DART * sin(PI * _startle / STARTLE_SECONDS)),
			round(sin(_phase * 0.5)))


## Bumped by the hook: a flick ahead and back, tail beating fast. Only the
## sprite moves -- see the note at the top.
func startle() -> void:
	_startle = STARTLE_SECONDS
