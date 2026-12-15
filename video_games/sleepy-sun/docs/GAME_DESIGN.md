# Sleepy Sun: Game Design

## 1. Overview

Sleepy Sun is the first adventure for the Play It Forward arcade cabinet. It is a
set of short pixel-art games controlled with one stick and one button. Each run
ends with a score and a letter grade.

Platform values shared by every game (hardware, display, input, backend and
payment) are defined in
[`TECHNICAL_SPECIFICATION.md`](../../../TECHNICAL_SPECIFICATION.md). This document
covers Sleepy Sun only.

| Game | Folder | Verb | Objective | The run ends when |
|---|---|---|---|---|
| Riverleap | `wind_leaf` | hop | Hop between leaves on an endless river and ring the chimes | all five lives are lost |
| Acorn Storm | `acorn_storm` | dodge, catch | Dodge falling acorns and catch the sunfruit that sustains the player | the vitality bar empties |
| Hush Meadow | `hush_meadow` | forage | Cross a scrolling meadow between patches of cover, avoiding the sight of birds | the nerve meter fills |
| Riverstrike | `riverstrike` | clean | Hook trash from a river, leading moving targets and clearing whole rows | the river clouds over |

All four games are endless. Difficulty rises continuously until the run ends.

## 2. Premise

The sun slept through the dawn and has not woken. The valley wakes it by hand.
Each game gathers one gift for the sleeping sun. In Riverleap the gift is the
river chimes, which the sun has always woken to and which the player must ring
by hand because the wind has stopped.

## 3. Design Constraints

| Constraint | Consequence |
|---|---|
| The cabinet is unattended in a public space | A game is playable by a first-time player without instructions |
| The player has paid for the session | The opening of every run is gentle, so a new player gets a real attempt before difficulty rises |
| One stick, one button | Every verb fits the two inputs |
| Raspberry Pi 4 or 5 | 480 x 270 internal resolution, GL Compatibility renderer |
| Payment is a purchase and part of the profit is shared | The cabinet states this plainly at the end of a run and never describes the payment as a donation |

## 4. Technical Details

### 4.1 Project Structure

```
src/
  autoload/   Audio (synthesised cues), Save (local scores), Dev (debug keys), Loader (scene changes)
  core/       minigame contract, player controller, camera, rank, golden prize, scrolling layers
  minigames/  wind_leaf, acorn_storm, hush_meadow, riverstrike
  ui/         HUD, theme, score popup, start card, run card
tests/        one headless suite per game
tools/        art generation scripts and the test runner
```

One game occupies one folder under `src/minigames/`, and its main scene has the
same name as the folder. The debug game cycle and the test runner discover games
by this convention, so a new game needs no registration. `tests/cabinet_test.gd`
fails if a game folder breaks the convention.

### 4.2 Minigame Contract

```gdscript
class_name MiniGame extends Node2D
signal finished(result: MiniGameResult)
@export var id: StringName
@export var par_score: int
func begin() -> void          # called by whatever starts the game
func finish(score, stats)     # emits `finished` exactly once
```

`finish()` is idempotent. A game starts itself only when it is the current scene,
so test suites can instance a game as a child and drive `begin()` directly.

### 4.3 Art Direction

| Property | Value |
|---|---|
| Art pixel | 2 x 2 game pixels, so the world reads at about 240 x 135 |
| Player sprite | 16 x 24 art pixels on a 32 x 48 canvas, drawn at scale 1 |
| Style | Bright daylight palette, one near-black outline on interactive objects, flat cel shading with one highlight band and one shadow band, mostly empty ground |
| Typefaces | Press Start 2P (titles, numbers) and Pixelify Sans (body), both under the SIL Open Font License, with licence files in `assets/game/fonts/` |
| Text | All text uses `src/ui/game_theme.tres`. Pixelify Sans is not used below 11 px |

The art style borrows broad traits from the 16-bit look of Google's Doodle
Champion Island Games (bright colour, outlines, flat shading) and no sprite,
character or location from it.

### 4.4 Art Pipeline

Three scripts in `tools/` generate every sprite. They require Python 3 and
Pillow. Their output is committed, so opening the project needs no build step.

