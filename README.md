# Play It Forward

*A public arcade machine that shares what it earns.*

**Created by:** Neo Maxwell Tartan
**Started:** August 2026

## 1. Summary

Play It Forward is a student-led social enterprise. It designs, builds and
operates arcade cabinets for high-traffic public venues such as shopping malls.
A passer-by pays the price of one play session through a dynamic QRIS code and
plays an original game. **80% of every payment we receive is given to people who
need it. The other 20% pays for the upkeep of the cabinets and for developing
new games.**

The project combines three elements: original games designed for short sessions
in public, a payment pipeline that starts a session the moment a payment is
confirmed, and a commitment to share revenue that is stated openly to every
player.

## 2. Background

The concept originated during a trip to Japan, where the author observed an
emulated retro arcade machine in an MRT station that collected public donations
for charity. The observation suggested that an arcade machine in a crowded public
space can turn casual attention into a regular source of income. The author
adapted the idea for Indonesia, using the local digital payment standard (QRIS)
and a business model that is simple to operate and transparent to the public.

## 3. Business Model

Play It Forward is a business that sells a service: a few minutes of a
well-made game. A payment is the price of a play session. It is a purchase, not
a donation, and Play It Forward is not a charity, a foundation (*yayasan*) or a
fundraiser. The cabinet states this plainly to the player. The 80% below is our
own commitment as a business. It is set in advance and calculated on gross
revenue, before costs.

### 3.1 Flow of Money

1. **Payment.** A player pays for a play session through a dynamic QRIS code.
2. **Given out: 80%.** 80% of the payment is set aside to be given to
   **[recipients to be decided]**, people in need.
3. **Kept: 20%.** 20% pays for the maintenance of the cabinets and for a
   research and development reserve. Payment fees, hardware, venue fees and
   electricity are paid from this share.
4. **The counter.** Each cabinet shows **Shared so far**: 80% of all the money
   players have paid, as recorded by our system, in rupiah.
5. **Reporting.** **[Frequency and format to be decided.]** The amounts earned
   and given out are made available to the public.

### 3.2 Social Enterprise

A social enterprise is a business whose social purpose is built into how it
earns. The cabinets finance themselves through play sessions, and the shared
revenue gives each session a purpose beyond the game.

### 3.3 Boards on the Cabinet

- **Game boards.** Every minigame has its own board of best scores: today, this
  week, this month and all time. A player types a name with the joystick when
  paying, and it appears next to their score.
- **Top payers.** The cabinet shows the players who have paid the most in total
  over all time, and the name of the week's top payer.

## 4. Product

Each cabinet runs one *adventure*, a collection of short minigames played with
one stick and one button. The first adventure, **Sleepy Sun**, contains four
games.

| Game | Verb | Objective |
|---|---|---|
| Riverleap | hop | Hop between leaves on an endless river and ring the chimes |
| Acorn Storm | dodge, catch | Dodge falling acorns and catch the sunfruit that sustains the player |
| Hush Meadow | forage | Cross a scrolling meadow between patches of cover without being seen |
| Riverstrike | clean | Hook trash from a river, leading moving targets and clearing whole rows |

Each run ends with a score and a letter grade from D to SS. The games share one
difficulty model and one grading scale, so a grade has the same meaning in every
game. The games are designed to be understood by a first-time player without
instructions and to give every player a fair attempt before difficulty rises.

The gameplay, storyline and visual style are original. The visual style is
inspired by the mechanics and the 16-bit look of Google's *Doodle Champion Island
Games*, which combine short athletic minigames with dynamic scoring.

## 5. System Overview

| Component | Technology |
|---|---|
| Game engine | Godot 4.7 with GDScript |
| Computer | Raspberry Pi 4 or 5 (single-board computer) |
| Controls | One arcade stick and one button, bridged to the computer by a microcontroller |
| Display | 480 x 270 internal resolution, scaled by exactly 4 to 1080p |
| Backend | Firebase (Cloud Functions and Cloud Firestore) |
| Payment | Dynamic QRIS, confirmed by a payment gateway |

The cabinet requests an order from the backend, shows the resulting QR code and
starts a session only when the backend reports the order as paid. The full
platform specification is in [`TECHNICAL_SPECIFICATION.md`](TECHNICAL_SPECIFICATION.md).

## 6. Documentation

| Document | Contents |
|---|---|
| [`TECHNICAL_SPECIFICATION.md`](TECHNICAL_SPECIFICATION.md) | The platform every game is built on: hardware, display, input, software stack, backend, payment pipeline and testing standard |
| [`video_games/sleepy-sun/docs/GAME_DESIGN.md`](video_games/sleepy-sun/docs/GAME_DESIGN.md) | The design and game-specific technical details of Sleepy Sun |

## 7. Development Method

System architecture and game design were directed by the author. Claude Code was
used as an AI assistant for boilerplate implementation and engineering
troubleshooting.

## 8. Acknowledgements

1. **Family.** For supporting the initial hardware concept and inspiring the
   journey to build technology for social good.
2. **Friends.** For being a constant source of inspiration and for introducing the
   author to *Doodle Champion Island Games*, a key aesthetic reference.
