extends Control
## The scene the cabinet boots into. It draws nothing of its own: it is the
## place the Cabinet puts the current screen.
##
## It is a scene rather than the Cabinet drawing on its own because a game
## replaces the running scene (through Loader, behind the curtain), and when
## the run ends the shell has to come back. The Cabinet remembers where it
## was; this just says "I am here" each time it loads.


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.06, 0.05, 0.11)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)

	Cabinet.attach(self)

	# Coming back from a game the curtain is still up; lift it once the first
	# screen is in place. Harmless when it is already down (first boot).
	await get_tree().process_frame
	Loader.lift()