| Script | Role |
|---|---|
| `normalize_assets.py` | Recovers true-resolution copies from upscaled hand-drawn exports |
| `make_placeholders.py` | Draws every sprite the project needs. Its `KEEP` set lists the sprites in use |
| `island_art.py` | Final step. Redraws every sprite in the current style. `PX` sets the art pixel |

Several sprites share one random stream, consumed in order. A change in the
number of draws in one sprite changes every sprite after it, so after any
regeneration `git status` should list only the sprites intended to change.

### 4.5 Running and Debugging

```bash
godot --path .              # play (boots into Riverleap)
godot --path . --editor     # edit
godot --path . src/minigames/acorn_storm/acorn_storm.tscn   # open one game
tools/run_tests.sh          # run every headless suite
```

There is no menu. Debug builds provide three keys: **F5** restarts the current
game, **F4** switches to the next game, and **F3** toggles slow motion (0.35 x).
All three are inactive in an exported build.

### 4.6 Scene Changes

All scene changes go through the `Loader` autoload, which loads on a background
thread behind a loading curtain (the player character running on the spot). The
curtain animates from the wall clock, so it keeps moving when frames stall. The
incoming game then draws every texture and font glyph once at near-zero alpha,
so that first-use GPU work completes while the curtain is still up, and the
curtain lifts after six consecutive frames under 50 ms. `tests/loading_test.gd`
checks that no code bypasses `Loader`.

## 5. Shared Systems

### 5.1 Difficulty Curve

Every game derives its difficulty from one value, `intensity`, in the range 0 to
1, computed by `MiniGame.curve`:

```
gentle = ceiling * min(t / gentle_seconds, 1)
steep  = (1 - ceiling) * (1 - exp(-max(t - gentle_seconds, 0) / tau))
intensity = gentle + steep
```

The curve rises linearly to a ceiling and then approaches 1 without reaching it.
Spawn rates, speeds, warning times and drain rates are all functions of
`intensity`, so lengthening the curve eases every parameter together.

| Game | Gentle seconds | Ceiling | Tau (s) | Launch (s) | Par (s) |
|---|---|---|---|---|---|
| Riverleap | 100 | 0.30 | 215 | 3.0 | 150 |
| Acorn Storm | 40 | 0.26 | 70 | 2.0 | 75 |
| Hush Meadow | 25 | 0.35 | 55 | 2.2 | 75 |
| Riverstrike | 30 | 0.30 | 30 | 2.5 | 110 |

### 5.2 Launch Phase

Each run begins with a launch of two to three seconds in which the scene
accelerates and nothing is thrown at the player. The difficulty clock
(`play_time()`) starts when the launch ends, so the gentle period is measured in
seconds of actual play.

### 5.3 Telegraphing

A hazard is announced before it acts, with a hard-edged mark that tightens onto
the target spot. The tightening is the only timer shown. Marks differ in shape
before colour, so they remain distinguishable in greyscale and to players with
colour-vision differences. Ground marks begin at high opacity so the warning is
clearest when it is needed.

### 5.4 Draw Order

Draw order encodes the rules of the world and is expressed in `z_index`. An
airborne player is drawn over a hazard that passes beneath, and a grounded player
is drawn under the hazard that strikes. In Godot a child's `z_index` is relative
to its parent, so containers set the layer and children set none. Test suites
resolve effective z by walking the parent chain.

### 5.5 Fair Placement

Each game has a director that places hazards. It rejects any placement that
would leave the player with no available response at that moment, and the test
suites assert this on every frame of a driven run. The guarantee is
instantaneous, not predictive: it concerns the player's position when the
hazard is placed. A player who commits to a poor move can still be cornered by
their own action. Because the guarantee holds, a perfectly reacting player does
not die, and the skill ceiling is set by human reaction time.

### 5.6 Ground Texture

The games use no shaders. Visible tiling is avoided with two layers of different
tile size and different scroll rate, so their periods never align. A layer
wider than the screen is drawn wider than the screen. Large layers use a few
hard-edged zones with hand-defined motifs stamped on a jittered grid. Soft
edges use a fixed ordered dither between two alpha steps, and flat-colour layers
use a single alpha. `SoakBase.mean_run()` measures the mean run length of one
tone along a row of the imported texture, and the suites require a minimum for
each layer (10 px for ground and shade tiles, 6 px for lily pads, 3.5 px for
outlined clumps) to confirm the art is made of shapes and not noise.

