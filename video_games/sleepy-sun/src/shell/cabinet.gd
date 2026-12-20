extends Node
## The cabinet's brain: one state machine that decides what is on screen.
##
## CabinetFlow holds the rules as data; this plays them. Screens report an
## outcome, `advance()` looks it up, `go()` moves, and the screen for the new
## state is shown. Screens never name each other.
##
## Two kinds of state:
##
##   * SCREEN states show a Screen inside the shell scene (`shell.tscn`),
##     which is the project's main scene. The shell is only a host: it
##     registers itself with `attach()` and the Cabinet fills it.
##   * GAME states (GAME_INTRO, PLAYING) are the minigame scene itself. The
##     Cabinet loads it through Loader, which frees the shell. When the run
##     ends the game calls `run_finished()` and the Cabinet loads the shell
##     again. The state, context and session live here, in an autoload, so
##     they survive both scene changes.
##
## A game started on its own (F5, F4, the editor) has no session, so it keeps
## the old behaviour: results card, then replay. See MiniGame.has_session.

signal state_changed(old_state: int, new_state: int)

const State := CabinetFlow.State

const SHELL_SCENE := "res://src/shell/shell.tscn"

## Screens that replace a placeholder: state -> path of a Screen script
## (.gd, constructed with new()) or scene (.tscn, instantiated). Each owning
## thread adds ONE line here and builds its screen; nothing else changes.
const SCREENS := {
	State.NAME_ENTRY: "res://src/shell/name_entry.gd",
	State.TIER_SELECT: "res://src/shell/tier_select.gd",
	CabinetFlow.State.ATTRACT: "res://src/shell/screens/attract_screen.gd",
	CabinetFlow.State.MENU: "res://src/shell/screens/menu_screen.gd",
	CabinetFlow.State.BOARDS: "res://src/shell/screens/boards_screen.gd",
	CabinetFlow.State.TOP_PAYERS: "res://src/shell/screens/top_payers_screen.gd",
	State.CREATING_ORDER: "res://src/shell/payment_screen.gd",
	State.AWAITING_PAYMENT: "res://src/shell/payment_screen.gd",
	State.PAID: "res://src/shell/paid_screen.gd",
	State.PICK_GAME: "res://src/shell/pick_game_screen.gd",
	State.SUBMITTING: "res://src/shell/submit_screen.gd",
	State.RESULTS: "res://src/shell/results_screen.gd",
}

var state: int = State.BOOT
## Everything learned during one visit: name, amount, runs, order_id,
## runs_left, game_id, session_id, result, message. Cleared on ATTRACT.
var ctx: Dictionary = {}
## Multiplies every idle timeout. Tests set it small; nothing else should.
var idle_scale: float = 1.0
## How a scene is loaded. Loader by default; tests replace it to record paths.
var scene_changer: Callable

var _host: Node = null
var _screen: Screen = null
var _started: bool = false


func _ready() -> void:
	scene_changer = Loader.change_to
	Api.online_changed.connect(_on_online_changed)


## The shell scene calls this when it is ready. The first call starts the
## boot; later calls (back from a game, or a reload) show whatever screen the
## current state calls for.
func attach(host: Node) -> void:
	_host = host
	_screen = null
	if not _started:
		_started = true
		_enter(state)
	elif state in CabinetFlow.GAME_STATES:
		# The shell appeared while a game was supposed to be running: the
		# session was lost somewhere. Start the visit over rather than leave a
		# blank screen.
		go(State.ATTRACT)
	else:
		_show_screen()


## Back to a clean BOOT with nothing hosted. For tests.
func reset() -> void:
	_clear_screen()
	_host = null
	_started = false
	state = State.BOOT
	ctx = {}


## True from the moment a game is launched for a paid run until it ends. The
## games ask this to decide who shows the results.
func has_session() -> bool:
	return state in CabinetFlow.GAME_STATES \
			and not String(ctx.get("session_id", "")).is_empty()


## The game's StartCard has finished and play has begun.
func game_began() -> void:
	if state == State.GAME_INTRO:
		advance(CabinetFlow.DONE)


## The run is over; the game has nothing more to do.
func run_finished(result: MiniGameResult) -> void:
	if state == State.GAME_INTRO:
		advance(CabinetFlow.DONE)
	if state == State.PLAYING:
		advance(CabinetFlow.DONE, {"result": result})


