class_name Screen
extends Control
## Base class of every screen the shell shows.
##
## A screen knows its own job and nothing else: it never changes scene and
## never names the screen that comes next. When it is finished it reports an
## OUTCOME -- `finish(CabinetFlow.DONE, {...})`, BACK or TIMEOUT -- and the
## Cabinet decides where that leads (see CabinetFlow.next). This is the same
## idea as MiniGame's contract (a game only calls finish()), one level up, and
## it is what lets every screen be built and tested alone.
##
## The base class also keeps the screen's IDLE CLOCK. The Cabinet sets
## `idle_seconds` from CabinetFlow.IDLE; any player input resets the clock
## (unless the table says this screen is a fixed window) and when it runs out
## the screen's `_on_idle_timeout()` fires, which by default reports TIMEOUT.

signal outcome(kind: StringName, data: Dictionary)

## What counts as "somebody is there". The cabinet has a stick and three
## buttons, nothing else.
const PLAYER_ACTIONS: Array[StringName] = [&"move_left", &"move_right", &"move_up",
		&"move_down", &"act", &"start", &"back"]

## The CabinetFlow.State this screen was made for.
var state: int = -1
## The cabinet's running context (name, amount, order_id ...). A COPY: a
## screen reports what it learned through `finish()`, it does not edit this.
var ctx: Dictionary = {}
var idle_seconds: float = 0.0
var resets_on_input: bool = true

var _idle: float = 0.0


func setup(p_state: int, p_ctx: Dictionary, p_idle_seconds: float,
		p_resets_on_input: bool) -> void:
	state = p_state
	ctx = p_ctx.duplicate()
	idle_seconds = p_idle_seconds
	resets_on_input = p_resets_on_input


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	if idle_seconds <= 0.0:
		return
	_idle += delta
	if _idle >= idle_seconds:
		# Restarted first, so a screen that overrides the timeout and stays
		# on screen gets another full window rather than firing every frame.
		_idle = 0.0
		_on_idle_timeout()


func _input(event: InputEvent) -> void:
	if resets_on_input and is_player_input(event):
		_idle = 0.0
	_on_input(event)


## Seconds before this screen times out, or 0 when it has no limit.
func idle_left() -> float:
	return maxf(idle_seconds - _idle, 0.0) if idle_seconds > 0.0 else 0.0


## Report that this screen is finished. See CabinetFlow for the outcomes.
func finish(kind: StringName, data: Dictionary = {}) -> void:
	outcome.emit(kind, data)


## Override to handle input. Called after the idle clock has been reset.
func _on_input(_event: InputEvent) -> void:
	pass


## Override when running out of time means something other than TIMEOUT
## (PICK_GAME picks a random game, because the player has paid).
func _on_idle_timeout() -> void:
	finish(CabinetFlow.TIMEOUT)


static func is_player_input(event: InputEvent) -> bool:
	for action in PLAYER_ACTIONS:
		if event.is_action(action) and event.get_action_strength(action) > 0.5:
			return true
	return false
