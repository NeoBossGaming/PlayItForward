class_name PaymentScreen
extends Screen
## CREATING_ORDER and AWAITING_PAYMENT: from "the player chose a price" to
## "the backend says it is paid".
##
## One script serves both states because they are one thought: the first asks
## the backend for an order, the second waits for it to be paid.
##
##   CREATING_ORDER    a spinner while `create_order` runs. DONE -> the order,
##                     REJECTED -> the name was refused, FAILED -> anything else.
##   AWAITING_PAYMENT  placeholder QR, amount, runs, a countdown, MORE TIME
##                     (last 20 s, while extensions remain) and CANCEL.
##
## Payment is only ever believed from the backend: the screen polls
## `check_order` and finishes DONE when it says "paid". The countdown is the
## time to scan and pay and has nothing to do with game time. It is the base
## class's idle clock (a fixed window, input does not reset it), so the
## Cabinet's `idle_scale` shrinks it in tests like every other screen.
##
## What this screen does NOT do: cancel the order. Leaving without paying
## sends the Cabinet to MENU, and `Cabinet._end_visit()` calls cancel_order.

const State := CabinetFlow.State

## Seconds between check_order calls; a network error doubles it up to the cap.
const POLL_SECONDS := 3.0
const POLL_MAX_SECONDS := 8.0
## MORE TIME is offered when this many seconds (or fewer) remain.
const MORE_TIME_WINDOW := 20.0
const EXTEND_SECONDS := 60.0
## The backend allows three; the first extend reply replaces this guess.
const MAX_EXTENSIONS := 3
## The countdown follows the backend's `remaining` when it drifts further than
## this from the local clock.
const RESYNC_TOLERANCE := 1.5

## Overridable so a test need not wait two seconds per poll.
var poll_seconds: float = POLL_SECONDS

var extensions_left: int = MAX_EXTENSIONS
var reconnecting: bool = false
var qr: QrView = null

var _poll_left: float = 0.0
var _poll_failures: int = 0
var _polling: bool = false
var _extending: bool = false
var _leaving: bool = false
var _finished: bool = false
var _flash_left: float = 0.0
var _clock: float = 0.0

var _time_label: Label
var _status_label: Label
var _more_label: Label
var _cancel_label: Label
var _spinner: Label


func _ready() -> void:
	super._ready()
	if state == State.CREATING_ORDER:
		_build_creating()
		_create_order()
	else:
		_build_awaiting()


func _process(delta: float) -> void:
	_clock += delta
	if state == State.CREATING_ORDER:
		_spinner.text = "PREPARING YOUR ORDER" + ".".repeat(1 + int(_clock * 3.0) % 3)
		return
	super._process(delta)
	if _finished or _leaving:
		return
	_poll_left -= delta
	if _poll_left <= 0.0 and not _polling:
		_poll_left = minf(poll_seconds * pow(2.0, _poll_failures), POLL_MAX_SECONDS)
		_poll_payment()
	_flash_left = maxf(_flash_left - delta, 0.0)
	_refresh()


func _on_input(event: InputEvent) -> void:
	if state != State.AWAITING_PAYMENT or _finished or _leaving:
		return
	# Debug builds only: pay for the current order the way the emulator would,
	# so the whole flow can be walked without a gateway. An exported cabinet
	# must not be able to give free plays.
	if OS.is_debug_build() and event.is_action_pressed(&"debug_mark_paid"):
		Api.dev_mark_paid(String(ctx.get("order_id", "")))
		return
	if event.is_action_pressed(&"act") or event.is_action_pressed(&"start"):
		if can_extend():
			_extend()
	elif event.is_action_pressed(&"back"):
		_leave(CabinetFlow.BACK)


func _on_idle_timeout() -> void:
	if state == State.AWAITING_PAYMENT:
		_leave(CabinetFlow.TIMEOUT)


# --- the countdown -----------------------------------------------------------

## Seconds left in the payment window, in real (unscaled) seconds.
func remaining() -> float:
	return idle_left() / _scale()


## MORE TIME is offered only near the end and only while extensions remain.
func can_extend() -> bool:
	return not _extending and extensions_left > 0 and remaining() <= MORE_TIME_WINDOW


