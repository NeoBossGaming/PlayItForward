extends Node
## The backend, as the rest of the cabinet sees it.
##
## A thin front over an `ApiClient`: every method forwards to `client`, which
## is a MockApi until thread 2 assigns the real HTTP client. Nothing else in
## the project should know which one it is talking to.
##
## Only ping() decides whether the cabinet is online. A failed order call is
## that call's problem; one unlucky request must not blank the attract screen.

signal online_changed(online: bool)

var online: bool = true
var client: ApiClient = null: set = set_client


func _ready() -> void:
	if client == null:
		set_client(MockApi.new())


func set_client(new_client: ApiClient) -> void:
	if client != null and is_instance_valid(client):
		client.queue_free()
	client = new_client
	if client != null:
		add_child(client)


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
