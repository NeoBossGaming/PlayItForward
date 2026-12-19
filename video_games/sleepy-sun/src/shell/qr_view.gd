class_name QrView
extends Control
## What draws the payment QR code.
##
## Godot has no QR encoder built in and the payment gateway is not chosen yet,
## so the cabinet draws a clearly labelled PLACEHOLDER. This class is the whole
## contract: give it the string the backend returned (`order.qr`) and it fills
## its own rectangle. When a real encoder exists, write a second subclass and
## change `create()` -- the payment screen does not need to know.

## The string to encode. Setting it redraws.
var payload: String = "": set = set_payload


## The one place that decides which implementation the cabinet uses.
static func create() -> QrView:
	return QrPlaceholder.new()


func set_payload(value: String) -> void:
	payload = value
	queue_redraw()
