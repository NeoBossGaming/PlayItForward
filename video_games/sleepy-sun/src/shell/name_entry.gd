class_name NameEntryScreen
extends Screen
## NAME_ENTRY: a keyboard played with the stick.
##
## The stick moves a cursor over the keys, ACT presses one. The keys are the
## characters the backend accepts (A-Z a-z 0-9 space . _ -, see NameRules) and
## four actions: CASE (upper/lower), DEL, SKIP (no name: the backend files the
## payment under Anonymous) and END (use this name). START is a shortcut for
## END, BACK leaves to the menu.
##
## Reports DONE with {"name": ..., "message": ""}; the name is "" for SKIP.
## When the backend refused the name the cabinet brings the player back here
## with ctx["message"] set and the refused name still typed, ready to edit.

const COLUMNS := 10
const KEY_W := 33.0
const KEY_H := 22.0
const GAP := 2.0
const TOP := 92.0
const ACTIONS: Array[String] = ["CASE", "DEL", "SKIP", "END"]

const COL_KEY := Color(0.17, 0.15, 0.3)
const COL_KEY_ACTIVE := Color(1, 0.89, 0.58)
const COL_TEXT := Color(0.85, 0.86, 1)
const COL_TEXT_ACTIVE := Color(0.1, 0.07, 0.16)

var _text: String = ""
var _lower: bool = false
var _row: int = 0
var _col: int = 0
var _note: String = ""
var _repeat := StickRepeat.new()

var _name_label: Label
var _note_label: Label
var _count_label: Label
var _backs: Array = []          # per row: Array[ColorRect]
var _labels: Array = []         # per row: Array[Label]


func _ready() -> void:
	super._ready()
	_text = String(ctx.get("name", "")).substr(0, NameRules.MAX_LENGTH)
	_note = String(ctx.get("message", ""))
	_build()
	_refresh()


func _process(delta: float) -> void:
	super._process(delta)
	var due := _repeat.tick(delta)
	if due > 0:
		_idle = 0.0
		for i in due:
			_step(_repeat.action())


# --- the keyboard ------------------------------------------------------------

func row_count() -> int:
	return NameRules.KEY_ROWS.size() + 1


func columns_in(row: int) -> int:
	return COLUMNS if row < NameRules.KEY_ROWS.size() else ACTIONS.size()


## The character on a key, in the current case. Space is " ".
func char_at(row: int, col: int) -> String:
	var c := NameRules.KEY_ROWS[row][col]
	return c.to_lower() if _lower else c


func _step(action: StringName) -> void:
	match action:
		&"move_left":
			_col = posmod(_col - 1, columns_in(_row))
		&"move_right":
			_col = posmod(_col + 1, columns_in(_row))
		&"move_up":
			_change_row(-1)
		&"move_down":
			_change_row(1)
	_refresh()


## Moving between the ten-wide rows and the four-wide action row keeps the
## cursor roughly under itself instead of snapping to the left edge.
func _change_row(step: int) -> void:
	var from := columns_in(_row)
	var fraction := (float(_col) + 0.5) / float(from)
	_row = posmod(_row + step, row_count())
	_col = clampi(int(fraction * columns_in(_row)), 0, columns_in(_row) - 1)


func _on_input(event: InputEvent) -> void:
	for action in [&"move_left", &"move_right", &"move_up", &"move_down"]:
		if event.is_action_pressed(action):
			_step(action)
			_repeat.press(action)
			return
		if event.is_action_released(action):
			_repeat.release(action)
	if event.is_action_pressed(&"act"):
		_press_key()
	elif event.is_action_pressed(&"start"):
		_end()
	elif event.is_action_pressed(&"back"):
		finish(CabinetFlow.BACK)


