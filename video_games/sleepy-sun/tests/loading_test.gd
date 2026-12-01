extends SoakBase
## Loading soak -- that the screen keeps moving while a game loads. Run it with:
##
##     godot --headless --fixed-fps 60 --path . tests/loading_test.tscn
##
## Neo: "make it so when lagi loading the animations all work correct." Three
## things have to stay true for that, and each has a check here:
##
##   * nothing changes scene on the main thread -- every load goes through
##     Loader, behind the animated LoadCurtain;
##   * the curtain is up and visibly animating for the whole load, and stays
##     up until the new game has settled, so the lesson never starts under it
##     and never starts in the stutter that follows a load;
##   * one long frame cannot eat a slide.
##
## Timing note: the curtain and the settle are measured on the WALL clock on
## purpose (see LoadCurtain), so the waits here are wall-clock waits too. Under
## --fixed-fps that is many game frames per wall second; that only makes the
## checks stricter.

const SRC := "res://src"
const GAME := "res://src/minigames/wind_leaf/wind_leaf.tscn"


func _ready() -> void:
	await _test_nothing_loads_on_the_main_thread()
	await _test_a_stall_cannot_eat_a_slide()
	await _test_the_curtain_moves_through_a_load()
	get_tree().quit(report("LOADING"))


## A source scan, because the way this breaks is someone writing the obvious
## line -- `get_tree().reload_current_scene()` -- in a new game's replay
## handler, which works, passes every game's own suite, and freezes the screen.
func _test_nothing_loads_on_the_main_thread() -> void:
	var offenders := PackedStringArray()
	for path in _scripts_under(SRC):
		if path.ends_with("loader.gd"):
			continue
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			var code := lines[i].strip_edges()
			if code.begins_with("#"):
				continue
			if "reload_current_scene(" in code or "change_scene_to_file(" in code \
					or "change_scene_to_packed(" in code:
				offenders.append("%s:%d" % [path.get_file(), i + 1])
	_check(offenders.is_empty(),
			"scene changes that bypass Loader and freeze the screen while they "
			+ "load: %s" % ", ".join(offenders))
	print("  scan       %d scripts, no scene change outside Loader"
			% _scripts_under(SRC).size())
	await _frames(1)


## A stall hands the next frame one huge delta. The card's clocks may take at
## most MAX_STEP of it, so a stall pauses the lesson instead of spending it.
func _test_a_stall_cannot_eat_a_slide() -> void:
	var cap: float = StartCard.MAX_STEP
	_check(StartCard.step(2.0) <= cap,
			"a 2s frame moved the card's clock %.2fs -- a stall that long skips "
			% StartCard.step(2.0) + "a whole slide unseen")
	_check(is_equal_approx(StartCard.step(0.016), 0.016),
			"an ordinary frame was not passed through untouched")
	var card := StartCard.new()
	add_child(card)
	await _frames(1)
	var before: float = card._clock
	card._process(2.0)
	_check(card._clock - before <= cap + 0.0001,
			"the card's own clock jumped %.2fs on a 2s frame" % (card._clock - before))
	card.free()
	print("  stall      a 2s frame moves the card %.2fs" % cap)


func _test_the_curtain_moves_through_a_load() -> void:
	# Step out of the way: a scene change frees the current scene, and that is
	# this suite unless it stops being the current scene first.
	get_tree().current_scene = null
	StartCard.tutorial_seen = false
	Loader.change_to(GAME)
	_check(Loader.is_covering(), "the curtain was not raised the moment the load began")

	var start := Time.get_ticks_msec()
	var poses := {}
	var lesson_under_curtain := false
	var opaque_frames := 0
	var scene_arrived := false
	# Read while the card is alive. Under --fixed-fps the whole lesson and
	# countdown run in a fraction of a wall second, so by the time the curtain
	# has faded the card has played and freed itself.
	var saw_card := false
	var lesson_seen := false
	var warmed := -1
	var warm_left_up := false
	while Time.get_ticks_msec() - start < 9000:
		await _frames(1)
		var curtain: LoadCurtain = Loader._curtain
		var scene := get_tree().current_scene
		var card: StartCard = null
		if scene != null and scene.scene_file_path == GAME:
			scene_arrived = true
			for child in scene.get_children():
				if child is StartCard:
					card = child
		if card != null:
			saw_card = true
			lesson_seen = lesson_seen or card.lesson_started
			if card.lesson_started:
				warmed = card.warmed_textures
				warm_left_up = warm_left_up or card._warm != null
		if curtain.opacity() >= 1.0:
			opaque_frames += 1
		# Visible at all counts: the fades are part of what the player watches,
		# and a fast machine can be fully opaque for only a few frames.
		if curtain.opacity() > 0.0:
			poses[curtain.runner_frame()] = true
		# Any of the curtain at all: a countdown starting under a curtain that
		# is still fading out loses its first beat.
		if curtain.opacity() > 0.0 and card != null and card.opened:
			lesson_under_curtain = true
		# The card waits for the curtain to be fully gone, so the lesson starts
		# a frame or more AFTER it clears: keep watching until it has.
		if scene_arrived and curtain.opacity() <= 0.0 and lesson_seen:
			break
	var took := float(Time.get_ticks_msec() - start) / 1000.0

	_check(scene_arrived, "the game never arrived")
	_check(saw_card, "the game opened without its card")
	_check(not Loader.is_covering(), "the curtain was still up after %.1fs" % took)
	_check(poses.size() >= 2,
			"the girl on the curtain showed %d pose(s) through the whole load -- "
			% poses.size() + "it is not animating")
	_check(not lesson_under_curtain,
			"the card showed its lesson while the curtain was still on screen")
	_check(lesson_seen, "the curtain lifted and the lesson never started")
	var expected := _textures_under("res://assets/game").size()
	_check(warmed == expected,
			"the warm-up drew %d of %d textures" % [warmed, expected])
	_check(not warm_left_up, "the warm-up was still on screen once the lesson began")
	print("  curtain    up %.2fs over %d frames, %d poses; %d textures warmed; lesson after the lift"
			% [took, opaque_frames, poses.size(), expected])

	# Leave nothing playing.
	var scene := get_tree().current_scene
	if scene != null:
		get_tree().current_scene = null
		scene.queue_free()
	await _frames(2)


static func _scripts_under(dir: String) -> PackedStringArray:
	var found := PackedStringArray()
	var access := DirAccess.open(dir)
	if access == null:
		return found
	for sub in access.get_directories():
		found.append_array(_scripts_under(dir.path_join(sub)))
	for file in access.get_files():
		if file.get_extension() == "gd":
			found.append(dir.path_join(file))
	return found


static func _textures_under(dir: String) -> PackedStringArray:
	return StartCard._textures_under(dir)
