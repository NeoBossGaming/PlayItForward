class_name Drifter
extends Node2D
## A piece of trash the current carries across the river -- the thing the hook
## is for.
##
## Neo, on the parked Riverstrike, where bottles were the hazard you shot
## around: *"not avoiding plastic bottles cus that seems a lil weird."* It was.
## A game about a river that wants clearing should not make the litter the
## thing to leave alone. So trash is the target now, every kind of it, and no
## kind of it ever stops the hook or costs a point.
##
## Moves in a straight line at one speed for its whole life, set when it is
## spawned. The director's promise about it (see riverstrike.gd) is made from
## that line, and a speed that changed later would break the promise.
## The bob is on the sprite only, so the node's y stays exactly on its lane.

enum Kind { BOTTLE, CAN, BAG, TYRE, GOLD }

const TEXTURES := {
	Kind.BOTTLE: preload("res://assets/game/riverstrike/bottle.png"),
	Kind.CAN: preload("res://assets/game/riverstrike/can.png"),
	Kind.BAG: preload("res://assets/game/riverstrike/bag.png"),
	Kind.TYRE: preload("res://assets/game/riverstrike/tyre.png"),
	Kind.GOLD: preload("res://assets/game/riverstrike/bottle_gold.png"),
}
const LOOSE_TEXTURE := preload("res://assets/game/riverstrike/tyre_loose.png")
## How close to the hook's column it has to be to come up on it, by kind.
const HALF := {
	Kind.BOTTLE: 12.0, Kind.CAN: 10.0, Kind.BAG: 12.0, Kind.TYRE: 14.0, Kind.GOLD: 16.0,
}
const VALUE := {
	Kind.BOTTLE: 40, Kind.CAN: 40, Kind.BAG: 40, Kind.TYRE: 100, Kind.GOLD: 0,
}

var kind: Kind = Kind.BOTTLE
## Index into Riverstrike.LANES.
var lane: int = 0
## Pixels per second, left to right.
var vx: float = 0.0
## A tyre takes two hooks; everything else one.
var hits_left: int = 1
## On the hook and being reeled in.
var hauled: bool = false
## The entry mark that warns it is coming. Owned by the game's Marks layer.
var mark: Sprite2D = null

var _sprite: Sprite2D
var _phase: float = 0.0


static func make(what: Kind, lane_index: int, at: Vector2, speed: float) -> Drifter:
	var item := Drifter.new()
	item.kind = what
	item.lane = lane_index
	item.position = at
	item.vx = speed
	item.hits_left = 2 if what == Kind.TYRE else 1
	return item


func _ready() -> void:
	_sprite = Sprite2D.new()
	_sprite.texture = TEXTURES[kind]
	add_child(_sprite)
	_phase = fmod(position.x * 0.37, TAU)


func advance(delta: float, factor: float) -> void:
	if hauled:
		return
	position.x += vx * factor * delta
	_phase += delta * 3.0
	_sprite.position.y = round(sin(_phase) * 1.5)
	_sprite.rotation = sin(_phase * 0.7) * 0.06


func catch_half() -> float:
	return HALF[kind]


func is_heavy() -> bool:
	return kind == Kind.TYRE


func is_golden() -> bool:
	return kind == Kind.GOLD


func value() -> int:
	return VALUE[kind]


## The first hook into a tyre: it comes loose, wears the rope, and waits for
## the second. The hook carries on through it.
func loosen() -> void:
	hits_left = 1
	_sprite.texture = LOOSE_TEXTURE


## On the hook: it stops drifting and hangs where the game puts it.
func haul() -> void:
	hauled = true
	_sprite.position = Vector2.ZERO
	_sprite.rotation = 0.0
	if mark != null and is_instance_valid(mark):
		mark.visible = false
