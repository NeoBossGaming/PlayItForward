class_name GameCatalog
extends RefCounted
## The games the cabinet can sell, in one place: id, scene and display name.
##
## The ids are the strings the backend accepts as `game_id`, so they must stay
## equal to ADVENTURES.sleepy_sun in back_end/functions/leaderboard.js --
## tests/shell_test.gd reads that file and fails if the two drift apart.
##
## This is a list rather than `Dev.discover_games()`'s folder scan because the
## shell needs ids and names as well as paths, and because a game that is not
## on this list must not be sellable even if its folder exists. The scan
## stays as a debug tool; the test checks the two agree.

const GAMES: Array[Dictionary] = [
	{"id": &"wind_leaf", "scene": "res://src/minigames/wind_leaf/wind_leaf.tscn",
			"name": "RIVERLEAP"},
	{"id": &"acorn_storm", "scene": "res://src/minigames/acorn_storm/acorn_storm.tscn",
			"name": "ACORN STORM"},
	{"id": &"hush_meadow", "scene": "res://src/minigames/hush_meadow/hush_meadow.tscn",
			"name": "HUSH MEADOW"},
	{"id": &"riverstrike", "scene": "res://src/minigames/riverstrike/riverstrike.tscn",
			"name": "RIVERSTRIKE"},
]


static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for game in GAMES:
		out.append(game["id"])
	return out


static func has(id: StringName) -> bool:
	return not _entry(id).is_empty()


## "" for an unknown id, so a caller can test the answer instead of crashing.
static func scene_for(id: StringName) -> String:
	return String(_entry(id).get("scene", ""))


static func name_for(id: StringName) -> String:
	return String(_entry(id).get("name", String(id).to_upper().replace("_", " ")))


## A game picked at random that is never `previous`, so two runs in a row
## cannot be the same game. With one game on the list there is no choice.
static func random_id(previous: StringName = &"") -> StringName:
	var pool := ids()
	if pool.size() > 1:
		pool.erase(previous)
	return pool[randi() % pool.size()]


static func _entry(id: StringName) -> Dictionary:
	for game in GAMES:
		if game["id"] == id:
			return game
	return {}