### 5.7 Camera

`GameCamera` conveys speed by zooming in as pressure rises and kicks briefly on
events. Shake is measured in fractions of a game pixel and is never rounded.
Constant shake is avoided because it reads as impact and not as pace.

### 5.8 Start Card

`StartCard` provides the opening lesson and the 3-2-1 countdown. Each game
supplies its slides by overriding `slide_count()` and `build_slide()`. Slides use
the real game objects, so the lesson cannot differ from the game. A first-time
player sees the lesson, and a replay goes straight to the countdown. The lesson
is shown again after the results card has been untouched for 30 seconds, on the
assumption that the next player is a different person.

### 5.9 Rank and Normalised Score

`MiniGameResult` carries the raw score and a `normalised` score from 0 to 1000.
Raw scores are unbounded and differ in scale between games, so the letter grade
is cut from the normalised score.

| Letter | Normalised score at least |
|---|---|
| SS | 900 |
| S | 750 |
| A | 600 |
| B | 450 |
| C | 250 |
| D | 0 |

All four games are endless, so the normalised score is computed from survival
time: `1000 * (1 - 2^(-t / par))`. A run at par scores 500 (a B), twice par
scores 750, and four times par scores 937. The score approaches 1000 without
reaching it. A new best is recognised by letter band, not by number.

### 5.10 Golden Prize

About one run in ten ends with a golden prize: a golden chime in Riverleap, a
golden acorn in Acorn Storm, a golden dew in Hush Meadow and a message in a
bottle in Riverstrike. `src/core/golden.gd` rolls once per run (probability
0.13) and sets the window in which the prize may appear (14 to 45 seconds). It
also provides the collect effect. Each game supplies the sprite and the
movement.

The prize scores nothing and affects nothing in play. It is counted and saved.
It is placed within 55 percent of a sunfruit's reachable range, falls slower and
has a larger catch radius, so it is a reward and not a test of dexterity. In
Acorn Storm the golden acorn has the same silhouette as a hazardous acorn. Its
ground mark remains distinguishable by shape, so the game never misrepresents
the outcome.

## 6. Riverleap (`wind_leaf`)

### 6.1 Description

Five lily pads sit in a row on a river that scrolls past without end. The player
hops between pads. A pad passes through the states stable, shaking, sinking,
gone and rising, and always returns, so the row is never empty. The run ends
when all five lives are lost. Lives are tracked in halves (ten in total).

### 6.2 Controls

| Input | Action |
|---|---|
| Button alone | Jump in place (0.32 s in the air) |
| Button with a direction | Hop one lane in that direction (0.26 s, then a 0.10 s cooldown) |
| Direction alone | Turns the character without moving |

A button press made during a hop is buffered for 0.16 s. Jumping builds fatigue
(0.24 per jump, 0.06 per hop), which recovers at 0.45 per second on a pad.
Above 0.70 jumps become lower and shorter. Fatigue is not displayed.

### 6.3 Threats

| Threat | Appears | Correct response |
|---|---|---|
| Shaking pad | From the start | Hop to another pad |
| Hornet | From 35 s | Jump, so the hornet passes underneath |
| Diving heron | From 100 s | Leave the lane. Jumping does not avoid a dive |

A shaking pad is signalled three ways at once: an accelerating wobble, a shift
toward red and a widening ripple. A heron is signalled by a ring that tightens on
its target lane.

### 6.4 Difficulty Parameters

| Parameter | Start | Late |
|---|---|---|
| Current speed | 204 px/s | 480 px/s |
| Shake interval | 2.6 s | 0.40 s |
| Shake telegraph | 1.15 s | 0.30 s |
| Pads shaking at once | 1 | 3 |
| Pad regeneration delay | 1.50 s | 0.65 s (floor) |
| Hornet interval | 4.5 s | 1.1 s |
| Hornet airspeed | 240 px/s | 360 px/s |
| Heron interval | 5.5 s | 2.4 s |
| Heron telegraph | 0.95 s | 0.50 s |

