class_name LoadCurtain
extends CanvasLayer
## What is on screen while a game loads: the night-blue backdrop, the girl
## running on the spot, and three dots taking turns.
##
## Every bit of it is driven by the WALL CLOCK, never by `delta`. That is the
## whole job. Loading is exactly when frames stall -- a thread finishing, a
## shader compiling on first use -- and an animation stepped by `delta` either
## freezes through the stall and then sprints to catch up, or (stepped per
## frame) slows to a crawl. Read from the clock, every frame that IS drawn
## shows the pose that belongs to that moment.
##
## It sits above everything, cards included, so the scene underneath can be
## drawing its warm-up without any of it being seen.

const FADE_IN := 0.12
const FADE_OUT := 0.25
## Walk-cycle frames per second, and the dots' beat.
const RUN_FPS := 9.0
const DOT_BEAT := 0.3
## A curtain nobody lifts would leave a game playing blind. StartCard lifts it
## within SETTLE_MAX of a game opening; this is the backstop for a scene that
## has no card at all.
const MAX_COVER := 6.0

const BACKDROP := Color(0.07, 0.06, 0.13)

var _root: ColorRect
var _runner: Sprite2D
var _dots: Array[ColorRect] = []
var _frames: Array[Texture2D] = []
## Alpha now, the alpha it is heading to, and when it set off.
var _from: float = 0.0
var _to: float = 0.0
var _fade_start: int = 0
var _fade_ms: float = 1.0
var _covered_at: int = 0


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = ColorRect.new()
	_root.color = BACKDROP
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	for i in 4:
		var path := "res://assets/game/player/walk_right_%d.png" % i
		if ResourceLoader.exists(path):
			_frames.append(load(path))
	_runner = Sprite2D.new()
	_runner.position = Vector2(416, 222)
	_root.add_child(_runner)

	for i in 3:
		var dot := ColorRect.new()
		dot.size = Vector2(4, 4)
		dot.position = Vector2(440.0 + float(i) * 8.0, 252.0)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(dot)
		_dots.append(dot)
	_apply(0.0)


func cover(instant: bool = false) -> void:
	if _to >= 1.0:
		# Already on its way up. An instant request means something is about
		# to draw underneath that must not be seen, so finish the fade now.
		if instant:
			_fade(1.0, 0.0)
		return
	_covered_at = Time.get_ticks_msec()
	_fade(1.0, 0.0 if instant else FADE_IN)


func lift() -> void:
	if _to <= 0.0:
		return
	_fade(0.0, FADE_OUT)


## Up, or on its way up.
func is_covering() -> bool:
	return _to >= 1.0


## How opaque it is right now. The suite reads it.
func opacity() -> float:
	return _root.modulate.a


## The walk-cycle frame showing right now. The suite reads it.
func runner_frame() -> int:
	return _frames.find(_runner.texture)


func _fade(target: float, seconds: float) -> void:
	_from = _root.modulate.a
	_to = target
	_fade_start = Time.get_ticks_msec()
	_fade_ms = maxf(seconds * 1000.0, 1.0)
	_apply(_from if seconds > 0.0 else target)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	var t := clampf(float(now - _fade_start) / _fade_ms, 0.0, 1.0)
	_apply(lerpf(_from, _to, t))
	if _to >= 1.0 and float(now - _covered_at) / 1000.0 > MAX_COVER \
			and not Loader.is_loading():
		lift()
	if _root.modulate.a <= 0.0:
		return
	var seconds := float(now) / 1000.0
	if not _frames.is_empty():
		_runner.texture = _frames[int(seconds * RUN_FPS) % _frames.size()]
	var beat := int(seconds / DOT_BEAT) % _dots.size()
	for i in _dots.size():
		_dots[i].color = Color(1, 0.86, 0.5) if i == beat else Color(0.36, 0.34, 0.5)


func _apply(alpha: float) -> void:
	_root.modulate.a = alpha
	_root.visible = alpha > 0.0
