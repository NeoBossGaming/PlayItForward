class_name MenuScreen
extends Screen
## MENU: the first choice after ATTRACT. Three rows -- PLAY, BOARDS, TOP
## PAYERS -- chosen with the stick and ACT. BACK returns to ATTRACT, and the
## shell's idle clock (30 s, see CabinetFlow.IDLE) does the same.
##
## It reports DONE with `{"choice": "play" | "boards" | "top_payers"}`;
## CabinetFlow decides where each one leads.

const ROWS: Array[Dictionary] = [
	{"label": "PLAY", "choice": "play"},
	{"label": "BOARDS", "choice": "boards"},
	{"label": "TOP PAYERS", "choice": "top_payers"},
]

var _selected: int = 0
var _rows: Array[Label] = []
var _total_label: Label = null
var _clock: float = 0.0


func _ready() -> void:
	super._ready()
	_build()
	_refresh_rows()
	_fetch_total()


func _process(delta: float) -> void:
	super._process(delta)
	_clock += delta
	_refresh_rows()


func _on_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"move_up"):
		_selected = posmod(_selected - 1, ROWS.size())
	elif event.is_action_pressed(&"move_down"):
		_selected = posmod(_selected + 1, ROWS.size())
	elif event.is_action_pressed(&"act") or event.is_action_pressed(&"start"):
		finish(CabinetFlow.DONE, {"choice": ROWS[_selected]["choice"]})
	elif event.is_action_pressed(&"back"):
		finish(CabinetFlow.BACK)


func _fetch_total() -> void:
	var reply: Dictionary = await Api.get_shared_total()
	if not is_inside_tree():
		return
	var total := ShellUi.shared_total(reply)
	if total >= 0:
		_total_label.text = "SHARED SO FAR  %s" % Pricing.format_rupiah(total)


func _refresh_rows() -> void:
	for i in _rows.size():
		var chosen := i == _selected
		var marker := ">" if chosen and ShellUi.blink(_clock, 0.8, 0.7) else " "
		if chosen:
			_rows[i].text = "%s %s" % [marker, ROWS[i]["label"]]
			_rows[i].add_theme_color_override(&"font_color", ShellUi.GOLD)
		else:
			_rows[i].text = "  %s" % ROWS[i]["label"]
			_rows[i].add_theme_color_override(&"font_color", ShellUi.DIM)


func _build() -> void:
	add_child(ShellBackdrop.new())

	var title := ShellUi.label("PLAY IT FORWARD", &"Title", ShellUi.GOLD)
	title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 28.0
	add_child(title)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.offset_left = -110.0
	box.offset_right = 110.0
	box.offset_top = -40.0
	box.offset_bottom = 60.0
	box.add_theme_constant_override(&"separation", 12)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	for row in ROWS:
		var label := ShellUi.label(row["label"], &"Score", ShellUi.DIM, HORIZONTAL_ALIGNMENT_LEFT)
		box.add_child(label)
		_rows.append(label)

	_total_label = ShellUi.label("", &"Small", ShellUi.SOFT)
	_total_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_total_label.offset_top = -44.0
	_total_label.offset_bottom = -30.0
	add_child(_total_label)

	var hint := ShellUi.label("STICK: CHOOSE    ACT: SELECT    BACK: LEAVE", &"Small", ShellUi.DIM)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -24.0
	hint.offset_bottom = -8.0
	add_child(hint)
