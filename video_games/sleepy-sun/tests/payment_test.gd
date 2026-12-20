extends SoakBase
## Payment screen suite -- CREATING_ORDER and AWAITING_PAYMENT against MockApi.
## Run it with:
##
##     godot --headless --fixed-fps 60 --path . tests/payment_test.tscn
##
## The window is shrunk with Cabinet.idle_scale (0.05 = a 6 s window), exactly
## as shell_test does, so a two-minute countdown takes a few seconds to run.
## The screens are driven only through the named input actions.

const State := CabinetFlow.State

var _host: Control = null


func _ready() -> void:
	Journal.path = "user://payment_test_journal.json"
	Journal.reload()
	await _test_the_qr_placeholder()
	await _test_time_format()
	await _test_the_shared_counter()
	await _test_creating_the_order()
	await _test_a_refused_name_and_a_failed_order()
	await _test_paid()
	await _test_the_debug_key_pays()
	await _test_timed_out()
	await _test_cancelled()
	await _test_more_time()
	await _test_extensions_run_out()
	await _test_network_errors_while_polling()
	await _test_a_repeated_paid_answer()
	await _test_a_payment_in_the_last_moment_counts()
	await _test_the_journal()
	_cleanup()
	get_tree().quit(report("PAYMENT"))


# --- pieces ------------------------------------------------------------------

func _test_the_shared_counter() -> void:
	_check(Pricing.shared_part(15000) == 12000 and Pricing.shared_part(35000) == 28000,
			"80% of a payment is shared")
	_check(Pricing.shared_part(15001) == 12000, "the share rounds down to whole rupiah")
	var before: int = Api.known_shared_total
	Api.known_shared_total = 100000
	var part: int = Api.note_payment(25000)
	_check(part == 20000 and Api.known_shared_total == 120000,
			"a confirmed payment raises the known total at once")
	Api.known_shared_total = -1
	Api.note_payment(25000)
	_check(Api.known_shared_total == -1, "an unknown total stays unknown")
	Api.known_shared_total = before
	print("  shared      a payment raises the counter by 80%")


func _test_the_qr_placeholder() -> void:
	var a := QrView.create()
	var b := QrView.create()
	var c := QrView.create()
	a.payload = "MOCK-QR:one"
	b.payload = "MOCK-QR:one"
	c.payload = "MOCK-QR:two"
	var same := true
	var differs := false
	for y in QrPlaceholder.MODULES:
		for x in QrPlaceholder.MODULES:
			same = same and a.is_dark(x, y) == b.is_dark(x, y)
			differs = differs or a.is_dark(x, y) != c.is_dark(x, y)
	_check(a is QrPlaceholder, "the factory should hand out the placeholder for now")
	_check(same, "the same payload must draw the same picture")
	_check(differs, "different payloads must draw different pictures")
	_check(a.is_dark(0, 0) and not a.is_dark(1, 1) and a.is_dark(3, 3),
			"the top-left finder square is malformed")
	_check(not a.set_image_base64("") and not a.set_image_base64("bm90YW5pbWFnZQ=="),
			"empty or broken pictures must fall back to the placeholder")
	_check(a.set_image_base64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")
			and a.has_image(), "a real PNG from the gateway should be drawn")
	print("  qr          placeholder is deterministic and payload-dependent")
	for q in [a, b, c]:
		q.free()


func _test_time_format() -> void:
	_check(PaymentScreen.format_time(120.0) == "2:00", "120 s: %s" % PaymentScreen.format_time(120.0))
	_check(PaymentScreen.format_time(59.2) == "1:00", "59.2 s should round up to 1:00")
	_check(PaymentScreen.format_time(0.0) == "0:00", "0 s")
	_check(PaymentScreen.format_time(-3.0) == "0:00", "negative time")
	_check(PaymentScreen.format_time(300.0) == "5:00", "300 s")


# --- CREATING_ORDER ----------------------------------------------------------

