class_name PlaceholderScreen
extends Screen
## Stands in for every screen that has not been built yet, so the whole flow
## can be walked from attract to results with the keyboard.
##
## It shows the state's name, how long the screen may idle, and a short list
## of choices (stick up/down, ACT to take one, BACK to go back). The few
## states that need the backend to move on do that one call here against
## whatever `Api.client` is, which is the MockApi until thread 2.
##
## A real screen replaces a placeholder by being added to Cabinet.SCREENS; it
## should not copy the backend calls made below -- those are the placeholder's
## shortcuts, and each owning thread writes the real version.

const State := CabinetFlow.State
const PAY_POLL_SECONDS := 0.5

var _choices: Array[Dictionary] = []
var _selected: int = 0
var _info: Label
var _list: VBoxContainer
var _busy: bool = false
var _poll_left: float = 0.0
var _note: String = ""


func _ready() -> void:
	super._ready()
	_choices = _make_choices()
	_build()
	match state:
		State.CREATING_ORDER:
			_create_order()
		State.SUBMITTING:
			_submit()


func _process(delta: float) -> void:
	super._process(delta)
	if state == State.AWAITING_PAYMENT and not _busy:
		_poll_left -= delta
		if _poll_left <= 0.0:
			_poll_left = PAY_POLL_SECONDS
			_poll_payment()
	if _info != null:
		_info.text = _info_text()


func _on_input(event: InputEvent) -> void:
	if _busy:
		return
	if event.is_action_pressed(&"move_up"):
		_move_selection(-1)
	elif event.is_action_pressed(&"move_down"):
		_move_selection(1)
	elif event.is_action_pressed(&"act") or (state == State.ATTRACT
			and event.is_action_pressed(&"start")):
		_take(_selected)
	elif event.is_action_pressed(&"back"):
		_go_back()


func _on_idle_timeout() -> void:
	if state == State.PICK_GAME:
		_start_game(GameCatalog.random_id(StringName(ctx.get("last_game_id", ""))))
	else:
		super._on_idle_timeout()


# --- what each state offers --------------------------------------------------

func _make_choices() -> Array[Dictionary]:
	match state:
		State.ATTRACT:
			return [_choice("PRESS START")]
		State.MENU:
			return [_choice("PLAY", CabinetFlow.DONE, {"choice": "play"}),
					_choice("BOARDS", CabinetFlow.DONE, {"choice": "boards"}),
					_choice("TOP PAYERS", CabinetFlow.DONE, {"choice": "top_payers"})]
		State.BOARDS, State.TOP_PAYERS:
			return [_choice("BACK TO MENU")]
		State.NAME_ENTRY:
			return [_choice("ENTER NAME 'Player'", CabinetFlow.DONE, {"name": "Player"}),
					_choice("SKIP (Anonymous)", CabinetFlow.DONE, {"name": ""})]
		State.TIER_SELECT:
			var out: Array[Dictionary] = []
			for tier in Pricing.TIERS:
				out.append(_choice("%s  =  %d run(s)" % [Pricing.format_rupiah(tier["amount"]),
						tier["runs"]], CabinetFlow.DONE,
						{"amount": tier["amount"], "runs": tier["runs"]}))
			out.append(_choice("CUSTOM %s  =  %d runs (its maximum)" % [
					Pricing.format_rupiah(55000), Pricing.max_custom_runs(55000)],
					CabinetFlow.DONE,
					{"amount": 55000, "runs": Pricing.max_custom_runs(55000)}))
			return out
		State.AWAITING_PAYMENT:
			return [_choice("PAY NOW (emulator markPaid)")]
		State.PICK_GAME:
			var out: Array[Dictionary] = [_choice("RANDOM")]
			for id in GameCatalog.ids():
				out.append(_choice(GameCatalog.name_for(id), &"pick", {"game_id": id}))
			return out
		State.RESULTS, State.ERROR, State.OFFLINE:
			return [_choice("CONTINUE")]
	return []


static func _choice(label: String, kind: StringName = CabinetFlow.DONE,
		data: Dictionary = {}) -> Dictionary:
	return {"label": label, "kind": kind, "data": data}


func _take(index: int) -> void:
	if index < 0 or index >= _choices.size():
		return
	var choice := _choices[index]
	match state:
		State.AWAITING_PAYMENT:
			_pay_now()
		State.PICK_GAME:
			if choice["kind"] == &"pick":
				_start_game(choice["data"]["game_id"])
			else:
				_start_game(GameCatalog.random_id(StringName(ctx.get("last_game_id", ""))))
		_:
			finish(choice["kind"], choice["data"])


func _go_back() -> void:
	# The player has paid, so these cannot be backed out of.
	if state in [State.PICK_GAME, State.PAID, State.CREATING_ORDER, State.SUBMITTING,
			State.RESULTS, State.ATTRACT, State.OFFLINE]:
		return
	finish(CabinetFlow.BACK)


