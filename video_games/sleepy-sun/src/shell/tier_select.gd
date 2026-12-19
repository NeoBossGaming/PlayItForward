class_name TierSelectScreen
extends Screen
## TIER_SELECT: what to pay and how many runs that buys.
##
## Three fixed tiles (Pricing.TIERS) and CUSTOM. CUSTOM is two steps:
##
##   1. the stick changes the amount in steps of Rp 1.000, faster the longer it
##      is held, between Pricing.MIN_AMOUNT and MAX_AMOUNT, with a live line
##      "up to N runs" (Pricing.max_custom_runs);
##   2. the player picks how many runs, 1..N (N by default).
##
## The amount chosen is charged in full, whatever number of runs is picked.
## BACK steps out one level at a time: runs -> amount -> tiles -> leave.
##
## Reports DONE with {"amount": ..., "runs": ...}.

enum Mode { TILES, AMOUNT, RUNS }

const AMOUNT_STEP := 1000
## Held for this long (seconds) the amount moves by this much per repeat.
const FAST_AFTER := 1.5
const FAST_STEP := 5000
const FASTER_AFTER := 3.5
const FASTER_STEP := 10000

const TILE_W := 100.0
const TILE_H := 96.0
const TILE_GAP := 8.0

var _mode: Mode = Mode.TILES
var _selected: int = 0
var _amount: int = Pricing.MIN_AMOUNT
var _runs: int = 1
var _repeat := StickRepeat.new()
var _view: Control


func _ready() -> void:
	super._ready()
	_view = Control.new()
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)
	_refresh()


func _process(delta: float) -> void:
	super._process(delta)
	var due := _repeat.tick(delta)
	if due > 0:
		_idle = 0.0
		for i in due:
			_step(_repeat.action(), _step_size())


## How far one repeat moves the amount, which grows the longer the stick is held.
func _step_size() -> int:
	if _repeat.held >= FASTER_AFTER:
		return FASTER_STEP
	if _repeat.held >= FAST_AFTER:
		return FAST_STEP
	return AMOUNT_STEP


## The current page of the screen, for tests: "tiles", "amount" or "runs".
func mode_name() -> String:
	return Mode.keys()[_mode].to_lower()


func current_amount() -> int:
	return _amount


func current_runs() -> int:
	return _runs


func _on_input(event: InputEvent) -> void:
	for action in [&"move_left", &"move_right", &"move_up", &"move_down"]:
		if event.is_action_pressed(action):
			_step(action, AMOUNT_STEP)
			_repeat.press(action)
			return
		if event.is_action_released(action):
			_repeat.release(action)
	if event.is_action_pressed(&"act") or event.is_action_pressed(&"start"):
		_confirm()
	elif event.is_action_pressed(&"back"):
		_back()


func _step(action: StringName, amount_step: int) -> void:
	var dir := 0
	match action:
		&"move_left", &"move_down":
			dir = -1
		&"move_right", &"move_up":
			dir = 1
	match _mode:
		Mode.TILES:
			# Left/right walk the row; up/down do the same so a stick that
			# drifts a little off-axis still works.
			_selected = posmod(_selected + dir, Pricing.TIERS.size() + 1)
		Mode.AMOUNT:
			_amount = clampi(_amount + dir * amount_step, Pricing.MIN_AMOUNT,
					Pricing.MAX_AMOUNT)
		Mode.RUNS:
			_runs = clampi(_runs + dir, 1, Pricing.max_custom_runs(_amount))
	_refresh()


func _confirm() -> void:
	match _mode:
		Mode.TILES:
			if _selected < Pricing.TIERS.size():
				var tier: Dictionary = Pricing.TIERS[_selected]
				finish(CabinetFlow.DONE, {"amount": tier["amount"], "runs": tier["runs"]})
			else:
				_mode = Mode.AMOUNT
				_repeat.stop()
		Mode.AMOUNT:
			_mode = Mode.RUNS
			_runs = Pricing.max_custom_runs(_amount)
			_repeat.stop()
		Mode.RUNS:
			finish(CabinetFlow.DONE, {"amount": _amount, "runs": _runs})
			return
	_refresh()


func _back() -> void:
	_repeat.stop()
	match _mode:
		Mode.TILES:
			finish(CabinetFlow.BACK)
			return
		Mode.AMOUNT:
			_mode = Mode.TILES
		Mode.RUNS:
			_mode = Mode.AMOUNT
	_refresh()


