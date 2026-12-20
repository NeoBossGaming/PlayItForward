# Play It Forward: Technical Specification

The backbone of every Play It Forward cabinet and every game that runs on one.

- [`README.md`](README.md) says **what Play It Forward is** and how the business works.
- **This document** says **how the platform is built**: the hardware, the display,
  the input, the software stack, the payment pipeline and the rules every game
  follows. A game or a future concept is built *on* this, not around it.
- Each game's own `docs/GAME_DESIGN.md` covers only that game: its design and
  its game-specific technical details. Where this document and a game disagree
  about a platform value, this document wins and the game is fixed.

**Status labels.** Each part is marked **Built** (exists in the repository
today), **Decided** (chosen, and nothing in the repository contradicts it),
**Planned** (decided, not yet built) or **Open** (not decided yet). Nothing here
is promised that the repository does not show.

---

## 1. Repository Map

```
README.md                      what Play It Forward is, and how it earns and shares
TECHNICAL_SPECIFICATION.md     this document: the platform every game stands on
back_end/                      Firebase project: Cloud Functions + Firestore
video_games/<adventure>/       one Godot project per adventure
    docs/GAME_DESIGN.md        that adventure's design and game-specific technical notes
```

An **adventure** is one Godot project that bundles several minigames
(`video_games/sleepy-sun/` is the first). One cabinet runs one adventure at a time.

---

## 2. System Overview

```
 Player's phone                       Cabinet (Raspberry Pi)
 (any QRIS app)                       Godot game + payment client
       │                                   │            ▲
       │ scans QR, pays                    │ 1. create  │ 4. poll status
       ▼                                   ▼ order      │    until "paid"
 QRIS payment gateway ──(5. confirms)──►  Firebase Cloud Functions
                                            │  ▲
                                  2. write  │  │ 3. read
                                            ▼  │
                                          Cloud Firestore  (orders)
```

1. The cabinet asks the backend to **create an order** for one play session.
2. The backend stores the order as `pending` and returns a QR code to show.
3. The player scans the QR with a QRIS-capable app and pays.
4. The cabinet **polls the order's status**. The game never decides on its own
   that payment happened.
5. When the gateway confirms the payment, the backend marks the order `paid`;
   the cabinet sees that and starts the session.

| Part | Status |
|---|---|
| Order creation and status check (steps 1–4) | **Built** |
| Real QRIS gateway behind the QR code and the payment confirmation (step 5) | **Built, untested against Midtrans sandbox** (Midtrans Core API with the server key: `createOrder` charges a real QRIS, `midtransNotify` confirms payment). Without credentials only the emulator works, with a placeholder QR and `markPaid`. Setup: `back_end/MIDTRANS_SETUP.md` |
| Payment client inside the Godot project | **Planned.** No game code calls the backend yet |
| Marking an order `consumed` once its session has started | **Built** in `startSession` (the Godot client does not call it yet) |

The payment step is deliberately **outside the games**. A game starts when it is
told to and reports a result when it ends; it never touches money. This is the
minigame contract in each game's design doc.

---

## 3. Cabinet Hardware

| Part | Specification | Status |
|---|---|---|
| Computer | Single-board computer: **Raspberry Pi 4 or 5** | Decided |
| Display output | **1920 × 1080** (the game renders at 480 × 270 and scales ×4 exactly) | Decided |
| Controls | **One stick and one action button**, wired through a microcontroller to the computer. The game's input map accepts both keyboard keys and gamepad input, so the bridge can present itself as either | Decided |
| Audio | Synthesised in code at startup; no audio files are required. Output device is not chosen yet | Built (software) / Open (hardware) |
| Network | The cabinet must reach the backend to create orders and read their status. Connection type (wired, Wi-Fi, mobile data) | **Open** |
| Microcontroller model, screen size and panel, enclosure, power supply, cooling | | **Open** |

The display and rendering choices in section 4 are made for what a Raspberry Pi
4 or 5 can drive.

---

## 4. Display and Rendering

| Setting | Value | Why |
|---|---|---|
| Internal resolution | **480 × 270** | ×4 is exactly 1080p, so every game pixel becomes a whole 4 × 4 block of screen pixels |
| Stretch mode | `canvas_items`, aspect `keep` | the picture fills the screen without being redrawn at another size |
| Scale mode | **integer** | no fractional scaling: pixel art stays sharp and evenly sized |
| Texture filter | **Nearest** (project-wide) | smoothing would blur pixel art |
| Renderer | **GL Compatibility** | the renderer a Pi 4/5 can drive |
| Engine | **Godot 4.7** | the version the cabinet runs. Tests run on the same version |

The window override (1440 × 810) in `project.godot` is for development on a
desktop only; it is the same picture at ×3.

