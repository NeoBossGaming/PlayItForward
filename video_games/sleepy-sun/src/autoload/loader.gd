extends Node
## Scene changes that keep the screen alive.
##
## Neo: *"make it so when lagi loading the animations all work correct."*
## Every way into a game -- a replay from the results card, F5, F4 -- used to
## be `reload_current_scene()` or `change_scene_to_file()`: a load on the main
## thread, during which nothing on screen moves. The results card froze mid
## pulse, the countdown froze, and on a Pi that is long enough to look broken.
##
## So a scene change is two halves now, and something is animating through both:
##
##   1. **The load**, on a background thread (`load_threaded_request`), behind
##      a curtain whose animation runs on the main thread, which is free.
##   2. **The first seconds of the new scene**, which is where a GPU compiles
##      shaders and uploads textures on first use and can stall for a quarter
##      of a second at a time. The curtain stays up through that: the new
##      scene's StartCard draws every texture and font once beneath it, waits
##      until frames come steadily, and only then calls `lift()` and starts
##      the lesson -- so the lesson's first slide is not the one that gets
##      eaten by a stall.
##
## The curtain animates on the wall clock, not on `delta`. A frame that stalls
## for half a second is followed by the pose that is right for that moment,
## not by four frames of the walk cycle crammed into one.

## The one scene being loaded, or empty.
var _pending: String = ""
var _curtain: LoadCurtain = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_curtain = LoadCurtain.new()
	add_child(_curtain)


## Start the current scene again -- a replay, or F5.
func reload() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path.is_empty():
		return
	change_to(scene.scene_file_path)


## Go to `path`, keeping the screen moving while it loads. A second call while
## one is in flight is ignored: a player mashing the button on the results
## card must not queue three loads.
func change_to(path: String) -> void:
	if not _pending.is_empty():
		return
	_curtain.cover()
	if ResourceLoader.load_threaded_request(path) != OK:
		# Nothing better to do than the old way; the curtain still covers it.
		get_tree().change_scene_to_file(path)
		return
	_pending = path


## Raise the curtain if it is not already up. StartCard calls this as a game
## opens, so a game that was booted into -- with no load before it -- still
## does its warm-up behind the curtain.
func cover(instant: bool = false) -> void:
	_curtain.cover(instant)


## Lower it. Called by StartCard once the new scene is running smoothly.
func lift() -> void:
	_curtain.lift()


func is_covering() -> bool:
	return _curtain.is_covering()


## How much of the curtain is on screen, 0 to 1.
func opacity() -> float:
	return _curtain.opacity()


func is_loading() -> bool:
	return not _pending.is_empty()


func _process(_delta: float) -> void:
	if _pending.is_empty():
		return
	match ResourceLoader.load_threaded_get_status(_pending):
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		ResourceLoader.THREAD_LOAD_LOADED:
			var packed := ResourceLoader.load_threaded_get(_pending) as PackedScene
			var path := _pending
			_pending = ""
			if packed == null or get_tree().change_scene_to_packed(packed) != OK:
				get_tree().change_scene_to_file(path)
		_:
			var path := _pending
			_pending = ""
			get_tree().change_scene_to_file(path)