# --- drawing -----------------------------------------------------------------

func _refresh() -> void:
	for child in _view.get_children():
		child.queue_free()
	match _mode:
		Mode.TILES:
			_draw_tiles()
		Mode.AMOUNT:
			_draw_amount()
		Mode.RUNS:
			_draw_runs()


func _text(text: String, variation: StringName, colour: Color, top: float,
		height: float = 20.0) -> Label:
	var label := PlaceholderScreen._label(variation, colour)
	label.text = text
	label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	label.offset_top = top
	label.offset_bottom = top + height
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_view.add_child(label)
	return label


func _runs_text(n: int) -> String:
	return "%d RUN%s" % [n, "" if n == 1 else "S"]


func _hint(text: String) -> void:
	var label := _text(text, &"Small", Color(0.6, 0.62, 0.8), 0.0)
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_top = -26.0
	label.offset_bottom = -6.0


func _draw_tiles() -> void:
	_text("CHOOSE YOUR PRICE", &"Title", Color(1, 0.89, 0.58), 16.0)
	_text("every run is one go at a game", &"Small", Color(0.6, 0.62, 0.8), 36.0)
	var count := Pricing.TIERS.size() + 1
	var left := get_viewport_rect().size.x / 2.0 \
			- (count * TILE_W + (count - 1) * TILE_GAP) / 2.0
	for i in count:
		var active := i == _selected
		var tile := ColorRect.new()
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.color = Color(1, 0.89, 0.58) if active else Color(0.17, 0.15, 0.3)
		tile.position = Vector2(left + i * (TILE_W + TILE_GAP), 78.0 - (6.0 if active else 0.0))
		tile.size = Vector2(TILE_W, TILE_H)
		_view.add_child(tile)
		var ink := Color(0.1, 0.07, 0.16) if active else Color(0.85, 0.86, 1)
		var top_line := "CUSTOM" if i == Pricing.TIERS.size() \
				else Pricing.format_rupiah(Pricing.TIERS[i]["amount"])
		var bottom_line := "you choose" if i == Pricing.TIERS.size() \
				else _runs_text(Pricing.TIERS[i]["runs"])
		_tile_label(tile, top_line, &"Heading", ink, 24.0)
		_tile_label(tile, bottom_line, &"Small", ink, 58.0)
	_hint("stick: choose   ACT: pay this   BACK: change name")


func _tile_label(tile: Control, text: String, variation: StringName, colour: Color,
		top: float) -> void:
	var label := PlaceholderScreen._label(variation, colour)
	label.text = text
	label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	label.offset_top = top
	label.offset_bottom = top + 20.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tile.add_child(label)


func _draw_amount() -> void:
	var most := Pricing.max_custom_runs(_amount)
	_text("CUSTOM AMOUNT", &"Title", Color(1, 0.89, 0.58), 16.0)
	_text(Pricing.format_rupiah(_amount), &"Score", Color(1, 1, 1), 82.0, 30.0)
	_text("up to %s" % _runs_text(most).to_lower(), &"Title", Color(0.65, 0.95, 0.7), 124.0)
	_text("Rp %s to Rp %s" % [Pricing.format_rupiah(Pricing.MIN_AMOUNT).substr(3),
			Pricing.format_rupiah(Pricing.MAX_AMOUNT).substr(3)],
			&"Small", Color(0.6, 0.62, 0.8), 150.0)
	_hint("stick up/down: change (hold to go faster)   ACT: next   BACK: tiles")


func _draw_runs() -> void:
	var most := Pricing.max_custom_runs(_amount)
	_text("HOW MANY RUNS?", &"Title", Color(1, 0.89, 0.58), 16.0)
	_text("%s paid in full" % Pricing.format_rupiah(_amount), &"Small",
			Color(0.6, 0.62, 0.8), 36.0)
	var arrows := "<   %d   >" % _runs
	_text(arrows, &"Score", Color(1, 1, 1), 82.0, 30.0)
	_text(_runs_text(_runs), &"Title", Color(0.65, 0.95, 0.7), 124.0)
	_text("1 to %d" % most, &"Small", Color(0.6, 0.62, 0.8), 150.0)
	_hint("stick left/right: change   ACT: pay   BACK: amount")
