class_name TopPayersScreen
extends Screen
## TOP_PAYERS: who has paid the most. One name for this week, one name for
## all time, and the next few behind the all-time leader. ACT or BACK returns
## to the menu; the 30 s idle clock sends the cabinet back to attract.
##
## Only the names players typed for themselves are shown, as typed (names were
## already filtered when the order was made).

const BEHIND_SHOWN := 4

var _body: Label = null
var _status: String = "LOADING..."


func _ready() -> void:
	super._ready()
	_build()
	_load()


func _on_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"act") or event.is_action_pressed(&"back"):
		finish(CabinetFlow.DONE)


func _load() -> void:
	var reply: Dictionary = await Api.get_top_payers()
	if not is_inside_tree():
		return
	if not reply["ok"]:
		_body.text = "CAN'T LOAD THE LIST"
		return
	_body.text = compose(reply["data"])


## The text of the whole board for a get_top_payers reply. Static so a test
## can check it without a scene. Reads the backend's names (`this_week`,
## `total_paid`) and the mock's older ones (`weekly`, `amount`).
static func compose(data: Dictionary) -> String:
	var rows: Array = data.get("all_time", [])
	var week: Variant = data.get("this_week", data.get("weekly", null))
	var lines := PackedStringArray()
	lines.append("THIS WEEK")
	lines.append(_line(week) if week is Dictionary and not (week as Dictionary).is_empty()
			else "NOBODY YET")
	lines.append("")
	lines.append("ALL TIME")
	lines.append(_line(rows[0]) if not rows.is_empty() else "NOBODY YET")
	if rows.size() > 1:
		lines.append("")
		for i in range(1, mini(rows.size(), 1 + BEHIND_SHOWN)):
			lines.append("%d  %s" % [i + 1, _line(rows[i])])
	return "\n".join(lines)


static func _line(row: Variant) -> String:
	var entry: Dictionary = row
	var paid := int(entry.get("total_paid", entry.get("amount", 0)))
	return "%s  %s" % [String(entry.get("name", "?")).left(12), Pricing.format_rupiah(paid)]


func _build() -> void:
	add_child(ShellBackdrop.new())

	var title := ShellUi.label("TOP PAYERS", &"Title", ShellUi.GOLD)
	title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 16.0
	add_child(title)

	_body = ShellUi.label(_status, &"Body", ShellUi.BRIGHT)
	_body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_body.offset_left = 60.0
	_body.offset_right = -60.0
	_body.offset_top = 50.0
	_body.offset_bottom = -30.0
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_body)

	var hint := ShellUi.label("ACT: MENU", &"Small", ShellUi.DIM)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -22.0
	hint.offset_bottom = -8.0
	add_child(hint)
