class_name StrikeCard
extends StartCard
## Riverstrike's opening lesson.
##
## Four slides: the controls, then the three things the river does -- trash
## has to be LED and a row comes up on one throw, a fish stops the hook, and
## trash that gets away clouds the river. Built from the game's real Drifters
## and fish, so the lesson cannot drift from what the game does, and every
## slide loops: somebody glancing up at any moment sees the whole of it.

## Above the caption line (y 200), which the first layout put her straight
## through: a figure is centred on where it is placed, so she stands 24px
## either side of it.
const ROD_Y := 146.0
## The slides' hook rises at the game's own speed, so the lead it teaches is
## the lead the game needs.
const SPEED := 380.0
## One telling of a slide's story, which is exactly as long as a slide is up
## (StartCard.SLIDE_SECONDS), counted from the moment the slide appears. The
## first draft told 3.2s stories on 2.2s slides, off the card's running clock:
## each slide opened somewhere in the middle and was cut before its point --
## the escape slide never once showed the trash escaping. Only the pictures
## caught it.
const CYCLE := 2.2
const THROW_AT := 0.6
## Lanes on the slides -- not the game's, but spaced as the game's are.
const SLIDE_LANES: Array[float] = [64.0, 92.0, 120.0]
const COLUMN := 210.0
const DRIFT := 46.0
const PLUME := preload("res://assets/game/riverstrike/plume.png")
const SILT := preload("res://assets/game/riverstrike/silt.png")
const HOOK := preload("res://assets/game/riverstrike/hook.png")
const Z_FIGURE := 20

## Kept for the suite: the line on slide 2 and its "x3", the fish and the hook
## on slide 3, the clouding on slide 4.
var line_items: Array[Drifter] = []
var line_count: Label = null
var slide_fish: RiverFish = null
var slide_hook: Sprite2D = null
var slide_murk: TextureRect = null
## The card's clock when the current slide appeared: its story starts there.
var slide_start: float = 0.0


func slide_count() -> int:
	return 4


func build_slide(index: int) -> void:
	slide_start = _clock
	line_items.clear()
	line_count = null
	slide_fish = null
	slide_hook = null
	slide_murk = null
	match index:
		0: _slide_controls()
		1: _slide_line()
		2: _slide_fish()
		3: _slide_escape()


func _slide_controls() -> void:
	slide_title("RIVERSTRIKE", "clean the river. let the fish go.")
	build_row(74.0, true, "STICK", "walk the bank", &"jump_right")
	build_row(122.0, false, "BUTTON", "throw", &"jump_up", true)


## Seconds into the current slide's story. Told once, not looped: it holds
## its last moment through the fade, rather than starting over as the slide
## goes -- a bag that has just clouded the river bobbing back into view.
func phase(clock: float) -> float:
	return clampf(clock - slide_start, 0.0, CYCLE)


## When the hook passes lane `y` on a throw made at THROW_AT.
static func pass_time(y: float) -> float:
	return THROW_AT + (ROD_Y - y) / SPEED


## Where a slide's item is at time `t` of the cycle, if it is to be under the
## column exactly when the hook passes its lane: a farther lane sits further
## upstream, by the extra time the hook needs to get there. The same slant the
## game spawns its lines with.
static func line_x(y: float, t: float) -> float:
	return COLUMN + DRIFT * (t - pass_time(y))


func _slide_line() -> void:
	slide_title("THROW AHEAD. LINE THEM UP.", "lead the current. one throw takes the row.")
	var kinds := [Drifter.Kind.BOTTLE, Drifter.Kind.CAN, Drifter.Kind.BAG]
	for i in SLIDE_LANES.size():
		var y := SLIDE_LANES[i]
		var item := Drifter.make(kinds[i], i, Vector2(line_x(y, 0.0), y), 0.0)
		art(item)
		line_items.append(item)
	var hook := _hook_sprite()
	var who := figure(Vector2(COLUMN, ROD_Y + 22.0), &"jump_up", 1.0, Z_FIGURE)
	pose(who, 0)
	var count := label(&"Title", Color(1, 0.9, 0.45))
	count.text = "x3"
	count.position = Vector2(COLUMN + 22.0, ROD_Y - 30.0)
	count.size = Vector2(60, 20)
	art(count)
	line_count = count
	_slide_tick = func(clock: float) -> void:
		var t := phase(clock)
		var hook_y := _hook_y(t, 40.0)
		hook.position = Vector2(COLUMN, hook_y)
		for i in line_items.size():
			var item := line_items[i]
			var y := SLIDE_LANES[i]
			if t >= pass_time(y):
				item.position = Vector2(COLUMN, hook_y + 6.0 + float(i) * 4.0)
			else:
				item.position = Vector2(line_x(y, t), y)
		count.visible = t > THROW_AT + (ROD_Y - 40.0) / SPEED + 0.25
		pose(who, 1 if t >= THROW_AT and t < THROW_AT + 0.3 else 0)


