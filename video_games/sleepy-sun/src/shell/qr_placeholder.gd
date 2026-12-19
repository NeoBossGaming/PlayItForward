class_name QrPlaceholder
extends QrView
## A QR-LOOKING picture that is not a QR code and cannot be scanned.
##
## Three finder squares and a block pattern derived from the payload, so two
## orders look different and nobody mistakes it for a scannable code: the
## payment screen also writes "PLACEHOLDER" under it. Testers pay by
## `Api.dev_mark_paid` (the emulator) or the debug key, never by scanning.

const MODULES := 25
const FINDER := 7
const DARK := Color(0.08, 0.06, 0.14)
const LIGHT := Color(1, 1, 1)


func _init() -> void:
	custom_minimum_size = Vector2(132, 132)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Whether the module at (x, y) is dark. Public so a test can check it is a
## pure function of the payload.
func is_dark(x: int, y: int) -> bool:
	if _in_finder(x, y):
		return _finder_pixel(x, y)
	# A cheap integer hash of position and payload: stable, uneven, no RNG.
	var h := payload.hash() ^ (x * 73856093) ^ (y * 19349663)
	h = (h ^ (h >> 13)) * 1274126177
	return (h >> 7) & 1 == 1


func _draw() -> void:
	if has_image():
		_draw_image()
		return
	draw_rect(Rect2(Vector2.ZERO, size), LIGHT)
	var cell := floorf(minf(size.x, size.y) / float(MODULES + 2))
	if cell < 1.0:
		return
	var origin := (size - Vector2.ONE * cell * MODULES) * 0.5
	for y in MODULES:
		for x in MODULES:
			if is_dark(x, y):
				draw_rect(Rect2(origin + Vector2(x, y) * cell, Vector2.ONE * cell), DARK)


static func _in_finder(x: int, y: int) -> bool:
	var far := MODULES - FINDER
	return (x < FINDER + 1 and y < FINDER + 1) \
			or (x >= far - 1 and y < FINDER + 1) \
			or (x < FINDER + 1 and y >= far - 1)


static func _finder_pixel(x: int, y: int) -> bool:
	var far := MODULES - FINDER
	var lx := x if x < FINDER + 1 else x - far
	var ly := y if y < FINDER + 1 else y - far
	if lx < 0 or ly < 0 or lx >= FINDER or ly >= FINDER:
		return false  # the quiet gap around a finder
	var ring := mini(mini(lx, FINDER - 1 - lx), mini(ly, FINDER - 1 - ly))
	return ring != 1  # dark rim, light ring, dark centre
