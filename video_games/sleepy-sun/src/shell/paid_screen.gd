class_name PaidScreen
extends Screen
## PAID: "payment received", for a few seconds, then PICK_GAME.
##
## The shared total goes up the moment the payment is confirmed, not at the
## next refresh: this screen tells `Api` about the payment, then counts the
## player's own share (80%) up from zero, and the running total with it.
## The cabinet's next refresh asks the backend and corrects any difference.

const COUNT_SECONDS := 1.4

var _share: int = 0
var _total_before: int = -1
var _clock: float = 0.0
var _share_label: Label = null
var _total_label: Label = null


func _ready() -> void:
	super._ready()
	_total_before = Api.known_shared_total
	_share = Api.note_payment(int(ctx.get("amount", 0)))
	_build()
	_show(0.0)


func _process(delta: float) -> void:
	super._process(delta)
	_clock += delta
	_show(clampf(_clock / COUNT_SECONDS, 0.0, 1.0))


## What the labels show when `progress` (0..1) of the count-up has run. Public
## so a test can check the end state without waiting.
func _show(progress: float) -> void:
	# Ease out: fast at first, settling on the final number.
	var eased := 1.0 - pow(1.0 - progress, 3.0)
	var part := int(round(float(_share) * eased))
	_share_label.text = "+%s SHARED" % Pricing.format_rupiah(part)
	if _total_before >= 0:
		_total_label.text = "SHARED SO FAR  %s" % Pricing.format_rupiah(_total_before + part)
	# A small pop while it counts, then rest.
	_share_label.pivot_offset = _share_label.size * 0.5
	_share_label.scale = Vector2.ONE * (1.0 + 0.15 * sin(progress * PI))


func _on_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"act") or event.is_action_pressed(&"start"):
		finish(CabinetFlow.DONE)


func _build() -> void:
	add_child(ShellBackdrop.new())
	var title := ShellUi.label("PAYMENT RECEIVED!", &"Title", ShellUi.GOLD)
	title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 40.0
	add_child(title)

	_share_label = ShellUi.label("", &"Display", ShellUi.BRIGHT)
	_share_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_share_label.custom_minimum_size = Vector2(440, 0)
	_share_label.offset_left = -220.0
	_share_label.offset_right = 220.0
	_share_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_share_label)

	_total_label = ShellUi.label("", &"Small", ShellUi.SOFT)
	_total_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_total_label.offset_top = -50.0
	_total_label.offset_bottom = -30.0
	add_child(_total_label)