**Rationale for the resolution.** A cabinet screen is viewed from a few feet away
by a player who has never seen the game. The time needed to cross a play field
depends on the size of the field, not on the size of the sprite, so a smaller
field makes the player character easier to read and follow. Games are laid out
for 480 × 270 from the start.

---

## 5. Input

A game is playable with **one stick and one button**. Every verb has to fit that.

Games read **named actions**, never raw keys, so the hardware can change without
touching a game:

| Action | Meaning | Keyboard | Gamepad |
|---|---|---|---|
| `move_left` `move_right` `move_up` `move_down` | the stick | arrow keys, `WASD` | D-pad, left stick |
| `act` | the one button | `Space` | south face button |
| `start` | begin / confirm | `Enter`, `1` | start |
| `back` | back / cancel | `Esc` | east face button |

The debug actions `restart` (F5), `next_game` (F4) and `slowmo` (F3) exist in
development builds only and do nothing in an exported cabinet.

---

## 6. Software Stack

| Layer | Technology | Status |
|---|---|---|
| Game engine | **Godot 4.7**, GL Compatibility renderer | Built |
| Game language | **GDScript** | Built |
| Backend platform | **Firebase** | Built |
| Backend functions | **Cloud Functions for Firebase** (v2 HTTPS functions), **Node.js 24**, `firebase-functions` 7, `firebase-admin` 13 | Built |
| Database | **Cloud Firestore**, database `(default)`, location **`asia-southeast2`** (Jakarta) | Built |
| Backend tooling | `firebase-tools` 15 (emulators, deploy), **ESLint** with the Google style (`npm run lint` runs before every deploy) | Built |
| Payments | **QRIS** through a dynamic-QR payment gateway | Planned (gateway provider **Open**) |
| Art tooling | **Python 3** + **Pillow** | Built |

### Local Development

- **Game:** `godot --path <project>` plays; add `--editor` to edit. Use Godot 4.7.
- **Backend:** run the Firebase emulators from `back_end/` (Functions on port
  **5001**, Firestore on **8080**, emulator UI enabled). Nothing in development
  touches production data.
- **Tests:** see section 9.

---

## 7. Backend and Payment Pipeline

All backend code is in `back_end/`.

### Order Lifecycle

```
pending ──► paid ──► consumed   (paid stays until the last run is used)
   │
   ├──► expired     (time to pay ran out)
   ├──► cancelled   (the player gave up)
   └──► failed
```

An order buys one or more **runs**. `startSession` uses one run at a time; the
order stays `paid` while runs are left and becomes `consumed` with the last one.

| Status | Meaning | Set by today |
|---|---|---|
| `pending` | order created, waiting for payment | `createOrder` |
| `paid` | payment confirmed, runs left | `midtransNotify` (Midtrans), `markPaid` (emulator only) |
| `consumed` | every run used | `startSession` |
| `expired` | time to pay ran out | noticed lazily by `checkOrder`, `extendOrder`, `cancelOrder`, `markPaid` |
| `cancelled` | the player gave up while paying | `cancelOrder` |
| `failed` | reserved | nothing yet |

