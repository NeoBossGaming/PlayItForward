# The cabinet shell

The shell is everything a paying player sees around a game: attract, menu,
name, price, payment, picking a game, results. This file is the map; the rules
themselves live in `src/shell/cabinet_flow.gd`, as data.

## How it fits together

- `Cabinet` (autoload, `src/shell/cabinet.gd`) is the one state machine. It
  owns the visit's context (name, amount, runs, order, session) and survives
  every scene change.
- `shell.tscn` is the main scene. It only hosts the current `Screen`; a game
  replaces it (through `Loader`) and the Cabinet loads it back afterwards.
- A `Screen` (`src/shell/screen.gd`) does one job and reports an outcome:
  `finish(CabinetFlow.DONE, {...})`, `BACK` or `TIMEOUT`. It never names the
  screen that comes next -- `CabinetFlow.next()` decides. It also keeps its
  own idle clock, set from `CabinetFlow.IDLE`.
- `Api` (autoload) fronts an `ApiClient`: `MockApi` for now, the HTTP client
  from the backend-client thread later. Methods are awaited and return
  `{ok, code, error, data}`.
- `GameCatalog` lists the sellable games (ids equal the backend's `game_id`s;
  a test checks this against `back_end/functions/leaderboard.js`).
- `Pricing` holds what a payment buys.

## One order, N runs

Rp 15.000 = 1 run, Rp 25.000 = 2, Rp 35.000 = 3. A custom amount allows
`(amount - 15.000) / 10.000` runs at most (Rp 55.000 -> 4), up to Rp 500.000,
but never fewer than the best fixed tier it reaches (25.000 -> 2, 35.000 and
45.000 -> 3).
While runs are left, RESULTS leads back to PICK_GAME instead of ATTRACT.

## Name entry and price tiers

`NameEntryScreen` is a stick-driven keyboard over the characters the backend
accepts (`NameRules`, a copy of `isValidName`): CASE, DEL, SKIP (no name, so the
backend files it as Anonymous) and END. `TierSelectScreen` shows the three
tiles and CUSTOM (amount in Rp 1.000 steps, faster when held, then a choice of
1..N runs; the amount is charged in full). `StickRepeat` gives both the
held-stick auto-repeat. Tests: `tests/name_tier_test.tscn`.

## Replacing a placeholder

1. Build the screen as a script extending `Screen` (or a scene whose root does).
2. Add one line to `Cabinet.SCREENS`: `CabinetFlow.State.MENU: "res://src/shell/menu.gd"`.
3. Report only through `finish()`. Read `ctx` for what earlier screens learned;
   hand new facts over in the data of `DONE`.

Walk the flow with the keyboard: `start`/`act` (Enter, Space) take the selected
row, the arrows move, `back` (Escape) goes back. `tests/shell_test.tscn` does
the same with synthesised input.

## A game inside the shell

`MiniGame.begin()` tells the Cabinet play has started; when the run ends
`MiniGame._on_run_finished()` calls `Cabinet.run_finished(result)` and draws
nothing. A game started alone (F5, F4, the editor) has no session and keeps its
own results card and replay.