func _scale() -> float:
	return maxf(Cabinet.idle_scale, 0.001)


static func format_time(seconds: float) -> String:
	var whole := int(ceilf(maxf(seconds, 0.0)))
	return "%d:%02d" % [whole / 60, whole % 60]


# --- CREATING_ORDER ----------------------------------------------------------

func _create_order() -> void:
	var reply: Dictionary = await Api.create_order(String(ctx.get("name", "")),
			int(ctx.get("amount", 0)), int(ctx.get("runs", 1)))
	if not is_inside_tree():
		return
	if reply["ok"]:
		var data: Dictionary = reply["data"]
		# Written the moment the order exists, so a power cut while the player
		# is paying cannot lose the runs (Cabinet resumes it at boot).
		Journal.set_order(String(data["order_id"]), int(ctx.get("runs", 1)))
		finish(CabinetFlow.DONE, {"order_id": data["order_id"], "qr": data["qr"],
				"qr_image": data.get("qr_image", ""),
				"qr_url": data.get("qr_url", ""),
				"expires_at": data.get("expires_at", 0.0),
				"runs_left": int(ctx.get("runs", 1)), "message": ""})
	elif reply["code"] == "NAME_NOT_ALLOWED":
		finish(CabinetFlow.REJECTED, {"message": "That name is not allowed."})
	else:
		finish(CabinetFlow.FAILED,
				{"message": "Could not create the order (%s)." % reply["code"]})


# --- AWAITING_PAYMENT --------------------------------------------------------

func _poll_payment() -> void:
	_polling = true
	var reply: Dictionary = await Api.check_order(String(ctx.get("order_id", "")))
	_polling = false
	if not is_inside_tree() or _finished or _leaving:
		return
	if not reply["ok"]:
		# A hiccup is not a verdict: keep the window running and keep asking.
		_poll_failures += 1
		reconnecting = true
		return
	_poll_failures = 0
	reconnecting = false
	var data: Dictionary = reply["data"]
	match String(data.get("status", "")):
		"paid":
			_finish_once(CabinetFlow.DONE, {"paid": true})
		"expired", "cancelled", "failed":
			_finish_once(CabinetFlow.TIMEOUT)
		_:
			_resync(float(data.get("remaining", -1.0)))


## Trust the backend's clock over ours when they disagree, which also picks up
## an extension that was granted but whose reply we never saw.
func _resync(backend_remaining: float) -> void:
	# Tests shrink the window with Cabinet.idle_scale; the backend's clock does
	# not shrink with it, so there is nothing to compare then.
	if backend_remaining < 0.0 or not is_equal_approx(_scale(), 1.0):
		return
	if absf(backend_remaining - remaining()) > RESYNC_TOLERANCE:
		idle_seconds = _idle + backend_remaining * _scale()


func _extend() -> void:
	_extending = true
	var reply: Dictionary = await Api.extend_order(String(ctx.get("order_id", "")))
	_extending = false
	if not is_inside_tree() or _finished or _leaving:
		return
	if reply["ok"]:
		idle_seconds += EXTEND_SECONDS * _scale()
		extensions_left = int(reply["data"].get("extensions_left", extensions_left - 1))
		_flash("+1:00 ADDED")
	elif reply["code"] == "NO_EXTENSIONS_LEFT":
		extensions_left = 0
	elif reply["code"] == "ORDER_NOT_PENDING":
		_leave(CabinetFlow.TIMEOUT)  # it ended while the button was pressed
	else:
		_flash("COULD NOT ADD TIME")


## Leaving without paying: ask the backend one last time first, because a
## payment that landed in the last moment must not be thrown away.
func _leave(kind: StringName) -> void:
	if _leaving or _finished:
		return
	_leaving = true
	var reply: Dictionary = await Api.check_order(String(ctx.get("order_id", "")))
	if not is_inside_tree():
		return
	if reply["ok"] and String(reply["data"].get("status", "")) == "paid":
		_finish_once(CabinetFlow.DONE, {"paid": true})
	else:
		_finish_once(kind)


