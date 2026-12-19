class_name ResultsScreen
extends Screen
## RESULTS: what the player just scored, and what happens to the runs they
## have left.
##
## One order buys N runs, so this screen says "RUN X OF N" and, while runs are
## left, offers CONTINUE (the next run, after picking a game) or FORFEIT (give
## the rest up and go back to attract). Doing nothing for 30 seconds forfeits:
## the player has walked away. After the last run there is only FINISH, and it
## leads to attract.

## A press this soon after the run is the tail of the game, not a choice.
const INPUT_DELAY := 0.7
const COUNT_SECONDS := 0.9

var _runs_left: int = 0
var _selected: int = 0
var _armed: bool = false   # FORFEIT was pressed once; a second press confirms
var _age: float = 0.0
var _score: int = 0
var _score_label: Label
var _rows: Array[Label] = []
var _clock: Label


func _ready() -> void:
	super._ready()
	_runs_left = int(ctx.get("runs_left", 0))
	var result: MiniGameResult = ctx.get("result")
	_score = result.score if result != null else 0
	_build()


func _process(delta: float) -> void:
	super._process(delta)
	_age += delta
	var shown := int(round(float(_score) * minf(_age / COUNT_SECONDS, 1.0)))
	_score_label.text = str(shown)
	_clock.text = ("%d s and the remaining %s forfeited" % [ceili(idle_left()), _runs_text(_runs_left)]) \
			if _runs_left > 0 else ""
	_refresh_rows()


func _on_input(event: InputEvent) -> void:
	if _age < INPUT_DELAY:
		return
	if _runs_left > 0:
		if event.is_action_pressed(&"move_up") or event.is_action_pressed(&"move_down"):
			_selected = 1 - _selected
			_armed = false
		elif event.is_action_pressed(&"act") or event.is_action_pressed(&"start"):
			_take()
		elif event.is_action_pressed(&"back"):
			_selected = 0
			_armed = false
	elif event.is_action_pressed(&"act") or event.is_action_pressed(&"start") \
			or event.is_action_pressed(&"back"):
		finish(CabinetFlow.DONE)


func _take() -> void:
	if _selected == 0:
		finish(CabinetFlow.DONE)
	elif _armed:
		finish(CabinetFlow.FORFEIT)
	else:
		_armed = true


static func _runs_text(count: int) -> String:
	return "%d run%s" % [count, "" if count == 1 else "s"]


# --- drawing -------------------------------------------------------------------

func _build() -> void:
	var total := maxi(int(ctx.get("runs", 1)), _runs_left + 1)
	var done := total - _runs_left
	var game_id := StringName(ctx.get("game_id", ctx.get("last_game_id", "")))
	_add_label(&"Small", "RUN %d OF %d" % [done, total], 16.0, Color(0.8, 0.82, 0.95))
	_add_label(&"Title", GameCatalog.name_for(game_id), 34.0, Color(1, 0.89, 0.58))
	_score_label = _add_label(&"Display", "0", 66.0, Color(1, 0.87, 0.55))

	var rank := int(ctx.get("rank", 0))
	var line := "RANK #%d ON THIS GAME'S BOARD" % rank if rank > 0 \
			else ("SCORE NOT SENT - SORRY" if bool(ctx.get("submit_failed", false)) else "")
	_add_label(&"Body", line, 104.0, Color(0.9, 0.9, 1))

	var labels: Array[String] = []
	if _runs_left > 0:
		labels = ["CONTINUE  -  %s left" % _runs_text(_runs_left), "FORFEIT"]
	else:
		labels = ["THANK YOU FOR PLAYING", "FINISH"]
	var top := 140.0 if _runs_left > 0 else 150.0
	for i in labels.size():
		_rows.append(_add_label(&"Body", labels[i], top + 26.0 * i, Color.WHITE))
	if _runs_left == 0:
		_rows[0].add_theme_color_override(&"font_color", Color(0.75, 0.9, 0.75))
	_clock = _add_label(&"Small", "", 238.0, Color(0.6, 0.62, 0.8))


func _refresh_rows() -> void:
	if _runs_left == 0:
		_rows[1].text = "> FINISH <"
		_rows[1].add_theme_color_override(&"font_color", Color(1, 0.92, 0.55))
		return
	for i in _rows.size():
		var on := i == _selected
		var text := "CONTINUE  -  %s left" % _runs_text(_runs_left) if i == 0 else \
				("PRESS AGAIN TO FORFEIT %s" % _runs_text(_runs_left) if _armed else "FORFEIT")
		_rows[i].text = ("> " if on else "  ") + text
		_rows[i].add_theme_color_override(&"font_color",
				(Color(1, 0.55, 0.45) if i == 1 and _armed else Color(1, 0.92, 0.55))
				if on else Color(0.72, 0.74, 0.9))


func _add_label(variation: StringName, text: String, top: float, colour: Color) -> Label:
	var label := Label.new()
	label.theme_type_variation = variation
	label.add_theme_color_override(&"font_color", colour)
	label.text = text
	label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	label.offset_top = top
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	return label
