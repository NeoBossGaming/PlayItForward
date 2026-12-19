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

## Attract, menu and boards

Built in `src/shell/screens/` and registered in `Cabinet.SCREENS`.

- **ATTRACT** (`attract_screen.gd`) loops `assets/game/attract/demo.ogv` with
  the cabinet's message over it: "PLAY TO GIVE", "80% IS SHARED WITH PEOPLE IN
  NEED!", the running total from `Api.get_shared_total()`, then "PRESS START".
  Without the video (it has to be recorded, see `tools/record_attract.sh`) a
  drawn night sky stands in. Any press wakes it. There is deliberately no "how
  it works" screen, and no charity, donation or foundation wording anywhere.
- **MENU** (`menu_screen.gd`) is PLAY / BOARDS / TOP PAYERS, with the total
  underneath. It reports `{"choice": "play" | "boards" | "top_payers"}`.
- **BOARDS** (`boards_screen.gd`) shows one minigame at a time, ranked by raw
  score. Left/right change game, up/down change period (daily, weekly,
  monthly, all time).
- **TOP_PAYERS** (`top_payers_screen.gd`) shows this week's top payer, the
  all-time top payer and the next few.

The screens read both the backend's field names (`player_name`, `raw_score`,
`shared`, `this_week`, `total_paid`) and the mock's older ones, so the
HTTP client can return either until the two are brought into line.
`tests/screens_test.tscn` covers them.
