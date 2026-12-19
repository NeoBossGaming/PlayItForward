class_name ShellUi
extends RefCounted
## Small helpers the attract, menu and board screens share, so each screen is
## about its own job rather than about building labels.

const GOLD := Color(1, 0.89, 0.58)
const SOFT := Color(0.78, 0.8, 0.95)
const DIM := Color(0.55, 0.57, 0.75)
const BRIGHT := Color(1, 0.96, 0.8)


## A Label using one of the project theme's variations (Display, Title,
## Heading, Body, Small), centred unless told otherwise.
static func label(text: String, variation: StringName = &"Small",
		colour: Color = SOFT, align: int = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var out := Label.new()
	out.theme_type_variation = variation
	out.text = text
	out.horizontal_alignment = align as HorizontalAlignment
	out.add_theme_color_override(&"font_color", colour)
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return out


## 12345 -> "12.345", the way rupiah are written (no "Rp").
static func group(amount: int) -> String:
	var digits := str(absi(amount))
	var out := ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			out += "."
		out += digits[i]
	return ("-" if amount < 0 else "") + out


## The running total shared with people in need, from a get_shared_total
## reply, or -1 when the call failed. The real backend names the field
## `shared`, the mock `total`; both are read so neither breaks the screen.
static func shared_total(reply: Dictionary) -> int:
	if not bool(reply.get("ok", false)):
		return -1
	var data: Dictionary = reply.get("data", {})
	return int(data.get("shared", data.get("total", -1)))


## True half of every second, for blinking prompts.
static func blink(clock: float, period: float = 1.0, on_share: float = 0.65) -> bool:
	return fmod(clock, period) < period * on_share
