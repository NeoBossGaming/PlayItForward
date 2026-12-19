class_name QrView
extends Control
## What draws the payment QR code.
##
## Godot has no QR encoder built in. When the backend returns a ready-made QR
## picture from the payment gateway (`order.qr_image`, a base64 PNG), this draws
## it. Without one (mock API, emulator) the cabinet draws a clearly labelled
## PLACEHOLDER. Give it the string the backend returned (`order.qr`) and,
## when there is one, the picture, and it fills its own rectangle.

## The string to encode. Setting it redraws.
var payload: String = "": set = set_payload


## The one place that decides which implementation the cabinet uses.
static func create() -> QrView:
	return QrPlaceholder.new()


## The gateway's QR picture, if any. Anything that is not a valid image is
## ignored, so a bad reply falls back to the placeholder.
var texture: Texture2D = null


## Decode a base64 PNG (or JPEG) from the backend. Returns true if it worked.
func set_image_base64(encoded: String) -> bool:
	texture = null
	queue_redraw()
	if encoded.is_empty():
		return false
	var bytes := Marshalls.base64_to_raw(encoded)
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK and image.load_jpg_from_buffer(bytes) != OK:
		return false
	texture = ImageTexture.create_from_image(image)
	return true


func has_image() -> bool:
	return texture != null


## Draw the gateway's picture over the whole rectangle, white behind it.
func _draw_image() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1))
	draw_texture_rect(texture, Rect2(Vector2.ZERO, size), false)


func set_payload(value: String) -> void:
	payload = value
	queue_redraw()