A new hazard eases in from its own first appearance. The first hornets fly at
150 px/s and the first heron telegraphs for 1.45 s, and both reach full pace over
40 seconds. Every hazard is on screen for at least 0.40 s at its top speed.
Hornets fly at their own airspeed, independent of the current.

### 6.5 Director

A shaking pad is chosen at random among stable lanes that leave the player an
escape route. The chance that the player's own pad is chosen rises from the
uniform share to 0.66 with intensity, and the player's own pad always receives a
telegraph of at least 0.60 s. A heron's lane is allowed only if the player keeps
a reachable lane that is neither shaking nor targeted. A hornet does not remove a
lane, because it can be jumped.

### 6.6 Scoring

| Event | Points |
|---|---|
| Chime | +80, multiplied by a chain that rises one step per three chimes, to x5 |
| Falling in the water | -150 and the chain resets |
| Survival | 20 per second rising to 85 per second with intensity |

A hit from a hazard costs one life, falling in the water costs half a life, and a
hit grants 1.1 s of invulnerability. Par is 150 s.

### 6.7 Presentation

The river is a parallax stack of layers, each moving at a fixed fraction of the
current. The pads and the player shed foam that streams downstream, and the pads
share one slow swell. The pad row sits at y = 206 of 270, which gives hazards
more screen to approach across. Jumping uses a posed animation (crouch,
stretch, apex lean, shrinking shadow, squash on landing).

## 7. Acorn Storm (`acorn_storm`)

### 7.1 Description

The player stands in an oak clearing during a gale. Acorns and sunfruit fall from
the canopy. A vitality bar drains continuously, and catching sunfruit is the
only way to refill it. The run ends when the bar empties.

### 7.2 Controls

Stick to move, button to sprint. The gale also raises the player's speed from 92
to 185 px/s over a run.

### 7.3 Vitality

| Event | Effect |
|---|---|
| Time | Drains at 0.0085 per second, rising to 0.108 with intensity |
| Sunfruit caught | +0.102 |
| Acorn hit | -0.14, a 0.55 s stun and -60 points |

The bar starts at 0.68 and sounds an alarm below 0.26.

### 7.4 Marks

An acorn is announced by an open ticked ring on the ground, and sunfruit by a
filled gold disc. Both tighten onto the landing spot as the object falls.

### 7.5 Fall Time and Reach

Fall time is the parameter on which the rest of the game depends. It decreases
from 1.60 s to 0.85 s. With a reaction time of 0.30 s, the distance the player
can cover is `speed * (fall - 0.30)`.

- **Sunfruit** always lands within reach, between 26 px and 0.82 of the reach
  from the player. Candidate positions outside the field are rejected and
  resampled, and the direction is pulled toward the field centre in proportion
  to the player's offset from it.
- **Acorns** aim at the player's predicted position (0.25 to 0.85 of the
  player's travel) with a random scatter that shrinks from 74 px to 14 px. A
  stationary player is rarely hit early and usually hit late.
- **Fair placement.** Before an acorn is placed, the director samples the area
  the player can reach, including the current position, and requires that some
  of it is clear of everything arriving at about that time. It retries up to
  twelve times.
- An acorn mark is not placed within 30 px of a sunfruit mark unless no other
  placement exists.
- The first sunfruit lands before the first acorn. The first acorns fall 38
  percent slower and arrive singly over the first 14 seconds.

### 7.6 Difficulty Parameters

| Parameter | Start | Late |
|---|---|---|
| Fall time | 1.60 s | 0.85 s |
| Acorn interval | 1.10 s | 0.21 s |
| Sunfruit interval | 2.10 s | 0.62 s |
| Acorns in the air | 1 | 5 |
| Player speed | 92 px/s | 185 px/s |

Acorn count is capped at five because beyond that no route to a sunfruit remains
and the game reduces to dodging.

### 7.7 Presentation

The ground does not scroll. Pressure is conveyed by wind: the canopy sways harder,
shade moves across the ground, leaves blow across the field, and gusts push the
camera zoom at intervals that fall from 4.4 s to 1.3 s. A squirrel appears above
each acorn as it is thrown.

### 7.8 Scoring