func _test_creating_the_order() -> void:
	await _fresh()
	Cabinet.go(State.CREATING_ORDER, {"name": "Ana", "amount": 25000, "runs": 2})
	_check(_screen() is PaymentScreen, "CREATING_ORDER should show the payment screen")
	await _frames(4)
	_check(Cabinet.state == State.AWAITING_PAYMENT, "an order should lead to the QR: %s" % _name())
	_check(String(Cabinet.ctx.get("order_id", "")).begins_with("mock_order_"), "no order id in the context")
	_check(String(Cabinet.ctx.get("qr", "")).begins_with("MOCK-QR:"), "no qr string in the context")
	_check(float(Cabinet.ctx.get("expires_at", 0.0)) > 0.0, "no expires_at in the context")
	_check(int(Cabinet.ctx.get("runs_left", 0)) == 2, "runs_left should start at the runs bought")
	var screen := _screen() as PaymentScreen
	_check(screen != null and screen.qr != null and screen.qr.payload == Cabinet.ctx["qr"],
			"the QR view was not given the order's qr string")
	print("  create      2-run order -> %s" % _name())


func _test_a_refused_name_and_a_failed_order() -> void:
	await _fresh()
	Cabinet.go(State.CREATING_ORDER, {"name": "badword", "amount": 15000, "runs": 1})
	await _frames(4)
	_check(Cabinet.state == State.NAME_ENTRY, "a refused name should return to NAME_ENTRY: %s" % _name())
	_check(String(Cabinet.ctx.get("message", "")) != "", "the refusal should carry a message")

	await _fresh()
	(Api.client as MockApi).fail_next("create_order", "SERVER_ERROR")
	Cabinet.go(State.CREATING_ORDER, {"name": "Ana", "amount": 15000, "runs": 1})
	await _frames(4)
	_check(Cabinet.state == State.ERROR, "a failed order should lead to ERROR: %s" % _name())
	print("  create      refused name -> NAME_ENTRY, failure -> ERROR")


# --- AWAITING_PAYMENT --------------------------------------------------------

func _test_paid() -> void:
	var id := await _awaiting()
	_poll_fast()
	_check(Cabinet.state == State.AWAITING_PAYMENT, "should be waiting: %s" % _name())
	await _frames(20)
	_check(Cabinet.state == State.AWAITING_PAYMENT, "an unpaid order must not advance")
	await Api.dev_mark_paid(id)
	await _frames(20)
	_check(Cabinet.state == State.PAID, "a paid order should lead to PAID: %s" % _name())
	_check(bool(Cabinet.ctx.get("paid", false)), "the visit should be marked paid")
	var status: String = (await Api.check_order(id))["data"]["status"]
	_check(status == "paid", "the paid order must not be cancelled on the way out: %s" % status)
	print("  paid        markPaid -> %s" % _name())


func _test_the_debug_key_pays() -> void:
	await _awaiting()
	_poll_fast()
	await _press(&"debug_mark_paid")
	await _frames(20)
	if OS.is_debug_build():
		_check(Cabinet.state == State.PAID, "F9 should pay in a debug build: %s" % _name())
	else:
		_check(Cabinet.state == State.AWAITING_PAYMENT, "F9 must do nothing in a release build")
	print("  debug key   F9 -> %s (debug build: %s)" % [_name(), OS.is_debug_build()])


func _test_timed_out() -> void:
	var id := await _awaiting(0.05)  # 6 s window
	_poll_fast()
	await _wait_while(State.AWAITING_PAYMENT, 600)
	_check(Cabinet.state == State.MENU, "running out of time should lead to MENU: %s" % _name())
	var status: String = (await Api.check_order(id))["data"]["status"]
	_check(status == "cancelled", "the abandoned order is %s, not cancelled" % status)
	print("  timeout     -> %s, order %s" % [_name(), status])


func _test_cancelled() -> void:
	var id := await _awaiting()
	_poll_fast()
	await _press(&"back")
	await _frames(6)
	_check(Cabinet.state == State.MENU, "BACK should cancel to MENU: %s" % _name())
	var status: String = (await Api.check_order(id))["data"]["status"]
	_check(status == "cancelled", "the cancelled order is %s" % status)
	print("  cancel      BACK -> %s, order %s" % [_name(), status])