func _move_selection(step: int) -> void:
	if _choices.is_empty():
		return
	_selected = posmod(_selected + step, _choices.size())
	_refresh_list()


# --- the backend shortcuts ---------------------------------------------------

func _create_order() -> void:
	_busy = true
	var reply: Dictionary = await Api.create_order(String(ctx.get("name", "")),
			int(ctx.get("amount", 0)), int(ctx.get("runs", 1)))
	if not is_inside_tree():
		return
	if reply["ok"]:
		finish(CabinetFlow.DONE, {"order_id": reply["data"]["order_id"],
				"qr": reply["data"]["qr"], "runs_left": int(ctx.get("runs", 1)),
				"message": ""})
	elif reply["code"] == "NAME_NOT_ALLOWED":
		finish(CabinetFlow.REJECTED, {"message": "That name is not allowed."})
	else:
		finish(CabinetFlow.FAILED, {"message": "Could not create the order (%s)." % reply["code"]})


func _pay_now() -> void:
	_busy = true
	await Api.dev_mark_paid(String(ctx.get("order_id", "")))
	_busy = false
	_poll_left = 0.0


func _poll_payment() -> void:
	_busy = true
	var reply: Dictionary = await Api.check_order(String(ctx.get("order_id", "")))
	_busy = false
	if not is_inside_tree():
		return
	if reply["ok"] and reply["data"]["status"] == "paid":
		finish(CabinetFlow.DONE, {"paid": true})
	elif reply["ok"] and reply["data"]["status"] in ["expired", "cancelled", "failed"]:
		finish(CabinetFlow.TIMEOUT)


func _start_game(game_id: StringName) -> void:
	_busy = true
	var reply: Dictionary = await Api.start_session(String(ctx.get("order_id", "")), game_id)
	if not is_inside_tree():
		return
	if reply["ok"]:
		finish(CabinetFlow.DONE, {"game_id": game_id,
				"session_id": reply["data"]["session_id"],
				"runs_left": int(reply["data"]["runs_left"])})
	else:
		# Thread 6 owns the real failure screen. Until then: say so and let
		# the player try again.
		_busy = false
		_idle = 0.0
		_note = "start failed: %s" % reply["code"]


func _submit() -> void:
	_busy = true
	var result: MiniGameResult = ctx.get("result")
	var reply: Dictionary = await Api.submit_score(String(ctx.get("session_id", "")),
			result.score if result != null else 0)
	if not is_inside_tree():
		return
	# A failed submit is queued for retry by thread 6; the player still sees
	# their result either way.
	finish(CabinetFlow.DONE, {"rank": reply["data"].get("rank", 0) if reply["ok"] else 0})


# --- drawing -----------------------------------------------------------------

func _build() -> void:
	var title := _label(&"Title", Color(1, 0.89, 0.58))
	title.text = CabinetFlow.state_name(state).replace("_", " ")
	title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 18.0
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)

	var tag := _label(&"Small", Color(0.6, 0.62, 0.8))
	tag.text = "placeholder screen"
	tag.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	tag.offset_top = 40.0
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(tag)

	_list = VBoxContainer.new()
	_list.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_list.offset_left = 90.0
	_list.offset_right = -90.0
	_list.offset_top = 70.0
	_list.add_theme_constant_override(&"separation", 3)
	add_child(_list)
	_refresh_list()

	_info = _label(&"Small", Color(0.78, 0.8, 0.95))
	_info.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_info.offset_top = -48.0
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_info)

	var message := String(ctx.get("message", ""))
	if not message.is_empty():
		var note := _label(&"Small", Color(1, 0.55, 0.45))
		note.text = message
		note.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		note.offset_top = 54.0
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(note)


func _refresh_list() -> void:
	for child in _list.get_children():
		child.queue_free()
	for i in _choices.size():
		var row := _label(&"Small", Color(1, 0.92, 0.62) if i == _selected
				else Color(0.8, 0.82, 0.95))
		row.text = ("> " if i == _selected else "   ") + String(_choices[i]["label"])
		_list.add_child(row)


func _info_text() -> String:
	var limit := "no time limit"
	if idle_seconds > 0.0:
		limit = "%s in %.0f s%s" % ["times out" if resets_on_input else "moves on",
				idle_left(), " of no input" if resets_on_input else ""]
	return "%s%s\nstick: choose   ACT: take   BACK: back" % [
			limit, ("\n" + _note) if not _note.is_empty() else ""]


static func _label(variation: StringName, colour: Color) -> Label:
	var label := Label.new()
	label.theme_type_variation = variation
	label.add_theme_color_override(&"font_color", colour)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