## The hook on a slide: from the rod up to `top` and back, starting at THROW_AT.
static func _hook_y(t: float, top: float) -> float:
	if t < THROW_AT:
		return ROD_Y
	var up := (ROD_Y - top) / SPEED
	if t < THROW_AT + up:
		return ROD_Y - (t - THROW_AT) * SPEED
	var down := t - THROW_AT - up
	return minf(top + down * SPEED * 1.6, ROD_Y)


func _hook_sprite() -> Sprite2D:
	var hook := Sprite2D.new()
	hook.texture = HOOK
	hook.position = Vector2(COLUMN, ROD_Y)
	hook.z_index = 12
	art(hook)
	slide_hook = hook
	return hook


func _slide_fish() -> void:
	slide_title("FISH STOP THE HOOK", "let them go. aim around them.")
	var fish := RiverFish.make(2, Vector2(COLUMN, SLIDE_LANES[2]), 0.0)
	art(fish)
	slide_fish = fish
	var bottle := Drifter.make(Drifter.Kind.BOTTLE, 0, Vector2(COLUMN, SLIDE_LANES[0]), 0.0)
	art(bottle)
	line_items.append(bottle)
	var hook := _hook_sprite()
	var who := figure(Vector2(COLUMN, ROD_Y + 22.0), &"jump_up", 1.0, Z_FIGURE)
	pose(who, 0)
	_slide_tick = func(clock: float) -> void:
		var t := phase(clock)
		# Up to the fish, held there, then let go: never past it.
		var stop := SLIDE_LANES[2]
		var y := ROD_Y
		if t >= THROW_AT:
			var up := (ROD_Y - stop) / SPEED
			if t < THROW_AT + up:
				y = ROD_Y - (t - THROW_AT) * SPEED
			elif t < THROW_AT + up + 0.9:
				y = stop
			else:
				y = minf(stop + (t - THROW_AT - up - 0.9) * SPEED * 1.6, ROD_Y)
		hook.position = Vector2(COLUMN, y)
		fish.position.x = COLUMN + sin(clock * 1.5) * 3.0
		pose(who, 1 if t >= THROW_AT and t < THROW_AT + 0.3 else 0)


## The bag reaches the edge 1.3s in, and the river has clouded by 1.8s.
const ESCAPE_FROM := 200.0
const ESCAPE_SPEED := 100.0


func _slide_escape() -> void:
	slide_title("DON'T LET IT DRIFT OFF", "trash that gets away clouds the river.")
	var bottle := Drifter.make(Drifter.Kind.BAG, 1, Vector2(ESCAPE_FROM, SLIDE_LANES[1]), 0.0)
	art(bottle)
	line_items.append(bottle)
	# The game's own silt over the whole river, rising the way the game's
	# does: what the slide shows clouding is what a clouded river looks like.
	# A flat grey box was the first try, and it read as a box.
	var murk := TextureRect.new()
	murk.texture = SILT
	murk.stretch_mode = TextureRect.STRETCH_TILE
	murk.position = Vector2(0.0, 32.0)
	# Down to just below the near lane, short of her head where she stands
	# behind the card.
	murk.size = Vector2(480.0, 168.0)
	murk.modulate.a = 0.0
	murk.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art(murk)
	murk.show_behind_parent = true
	slide_murk = murk
	var plume := Sprite2D.new()
	plume.texture = PLUME
	plume.position = Vector2(330.0, SLIDE_LANES[1])
	art(plume)
	_slide_tick = func(clock: float) -> void:
		var t := phase(clock)
		var x := ESCAPE_FROM + t * ESCAPE_SPEED
		bottle.visible = x < 330.0
		bottle.position.x = minf(x, 330.0)
		var gone := clampf((x - 330.0) / 60.0, 0.0, 1.0)
		plume.modulate.a = (1.0 - gone) if x >= 330.0 else 0.0
		plume.scale = Vector2.ONE * (1.0 + gone)
		murk.modulate.a = 0.6 * clampf((x - 330.0) / 40.0, 0.0, 1.0)
