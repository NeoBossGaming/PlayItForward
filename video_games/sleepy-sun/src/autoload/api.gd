extends Node
## The backend, as the rest of the cabinet sees it.
##
## A thin front over an `ApiClient`: every method forwards to `client`, which
## is an HttpApi (the real backend) or a MockApi, chosen at start-up by
## ApiConfig (launch argument `-- --api=http|mock`, then `user://api.cfg`, then
## mock in a debug build and http in an export). Nothing else in the project
## should know which one it is talking to.
##
## Only ping() decides whether the cabinet is online. A failed order call is
## that call's problem; one unlucky request must not blank the attract screen.
## With the real backend a monitor pings every `MONITOR_SECONDS`, so a lost
## connection is noticed (and a restored one too) without anybody pressing a
## button. Each ping answers `online_changed` only when the state flips.

signal online_changed(online: bool)

## Seconds between background pings (the real backend only).
const MONITOR_SECONDS := 120.0

## The real backend bills per request, so boards and totals are remembered for
## a while. Not used with the mock (tests change its data under our feet).
const READ_CACHE_SECONDS := 60.0

var online: bool = true
var client: ApiClient = null: set = set_client

var _monitor: Timer = null
var _pinging: bool = false

## The last shared total this cabinet knew (from the backend, plus payments it
## has seen since), or -1 before the first answer. Lets a screen count up from
## the right number without another request.
var known_shared_total: int = -1
var _read_cache: Dictionary = {}  # key -> {"at": msec, "reply": Dictionary}


func _ready() -> void:
	if client == null:
		var config := ApiConfig.load_config()
		if config.resolved_mode() == "http":
			set_client(HttpApi.new(config))
		else:
			set_client(MockApi.new())
	_monitor = Timer.new()
	_monitor.wait_time = MONITOR_SECONDS
	_monitor.timeout.connect(_on_monitor_tick)
	add_child(_monitor)
	_update_monitor()


func set_client(new_client: ApiClient) -> void:
	if client != null and is_instance_valid(client):
		client.queue_free()
	client = new_client
	if client != null:
		add_child(client)
	_update_monitor()


## Background pings run for the real backend only: the mock is always there,
## and a test that wants a lost connection sets `offline` on it.
func _update_monitor() -> void:
	if _monitor == null:
		return
	if client is HttpApi:
		_monitor.start()
	else:
		_monitor.stop()


func _on_monitor_tick() -> void:
	if _pinging:
		return
	_pinging = true
	await ping()
	_pinging = false


func create_order(payer_name: String, amount: int, runs: int) -> Dictionary:
	return await client.create_order(payer_name, amount, runs)


func check_order(order_id: String) -> Dictionary:
	return await client.check_order(order_id)


func cancel_order(order_id: String) -> Dictionary:
	return await client.cancel_order(order_id)


func extend_order(order_id: String) -> Dictionary:
	return await client.extend_order(order_id)


func start_session(order_id: String, game_id: StringName) -> Dictionary:
	return await client.start_session(order_id, game_id)


func submit_score(session_id: String, raw_score: int) -> Dictionary:
	_read_cache.clear()  # the boards just changed
	return await client.submit_score(session_id, raw_score)


func get_leaderboard(game_id: StringName, period: String) -> Dictionary:
	return await _cached("board:%s:%s" % [game_id, period],
			func() -> Dictionary: return await client.get_leaderboard(game_id, period))


func get_shared_total() -> Dictionary:
	var reply: Dictionary = await _cached("total",
			func() -> Dictionary: return await client.get_shared_total())
	var total := ShellUi.shared_total(reply)
	if total >= 0:
		known_shared_total = total  # the backend's number wins over our estimate
	return reply


## A payment was just confirmed: raise the known total at once (80% of it) and
## forget the remembered totals, so the next refresh asks the backend, which
## corrects the estimate if needed. Returns the part that was added.
func note_payment(amount: int) -> int:
	var part := Pricing.shared_part(amount)
	if known_shared_total >= 0:
		known_shared_total += part
	_read_cache.erase("total")
	_read_cache.erase("payers")
	return part


func get_top_payers() -> Dictionary:
	return await _cached("payers", func() -> Dictionary: return await client.get_top_payers())


## A good answer from the real backend is reused for READ_CACHE_SECONDS.
## Failures are never cached.
func _cached(key: String, fetch: Callable) -> Dictionary:
	if not client is HttpApi:
		return await fetch.call()
	var hit: Dictionary = _read_cache.get(key, {})
	if not hit.is_empty() and Time.get_ticks_msec() - int(hit["at"]) < READ_CACHE_SECONDS * 1000.0:
		return hit["reply"]
	var reply: Dictionary = await fetch.call()
	if reply["ok"]:
		_read_cache[key] = {"at": Time.get_ticks_msec(), "reply": reply}
	return reply


func dev_mark_paid(order_id: String) -> Dictionary:
	return await client.dev_mark_paid(order_id)


func ping() -> Dictionary:
	var result: Dictionary = await client.ping()
	var now_online: bool = result["ok"]
	if now_online != online:
		online = now_online
		online_changed.emit(online)
	return result
