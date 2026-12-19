class_name BoardsScreen
extends Screen
## BOARDS: the score board of one minigame at a time, ranked by raw score.
##
##   stick left / right   previous / next game
##   stick up / down      previous / next period (daily, weekly, monthly, all time)
##   ACT or BACK          back to the menu
##
## Each change asks the backend again. Replies can arrive out of order when
## the stick is flicked quickly, so every request carries a number and only
## the newest one is drawn.

const PERIODS: Array[Dictionary] = [
	{"id": "daily", "label": "DAILY"},
	{"id": "weekly", "label": "WEEKLY"},
	{"id": "monthly", "label": "MONTHLY"},
	{"id": "all_time", "label": "ALL TIME"},
]
const DEFAULT_PERIOD := 1
const ROWS_SHOWN := 8

var _game_index: int = 0
var _period_index: int = DEFAULT_PERIOD
var _request: int = 0
var _entries: Array = []
var _status: String = "LOADING..."

var _game_label: Label = null
var _period_labels: Array[Label] = []
var _body: Label = null
var _scores: Label = null


func _ready() -> void:
	super._ready()
	_build()
	_load_board()


func _on_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"move_left"):
		_game_index = posmod(_game_index - 1, GameCatalog.ids().size())
		_load_board()
	elif event.is_action_pressed(&"move_right"):
		_game_index = posmod(_game_index + 1, GameCatalog.ids().size())
		_load_board()
	elif event.is_action_pressed(&"move_up"):
		_period_index = posmod(_period_index - 1, PERIODS.size())
		_load_board()
	elif event.is_action_pressed(&"move_down"):
		_period_index = posmod(_period_index + 1, PERIODS.size())
		_load_board()
	elif event.is_action_pressed(&"act") or event.is_action_pressed(&"back"):
		finish(CabinetFlow.DONE)


func _load_board() -> void:
	_request += 1
	var mine := _request
	_entries = []
	_status = "LOADING..."
	_redraw()
	var game_id: StringName = GameCatalog.ids()[_game_index]
	var reply: Dictionary = await Api.get_leaderboard(game_id, PERIODS[_period_index]["id"])
	if not is_inside_tree() or mine != _request:
		return
	if not reply["ok"]:
		_status = "CAN'T LOAD THE BOARD"
	else:
		_entries = reply["data"].get("entries", [])
		_status = "" if not _entries.is_empty() else "NO SCORES YET - BE THE FIRST!"
	_redraw()


## `player_name` / `raw_score` are the backend's names; the mock's older
## `name` / `score` are read too.
static func entry_name(entry: Dictionary) -> String:
	return String(entry.get("player_name", entry.get("name", "?")))


static func entry_score(entry: Dictionary) -> int:
	return int(entry.get("raw_score", entry.get("score", 0)))


func _redraw() -> void:
	var game_id: StringName = GameCatalog.ids()[_game_index]
	_game_label.text = "<  %s  >" % GameCatalog.name_for(game_id)
	for i in _period_labels.size():
		var chosen := i == _period_index
		_period_labels[i].add_theme_color_override(&"font_color",
				ShellUi.GOLD if chosen else ShellUi.DIM)
	var names := PackedStringArray()
	var points := PackedStringArray()
	for i in mini(_entries.size(), ROWS_SHOWN):
		var entry: Dictionary = _entries[i]
		names.append("%2d  %s" % [i + 1, entry_name(entry).left(12)])
		points.append(ShellUi.group(entry_score(entry)))
	_body.text = _status if not _status.is_empty() else "\n".join(names)
	_scores.text = "\n".join(points)
	_scores.visible = _status.is_empty()


func _build() -> void:
	add_child(ShellBackdrop.new())

	_game_label = ShellUi.label("", &"Title", ShellUi.GOLD)
	_game_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_game_label.offset_top = 16.0
	add_child(_game_label)

	var tabs := HBoxContainer.new()
	tabs.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	tabs.offset_top = 42.0
	tabs.offset_left = 40.0
	tabs.offset_right = -40.0
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override(&"separation", 18)
	tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tabs)
	for period in PERIODS:
		var tab := ShellUi.label(period["label"], &"Small", ShellUi.DIM)
		tabs.add_child(tab)
		_period_labels.append(tab)

	_body = ShellUi.label("", &"Body", ShellUi.BRIGHT, HORIZONTAL_ALIGNMENT_LEFT)
	_body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_body.offset_left = 110.0
	_body.offset_right = -110.0
	_body.offset_top = 66.0
	_body.offset_bottom = -34.0
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_body)

	_scores = ShellUi.label("", &"Body", ShellUi.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	_scores.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scores.offset_left = 110.0
	_scores.offset_right = -110.0
	_scores.offset_top = 66.0
	_scores.offset_bottom = -34.0
	add_child(_scores)

	var hint := ShellUi.label("LEFT/RIGHT: GAME   UP/DOWN: PERIOD   ACT: MENU", &"Small",
			ShellUi.DIM)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -22.0
	hint.offset_bottom = -8.0
	add_child(hint)
