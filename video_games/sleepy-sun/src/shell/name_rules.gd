class_name NameRules
extends RefCounted
## What a payer's name may be. This is the cabinet's copy of `isValidName` and
## `cleanName` in back_end/functions/giving.js, so the keyboard never offers a
## name the backend will refuse for its SHAPE. (Whether a name is rude is the
## backend's call alone -- it answers NAME_NOT_ALLOWED and the player is sent
## back to the keyboard.)
##
## 1 to 20 letters, digits, spaces, dots, dashes or underscores -- exactly what
## the joystick keyboard can type. An empty name is not "invalid": it means the
## player skipped, and the backend files the payment under Anonymous.

const MAX_LENGTH := 20

## The keys of the joystick keyboard, in reading order, ten to a row. Letters
## are listed upper case; the keyboard has a case key for lower case.
const KEY_ROWS: Array[String] = [
	"ABCDEFGHIJ",
	"KLMNOPQRST",
	"UVWXYZ0123",
	"456789._- ",
]


## True when `name` is something the backend accepts as a name.
static func is_valid(name: String) -> bool:
	var trimmed := name.strip_edges()
	if trimmed.is_empty() or trimmed.length() > MAX_LENGTH:
		return false
	var rule := RegEx.new()
	rule.compile("^[A-Za-z0-9 ._-]+$")
	return rule.search(trimmed) != null


## The name as it is stored: no spaces at the ends, runs of spaces collapsed.
static func clean(name: String) -> String:
	var out := name.strip_edges()
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out
