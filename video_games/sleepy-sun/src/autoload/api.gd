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
const MONITOR_SECONDS := 20.0

var online: bool = true
var client: ApiClient = null: set = set_client

var _monitor: Timer = null
var _pinging: bool = false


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
	return await client.submit_score(session_id, raw_score)


func get_leaderboard(game_id: StringName, period: String) -> Dictionary:
	return await client.get_leaderboard(game_id, period)


func get_shared_total() -> Dictionary:
	return await client.get_shared_total()


func get_top_payers() -> Dictionary:
	return await client.get_top_payers()


func dev_mark_paid(order_id: String) -> Dictionary:
	return await client.dev_mark_paid(order_id)


func ping() -> Dictionary:
	var result: Dictionary = await client.ping()
	var now_online: bool = result["ok"]
	if now_online != online:
		online = now_online
		online_changed.emit(online)
	return result
