extends Node
## What must survive a reboot or a lost connection, kept in one small file.
##
## Two things, both money-adjacent:
##
##   * the order a player has paid for (or is paying for) and the runs they
##     have left, so a power cut mid-order does not eat the runs;
##   * scores whose submitScore did not get through, so a run is not lost
##     because the wifi blinked at the wrong moment.
##
## Screens call `set_order()` when an order is created, `set_runs_left()` as
## runs are used, and `clear_order()` on any final outcome. A score that
## cannot be submitted goes to `queue_score()`; `flush_scores()` retries the
## queue, and runs by itself at boot and whenever the cabinet comes back online.
##
## The file is JSON, written to a temporary name and renamed over the old one
## so a power cut mid-write cannot leave half a file. A file that cannot be
## read is treated as empty (and left alone until the next write).

signal changed

const PATH := "user://journal.json"

## Where the journal lives. Tests point this somewhere else.
var path: String = PATH

var _order: Dictionary = {}
var _scores: Array[Dictionary] = []
var _flushing: bool = false


func _ready() -> void:
	reload()
	Api.online_changed.connect(_on_online_changed)
	flush_scores.call_deferred()


## Read the file again. Anything unreadable leaves the journal empty.
func reload() -> void:
	_order = {}
	_scores = []
	if not FileAccess.file_exists(path):
		return
	var json := JSON.new()  # not JSON.parse_string: that logs an engine error on bad input
	var parsed: Variant = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
	if not parsed is Dictionary:
		push_warning("Journal: %s is unreadable, starting empty" % path)
		return
	var order: Variant = parsed.get("order", {})
	if order is Dictionary and not String(order.get("order_id", "")).is_empty():
		_order = {"order_id": String(order["order_id"]), "runs_left": int(order.get("runs_left", 0))}
	var scores: Variant = parsed.get("scores", [])
	if scores is Array:
		for entry in scores:
			if entry is Dictionary and not String(entry.get("session_id", "")).is_empty():
				_scores.append({"session_id": String(entry["session_id"]),
						"score": int(entry.get("score", 0))})


# --- the pending order -------------------------------------------------------

## The order in progress: {"order_id", "runs_left"}, or {} when there is none.
func order() -> Dictionary:
	return _order.duplicate()


func set_order(order_id: String, runs_left: int) -> void:
	_order = {"order_id": order_id, "runs_left": runs_left}
	_save()


func set_runs_left(runs_left: int) -> void:
	if _order.is_empty():
		return
	_order["runs_left"] = runs_left
	_save()


func clear_order() -> void:
	if _order.is_empty():
		return
	_order = {}
	_save()


# --- scores that did not get through ----------------------------------------

func pending_scores() -> Array[Dictionary]:
	return _scores.duplicate(true)


## Remember a score to send later. One entry per session: a session can
## only be scored once, so queuing it twice keeps the first.
func queue_score(session_id: String, score: int) -> void:
	for entry in _scores:
		if entry["session_id"] == session_id:
			return
	_scores.append({"session_id": session_id, "score": score})
	_save()


## Try to send every queued score. A score leaves the queue when the backend
## took it, or answers that it never will (the session is unknown, or already
## scored). Anything else -- no connection, a server error -- stays queued.
## Returns how many are still waiting.
func flush_scores() -> int:
	if _flushing:
		return _scores.size()
	_flushing = true
	for entry in pending_scores():
		var reply: Dictionary = await Api.submit_score(entry["session_id"], entry["score"])
		if reply["ok"] or reply["code"] in ["ALREADY_SUBMITTED", "SESSION_NOT_FOUND",
				"INVALID_REQUEST"]:
			_remove_score(entry["session_id"])
		elif reply["code"] in ["NETWORK", "SERVER_ERROR", ApiClient.NOT_IMPLEMENTED]:
			break  # the rest would fail the same way
	_flushing = false
	return _scores.size()


func _remove_score(session_id: String) -> void:
	for i in _scores.size():
		if _scores[i]["session_id"] == session_id:
			_scores.remove_at(i)
			_save()
			return


func _on_online_changed(online: bool) -> void:
	if online:
		flush_scores()


# --- the file ----------------------------------------------------------------

func _save() -> void:
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		push_warning("Journal: cannot write %s (%s)" % [temporary, error_string(FileAccess.get_open_error())])
		return
	file.store_string(JSON.stringify({"order": _order, "scores": _scores}))
	file.close()
	if DirAccess.rename_absolute(temporary, path) != OK:
		# Some file systems will not rename over an existing file.
		DirAccess.remove_absolute(path)
		DirAccess.rename_absolute(temporary, path)
	changed.emit()
