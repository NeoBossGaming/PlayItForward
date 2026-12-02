# Sleepy Sun

The first adventure for the **Play It Forward** charity arcade cabinet, built in
Godot 4.7 for a Raspberry Pi 4/5.

**Right now this project is four games.** Four earlier rounds built eight
minigames and a whole cabinet shell around them; none of them got finished
properly, because the work was always split eight ways. So it was stripped back
to one, and games return **one at a time, each polished until it is genuinely
good**: **Riverleap**, then **Acorn Storm**, then **Hush Meadow**, then
**Riverstrike**. Everything still parked is in `main`'s history and listed at
the end of [`docs/GAME_DESIGN.md`](docs/GAME_DESIGN.md).

```bash
godot --path .              # play -- boots straight into Riverleap
godot --path . --editor     # edit
tools/run_tests.sh          # headless soak suites, one per game
```

There is no menu, by choice. The cabinet shell that picked games is parked, so
**F4 cycles between them** while you play — a debug key, not a picker, and inert
in an exported build. To open one directly:

```bash
godot --path . src/minigames/acorn_storm/acorn_storm.tscn
```

**Debug keys**, in debug builds only: **F5** restarts instantly, **F4** switches
to the next game, **F3** toggles slow motion.

Every scene change — those keys, and **replay** from the results card — loads
in the background behind a short loading screen (the girl running on the
spot), so nothing freezes while a game loads. See "A load never freezes the
screen" in the design doc.

## Riverleap — *hop*

The sun slept through the dawn, and it has always woken to the river chimes. The
wind has stopped, so somebody has to cross and ring them by hand.

Five leaves ride a river that never ends, and you hop between them for as long
as you can hold on. A pad that shakes is about to sink — telegraphed three ways
at once, because this has to read on a scuffed screen from a few feet back. Pads
always come back, so the row can never be wiped out. Hornets fly at you (jump
them) and herons dive (jumping will not help; move). The river takes all five
lives and the run is over.

**Controls** — stick or arrows/WASD plus the button to hop left and right;
button alone jumps on the spot. That is the whole game. Jumping tires your
legs: jump when a hornet comes and you will never notice, but mash the button
and each jump gets lower and slower, and a bar under the hearts shows it.

The river turns personal: early on your own pad is as likely to sink as any
other, and by the end two sinks in three are the one you are standing on.

## Acorn Storm — *dodge, catch*

Stand in a clearing under an oak in a gale. Things fall out of the canopy.

**The vitality bar never stops falling** — slowly at first, fast enough to empty
in twelve seconds by the end — and sunfruit is the only thing that fills it. A
hot ticked **ring** on the grass means an acorn is coming; a filled gold **disc**
means sunfruit. The two differ by shape before colour, so they separate at a
glance and in greyscale. Acorns aim at where you will be, so standing still goes
from unwise to fatal.

**Controls** — stick or arrows/WASD to move, button to sprint.

As the gale builds, things fall faster, land further away, *and you move
quicker* — so the clearing stays worth crossing instead of shrinking to a
shuffle.

## Hush Meadow — *forage*

A meadow that slides down the screen and off the bottom while you work it —
and carries you with it, so standing still drifts you off the bottom of the
screen, where your nerve goes fast. Walk against it; it speeds up the longer
you last. Tall grass hides you completely; **dew only appears once you are standing
inside a patch**, and dew is the only thing that calms your nerve. So cover is
somewhere to go rather than somewhere to hide — and the patch you are hiding
in is already on its way off the screen.

Birds patrol with a visible cone of sight. Being seen is expensive rather than
fatal. The run ends when your nerve runs out, and the meadow gets harder as it
goes: it moves faster, its cover grows further apart, and there are eight
pairs of eyes where there were three.

**At a minute and a half, a hawk starts hunting.** Its shadow circles the
meadow; every few seconds a red ring follows you, locks, tightens and the hawk
dives. Caught in the open inside the ring costs more than being spotted. Get
into tall grass or out of the ring before it closes — the pebble cannot reach
it. Later it comes in twos and threes.

**Controls** — stick or arrows/WASD to move, button to throw a pebble that
**shoos a bird away**. The bird it would hit wears a white reticle; hit, it
flies off the meadow and its place stays empty for nine seconds — and hitting
one that is just turning on you (the "?") saves you from being spotted. One
pebble every three seconds; the bar top-left shows when the next is ready.
With no bird in reach it lands ahead of you as a distraction. There is no
sprint. Measured with the test bots, a player who uses the button lasts about
half as long again as one who ignores it.

## Riverstrike — *clean*

Trash drifts down a river on the current, and you walk the bank with a hook.
The hook flies **straight up from where you stand**, so standing in the right
place is the aim. It takes a moment to get there, so moving trash has to be
**led**: throw where it will be, not where it is. A row of trash lined up
across the lanes comes up whole on one throw, and scores each piece times the
row.

**Fish stop the hook.** A hook that reaches one hangs there for a second while
you let it go, and the fish swims on unharmed. Aim around them; the dotted aim
line stops where a fish is in the way. Trash that drifts off the far side
**clouds the river** a notch; a single catch just keeps up, and only a line
clears it again. When the river clouds over completely, the run is over. A
tyre takes two hooks and clouds it twice as much if it gets away.

**Controls** — stick or arrows/WASD to walk the bank, button to throw. One hook
at a time.

The river runs faster, sends more, opens its far lanes, and brings more fish —
then schools of them — the longer you keep it clear.

## All four games

Every run ends with a **letter** — D through SS — stamped next to the score.
It is cut from a shared 0–1000 scale, so a grade means the same thing in every
game: a par run is a B, a good one an A.

About **one run in ten** also turns up a **golden prize** — a golden chime in
Riverleap, a golden acorn in Acorn Storm, a golden dew in Hush Meadow, a
message in a bottle in Riverstrike. The
acorn one deliberately looks
much like the thing that hurts you — spotting it is part of the challenge,
though the mark on the ground always tells you the truth. It scores nothing
and nothing depends on it yet; it is counted and saved, and what it unlocks is
still to be decided.

**Fonts** — Press Start 2P and Pixelify Sans, both under the SIL Open Font
License; the licence files ship beside them in `assets/game/fonts/`.

## Documentation

- [`docs/GAME_DESIGN.md`](docs/GAME_DESIGN.md) — the premise, the technical
  baseline, what every game inherits, a section per game, testing, and the
  full list of what is parked and where to find it.
- [`docs/ASSET_REQUESTS.md`](docs/ASSET_REQUESTS.md) — the art still to draw,
  with exact sizes. Everything on that list ships as a placeholder today.

**Art pipeline** — `tools/make_placeholders.py` draws every sprite, and its
last step, `tools/island_art.py`, redraws all of them (the player included) in
the bright, outlined 16-bit style the games use now.
`tools/normalize_assets.py` recovers true-resolution copies from hugely
upscaled hand-drawn exports. All need `pillow`; their outputs are committed, so
none is needed just to open the project.
