class_name AttractScreen
extends Screen
## ATTRACT: what the cabinet shows while nobody is playing.
##
## A looped recording of real gameplay with the cabinet's message over it. The
## recording is `assets/game/attract/demo.ogv` (made with
## `tools/record_attract.sh`); until it exists, or if it cannot be decoded, the
## night-sky backdrop stands in so the text still shows.
##
## The wording is deliberate. Play It Forward is a social enterprise, not a
## foundation, so the text says what happens ("80% is shared with people in
## need") and never uses charity, donation or foundation language.
##
## Any press of the stick or a button reports DONE, which leads to MENU. No
## limit: ATTRACT is where the cabinet rests.

const VIDEO_PATH := "res://assets/game/attract/demo.ogv"
## Seconds each message stays up, and how long it takes to fade in and out.
const LINE_SECONDS := 3.5
const FADE_SECONDS := 0.45
## How often the shared total is asked for again while the screen is up.
const TOTAL_REFRESH_SECONDS := 300.0

var _video: VideoStreamPlayer = null
var _line: Label = null
var _prompt: Label = null
var _lines: Array[String] = []
var _line_index: int = 0
var _line_clock: float = 0.0
var _clock: float = 0.0
var _refresh_clock: float = 0.0
var _total: int = -1


func _ready() -> void:
	super._ready()
	_build()
	_set_lines()
	_show_line()
	_fetch_total()


func _process(delta: float) -> void:
	super._process(delta)
	_clock += delta
	_line_clock += delta
	if _line_clock >= LINE_SECONDS:
		_line_clock = 0.0
		_line_index = (_line_index + 1) % _lines.size()
		_show_line()
	_line.modulate.a = clampf(minf(_line_clock, LINE_SECONDS - _line_clock) / FADE_SECONDS,
			0.0, 1.0)
	_prompt.visible = ShellUi.blink(_clock)
	_refresh_clock += delta
	if _refresh_clock >= TOTAL_REFRESH_SECONDS:
		_refresh_clock = 0.0
		_fetch_total()


func _on_input(event: InputEvent) -> void:
	# A press (or a tilt of the stick past its deadzone), not a release, so
	# letting go of a button never wakes the cabinet.
	for action in PLAYER_ACTIONS:
		if event.is_action_pressed(action):
			finish(CabinetFlow.DONE)
			return


# --- content -----------------------------------------------------------------

func _set_lines() -> void:
	_lines = ["80% IS SHARED WITH\nPEOPLE IN NEED!", "PLAY. SCORE. SHARE.",
			"BEAT TODAY'S BEST\nON THE BOARDS!"]
	if _total >= 0:
		_lines.insert(1, "SHARED SO FAR\n%s" % Pricing.format_rupiah(_total))
	_line_index = mini(_line_index, _lines.size() - 1)


func _show_line() -> void:
	_line.text = _lines[_line_index]


func _fetch_total() -> void:
	var reply: Dictionary = await Api.get_shared_total()
	if not is_inside_tree():
		return
	var total := ShellUi.shared_total(reply)
	if total < 0 or total == _total:
		return
	_total = total
	var showing := _lines[_line_index]
	_set_lines()
	# Keep whatever message is on screen on screen; the new one joins the loop.
	var kept := _lines.find(showing)
	if kept >= 0:
		_line_index = kept


# --- drawing -----------------------------------------------------------------

func _build() -> void:
	add_child(ShellBackdrop.new())
	_try_video()

	# A dark veil so the text reads over any footage.
	var veil := ColorRect.new()
	veil.color = Color(0.03, 0.02, 0.08, 0.38)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil)

	var title := ShellUi.label("PLAY TO GIVE", &"Display", ShellUi.GOLD)
	title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 34.0
	add_child(title)

	_line = ShellUi.label("", &"Title", ShellUi.BRIGHT)
	_line.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_line.custom_minimum_size = Vector2(420.0, 40.0)
	_line.offset_left = -210.0
	_line.offset_right = 210.0
	_line.offset_top = -8.0
	_line.offset_bottom = 32.0
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_line)

	_prompt = ShellUi.label("PRESS START", &"Heading", ShellUi.GOLD)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_prompt.offset_top = -44.0
	_prompt.offset_bottom = -26.0
	add_child(_prompt)


## Plays the recording if it is there. A missing or undecodable file is not an
## error: the backdrop under it is a complete attract screen.
func _try_video() -> void:
	if not ResourceLoader.exists(VIDEO_PATH):
		return
	var stream := load(VIDEO_PATH) as VideoStream
	if stream == null:
		return
	_video = VideoStreamPlayer.new()
	_video.stream = stream
	_video.expand = true
	_video.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# A loop that restarts itself, so it also works on builds where the
	# player has no loop switch.
	_video.finished.connect(_video.play)
	add_child(_video)
	_video.play()