| Endpoint | Input | Output | Errors |
|---|---|---|---|
| `createOrder` | `machine_id` (non-empty string), `amount` (whole rupiah, multiple of 1,000, 15,000 to 500,000), optional `runs` (default: the tier's runs, else 1), optional `payer_name` (1 to 20 letters, digits, space, `.` `_` `-`; default `Anonymous`) | `order_id`, `machine_id`, `amount`, `payer_name`, `runs`, `qr` (the QRIS string; a placeholder in the emulator), `qr_image` (base64 PNG of the QR, empty in the emulator), `status: "pending"`, `seconds_left` | `400` invalid amount, runs, machine id or name; `400 NAME NOT ALLOWED` for a rude name; `502` Midtrans refused or failed; `503` payment not configured (deployed without credentials) |
| `checkOrder` | `order_id` | `order_id`, `status`, `seconds_left` (0 unless pending), `extensions_left`, `runs_total`, `runs_left` | `400` invalid id, `404` not found |
| `extendOrder` | `order_id` | `order_id`, `status`, `seconds_left`, `extensions_left` | `400` invalid id, `404` not found, `409` not pending, expired, or extension limit reached |
| `cancelOrder` | `order_id` | `order_id`, `status: "cancelled"` | `400` invalid id, `404` not found, `409` not pending or expired |
| `markPaid` | `order_id` | `order_id`, `status: "paid"` | `403` outside the emulator, `400` invalid id, `404` not found, `409` order is not pending or has expired, `500` unexpected |
| `midtransNotify` | Called by Midtrans, not the cabinet: a `POST` with `order_id` (ours), `transaction_status`, `status_code`, `gross_amount` and `signature_key` (SHA-512 with the server key) | plain `OK` | `401` bad signature, `405` not POST, `500` unexpected |
| `startSession` | `order_id`, `machine_id`, `adventure_id`, `game_id` | `session_id`, `adventure_id`, `game_id`, `status: "playing"`, `runs_left` | `400` invalid input or unknown adventure or game, `403` machine does not match the order, `404` order not found, `409` order is not paid or has no runs left |
| `submitScore` | `session_id`, `raw_score` (integer, 0 to 100,000,000) | `session_id`, `raw_score` | `400` invalid input, `404` session not found, `409` session already submitted |
| `getLeaderboard` | `adventure_id`, `game_id`, optional `period` (`daily`, `weekly`, `monthly` default, `all_time`), optional `limit` (1 to 50, default 10: the most entries returned) | `adventure_id`, `game_id`, `period`, `entries` of `rank`, `player_name`, `raw_score` | `400` invalid input |
| `getSharedTotal` | none | `shared`: 80% of gross revenue, whole rupiah, rounded down | `500` unexpected |
| `getTopPayers` | none | `all_time`: top 10 of `rank`, `name`, `total_paid`; `this_week`: one `name` and `total_paid`, or `null` | `500` unexpected |

- **Price and runs.** `amount` is at least **Rp 15,000**, at most
  **Rp 500,000**, in steps of Rp 1,000 (`MINIMUM_PAYMENT`, `MAXIMUM_PAYMENT`,
  `PAYMENT_STEP` in `back_end/functions/orders.js`). Tiers: Rp 15,000 = 1 run,
  Rp 25,000 = 2 runs, Rp 35,000 = 3 runs. A custom amount allows at most
  `(amount - 15,000) / 10,000` runs (rounded down), but never fewer than the
  highest tier it reaches (Rp 35,000 and 45,000 allow 3), and the cabinet
  chooses how many with `runs`; for example Rp 55,000 allows up to 4. These are
  the current values of constants, not pricing decisions made in this document.
- **Payment window.** An order has `expires_at`, 120 seconds after creation.
  `extendOrder` adds 60 seconds, at most 3 times. An overdue `pending` order
  turns `expired` the next time anything touches it, and `markPaid` and
  `midtransNotify` refuse it, so a late payment never starts a session. The
  order is flagged `late_payment: true` so a person can refund or honour it.
- **Name filter.** `payer_name` is checked against a blocklist
  (`back_end/functions/blocklist.js`, Indonesian and English). Case, look-alike
  characters (`1`=i, `4`=a, `$`=s...), separators and repeated letters are
  ignored. The list needs a human review.
- **Tests.** `npm test` in `back_end/` starts the emulators and runs
  `functions/test/orders.test.js`.
- **`markPaid` is a debug tool.** It refuses to run unless
  `FUNCTIONS_EMULATOR` is `"true"`, so in production only a Midtrans
  notification whose signature verifies (and whose amount matches the order)
  can mark an order paid. Notifications are idempotent: a repeat is accepted
  and counted once.
- **Instance limits.** Functions are capped (`maxInstances`: 10 globally, 5 per
  order endpoint, 2 for `markPaid`).

### Leaderboard, payers and the shared total

**Money.** 80% of gross revenue (everything players have paid) is given to
people in need; 20% is for maintenance and a research and development reserve.
`SHARE_PERCENT` in `giving.js` is that 80. When an order becomes `paid`, the
same database transaction adds its amount to `stats/totals.gross_paid` and to
the payer's totals, so a payment is counted exactly once. Only the gross total
is stored; `getSharedTotal` computes the share when it is read.

**Payers.** The player types a name with the joystick when ordering. It is
stored on the order and reused as the name on the game boards, so it is typed
once. Payers are identified by their name in lowercase (`payers/{name key}`),
so "Neo Max" and "neo  max" are the same payer. This is a typed name, not an
identity: two people can share one.

**Game boards.** One run is one session. `startSession` uses one run of a
`paid` order and creates a `sessions` document in one transaction, so a run
can start only one session; the order becomes `consumed` with its last run.
`submitScore` accepts one score per session and uses the game's own raw score.
It checks only the type and a ceiling of 100,000,000. There are no timing or
rate checks: a cabinet in a public place has little reason to cheat, and every
entry needs a paid order of at least Rp 15,000. Boards exist per minigame, for
today, this week (from Monday), this month and all time, in Asia/Jakarta time.
Equal scores are unordered.

| Collection | Key | Fields |
|---|---|---|
| `orders` | random UUID | see Data Model |
| `sessions` | random UUID | `order_id`, `machine_id`, `adventure_id`, `game_id`, `run_number`, `player_name`, `status` (`playing`, `submitted`), `startedAt` |
| `scores` | the session id | `adventure_id`, `game_id`, `machine_id`, `player_name`, `raw_score`, `createdAt`, `day`, `week` (date of that Monday), `month` |
| `payers` | name key | `name`, `total_paid` |
| `payer_weeks` | week + `_` + name key | `name`, `week`, `total_paid` |
| `stats` | `totals` | `gross_paid` |

### Data Model

Collection `orders`, one document per order, keyed by a random UUID:

| Field | Type | Notes |
|---|---|---|
| `machine_id` | string | which cabinet asked |
| `amount` | integer | rupiah |
| `payer_name` | string | typed by the player; `Anonymous` if none |
| `status` | string | one of the statuses above |
| `runs_total` | integer | runs bought |
| `runs_used` | integer | runs started so far |
| `expires_at` | timestamp | when the time to pay runs out |
| `extensions` | integer | times `extendOrder` was used |
| `createdAt` | timestamp | server time |

### Security Model

- **Clients never touch the database.** `firestore.rules` denies every read and
  write from any client. Only the Cloud Functions read and write orders, using
  the Admin SDK, which is not subject to those rules.
- **The cabinet is untrusted.** The game asks; the backend decides. A session
  starts only on a `paid` status read from the backend.
- **Secrets stay out of the repository.** Gateway keys and webhook secrets, when
  they exist, belong in Firebase's secret storage, never in code or in a game.

---

## 8. Art, fonts and audio

- **Pixel art**, drawn on a fixed art pixel chosen per game (a multiple of the
  480 × 270 game pixel) so everything on screen shares one density.
- **Art is generated or normalised by scripts and the outputs are committed.**
  Opening a project in Godot needs no build step; Python and Pillow are needed
  only to regenerate art. Each game documents its own pipeline.
- **Fonts must be openly licensed**, with their licence files shipped beside
  them. All text goes through one theme resource per project, so restyling is a
  one-file edit.
- **Audio is synthesised in code** today (an `Audio` singleton builds every cue
  once at startup). Swapping in recorded samples later changes one function; no
  game changes.

---

## 9. Testing Standard

Every game ships a **headless test suite**, so the whole platform can be checked
without a screen, over SSH and in CI.

- One suite per game: `tests/<name>_test.tscn`, discovered automatically by the
  project's `tools/run_tests.sh`. Adding a game means adding a file, not editing
  the runner.
- Runs on **Godot 4.7**, with a fixed 60 fps clock so a minute of play takes a
  couple of seconds.
- **A suite is judged on three things, not one:** its own checks, a syntax check
  that must pass before the suite is allowed to run, and the engine's error log.
  A script error fails the run even if every check passed.
- Backend: `npm run lint` must be clean before any deploy. There is no
  automated backend test suite yet (**Open**).

---

## 10. Requirements for a New Game

A new game is added to the platform when it:

1. Runs on **Godot 4.7** with **GL Compatibility**, at **480 × 270**, integer-scaled,
   with **Nearest** filtering.
2. Is fully playable with **one stick and one button**, through the named
   actions in section 5 only.
3. Never handles payment. It begins when told to and reports a result when it
   ends.
4. Uses only **openly licensed** fonts and assets.
5. Ships a **headless test suite** that the shared runner picks up.
6. Has its own `docs/GAME_DESIGN.md` covering its design and its game-specific
   technical details, and leaves platform values to this document.

---

## 11. Open Decisions

| Decision | Notes |
|---|---|
| Midtrans production / BI-SNAP | Core API sandbox first (BI-SNAP credentials were refused for the sandbox account); production needs its own credentials, notification URL and IP allow-listing |
| Recipients of the 80% | Who receives the shared money, and how it is paid out (not decided; it is for people in need) |
| Recovery mid-session | A cabinet that loses power after `startSession` leaves a `playing` session and a consumed order; whether that player is refunded or replays is undecided |
| Leaderboard details | Equal scores are unordered; the camera option is not designed; the payer name is typed, not verified |
| Endpoint protection | `createOrder` and `checkOrder` are open HTTPS endpoints; nothing yet proves a request comes from a real cabinet (for example App Check or a per-machine key) |
| Function region | Functions have no region set, so they use the Firebase default, while Firestore is in Jakarta. Putting the functions in `asia-southeast2` too keeps them next to the data and nearer the cabinets |
| Machine registry | `machine_id` is accepted as any non-empty string; there is no list of known cabinets |
| Cabinet hardware | Microcontroller, display, enclosure, power, network (section 3) |
| Backend tests | No automated suite for the functions yet |
