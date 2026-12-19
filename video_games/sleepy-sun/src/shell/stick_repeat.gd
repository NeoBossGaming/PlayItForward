class_name StickRepeat
extends RefCounted
## Auto-repeat for a held stick direction.
##
## A key event fires once however long it is held, but a cabinet stick is held
## down to scroll through a keyboard or a price. The screen reports each press
## and release here and calls `tick()` every frame; `tick()` says how many
## extra steps are due, and `held` says for how long the stick has been down,
## so a screen can also go faster the longer it is held.
##
## It trusts the release event: a stick that is let go always sends one, and a
## screen that is replaced while the stick is down takes this object with it.

## Wait this long after the first step before repeating.
var delay: float = 0.35
## Then repeat this often.
var interval: float = 0.09
## Seconds the current direction has been held, 0 when none is.
var held: float = 0.0

var _action: StringName = &""
var _next: float = 0.0


func press(action: StringName) -> void:
	_action = action
	held = 0.0
	_next = delay


func release(action: StringName) -> void:
	if action == _action:
		stop()


func stop() -> void:
	_action = &""
	held = 0.0


## The held direction, or &"" when the stick is at rest.
func action() -> StringName:
	return _action


## Advance by `delta`. Returns how many repeats came due (usually 0 or 1).
func tick(delta: float) -> int:
	if _action == &"":
		return 0
	held += delta
	var due := 0
	while held >= _next:
		due += 1
		_next += interval
	return due