## A repeated "paid" answer (a poll and a final check crossing) must not
## advance the cabinet twice.
func _finish_once(kind: StringName, data: Dictionary = {}) -> void:
	if _finished:
		return
	_finished = true
	# Only a payment keeps the order: any other ending abandons it.
	if kind != CabinetFlow.DONE:
		Journal.clear_order()
	finish(kind, data)


func _flash(text: String) -> void:
	_flash_left = 2.0
	_status_label.text = text


# --- drawing -----------------------------------------------------------------

func _build_creating() -> void:
	_spinner = _label(&"Title", Color(1, 0.89, 0.58))
	_spinner.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_spinner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spinner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_spinner.custom_minimum_size = Vector2(400, 0)
	_spinner.offset_left = -200.0
	_spinner.offset_right = 200.0
	add_child(_spinner)


func _build_awaiting() -> void:
	var title := _place(_label(&"Title", Color(1, 0.89, 0.58)), 14.0, 0.0, 480.0, "SCAN TO PAY")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var frame := ColorRect.new()
	frame.color = Color(1, 1, 1)
	frame.position = Vector2(40, 52)
	frame.size = Vector2(140, 140)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame)
	qr = QrView.create()
	qr.position = Vector2(44, 56)
	qr.size = Vector2(132, 132)
	qr.payload = String(ctx.get("qr", ""))
	if OS.is_debug_build() and not String(ctx.get("qr_url", "")).is_empty():
		# For the Midtrans sandbox simulator: paste this link into it.
		print("QR URL (paste into the Midtrans simulator): ", ctx["qr_url"])
	var real_qr := qr.set_image_base64(String(ctx.get("qr_image", "")))
	add_child(qr)
	var note := _place(_label(&"Small", Color(1, 0.7, 0.5)), 196.0, 0.0, 260.0,
			"SCAN WITH ANY QRIS APP" if real_qr else "PLACEHOLDER QR")
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.position.x = 40.0
	note.size.x = 140.0

	var amount := int(ctx.get("amount", 0))
	var runs := int(ctx.get("runs", 1))
	_place(_label(&"Score", Color(1, 0.87, 0.55)), 58.0, 214.0, 260.0, Pricing.format_rupiah(amount))
	_place(_label(&"Body"), 84.0, 214.0, 260.0, "%d RUN%s" % [runs, "" if runs == 1 else "S"])
	_place(_label(&"Small"), 112.0, 214.0, 260.0, "TIME TO PAY")
	_time_label = _place(_label(&"Display"), 124.0, 214.0, 260.0, "2:00")
	_status_label = _place(_label(&"Small"), 160.0, 214.0, 260.0, "")

	_more_label = _place(_label(&"Heading", Color(0.7, 1, 0.75)), 214.0, 40.0, 440.0,
			"ACT  MORE TIME")
	_cancel_label = _place(_label(&"Heading", Color(0.8, 0.82, 0.95)), 236.0, 40.0, 440.0,
			"BACK  CANCEL")
	_more_label.visible = false
	_refresh()


func _refresh() -> void:
	var left := remaining()
	_time_label.text = format_time(left)
	var urgent := left <= MORE_TIME_WINDOW
	_time_label.add_theme_color_override(&"font_color", Color(1, 0.45, 0.4) if urgent
			and int(_clock * 2.0) % 2 == 0 else Color(1, 0.89, 0.58))
	_more_label.visible = can_extend()
	if _flash_left <= 0.0:
		_status_label.text = "RECONNECTING..." if reconnecting else "Waiting for payment..."


## Positions `label` at `top`, spanning `left` .. `right` in screen pixels.
func _place(label: Label, top: float, left: float, right: float, text: String = "") -> Label:
	label.text = text
	label.position = Vector2(left, top)
	label.custom_minimum_size = Vector2(right - left, 0)
	label.size = Vector2(right - left, 0)
	add_child(label)
	return label


static func _label(variation: StringName, colour: Color = Color(-1, 0, 0)) -> Label:
	var label := Label.new()
	label.theme_type_variation = variation
	if colour.r >= 0.0:
		label.add_theme_color_override(&"font_color", colour)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
