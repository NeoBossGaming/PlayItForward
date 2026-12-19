class_name PickGameScreen
extends Screen
## PICK_GAME: the player has paid and chooses what to play -- before EVERY run.
##
## Two ways to choose, both on the same list:
##
##   * ROULETTE (the first row, selected by default): the cursor spins across
##     the games, slows down and lands on one that is never the game just
##     played, so two runs in a row cannot be the same game.
##   * Any game's own row: a manual pick, taken at once.
##
## Running out of the idle time spins the roulette for the player, because they
## have paid and the cabinet must not sit on this screen. The screen starts the
## backend session itself and reports DONE with the game, the session and the
## runs left; a start that keeps failing is reported as FAILED.

const ROULETTE_ROW := 0
## The cursor steps fast and slows down like a wheel running out of speed.
const SPIN_FAST := 0.05
const SPIN_SLOW := 0.30
const SPIN_LAPS := 3
## The landed game stays lit for a moment so the player sees what was chosen.
const LAND_HOLD := 0.9
const MAX_START_FAILURES := 3

var _ids: Array[StringName] = []
var _selected: int = ROULETTE_ROW
var _rows: Array[Label] = []
var _note: Label
var _clock: Label

var _locked: bool = false
var _spinning: bool = false
var _spin_step: int = 0
var _spin_steps: int = 0
var _spin_wait: float = 0.0
var _spin_from: int = 0
var _target: int = 0
var _hold: float = -1.0
var _failures: int = 0
var _flash: float = 0.0


func _ready() -> void:
	super._ready()
	_ids = GameCatalog.ids()
	_build()


func _process(delta: float) -> void:
	super._process(delta)
	_flash += delta
	if _spinning:
		_spin_wait -= delta
		while _spinning and _spin_wait <= 0.0:
			_spin_tick()
	elif _hold >= 0.0:
		_hold -= delta
		if _hold < 0.0:
			_start_game(_ids[_target])
	if _clock != null:
		_clock.text = "" if _locked else "no choice in %d s: roulette picks for you" \
				% ceili(idle_left())
	_refresh_rows()


func _on_input(event: InputEvent) -> void:
	if _locked:
		return
	if event.is_action_pressed(&"move_up"):
		_selected = posmod(_selected - 1, _ids.size() + 1)
	elif event.is_action_pressed(&"move_down"):
		_selected = posmod(_selected + 1, _ids.size() + 1)
	elif event.is_action_pressed(&"act") or event.is_action_pressed(&"start"):
		if _selected == ROULETTE_ROW:
			_spin()
		else:
			_start_game(_ids[_selected - 1])
	# BACK means nothing here: the player has paid.


func _on_idle_timeout() -> void:
	if not _locked:
		_spin()


# --- the roulette --------------------------------------------------------------

## Pick the winner first, then animate towards it: the animation is only a
## show, so it cannot make the result unfair or repeat the last game.
func _spin() -> void:
	_locked = true
	_note.text = ""
	_target = _ids.find(GameCatalog.random_id(StringName(ctx.get("last_game_id", ""))))
	_spin_from = randi() % _ids.size()
	_spin_steps = _ids.size() * SPIN_LAPS + posmod(_target - _spin_from, _ids.size())
	_spin_step = 0
	_spin_wait = 0.0
	_spinning = true


func _spin_tick() -> void:
	var cursor := posmod(_spin_from + _spin_step, _ids.size())
	_selected = cursor + 1
	Audio.sfx(&"tick", 1.0 + 0.5 * float(_spin_step) / float(maxi(_spin_steps, 1)))
	if _spin_step >= _spin_steps:
		_spinning = false
		_hold = LAND_HOLD
		_flash = 0.0
		Audio.sfx(&"confirm")
		return
	var progress := float(_spin_step) / float(_spin_steps)
	_spin_wait += lerpf(SPIN_FAST, SPIN_SLOW, pow(progress, 2.5))
	_spin_step += 1


# --- starting the run ----------------------------------------------------------

func _start_game(game_id: StringName) -> void:
	_locked = true
	_selected = _ids.find(game_id) + 1
	var reply: Dictionary = await Api.start_session(String(ctx.get("order_id", "")), game_id)
	if not is_inside_tree():
		return
	if reply["ok"]:
		finish(CabinetFlow.DONE, {"game_id": game_id,
				"session_id": reply["data"]["session_id"],
				"runs_left": int(reply["data"]["runs_left"]), "message": ""})
		return
	_failures += 1
	if _failures >= MAX_START_FAILURES:
		finish(CabinetFlow.FAILED, {"message": "Could not start the game (%s)." % reply["code"]})
		return
	_note.text = "Could not start. Try again."
	_selected = ROULETTE_ROW
	_idle = 0.0
	_locked = false


# --- drawing -------------------------------------------------------------------

func _build() -> void:
	var total := maxi(int(ctx.get("runs", 1)), int(ctx.get("runs_left", 1)))
	var number := total - int(ctx.get("runs_left", 1)) + 1
	_add_label(&"Title", "PICK YOUR GAME", 18.0, Color(1, 0.89, 0.58))
	_add_label(&"Small", "RUN %d OF %d" % [number, total], 40.0, Color(0.8, 0.82, 0.95))

	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	column.offset_left = 120.0
	column.offset_right = -120.0
	column.offset_top = 72.0
	column.add_theme_constant_override(&"separation", 6)
	add_child(column)
	var texts: Array[String] = ["ROULETTE  -  SURPRISE ME"]
	for id in _ids:
		texts.append(GameCatalog.name_for(id))
	for text in texts:
		var row := Label.new()
		row.theme_type_variation = &"Body"
		row.text = text
		row.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(row)
		_rows.append(row)

	_note = _add_label(&"Small", String(ctx.get("message", "")), 206.0, Color(1, 0.55, 0.45))
	_clock = _add_label(&"Small", "", 240.0, Color(0.6, 0.62, 0.8))
	_refresh_rows()


func _refresh_rows() -> void:
	for i in _rows.size():
		var row := _rows[i]
		var on := i == _selected
		var text := row.text.trim_prefix("> ").trim_prefix("  ")
		if on and not _spinning and _hold >= 0.0 and fmod(_flash, 0.3) > 0.15:
			row.modulate = Color(1, 1, 1, 0.4)
		else:
			row.modulate = Color(1, 1, 1, 1)
		row.add_theme_color_override(&"font_color",
				Color(1, 0.92, 0.55) if on else Color(0.72, 0.74, 0.9))
		row.text = ("> " if on else "  ") + text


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