func _test_more_time() -> void:
	await _awaiting(0.05)  # 6 s window, MORE TIME shows in the last second
	var screen := _screen() as PaymentScreen
	_poll_fast()
	_check(not screen.can_extend(), "MORE TIME must be hidden at the start")
	await _press(&"act")
	_check(screen.extensions_left == PaymentScreen.MAX_EXTENSIONS, "ACT before the last 20 s must not extend")
	while screen.remaining() > PaymentScreen.MORE_TIME_WINDOW - 2.0 and _alive(screen):
		await _frames(5)
	_check(screen.can_extend(), "MORE TIME should be offered in the last 20 s")
	var before := screen.remaining()
	await _press(&"act")
	await _frames(4)
	_check(screen.extensions_left == PaymentScreen.MAX_EXTENSIONS - 1, "extensions_left: %d" % screen.extensions_left)
	_check(screen.remaining() > before + 50.0, "the window should grow by 60 s: %.1f -> %.1f"
			% [before, screen.remaining()])
	_check(Cabinet.state == State.AWAITING_PAYMENT, "an extended window must still be open")
	print("  extend      %.0f s -> %.0f s, %d left" % [before, screen.remaining(), screen.extensions_left])


func _test_extensions_run_out() -> void:
	var id := await _awaiting(0.05)
	var screen := _screen() as PaymentScreen
	_poll_fast()
	var granted := 0
	for i in 5:
		while not screen.can_extend() and _alive(screen) and screen.extensions_left > 0:
			await _frames(5)
		if not screen.can_extend():
			break
		await _press(&"act")
		await _frames(4)
		granted += 1
	_check(granted == 3, "exactly three extensions should be granted, got %d" % granted)
	_check(screen.extensions_left == 0, "none should be left")
	# Let the window reach its last seconds: the button must stay hidden.
	while screen.remaining() > PaymentScreen.MORE_TIME_WINDOW - 2.0 and _alive(screen):
		await _frames(5)
	_check(not screen.can_extend(), "MORE TIME must be hidden once none remain")
	var order: Dictionary = (await Api.extend_order(id))
	_check(not order["ok"] and order["code"] in ["ORDER_NOT_PENDING", "NO_EXTENSIONS_LEFT"],
			"the backend should refuse a fourth extension")
	print("  extend      %d granted, then hidden" % granted)


func _test_network_errors_while_polling() -> void:
	var id := await _awaiting()
	var screen := _screen() as PaymentScreen
	_poll_fast()
	var mock := Api.client as MockApi
	mock.offline = true
	await _frames(60)
	_check(screen.reconnecting, "a failing poll should show RECONNECTING")
	_check(Cabinet.state == State.AWAITING_PAYMENT, "a network error must not end the payment window")
	mock.offline = false
	await Api.dev_mark_paid(id)
	await _frames(60)
	_check(Cabinet.state == State.PAID, "polling should resume and see the payment: %s" % _name())
	print("  network     kept polling through an outage -> %s" % _name())


func _test_a_repeated_paid_answer() -> void:
	var id := await _awaiting()
	var screen := _screen() as PaymentScreen
	var count := [0]
	screen.outcome.connect(func(_k: StringName, _d: Dictionary) -> void: count[0] += 1)
	await Api.dev_mark_paid(id)
	# Three answers in flight at once: two polls and a final check on leaving.
	screen._poll_payment()
	screen._poll_payment()
	screen._leave(CabinetFlow.BACK)
	await _frames(10)
	_check(count[0] == 1, "a repeated paid answer reported %d outcomes" % count[0])
	_check(Cabinet.state == State.PAID, "should be PAID once: %s" % _name())
	print("  repeat      paid x3 -> %d outcome" % count[0])


func _test_a_payment_in_the_last_moment_counts() -> void:
	var id := await _awaiting()
	var screen := _screen() as PaymentScreen
	screen.poll_seconds = 1000.0  # no poll will notice; only the final check can
	await Api.dev_mark_paid(id)
	await _press(&"back")
	await _frames(6)
	_check(Cabinet.state == State.PAID, "paying just as the player cancels must still count: %s" % _name())
	print("  last call   paid while leaving -> %s" % _name())


