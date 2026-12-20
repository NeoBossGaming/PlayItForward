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
- `Api` (autoload) fronts an `ApiClient`: `HttpApi` (the real backend) or
  `MockApi`. Methods are awaited and return `{ok, code, error, data}`.
  See "The backend client" below.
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

## The backend client

`Api.client` is chosen once, at start-up, by `ApiConfig`: the launch argument
`-- --api=http` or `-- --api=mock`, then `mode` in `user://api.cfg`, then a
default of mock in a debug build (editor, tests) and http in an export.

To try the deployed backend from the editor or a debug build without a file:
`-- --api=http --api-url=https://us-central1-playitforward-e61ce.cloudfunctions.net`
(the F9 debug key cannot pay there: `markPaid` only exists for the emulator, so
pay the real sandbox QR with the Midtrans simulator).

`user://api.cfg` (all keys optional; the defaults point at the Firebase
emulator on this machine):

```
[backend]
mode = "http"
base_url = "https://.../"      ; functions live at <base_url>/<name>
machine_id = "cabinet-1"       ; one per cabinet; startSession checks it
timeout = 8.0                  ; seconds per attempt

[urls]                          ; 2nd-gen functions each have their own address
createOrder = "https://createorder-xyz-uc.a.run.app"
```

`HttpApi` answers in the mock's shapes (so screens do not care which they
have) and keeps the backend's extras: `check_order` also gives `runs_total`,
`seconds_left`, `extensions_left`; `create_order` and `extend_order` give an
`expires_at` (unix time, from this machine's clock) beside `seconds_left`.
Differences to know about: `submit_score` has no `rank` (the backend does not
rank on submit); leaderboard rows are `{rank, name, score}`; top payers are
`{all_time: [{rank, name, amount}], weekly: {name, amount} or {}}`.

Error codes: `NETWORK` (no answer, timeout), `SERVER_ERROR` (5xx),
`INVALID_AMOUNT`, `INVALID_NAME`, `NAME_NOT_ALLOWED`, `ORDER_NOT_FOUND`,
`ORDER_NOT_PENDING`, `ORDER_NOT_PAID` (also: no runs left),
`NO_EXTENSIONS_LEFT`, `UNKNOWN_GAME`, `MACHINE_MISMATCH`, `SESSION_NOT_FOUND`,
`ALREADY_SUBMITTED`, `NOT_AVAILABLE`, `INVALID_REQUEST`, `REJECTED`. The mapping
is `HttpApi.code_for()`, pinned to the backend's messages by a test.

Retries: the reads (`check_order`, `get_leaderboard`, `get_shared_total`,
`get_top_payers`) retry no-answer and 5xx failures twice, after 0.4 s and
0.8 s. Everything that changes something (`create_order`, `cancel_order`,
`extend_order`, `start_session`, `submit_score`) is tried once: after a lost
reply the first try may have worked, so the failure is handed to the screen,
which decides. `ping` is one attempt with a 4 s timeout.

Online monitor: with the real backend, `Api` pings (`getSharedTotal`) every
120 s and emits `online_changed` when the answer flips.

`Journal` (autoload, `user://journal.json`, written atomically) keeps what
must survive a reboot:

- `set_order(order_id, runs_left)`, `set_runs_left(n)`, `order()`,
  `clear_order()`: the order in progress. Screens write it on create and clear
  it on any final outcome; at boot, a leftover paid order with runs left goes
  to PICK_GAME.
- `queue_score(session_id, score)`, `flush_scores()`, `pending_scores()`: a
  score that could not be sent. The queue flushes at boot and whenever the
  cabinet comes back online. A score leaves it when sent, or when the backend
  says it never will be (`ALREADY_SUBMITTED`, `SESSION_NOT_FOUND`).

`Api.dev_mark_paid()` calls `markPaid`, which the backend itself allows only
in the emulator; the client refuses outside a debug build.

Tests: `tests/http_api_test.tscn` (fake transport, no server needed) and
`tests/backend_roundtrip_test.tscn` (the real client against the emulator;
skips itself when none is running; run it without `--fixed-fps`).