## Apply what a screen reported. Outcomes that mean nothing in the current
## state are ignored.
func advance(outcome: StringName, data: Dictionary = {}) -> void:
	var target := CabinetFlow.next(state, outcome, data, ctx)
	if target == CabinetFlow.NONE:
		return
	go(target, data)


## Move to `new_state` and show it. `data` is merged into the context first.
func go(new_state: int, data: Dictionary = {}) -> void:
	var old := state
	ctx.merge(data, true)
	state = new_state
	if new_state == State.PAID:
		ctx["paid"] = true
	elif new_state == State.ATTRACT or new_state == State.MENU:
		_end_visit()
	state_changed.emit(old, new_state)
	_enter(new_state)


# --- entering a state --------------------------------------------------------

func _enter(entered: int) -> void:
	match entered:
		State.BOOT:
			_boot()
		State.GAME_INTRO:
			_launch_game()
		State.PLAYING:
			pass
		_:
			_show_screen()


func _boot() -> void:
	_show_screen()
	var reply: Dictionary = await Api.ping()
	if state == State.BOOT:
		advance(CabinetFlow.DONE, {"online": reply["ok"]})
		if reply["ok"]:
			_resume_journal_order()


## After a power cut: a paid order with runs left goes straight to PICK_GAME;
## anything else the journal remembers is forgotten. An unreachable backend
## leaves the entry alone, to be tried at the next boot.
func _resume_journal_order() -> void:
	var saved: Dictionary = Journal.order()
	if saved.is_empty():
		return
	var reply: Dictionary = await Api.check_order(String(saved["order_id"]))
	if not reply["ok"]:
		if reply["code"] == "ORDER_NOT_FOUND":
			Journal.clear_order()
		return
	var runs_left := int(reply["data"].get("runs_left", 0))
	if String(reply["data"].get("status", "")) == "paid" and runs_left > 0:
		if state == State.ATTRACT:
			go(State.PICK_GAME, {"order_id": saved["order_id"], "runs_left": runs_left,
					"paid": true})
	else:
		Journal.clear_order()


func _launch_game() -> void:
	var game_id := StringName(ctx.get("game_id", ""))
	var scene := GameCatalog.scene_for(game_id)
	if scene.is_empty() or String(ctx.get("session_id", "")).is_empty():
		ctx["message"] = "Could not start the game."
		go(State.ERROR)
		return
	ctx["last_game_id"] = game_id
	_clear_screen()
	_host = null
	scene_changer.call(scene)


## Showing a screen. If the shell is not the scene on display (a game is),
## it is loaded first and shows the screen itself when it attaches.
func _show_screen() -> void:
	if _host == null or not is_instance_valid(_host) or not _host.is_inside_tree():
		_host = null
		scene_changer.call(SHELL_SCENE)
		return
	_clear_screen()
	var idle := CabinetFlow.idle_for(state)
	var screen := _make_screen(state)
	screen.setup(state, ctx, float(idle["seconds"]) * idle_scale, bool(idle["resets"]))
	screen.outcome.connect(_on_screen_outcome.bind(screen))
	_screen = screen
	_host.add_child(screen)


func _make_screen(for_state: int) -> Screen:
	var path: String = SCREENS.get(for_state, "")
	if path.ends_with(".tscn"):
		return (load(path) as PackedScene).instantiate() as Screen
	if path.ends_with(".gd"):
		return (load(path) as GDScript).new() as Screen
	return PlaceholderScreen.new()


func _clear_screen() -> void:
	if _screen != null and is_instance_valid(_screen):
		_screen.queue_free()
	_screen = null


func _on_screen_outcome(kind: StringName, data: Dictionary, screen: Screen) -> void:
	# A screen that was replaced a moment ago can still have a signal in flight.
	if screen != _screen or screen.state != state:
		return
	advance(kind, data)


# --- a visit -----------------------------------------------------------------

## Leaving the order flow: forget the typed name, amount and order, and give
## an unpaid order back to the backend. Paid runs are never dropped here --
## CabinetFlow keeps a player who has paid inside PICK_GAME until they are used.
func _end_visit() -> void:
	var order_id := String(ctx.get("order_id", ""))
	if not order_id.is_empty() and not bool(ctx.get("paid", false)):
		# Best effort: the order expires by itself in two minutes anyway.
		Api.cancel_order(order_id)
	ctx = {"last_game_id": ctx.get("last_game_id", "")}


func _on_online_changed(online: bool) -> void:
	if not online and state in CabinetFlow.PRE_PAYMENT:
		go(State.OFFLINE)
	elif online and state == State.OFFLINE:
		go(State.ATTRACT)