func _test_the_journal() -> void:
	# Created: remembered. Paid: kept. Cancelled or timed out: forgotten.
	var id := await _awaiting()
	_check(Journal.order().get("order_id", "") == id and Journal.order()["runs_left"] == 1,
			"a new order should be journaled: %s" % Journal.order())
	await Api.dev_mark_paid(id)
	_poll_fast()
	await _frames(20)
	_check(Journal.order().get("order_id", "") == id, "a paid order must stay in the journal")

	await _awaiting()
	await _press(&"back")
	await _frames(6)
	_check(Journal.order().is_empty(), "a cancelled order must leave the journal")

	await _awaiting(0.05)
	await _wait_while(State.AWAITING_PAYMENT, 600)
	_check(Journal.order().is_empty(), "a timed-out order must leave the journal")

	# Boot after a power cut: a paid order with runs left resumes at PICK_GAME.
	id = await _awaiting()
	await Api.dev_mark_paid(id)
	await _fresh_keep_journal()
	await _wait_while(State.BOOT, 60)
	await _frames(20)
	_check(Cabinet.state == State.PICK_GAME, "a paid order should resume at PICK_GAME: %s" % _name())
	_check(String(Cabinet.ctx.get("order_id", "")) == id and Cabinet.ctx.get("runs_left", 0) == 1,
			"the resumed order's context is wrong: %s" % Cabinet.ctx)

	# An unpaid leftover is discarded, not resumed.
	Journal.set_order("mock_order_999", 1)
	await _fresh_keep_journal()
	await _frames(40)
	_check(Cabinet.state != State.PICK_GAME and Journal.order().is_empty(),
			"an unknown order must be forgotten, not resumed")
	print("  journal     created, paid, abandoned, resumed after boot")


# --- harness -----------------------------------------------------------------

## A fresh cabinet with an order created and the QR on screen. Returns its id.
func _awaiting(scale: float = 1.0) -> String:
	await _fresh(scale)
	Cabinet.go(State.CREATING_ORDER, {"name": "Ana", "amount": 15000, "runs": 1})
	await _frames(4)
	return String(Cabinet.ctx.get("order_id", ""))


func _poll_fast() -> void:
	var screen := _screen() as PaymentScreen
	if screen != null:
		screen.poll_seconds = 0.05
		screen._poll_left = 0.0


func _wait_while(state: int, max_frames: int) -> void:
	var frames := 0
	while frames < max_frames and Cabinet.state == state:
		await _frames(10)
		frames += 10


func _alive(screen: Screen) -> bool:
	return is_instance_valid(screen) and Cabinet.state == State.AWAITING_PAYMENT


func _screen() -> Screen:
	return Cabinet._screen


func _name() -> String:
	return CabinetFlow.state_name(Cabinet.state)


func _fresh(scale: float = 1.0) -> void:
	Journal.clear_order()
	if _host != null:
		_host.queue_free()
		await _frames(1)
	Cabinet.reset()
	Cabinet.idle_scale = scale
	Cabinet.scene_changer = func(_path: String) -> void: pass
	Api.set_client(MockApi.new())
	await _frames(1)
	Api.client.delay = 0.0
	Api.online = true
	_host = Control.new()
	add_child(_host)
	Cabinet.attach(_host)
	# attach() starts at BOOT, which pings and moves to ATTRACT; park the flow.
	await _frames(3)


## A reboot: everything but the journal and the backend is new.
func _fresh_keep_journal() -> void:
	var mock := Api.client as MockApi
	if _host != null:
		_host.queue_free()
		await _frames(1)
	Cabinet.reset()
	Cabinet.idle_scale = 1.0
	Api.online = true
	mock.delay = 0.0
	_host = Control.new()
	add_child(_host)
	Cabinet.attach(_host)


func _cleanup() -> void:
	Journal.clear_order()
	Cabinet.reset()
	Cabinet.idle_scale = 1.0
	if _host != null:
		_host.queue_free()


func _press(action: StringName) -> void:
	_send(action, true)
	await _frames(2)
	_send(action, false)
	await _frames(2)
