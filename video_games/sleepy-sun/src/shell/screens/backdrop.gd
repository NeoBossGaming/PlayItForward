class_name ShellBackdrop
extends Control
## The night sky behind the menu and board screens: a dusk gradient and a few
## slowly twinkling stars. Drawn, not imported, so it costs no assets and
## looks the same at any size. It repaints ten times a second, which is
## plenty for a twinkle.

const STARS := 48
const BANDS := 18
const TOP := Color(0.05, 0.04, 0.12)
const BOTTOM := Color(0.2, 0.12, 0.3)

var _stars: Array[Vector3] = []   # x and y in 0..1, phase in radians
var _clock: float = 0.0
var _redraw_in: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261219
	for i in STARS:
		_stars.append(Vector3(rng.randf(), rng.randf() * 0.8, rng.randf() * TAU))


func _process(delta: float) -> void:
	_clock += delta
	_redraw_in -= delta
	if _redraw_in <= 0.0:
		_redraw_in = 0.1
		queue_redraw()


func _draw() -> void:
	var band_height := size.y / BANDS
	for i in BANDS:
		var colour := TOP.lerp(BOTTOM, float(i) / float(BANDS - 1))
		draw_rect(Rect2(0.0, i * band_height, size.x, band_height + 1.0), colour)
	for star in _stars:
		var glow := 0.5 + 0.5 * sin(_clock * 1.6 + star.z)
		var colour := Color(1, 0.95, 0.8, 0.25 + 0.6 * glow)
		draw_rect(Rect2(floorf(star.x * size.x), floorf(star.y * size.y), 1.0, 1.0), colour)