| Event | Points |
|---|---|
| Sunfruit | 70, multiplied by a combo that rises one step per three catches, to x4 |
| Acorn hit | -60 and the combo resets |
| Survival | 6 per second rising to 26 per second |

Par is 75 s.

## 8. Hush Meadow (`hush_meadow`)

### 8.1 Description

A meadow scrolls down the screen and off the bottom edge, carrying the player
with it. Tall grass hides the player completely. Dew, the only thing that lowers
the nerve meter, appears only while the player stands inside a patch. Birds
patrol with a visible cone of sight. The run ends when the nerve meter fills.

The core loop is to move to a patch, collect the dew revealed inside it, and
cross open ground to the next patch while the current one scrolls away.

### 8.2 Controls

Stick to move, button to throw a pebble. The pebble recharges every 3 s. A bird
within 120 px is hit by a homing pebble (0.22 s flight). The bird flies off the
meadow and its place on the patrol stays empty for 9 s, for +40 points. The bird
that would be hit wears a white reticle. The pebble selects a suspicious bird
first, then one whose cone is turning toward the player, then the nearest. With
no bird in reach the pebble lands ahead of the player as a distraction. The
pebble cannot stop the hawk.

### 8.3 Nerve

| Condition | Change in nerve |
|---|---|
| Open ground, unseen | +0.025 per second rising to +0.060 |
| Inside a bird's cone | +0.42 per second |
| Inside grass | +0.020 per second (never lowered) |
| Below the bottom edge of the screen | +0.75 per second, overriding grass and cones |
| Dew collected | -0.42 |
| Petal collected | -0.09 |
| Spotted | +0.25, a stun and -100 points |

Hiding slows the rise but never reduces it, so a player who only hides loses
slowly. Cover is worth more as the open-ground rate climbs.

The player is carried by the meadow, so standing still moves her toward the
bottom edge. The edge is computed from the camera zoom each frame. The meadow
can carry her up to 16 px beyond it before her head leaves the screen. A patch
that holds dew is marked by a pale mote above the grass. The mote shows that
something is there and not what.

### 8.4 Hawk

From 90 s of play a hawk hunts at intervals that fall from 10 s to 5 s over the
following 75 s. Each hunt places a red ring that follows the player for 0.6 s
(1.6 s on the first hunt), then locks, tightens over 0.85 s and scrolls with the
meadow. A player caught in the open inside the 50 px ring is snatched (+0.32
nerve, a stun, -150 points). A player in grass or outside the ring is missed
(+40 points). A second ring is placed ahead of the player from 110 s, and a third
from 150 s. A hunt never starts while the player is stunned or in mercy.

### 8.5 Difficulty Parameters

The player walks at a constant 112 px/s.

| Parameter | Start | Late |
|---|---|---|
| Meadow scroll | 28 px/s | 72 px/s |
| Gap between patches | 60 px | 150 px |
| Birds | 3 | 8 |
| Bird speed | 30 px/s | 54 px/s |

After a spotting the player has 1.6 s of mercy.

### 8.6 Director

Patch spacing is controlled by distance along the meadow and not by a count of
live patches, because patches are planted above the visible field. The director
guarantees that a patch exists which the player can reach at walking pace after
a 0.30 s reaction, which will still be on the field when she arrives, and which
is not inside a cone. Arrival time is the greater of the walking time and the
time for a patch above the field to scroll in. The guarantee is checked every
frame. The dew on offer is always worth more nerve per second than the open
meadow costs, so a run never ends on arithmetic alone.

### 8.7 Scoring

Survival pays 5 per second rising to 22 per second. Other events are listed in
the tables above. Par is 75 s, measured for a player who uses the pebble.

## 9. Riverstrike (`riverstrike`)

### 9.1 Description

The player walks the near bank. Trash is carried across the river from left to
right on up to five lanes, and the button throws a hook straight up the player's
column. Standing in the right place is the aim. The hook takes time to travel,
so a moving target must be led. One throw through a row catches every item in
it. The run ends when the river clouds over completely.

### 9.2 Controls

Stick to walk the bank (up and down have no effect). Button to throw one hook at
a time. The hook rises at 380 px/s and returns at 720 px/s.