func _press_key() -> void:
	_note = ""
	if _row < NameRules.KEY_ROWS.size():
		_type(char_at(_row, _col))
	else:
		match ACTIONS[_col]:
			"CASE":
				_lower = not _lower
			"DEL":
				_text = _text.substr(0, _text.length() - 1)
			"SKIP":
				finish(CabinetFlow.DONE, {"name": "", "message": ""})
				return
			"END":
				_end()
				return
	_refresh()


func _type(c: String) -> void:
	if _text.length() >= NameRules.MAX_LENGTH:
		_note = "That is the longest a name can be."
	elif c == " " and (_text.is_empty() or _text.ends_with(" ")):
		pass  # no leading space, no double space
	else:
		_text += c


func _end() -> void:
	var typed := NameRules.clean(_text)
	if not NameRules.is_valid(typed):
		_note = "Type a name, or choose SKIP."
		_refresh()
		return
	finish(CabinetFlow.DONE, {"name": typed, "message": ""})


# --- drawing -----------------------------------------------------------------

func _build() -> void:
	var title := PlaceholderScreen._label(&"Title", Color(1, 0.89, 0.58))
	title.text = "YOUR NAME"
	title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 14.0
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)

	var sub := PlaceholderScreen._label(&"Small", Color(0.6, 0.62, 0.8))
	sub.text = "shown on the leaderboards"
	sub.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	sub.offset_top = 32.0
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(sub)

	_name_label = PlaceholderScreen._label(&"Score", Color(1, 1, 1))
	_name_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_name_label.offset_top = 52.0
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_name_label)

	_count_label = PlaceholderScreen._label(&"Small", Color(0.6, 0.62, 0.8))
	_count_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_count_label.offset_top = 74.0
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_count_label)

	for r in row_count():
		var backs := []
		var labels := []
		var count := columns_in(r)
		var key_w := KEY_W if r < NameRules.KEY_ROWS.size() \
				else (KEY_W * COLUMNS + GAP * (COLUMNS - 1) - GAP * (count - 1)) / count
		var row_w := count * key_w + (count - 1) * GAP
		var left := get_viewport_rect().size.x / 2.0 - row_w / 2.0
		for c in count:
			var back := ColorRect.new()
			back.mouse_filter = Control.MOUSE_FILTER_IGNORE
			back.position = Vector2(left + c * (key_w + GAP), TOP + r * (KEY_H + GAP)
					+ (6.0 if r == NameRules.KEY_ROWS.size() else 0.0))
			back.size = Vector2(key_w, KEY_H)
			add_child(back)
			var label := PlaceholderScreen._label(&"Small", COL_TEXT)
			label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			back.add_child(label)
			backs.append(back)
			labels.append(label)
		_backs.append(backs)
		_labels.append(labels)

	_note_label = PlaceholderScreen._label(&"Small", Color(1, 0.55, 0.45))
	_note_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_note_label.offset_top = -46.0
	_note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_note_label)

	var hint := PlaceholderScreen._label(&"Small", Color(0.6, 0.62, 0.8))
	hint.text = "stick: move   ACT: type   START: done   BACK: leave"
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -24.0
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(hint)


func _refresh() -> void:
	_name_label.text = _text + "_" if _text.length() < NameRules.MAX_LENGTH else _text
	_count_label.text = "%d / %d" % [_text.length(), NameRules.MAX_LENGTH]
	_note_label.text = _note
	for r in row_count():
		for c in columns_in(r):
			var active := r == _row and c == _col
			var back: ColorRect = _backs[r][c]
			var label: Label = _labels[r][c]
			back.color = COL_KEY_ACTIVE if active else COL_KEY
			label.add_theme_color_override(&"font_color",
					COL_TEXT_ACTIVE if active else COL_TEXT)
			if r < NameRules.KEY_ROWS.size():
				var ch := char_at(r, c)
				label.text = "SP" if ch == " " else ch
			else:
				label.text = ("abc" if _lower else "ABC") if ACTIONS[c] == "CASE" \
						else ACTIONS[c]
