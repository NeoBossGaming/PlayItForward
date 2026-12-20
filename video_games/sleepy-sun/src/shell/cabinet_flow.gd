class_name CabinetFlow
extends RefCounted
## The cabinet's state machine as DATA: which states exist, where each
## outcome leads, and how long a screen may sit untouched.
##
## No node is involved, so every row can be tested without a scene. The
## Cabinet autoload plays this table; screens never read it and know nothing
## about each other -- a screen only reports an outcome.

enum State {
	BOOT, ATTRACT, OFFLINE, MENU, BOARDS, TOP_PAYERS, NAME_ENTRY, TIER_SELECT,
	CREATING_ORDER, AWAITING_PAYMENT, PAID, PICK_GAME, GAME_INTRO, PLAYING,
	SUBMITTING, RESULTS, ERROR,
}

## What a screen can report. DONE is "I finished what I was for" and may carry
## data (a name, an amount, a game); the rest carry none.
const DONE := &"done"
const BACK := &"back"
const TIMEOUT := &"timeout"
## CREATING_ORDER only: the backend refused the name.
const REJECTED := &"rejected"
## CREATING_ORDER only: the order could not be created (network or backend).
const FAILED := &"failed"
## RESULTS only: the player gives up the runs they have left.
const FORFEIT := &"forfeit"

## "No transition": the outcome is not meaningful in this state.
const NONE := -1

## How long a screen may go without a reaction, from section 4 of the plan.
## `seconds` 0 means no limit. `resets` says whether a player's input restarts
## the clock (an idle timeout) or not (a fixed window or an automatic beat).
const IDLE := {
	State.BOOT: {"seconds": 0.0, "resets": false},
	State.MENU: {"seconds": 30.0, "resets": true},
	State.BOARDS: {"seconds": 30.0, "resets": true},
	State.TOP_PAYERS: {"seconds": 30.0, "resets": true},
	State.NAME_ENTRY: {"seconds": 45.0, "resets": true},
	State.TIER_SELECT: {"seconds": 30.0, "resets": true},
	# The payment window. EXTEND (thread 5) adds to it; input does not reset it.
	State.AWAITING_PAYMENT: {"seconds": 120.0, "resets": false},
	# "Payment received" holds for a beat, then moves on by itself.
	State.PAID: {"seconds": 3.0, "resets": false},
	# The player has paid, so running out of time picks RANDOM for them.
	State.PICK_GAME: {"seconds": 15.0, "resets": true},
	State.RESULTS: {"seconds": 30.0, "resets": true},
	State.ERROR: {"seconds": 10.0, "resets": false},
}

## States whose screen is a scene in the shell. The others are the game itself.
const GAME_STATES := [State.GAME_INTRO, State.PLAYING]

## States a player can be standing in before they have paid anything, which
## are the ones that give way to OFFLINE when the connection drops.
const PRE_PAYMENT := [State.ATTRACT, State.MENU, State.BOARDS, State.TOP_PAYERS,
		State.NAME_ENTRY, State.TIER_SELECT]


static func idle_for(state: int) -> Dictionary:
	return IDLE.get(state, {"seconds": 0.0, "resets": false})


static func state_name(state: int) -> String:
	return State.keys()[state] if state >= 0 and state < State.size() else "?"


## Where `outcome` leads from `state`, or NONE. `data` is what the screen
## handed over with the outcome; `ctx` is the cabinet's running context
## (read here only for how many runs are left).
static func next(state: int, outcome: StringName, data: Dictionary = {},
		ctx: Dictionary = {}) -> int:
	match state:
		State.BOOT:
			if outcome == DONE or outcome == TIMEOUT:
				return State.OFFLINE if data.get("online", true) == false \
						else State.ATTRACT
		State.ATTRACT:
			if outcome == DONE:
				return State.MENU
		State.OFFLINE:
			if outcome == DONE:
				return State.ATTRACT
		State.MENU:
			match outcome:
				DONE:
					return _menu_choice(String(data.get("choice", "")))
				BACK, TIMEOUT:
					return State.ATTRACT
		State.BOARDS, State.TOP_PAYERS:
			match outcome:
				DONE, BACK:
					return State.MENU
				TIMEOUT:
					return State.ATTRACT
		State.NAME_ENTRY:
			match outcome:
				DONE:
					return State.TIER_SELECT
				BACK, TIMEOUT:
					return State.MENU
		State.TIER_SELECT:
			match outcome:
				DONE:
					return State.CREATING_ORDER
				BACK:
					return State.NAME_ENTRY
				TIMEOUT:
					return State.MENU
		State.CREATING_ORDER:
			match outcome:
				DONE:
					return State.AWAITING_PAYMENT
				REJECTED:
					return State.NAME_ENTRY
				FAILED:
					return State.ERROR
		State.AWAITING_PAYMENT:
			match outcome:
				DONE:
					return State.PAID
				BACK, TIMEOUT:
					return State.MENU
		State.PAID:
			if outcome == DONE or outcome == TIMEOUT:
				return State.PICK_GAME
		State.PICK_GAME:
			# BACK and TIMEOUT mean nothing here: the player has paid, so the
			# screen can only move forward. On timeout the SCREEN spins the
			# roulette and reports DONE with the game it started. A game that
			# will not start after a few tries is FAILED.
			if outcome == DONE:
				return State.GAME_INTRO
			if outcome == FAILED:
				return State.ERROR
		State.GAME_INTRO:
			if outcome == DONE:
				return State.PLAYING
		State.PLAYING:
			if outcome == DONE:
				return State.SUBMITTING
		State.SUBMITTING:
			if outcome == DONE:
				return State.RESULTS
		State.RESULTS:
			# One order buys N runs: DONE means "continue", so while any are
			# left the player picks the next game, and the last results screen
			# ends the visit. FORFEIT, or walking away (TIMEOUT, 30 s), gives
			# the remaining runs up and ends it too.
			if outcome == DONE:
				return State.PICK_GAME if int(ctx.get("runs_left", 0)) > 0 \
						else State.ATTRACT
			if outcome == FORFEIT or outcome == TIMEOUT:
				return State.ATTRACT
		State.ERROR:
			if outcome == DONE or outcome == BACK or outcome == TIMEOUT:
				# Somebody who has already paid and still has runs goes back to
				# choosing a game; everybody else to the menu.
				if bool(ctx.get("paid", false)) and int(ctx.get("runs_left", 0)) > 0:
					return State.PICK_GAME
				return State.MENU
	return NONE


static func _menu_choice(choice: String) -> int:
	match choice:
		"play":
			return State.NAME_ENTRY
		"boards":
			return State.BOARDS
		"top_payers":
			return State.TOP_PAYERS
	return NONE