### 9.3 Targets and Obstacles

| Object | Behaviour |
|---|---|
| Bottle, can, bag | 40 points, one hook |
| Tyre | 100 points. The first hook loosens it and the second lands it |
| Line of n items on one throw | Each item scores multiplied by n |
| Fish | A hook that reaches a fish stops and hangs for 0.9 s before it can be reeled in. The fish is unharmed and scores nothing |
| Golden bottle | Scores nothing (see 5.10) |

Trash is always a target and never an obstacle. A dotted aim line stops at the
first fish in the way.

### 9.4 Clarity

Clarity is measured in twelfths, called notches.

| Event | Murk |
|---|---|
| A light item drifts off the far side | +1 notch |
| A tyre drifts off | +2 notches |
| A single catch | none |
| Each item beyond the first on one throw | -0.25 notch |
| Twelve notches | the river clouds and the run ends |

A single catch only keeps pace, while clearing lines recovers clarity. The state
is shown by a meter with a water-drop icon, an alarm from three quarters, and a
silt layer that thickens by a notch at a time. The silt is drawn above fish and
below trash.

### 9.5 Difficulty Parameters

| Parameter | Start | Late |
|---|---|---|
| Current | 24 px/s | 92 px/s |
| Time between arrivals | 3.2 s | 0.9 s |
| Lanes in use | 3 | 5 |
| Arrivals that are lines | 10 percent (pairs) | 45 percent (up to four) |
| Fish alive | 1 | 5 |
| Fish speed | 26 px/s | 58 px/s |
| Share of fish in the near lanes | 20 percent | 65 percent |

Tyres appear from 20 s (30 percent of arrivals). Schools of four to six fish
appear from 60 s every 16 s, falling to every 8 s. Late in a run the river sends
2.1 items per second, which is more than single throws can remove (1.2) and less
than lines can (2.25), so clearing rows becomes necessary to keep up.

### 9.6 Lead and Lines

Late in a run a throw needs about 7 px of lead in the nearest lane and 38 px in
the farthest. Lead ticks on each active lane show where an item must be now for
a throw now to catch it. Lines arrive pre-slanted, offset by the extra time the
hook needs to reach a farther lane, so every item in a line shares one catching
column at any moment.

### 9.7 Director

No fish carries trash off the river. Each item keeps 0.6 s of clear throws within
its last 2.0 s before leaving the bank (a tyre keeps 1.6 s within its last
3.5 s). A fish or school that would remove that window is not admitted, and the
check is solved exactly from the straight-line motion of each object. An arrival
is placed only if the player could catch it from her current position after a
0.30 s reaction. Fish never leave their line. Only the sprite flicks when a hook
snags.

### 9.8 Scoring

Survival pays 4 per second rising to 18 per second. Par is 110 s.

## 10. Testing

Each game has a headless suite in `tests/`, run by `tools/run_tests.sh` as
described in the technical specification. Suites share `tests/soak_base.gd`,
which provides check counting, input synthesis, frame pumping and effective z
resolution. Each suite drives bots with fixed reaction lags (about 50 ms, 133 ms,
216 ms and 300 ms) and a bot that never touches the controls.

| Suite | Principal assertions |
|---|---|
| `riverleap_test` | Directors never create a cornered frame. Skilled play stays under the fatigue limit. The two scrolling layers keep different rates. The launch is quiet. Draw order resolves correctly |
| `acorn_test` | Every sunfruit is reachable. A motionless player is eventually hit. Landing positions are not biased toward the walls. Marks are not stacked. The second half of a run demands longer trips than the first |
| `hush_test` | A reachable patch that will still be present on arrival exists on every frame. The player moves with the meadow. Foraging yields more dew per second than hiding |
| `riverstrike_test` | Every line comes up whole. The clear-throw promise holds on every frame. Trash never stops a hook or costs points. Fish and trash stay on their straight lines |
| `loading_test` | All scene changes use `Loader`. The loading curtain animates and lifts |
| `cabinet_test` | Every game folder follows the naming convention and is reachable by the debug cycle |

Measured survival times for the bots are a guide to difficulty and are not
guarantees. The bots know every landing position exactly, so their results are
an upper bound for a human of equivalent reaction time.
