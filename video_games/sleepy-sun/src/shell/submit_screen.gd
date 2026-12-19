class_name SubmitScreen
extends Screen
## SUBMITTING: the run is over; send its score to the backend.
##
## Shows "saving" for as long as it takes, tries a few times when the network
## hiccups, and then moves on either way: the player always sees their score.
## A score that could not be sent is reported as rank 0 with `submit_failed`.

const ATTEMPTS := 3
const RETRY_SECONDS := 0.6


func _ready() -> void:
	super._ready()
	var label := Label.new()
	label.theme_type_variation = &"Title"
	label.text = "SAVING YOUR SCORE..."
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	_submit()


func _submit() -> void:
	var result: MiniGameResult = ctx.get("result")
	var score := result.score if result != null else 0
	var rank := 0
	var failed := true
	for attempt in ATTEMPTS:
		var reply: Dictionary = await Api.submit_score(String(ctx.get("session_id", "")), score)
		if not is_inside_tree():
			return
		if reply["ok"]:
			rank = int(reply["data"].get("rank", 0))
			failed = false
			break
		# The backend already has it: retrying cannot help.
		if reply["code"] == "ALREADY_SUBMITTED" or reply["code"] == "SESSION_NOT_FOUND":
			break
		await get_tree().create_timer(RETRY_SECONDS * idle_scale_for_tests()).timeout
		if not is_inside_tree():
			return
	finish(CabinetFlow.DONE, {"rank": rank, "submit_failed": failed})


func idle_scale_for_tests() -> float:
	return Cabinet.idle_scale
