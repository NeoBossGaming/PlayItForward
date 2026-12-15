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
| Real QRIS gateway behind the QR code and the payment confirmation (step 5) | **Planned.** The QR is a placeholder string, and `markPaid` stands in for the gateway in the emulator only |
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
pending ──► paid ──► consumed
   │
   ├──► expired
   └──► failed
```

| Status | Meaning | Set by today |
|---|---|---|
| `pending` | order created, waiting for payment | `createOrder` |
| `paid` | payment confirmed, session not yet started | `markPaid` (emulator only) |
| `consumed` | the paid session has been started; the order can never be used again | `startSession` |
| `expired` | not paid in time | nothing yet |
| `failed` | payment failed | nothing yet |

### Endpoints

All are HTTPS functions that take a JSON body.

| Endpoint | Request | Success response | Errors |
|---|---|---|---|
| `createOrder` | `machine_id` (non-empty string), `amount` (whole number, rupiah) | `order_id`, `machine_id`, `amount`, `qr`, `status: "pending"` | `400` invalid amount or machine id |
| `checkOrder` | `order_id` (non-empty string) | `order_id`, `status` | `400` invalid id, `404` order not found |
| `markPaid` | `order_id` | `order_id`, `status: "paid"` | `403` outside the emulator, `400` invalid id, `404` not found, `409` order is not pending, `500` unexpected |
| `startSession` | `order_id`, `machine_id`, `adventure_id`, `game_id` | `session_id`, `adventure_id`, `game_id`, `status: "playing"` | `400` invalid input or unknown adventure or game, `403` machine does not match the order, `404` order not found, `409` order is not paid |
| `submitScore` | `session_id`, `survival_ms` (integer), `raw_score` (integer), optional `initials` (three capital letters) | `session_id`, `normalised`, `initials` | `400` invalid input, `404` session not found, `409` session already submitted, `422` implausible result |
| `getLeaderboard` | optional `adventure_id` (an adventure, or `global`), optional `game_id` (a minigame of that adventure, or `global`), `period` (`daily`, `weekly`, `monthly` default, `yearly`, `global`), `limit` (1 to 50, default 10) | `adventure_id`, `game_id`, `period`, `entries` of `rank`, `adventure_id`, `game_id`, `initials`, `normalised`, `survival_ms` | `400` invalid input |

### Leaderboard

One order is one run, and one run is one session. `startSession` turns a `paid`
order into `consumed` and a `sessions` document in one transaction, so a payment
can start only one session. `submitScore` accepts one score per session. It
rejects a survival time longer than the server-measured time since the session
started (plus 15 s of grace), longer than a per-game ceiling, or paired with a
raw score above a per-game rate. The server recomputes `normalised` from the
survival time and the game's par (the same formula as the game), and never
trusts a client-supplied value. The par times, ceilings and score rate are
constants at the top of `leaderboard.js`; the par times copy each game's
`PAR_SECONDS` and the score rate is a placeholder to tune against real play.

Each score stores its day, week (the date of that week's Monday), month and year in Asia/Jakarta time, so
every ranking is an equality filter ordered by `normalised`. Rankings exist per
minigame (`adventure_id` and `game_id`), per adventure (`adventure_id` only) and across everything (neither), for each of the five periods.

| Collection | Key | Fields |
|---|---|---|
| `sessions` | random UUID | `order_id`, `machine_id`, `adventure_id`, `game_id`, `status` (`playing`, `submitted`), `startedAt` |
| `scores` | the session id | `adventure_id`, `game_id`, `machine_id`, `initials`, `survival_ms`, `raw_score`, `normalised`, `createdAt`, `day`, `week`, `month`, `year` |

A modified cabinet could still report a plausible but inflated time. The server
bounds and limits this, and a paid order is needed for every entry.

- **Minimum price.** `amount` must be at least **Rp 15,000** per session
  (`MINIMUM_PAYMENT` in `back_end/functions/orders.js`). This is the current
  value of one constant, not a pricing decision made in this document.
- **`markPaid` is a development tool.** It refuses to run unless
  `FUNCTIONS_EMULATOR` is `"true"`, and it is marked in the code to be **deleted
  before the first deploy**. In production only the payment gateway may mark an
  order paid.
- **Instance limits.** Functions are capped (`maxInstances`: 10 globally, 5 per
  order endpoint, 2 for `markPaid`).

### Data Model

Collection `orders`, one document per order, keyed by a random UUID:

| Field | Type | Notes |
|---|---|---|
| `machine_id` | string | which cabinet asked |
| `amount` | integer | rupiah |
| `status` | string | one of the statuses above |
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
| QRIS gateway provider | Needs dynamic QR generation and a server-to-server payment confirmation |
| Gateway confirmation endpoint | Replaces `markPaid`; must verify the gateway's signature |
| Recovery mid-session | A cabinet that loses power after `startSession` leaves a `playing` session and a consumed order; whether that player is refunded or replays is undecided |
| Leaderboard tuning | The per-game score-rate ceiling is a placeholder; ties are unordered; no profanity filter for initials; the camera option is not designed |
| Order expiry | How long a `pending` order lives before it becomes `expired` |
| Endpoint protection | `createOrder` and `checkOrder` are open HTTPS endpoints; nothing yet proves a request comes from a real cabinet (for example App Check or a per-machine key) |
| Function region | Functions have no region set, so they use the Firebase default, while Firestore is in Jakarta. Putting the functions in `asia-southeast2` too keeps them next to the data and nearer the cabinets |
| Machine registry | `machine_id` is accepted as any non-empty string; there is no list of known cabinets |
| Cabinet hardware | Microcontroller, display, enclosure, power, network (section 3) |
| Backend tests | No automated suite for the functions yet |
