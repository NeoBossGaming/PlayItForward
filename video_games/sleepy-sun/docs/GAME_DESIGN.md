# Sleepy Sun — Design & Planning Document

**Status: four games.** Four earlier rounds built eight minigames, a
card draw, an attract screen, a results screen and seventeen cutscenes. All of
it works and all of it is in `main`'s history — but none of it was *finished*,
because the budget was always split eight ways.

So the project is now one game at a time, each polished until it is genuinely
good: **Riverleap**, then **Acorn Storm**, then **Hush Meadow**, then
**Riverstrike** — and only then the shell that holds them. Everything still
parked is listed in §11, with the commit it lives in.

---

## 1. What this is

**Play It Forward** is a charity arcade cabinet. One cabinet hosts one
*adventure* made of minigames; Sleepy Sun is the first adventure.

The constraints that shape every decision:

| Constraint | Consequence |
|---|---|
| It sits unattended in a public space | Playable by someone who has never seen it, with no instructions |
| The player has already paid | **No fail state** — *amended for the endless games, see §5.* A game over thirty seconds in is a machine that took money and gave nothing. Riverleap now has five lives, chosen deliberately, with a gentle first minute as the compromise |
| One stick, one button | Every verb has to fit that |
| Raspberry Pi 4/5 | 480 × 270 internal, GL Compatibility renderer |
| The money is a donation | The cabinet says so when the run ends |

---

## 2. The fantasy — The Waking

> The sun slept straight through the dawn. It has overslept before, but never
> this long, and never with the bell unrung. The valley is doing the waking by
> hand.

Each minigame gathers one **gift** for the sleeping sun. Riverleap's is **the
river chimes**: the sun has always woken to them, and the wind has stopped, so
somebody has to cross the river and ring them by hand.

The lore is written and parked (§11). It belongs with the shell, because a
cutscene with nothing on either side of it is just a delay.

---

## 3. Technical baseline

| Decision | Value | Why |
|---|---|---|
| Base resolution | **480 × 270** | ×4 is exactly 1080p |
| Stretch | `canvas_items`, `keep`, **integer** | pixel-perfect at any size |
| Texture filter | **Nearest** (project-wide) | it is pixel art |
| Renderer | GL Compatibility | what a Pi 4/5 can drive |
| Engine | **Godot 4.7** | and the tests must run on it, not on whatever is handy |
| Player sprite | **1×** (32 × 48 canvas; the girl is drawn 16 × 24 and doubled, ≈28 × 44 px) | ~6 % of screen width at 480 wide; drawn on the same 2 × 2 art pixel as everything else |
| Art pixel | **2 × 2 game pixels** (`PX` in `tools/island_art.py`) | the world reads at about 240 × 135, the density of a GBA game; see "The island style" |

The resolution drop was the second attempt at making the player read. Scaling
the sprite alone did nothing, because a bigger character on a 640px field still
takes exactly as long to cross it. The viewport went to 480 × 270 and the play
fields shrank with it.

Fonts: **Press Start 2P** (titles, numbers) and **Pixelify Sans** (body), both
OFL, licences shipped alongside in `assets/game/fonts/`. Press Start 2P is about
twice the width of a normal face, so columns are tight; Pixelify Sans is
unreadable below 11 px, which is a hard floor. All text goes through
`src/ui/game_theme.tres` — restyling the game is a one-file edit.

### Art pipeline

`tools/normalize_assets.py` recovers true-resolution copies from hugely
upscaled hand-drawn exports. `tools/make_placeholders.py` fills the gaps; its
`KEEP` set lists exactly which sprites the stripped project wants, so re-running
it cannot resurrect art for a parked game. Its last step is
`tools/island_art.py`, which redraws **every** sprite in the current style (see
"The island style" in §5) — the earlier drawing functions still run first and
are kept as the record. Both scripts' outputs are committed, so opening the
project needs no build step.

The player is the one exception to "normalize copies, placeholders fill gaps":
`normalize_assets.py` no longer copies Neo's original player frames, because
copying them would undo the restyle. They stay untouched in
`assets/player_sprite/` as the design reference the island-style girl is drawn
from.

Several sprites in one game are drawn from **one random stream**, in order. A
redrawn sprite that takes a different number of draws re-randomises every
sprite after it, silently. That is why `_acorn_floor_v1()` and
`_hush_floor_v1()` still run when the floors they drew are gone: their names
are not in `KEEP`, so nothing is written, but their draws keep the canopy and
the hedge byte-identical. After any regeneration, `git status` should list only
the sprites you meant to change.

---

## 4. Architecture

```
src/
├── autoload/   Audio (synth), Save (local scores), Dev (two debug keys)
├── core/       minigame contract, player controller, decor, juice, timers
├── minigames/  wind_leaf
└── ui/         HUD, theme, score popup, run card
```

There is no Router, no Game singleton and no shell. The game is the main scene;
it starts itself and loops.

### The minigame contract

```gdscript
class_name MiniGame extends Node2D
signal finished(result: MiniGameResult)
@export var id: StringName
@export var par_score: int
func begin() -> void          # something calls this
func finish(score, stats)     # emits `finished`, exactly once, ever
```

Unchanged from when the shell existed, which is the point of having one: the
card draw can be put back in front of it without the game knowing. `finish()`
is idempotent, so a race between "the crossing ended" and "the timer ran out"
cannot double-report a score.

**Riverleap self-starts only when it is the current scene**
(`get_tree().current_scene == self`). The soak test instances it as a child and
drives `begin()` itself, and must not get a run card or a scene reload out of
the bargain.

### Running it

`project.godot` boots straight into `wind_leaf.tscn` — no boot scene, no
attract. During a polish round the loop is play, change, play, and every second
of shell between those is friction.

- **F5** restarts instantly, from anywhere.
- **F4** switches to the next game.
- **F3** toggles slow motion (0.35×), for looking at a frame of animation.

That is the whole debug surface, and all three keys are inert outside a debug
build.

**F4 exists because there is no Router any more.** Each game starts itself and
reloads itself on replay, so with two games the boot scene was the only one
reachable without a terminal — and six more are coming. It is deliberately a
debug key rather than a picker: a picker would be the first brick of the shell
that was parked on purpose, and an exported cabinet must not grow one by
accident.

`Dev` finds the games rather than listing them, by the convention below, and
clears `StartCard.tutorial_seen` on the way so the game you land on teaches its
own lesson. Without that, arriving at Acorn Storm after Riverleap's card would
skip Acorn Storm's intro entirely — which is the thing you are most likely to
have pressed the key to look at.

### Score feedback

- **Gains pop at the object** — the chime that scored, not a corner of the HUD.
- **Losses pop on the player**, and they *shake* instead of drifting, so a loss
  cannot be mistaken for a win at a glance.
- **Nothing permanent on screen is a sentence.** Score, a meter bar with an
  icon, and a multiplier badge that only appears above ×1.

---

## 5. What every game inherits

Riverleap was built first and alone, so a fair amount of what looks like
Riverleap is actually *the cabinet*. This section is the part the second game
did not have to rediscover, written down so the third does not either.

### The difficulty curve has one shape

`MiniGame.curve(seconds, gentle_seconds, gentle_ceiling, steep_tau)` — a gentle
linear climb to a ceiling, then an exponential approach to 1 that never
arrives. Each game passes its own three numbers; the shape is shared.

The shape encodes two decisions. The gentle opening is **the compromise that
buys a fail state**: a stranger who has not worked out the controls still gets
a real go for their credit. The ceiling that is never reached is **what a good
player is chasing**: there is always a next thirty seconds that is worse than
this one.

One curve, not a dozen tuned constants, is also what makes a game tunable at
all. Everything reads `_intensity` — spawn rates, speeds, how many things are
in the air at once, how fast a bar drains — so stretching the curve eases all
of them together and keeps their relationships intact. Riverleap's opening was
lengthened twice by changing two numbers.

### Nothing happens until the world is up to speed

Every game has a **launch**: a second or three after GO where the scene gets
going and nothing is thrown at the player. Riverleap's river accelerates from
a standstill; Acorn Storm's gale builds and the canopy starts to thrash.

The pattern, in both:

```gdscript
func launch_factor() -> float:       # 0 at the gun, 1 once up to speed
    return smoothstep(0.0, LAUNCH_SECONDS, elapsed)

func play_time() -> float:           # the clock the difficulty runs on
    return maxf(elapsed - LAUNCH_SECONDS, 0.0)

func sequence_started() -> bool:     # the gate everything spawning reads
    return elapsed >= LAUNCH_SECONDS
```

`play_time()` rather than `elapsed` matters: without it the "gentle first
minute" is a gentle fifty-seven seconds, and every debut clock is early.

### A thing that is about to happen is marked on the ground

Both games warn with a **hard-edged mark that tightens onto the spot**, and
both learned the same lessons getting there:

- **Colour alone is not a cue.** Riverleap's dive marker was redrawn twice
  before it was legible; Acorn Storm's two marks differ by *shape* first — an
  open ticked ring against a filled disc — and are checked in greyscale.
- **A plain circle reads as a ripple**, which these games already use to mean
  something else. Ticks outside the ring fix it.
- **The tightening is the clock.** Nothing else on screen says how long is
  left, so the mark has to carry it on its own.

### Draw order is a rule, and it is expressed in z

Where something is drawn says what it is. In Riverleap an airborne player
passes over a hornet; in Acorn Storm a falling body passes over the player and
its ground mark goes under them.

**Godot's child `z_index` is relative: it accumulates up the parent chain.**
This shipped inverted once, with every constant in the file correct and only
the scene wrong — so both suites resolve effective z by walking the chain
rather than reading the constants back. Containers for things that set their
own layers carry no `z_index` at all.

### The director never corners you

Each game defines what "cornered" means for it — Riverleap, a row with no
reachable safe pad; Acorn Storm, no reachable spot clear of what is landing —
and the director **rejects a placement that would create one** rather than
throwing it and hoping.

The guarantee is deliberately **instantaneous, not predictive**: could the
player get somewhere from where they are *now*. That is the only promise a
director can keep, and both suites assert it every frame of a driven run while
ignoring the fraction of a second after the player has committed to a move of
their own.

### Two layers on different periods, or the ground looks tiled

No shaders anywhere (§3), so repetition is beaten with geometry: a large base
tile plus a second layer on a **different tile size and a different scroll
rate**, so their periods never align. Riverleap's water is 192 px at 0.45×
under 256 px at 0.38×; Acorn Storm's clearing is 160 px under a 224 px shade
layer drifting with the wind.

A bigger tile on its own only makes the grid bigger. And anything that must
be *wider than the screen* — Acorn Storm's canopy band — should simply be drawn
wider than the screen, because a tile with no period is the cheapest fix there
is.

### The ground is drawn in shapes, not grain

Neo, on the two games after Riverleap: *"the assets look too realistic for a
2d pixel game."* It was not the palette — every sprite was already four to six
colours. It was **grain**: how often the colour changes from one pixel to the
next along a row. Riverleap's water is a few big deliberate blobs and short
streaks, a mean run of **20 px**. Acorn Storm's clearing and Hush Meadow's
meadow were thousands of single-pixel random strokes, **2.0 and 1.8 px**, and
fine random grain is exactly what a camera produces. Every check passed,
because nothing was asking.

The rules every large layer is now built by, in `tools/make_placeholders.py`:

- **Shapes, then motifs.** A few big hard-edged zones from a thresholded field,
  close together in value so they give the ground shape without reading as
  camouflage; then a handful of small hand-defined tufts *stamped* at random
  places. Detail is repetition of deliberate shapes, never per-pixel chance.
- **Nothing alone.** No lone pixel in a zone map; every mark is a cluster.
- **Ordered dither, never random alpha.** A soft edge is two fixed alpha steps
  with a 4×4 Bayer pattern between them, in a narrow band. The cover disc went
  from 208 alpha levels to 2.

Targets: a ground or shade tile **≥ 10 px**, a grass clump or cover disc
**≥ 6 px**. `SoakBase.mean_run()` measures the imported texture, and both
suites assert it on their layers. It is the only objective check on "does this
look retro", and it found the problem.

Two things the pictures caught and the number could not: a tuft cleanup pass
run after stamping erased every tuft's tips to dots, and five-pixel cross
flowers sprinkled Hush Meadow with small copies of the dew mote — the one cross
on that ground that is supposed to mean something.

**Then Riverleap, the reference, became the odd one out.** Once the other two
were redrawn Neo saw it at once: *"You see how there's such a different art
style in the 2nd and 3rd game with the first? I think you should modify the
first one too."* Its water had always passed the grain test (20 px). What did
not match was everything around it:

- **Airbrushed alpha.** The depth layer faded through 64 alpha levels, the
  glints through 75, the bank edge through 61, the bank tree's shadow was a
  blur. The new rule is two fixed steps and an ordered dither.
- **Speckle.** The bank was a 32 px tile of single random pixels — which
  scraped past the grain floor at 10.1, so the number alone would not have
  caught it. Its real fault was its height: a 32 px tile scrolling down the
  bank repeats eight times on screen. It is 32×128 now, zones and tufts like
  the clearing, and the suite asserts the height.
- **A different pixel.** The lily pads were 32×26 drawn at **2×**, and the
  chimes 16×16 at 2× — the only things in three games whose pixels were twice
  the size of everyone else's. A screen of mixed pixel sizes reads as two
  styles even when every sprite is clean. Both are drawn at the size they
  appear now (64×52, 32×32), at scale 1, and the suite asserts that too.

The water itself went from 243 blobs and 198 streaks to three close blues and
a sparse scatter of wave marks — the river had texture everywhere, and so
nowhere for the eye to rest. The pads kept every lesson their first version
learned (the notch, top-left light, a float that only breathes) and lost the
saturated gloss for the meadow's muted greens. `riverleap_art()` runs last in
the generator and overwrites only these files; the originals still run, so
the sprites that were not redrawn — hornet, heron, treeline — are untouched.

### The island style

Then Neo, on all three: *"its beautiful but it looks too AI. My artstyle is
from the google island games so make it similar to that."* The reference is
the 16-bit JRPG look of Google's Doodle Champion Island Games. What read as
"AI" was not any one sprite but the method: every large layer was a noise
field cut into zones, every sprite was shaded by formula, and the palette was
dark and muddy enough that nothing could look wrong. Fine, even, and anonymous.

`tools/island_art.py` redraws every sprite, borrowing that look's broad
**traits** and nothing else — no sprite, character or place from it:

- **Bright daylight.** Grass is green, water is turquoise-blue, sand is sand.
- **An outline on everything.** Characters, pickups and hazards share one
  near-black ink, so anything you interact with stands out from the ground;
  scenery is lined in a darker shade of itself.
- **Flat cel shading.** A base, one highlight band on the top-left, one shadow
  band opposite — `cel()` derives both from any silhouette. No gradients, no
  dither, no noise.
- **Mostly empty ground.** One flat colour, a few large patches a shade off,
  and a handful of hand-typed marks (a tuft, a flower, a wave curl) dotted on
  a **jittered grid**, one per cell: spread evenly, never lined up. The
  two-period anti-tiling rule is unchanged.
- **Chibi characters,** typed as pixel grids and assembled from parts, then
  outlined after assembly, so an arm over the shirt or the skirt over the legs
  gets its inner line for free.

This supersedes "ordered dither" above: in flat colour a layer gets **one**
alpha, never steps. Sizes are unchanged, because the games, their hit areas
and their tests were tuned against these canvases — except the player, below.

**The girl** is Neo's design kept exactly — long brown hair with a fringe, pink
top, red neckerchief, gold medal, blue pleated skirt, brown shoes — redrawn
with an outline at **scale 1**. She was a 32×32 sprite shown at 1.5×, so her
pixels were half again the size of everyone else's. Idle, a four-frame walk
and a three-frame jump (crouch, airborne with the hem up, land) are drawn for
every facing, and right is the left set mirrored, so the two side sets can no
longer disagree the way Neo's originals did.

**Then, the chunky pass.** Neo, on the first island art: *"The art style is
too girlish now. Do a major revamp so its more low res and more pixel, but not
too low res. Make it still very fun and very aesthetic."* That pass had been
drawn one texel per game pixel, in pastel colours, with round bubbly shapes, a
big-headed chibi with blushing cheeks and sparkling eyes, cartoon shines and
pink flowers. The second pass changed three things:

- **Chunkier pixels.** Every sprite is drawn at half size and doubled
  (`PX = 2`), so one art pixel is a 2 × 2 block and the world reads at about
  240 × 135 — a GBA game's density. Lower than before and plainly pixel art,
  still enough to draw a face. Canvas sizes did not change, so nothing in any
  game or test had to. `PX = 1` puts the fine grid back.
- **Bolder colour.** Deeper greens and blues, more contrast between the three
  tones, darker outlines, no pastel. Flowers are white, yellow, red and a
  little blue; petals are buttercup yellow. Nothing is pink but Neo's girl's
  own top.
- **A sturdier girl.** 16 × 24 art pixels on a 32 × 48 canvas (soles on art
  row 22, the sprite offset so they sit on the node origin). Her head is about
  two-fifths of her height where it was nearly half, the eyes are one pixel
  wide and two tall, and there is no blush and no sparkle — the cuteness that
  read as "girlish" lived in exactly those three things. The intro cards show
  her at scale 1 too: at their old 1.3 the doubled pixels came out 2 and 3
  wide in turn and she shimmered.

What the pictures caught that no number would have:

- **A dark cloud shadow looks like cover.** Hush Meadow's drifting shade layer
  was first drawn as dark pools, and on the bright meadow they were the same
  dark oval as the cover under each clump — somewhere to hide that is not.
  The meadow's drifting layer is sunlit patches now, lighter than the ground;
  the cover disc is the only dark oval it has.
- **Distinct features tile in plain sight.** Two dirt patches on Acorn Storm's
  160 px clearing repeated three times across the screen in a visible grid.
  Anything that distinct belongs on a prop, not on a tile.
- **A flat vignette is a hard ring.** The old one darkened through 150 alpha
  levels; in flat colour it can only be a band, and it read as an oval frame
  drawn round the field. Daylight does not darken at the corners, so the HUD
  vignette is empty.
- **Nine outlined blades are a thicket.** The first tall-grass clump outlined
  every blade and measured a mean run of 2.0 — noise level — on the sprite the
  player most needs to find at a glance. It is one mound with a jagged crown
  now, which also reads more like 16-bit grass.

The grain floors for tiles (10 px) and pads (6 px) are unchanged and the new
art clears them easily — flat colour is the opposite of grain. The **clump**
floor came down from 6 to **3.5**: a run is broken by every change of tone, and
an outlined, cel-shaded sprite pays about six per row by construction (outside,
line, lit, base, shadow, line, outside), so a 28 px clump tops out near 4.5
however cleanly it is drawn. 3.5 is still nearly double the 1.7–2.0 of the
noise the check was written to catch, and the nine-blade clump failed it.

### Speed is sold with the camera, not with shake

`GameCamera` pushes **in** as pressure rises and kicks briefly when something
happens. Widening the field of view is the most reliable way to express speed;
shake expresses impact, so a constant tremble reads as an earthquake rather
than as pace. Shake is in fractions of a game pixel and never rounded.

### The opening card, then 3-2-1

`StartCard` owns the backdrop, the page dots, the skip, the pacing and the
countdown; each game supplies its slides by overriding `slide_count()` and
`build_slide()`. Slides use the **real game objects** — a real lily pad, a real
faller — so the lesson cannot drift away from what the game does.

A first-timer is taught; a replay goes straight to the countdown; and
`note_idle()` re-arms the lesson once the results card has sat untouched long
enough that whoever presses next is probably a different person. A cabinet runs
all day, so a flag set once per process would teach the first player of the
morning and nobody else.

### A load never freezes the screen

Neo: *"make it so when lagi loading the animations all work correct."* Every
way into a game — a replay from the results card, F5, F4 — used to be
`reload_current_scene()` or `change_scene_to_file()`: a load on the main
thread, during which nothing on screen moves. And the first seconds of a scene
are when a GPU compiles shaders and uploads textures on first use, so the
stalls landed on the card: the slide clock counted a stalled frame's whole
`delta`, and a long stall took the first slide off the screen unseen.

So a scene change is two halves now, and something is animating through both:

- **`Loader` (an autoload) loads on a background thread** behind the
  `LoadCurtain`: the night-blue backdrop, the girl running on the spot, three
  dots taking turns. The main thread is free, so the curtain keeps moving.
  `Loader.reload()` and `Loader.change_to(path)` are the only scene changes in
  the project; `tests/loading_test.gd` scans the source to keep it that way.
- **The curtain animates on the wall clock, not on `delta`.** Loading is
  exactly when frames stall, and an animation stepped by `delta` freezes and
  then sprints, or (stepped per frame) crawls. Read from the clock, every
  frame that is drawn shows the pose that belongs to that moment.
- **The new game's card settles behind the curtain before anything starts.**
  It draws every texture under `assets/game/`, a label in each font variation
  holding every glyph the games print, and a polygon, for two frames at a
  near-zero alpha — so the GPU's first-use work happens now, not in the middle
  of a slide or a hop — then waits for six frames in a row under 50 ms (three
  seconds at most) and lifts the curtain. The lesson or countdown starts only
  once the curtain is fully gone; starting at the lift put the first "3" behind
  a curtain still fading out.
- **One frame can move the card's clocks at most 0.1 s** (`StartCard.step()`),
  the results card's pulse too. A stall now pauses the lesson instead of
  eating it.

Two things the captures caught: a replay loads from cache in a frame, so the
warm-up first drew while the curtain was still fading in and a collage of every
sprite in the game showed through it (the curtain now snaps opaque when the
warm-up begins, and the warm-up is drawn nearly transparent anyway); and the
warm-up left on screen made every frame heavy, so on a slow renderer "steady
frames" never came and the curtain sat over a replay for its full three
seconds (it is drawn for two frames now, then removed, and only then is
steadiness measured).

### The folder name is load-bearing

**One game per folder under `src/minigames/`, in a scene named after its
folder.** `wind_leaf/wind_leaf.tscn` is a game; `wind_leaf/leaf.tscn` and
`acorn_storm/faller.tscn` are pieces one is built from. Test suites follow the
same idea: `tests/*_test.tscn`, one per game.

Two things discover by it rather than holding a list — `Dev`'s game cycle and
`tools/run_tests.sh` — so adding game three means adding a folder, not editing
files nobody thinks to look at. With six games still to return, a
hand-maintained list would rot.

The catch is that a folder whose scene is named something else is **silently
unreachable**: it runs, its own suite passes, and the cycle simply never offers
it. `tests/cabinet_test.gd` exists to turn that silence into a failure, and was
verified by breaking the convention on purpose and watching it fail.

### Every run ends with a letter

`MiniGameResult` carries a `normalised` 0-1000; `src/core/rank.gd` bands it
into **D C B A S SS**, and `RunCard` stamps the letter in once the score has
finished counting.

It is cut from the normalised number rather than the raw score on purpose. Raw
scores are per-game and unbounded -- Riverleap pays tens of thousands for a
long run, a fixed-length game pays hundreds -- so a letter cut from them would
grade the game rather than the player. Par is 500, so **a par run is a B**, a
good one an A, a strong one an S, and SS is several times par.

"Best yet" is compared **by band, not by number**, so two runs inside SS do not
both claim it.

### The rare golden prize

About one run in ten ends with one, in every game: a golden chime in
Riverleap, a golden acorn in Acorn Storm, a golden dew in Hush Meadow, a
message in a bottle in Riverstrike. `src/core/golden.gd` owns the
once-per-run roll, the window it may appear in, and the collect effect (white
flash, sparks, camera kick, a rising three-note fanfare). Each game supplies
only the sprite and how the thing travels.

**It scores nothing and nothing branches on it.** What it is for has not been
decided yet; quietly making it worth points would be deciding.

Two things that look like details and are not:

- **"One in ten" means collected, not offered**, and bots are the wrong
  instrument for measuring it. The roll sat at 34% for a round because bots
  collected under half of what they were offered; a person who sees SOMETHING
  BRIGHT and a glowing ball simply goes and gets it, and Neo caught one on his
  first run. A reward whose whole appeal is that a player will always chase it
  cannot be calibrated against players who do not. The roll is now 0.13, close
  to the rate it is meant to produce, with a small allowance for runs that end
  before the prize is due.
- **It is a gift, not a dexterity test.** It lands inside 55% of a sunfruit's
  reachable range, falls 40% slower, and has a wider catch radius. The roll is
  what makes it rare. "Something bright appeared and I could not get to it" is
  a worse non-event than never seeing one at all.
- **In Acorn Storm, telling it apart is now part of the game.** It began as a
  white-hot star, unmistakable in the air -- and Neo asked for the opposite:
  *"make the acorns kinda hard to distinguish from the golden ball so that's
  also part of the challenge (but not too hard)."* So the prize is a **golden
  acorn**: the same silhouette as the thing that hurts you, in gold, with a
  four-point glint and only a slight size difference.

  The ambiguity is deliberately confined to the **air**. On the ground the
  marks still differ by shape -- hot ticked ring means move, filled disc means
  take it -- so a player who checks always gets a straight answer and the game
  never lies to them. What the change costs is a glance, which is exactly the
  challenge that was asked for. A third mark shape would have crossed the
  line, because it would make the player learn a new symbol in the half second
  they have to act.
- **In Riverstrike it is a message in a bottle**, drifting at 0.6 of the
  current in the nearest lane with no fish in it. Its first draft quietly broke
  the rule above twice — 500 points, and it counted toward the line it came up
  in, doubling the trash beside it. It scores nothing now, clouds nothing if it
  gets away, and Riverstrike's suite holds both.

### Endless games are compared on how long you lasted

`MiniGameResult` carries a `normalised` field, 0–1000, alongside the raw score,
so games on wildly different scales can share one table. A fixed-length game
normalises on `par_score`; an **endless** one must not, because its score is
unbounded and accelerating, and two endless games compared on points compare
their scoring rates rather than their players.

`MiniGame.normalised_from_duration(seconds, par_seconds)` gives par 500 and
saturates without reaching 1000 — twice par is 750, four times is 937. The
same "approach but never arrive" shape as the difficulty curves, for the same
reason.

---

## 6. Riverleap (`wind_leaf`) — *hop*

Five drifting leaves on a river that never ends. **Ride it for as long as you
can hold on.** A leaf's life is `STABLE → SHAKING → SINKING → GONE → RISING`,
and leaves always come back, so the row can never be wiped out.

There is no far bank. The run ends when the river has taken all five lives.

### Why it has a fail state at all

This reverses §1's no-fail-state rule, knowingly. Stripped of decoration the
old 62-second crossing was **one binary choice — left or right — repeated for a
minute**, with nothing for a good player to reach for; it is the weakness the
previous version of this section flagged and asked to be answered by playing.
It was played, and the answer was *"still not high octane enough… so pro
players can actually enjoy this game too."*

The compromise is the **shape** of the curve rather than the absence of a
ceiling: the first minute is gentle enough that a stranger who has not worked
the controls out still gets a real go for their credit, and only then does it
turn steep.

### One number drives everything

`intensity_at(seconds)` in `wind_leaf.gd` — shallow for a minute, then steep,
approaching but never reaching 1:

```
gentle := 0.30 * min(t / 60, 1)
steep  := 0.70 * (1 - exp(-max(t - 60, 0) / 90))
```

≈0.12 at 30 s, 0.24 at 60 s, 0.48 at 120 s, 0.65 at 180 s — stretched once
already, because a beginner was getting about 90 seconds. **Both numbers
lengthen the climb without touching the ceiling**, so the late game is exactly
as nasty and simply takes longer to arrive.

This is the whole reason it is one curve rather than a dozen tuned constants:
the shake interval, the telegraph, how many pads go at once, the regen delay
and every hazard clock all read it, so stretching it eases all of them
together and keeps their relationships intact. Everything speed- or
difficulty-linked reads this one value and nothing else:

| | t=0 | t=60 | late |
|---|---|---|---|
| current | **204 px/s** | 290 | → 480 |
| hornet airspeed | *(none yet)* | 150 → 260 | → 360 |
| heron telegraph | *(none yet)* | — | 1.45 s → 0.50 s |
| shake interval | 2.6 s | 1.7 s | 0.40 s |
| shake telegraph | 1.15 s | 0.85 s | 0.30 s |
| pads shaking at once | 1 | 1–2 | 3 |
| hornet interval (from 35 s) | — | 4.5 s | 1.1 s |
| heron interval (from 100 s) | — | — | 2.4 s |
| survival pay | 20/s | ~30/s | 85/s |

### Three things to read, wanting three different reactions

If every threat collapses into one button pressed on a rhythm there is no game,
so each of these is answered differently:

| | Reaction |
|---|---|
| **a pad shaking** | hop off it |
| **a river hornet** (from 35 s) | **jump** — it passes underneath you |
| **a diving heron** (from 100 s) | jumping will **not** save you; get out of the lane |

### Why the river stopped looking tiled

The surface was one **64 px** tile across a 504 px river — about **forty
visible repeats**, and no amount of detail inside a tile hides a grid that
regular. Three things fix it, and the order of importance is not the obvious
one:

1. **A second period that never lines up.** `water_depth.png` is **256 px**
   drifting at **0.38×** the current, under a surface that is **192 px** at
   **0.45×**. Different size *and* different speed means the two patterns beat
   against each other over a distance no player will ever watch. **This is the
   one that does the work** — a bigger tile on its own would only have made
   the grid bigger. The soak suite asserts the two rates stay different,
   because setting them equal brings the grid straight back and nothing else
   would catch it.
2. **Fewer repeats.** The surface goes 64 → **192 px**, so ~40 repeats become
   ~4, and at that size the tile can hold actual current shapes rather than
   only speckle.
3. **Animation, in the one place it is safe.** The base stays a still image.
   An early version cycled three base frames that each shifted the pattern
   3 px, so at 4 fps the whole river teleported four times a second. Only the
   **glints** animate, across four frames whose streaks share identical
   positions and differ solely in alpha — nothing translates, so nothing can
   teleport.

**A note on evidence.** The claim "it looks less tiled" was checked with a
self-difference measurement at the tile period, and that measurement came back
**inconclusive — it found no standout repeat in the old water either**. So the
case for this change rests on the arithmetic (forty repeats to four, plus a
second period) and on looking at it, not on that number. Recorded here so
nobody later mistakes it for a measured result.

### Pads come back faster as the pace rises, then stop improving

A sunken pad used to stay gone for a flat **2.2 s** whether the river was
ambling or tearing along — and late on, with three pads going at once, that is
most of the row missing most of the time. `regen_delay()` now decays toward a
floor: **1.50 s** at the start, 1.04 s at intensity 0.3, 0.83 s at 0.6, 0.71 s
at 1.0, approaching 0.65 without reaching it.

Exponential decay to a floor is the "fast improvement, then plateau" shape
wanted here, and unlike an actual logarithm it cannot run away toward zero. It
is forgiveness at both ends: a beginner spends less time facing a hole, and the
late game keeps a usable row despite the churn.

### The row sits low on purpose

`ROW_Y` is **206** of 270. The river *upstream* of the player is the only place
a hazard can be seen coming, so a low row buys reaction time — a hornet at top
airspeed is on screen about 0.53 s before it strikes rather than 0.44 s, and
the first one a player ever meets gives 1.27 s rather than 1.05 s. It costs the
late game nothing, which makes it the cheapest forgiveness available.

Anything needing this number must **read** it. It was once copied into six
other places, including four in the test suite, and a test holding its own copy
would have gone on passing while measuring a row the game no longer used.

### Walking up to it: the card, then 3-2-1

A ~5 s card over the still river, then a racing-style countdown, then play.

**Four slides**, about 2.2 s each: the controls, the pads going under, the
hornet, the heron. Page dots underneath, any button skips the lot.

**The slides use the real game objects, not drawings of them.** The sinking
pad is an actual `RiverLeaf` put through `start_shake()`; the ring, the hornet
and the heron are the sprites the river uses. A diagram would be free to drift
away from what the game does; this cannot.

**They are also still taught in play.** A hornet does not turn up until 35 s
into a run and a heron more than a minute after that, so the slide gets them
recognised and a one-line `HUD.prompt()` the first time each appears does the
rest — the small bottom line, not a centre toast, because it fires at the
instant the player needs to be looking at the river.

**Within a slide, everything is up at once and loops.** Somebody glances up at
a random moment; whatever is on screen then has to be the whole picture. On
the controls slide the stick carries an arrow either side, lighting with the
lean — a stick alone says "there is a stick", not which way to push it.

**Draw order inside a slide is the lesson.** Three of these were wrong first
time and each said the opposite of its own caption: the hornet was added after
the figure so it crossed her face instead of passing under her feet, and the
heron's ring was painted over her when in the river it is on the water beneath
her. The hazard that can be jumped goes in *before* the figure, the ring goes
in before her, and the diving bird goes in after everything.

A fourth was worse because it looked fine in motion: the figure fled the
sinking pad on `shake_amount()`, which is zero once the pad has actually gone
under — so she walked straight back and stood on open water. She now stays
away for the whole of that pad's life and only returns when it is `STABLE`.

**Full card the first time, countdown only on a replay** (~12 s against ~3 s).
`StartCard.tutorial_seen` is a `static var`, so it survives the
`reload_current_scene()` that replay uses, and is deliberately **not** saved to
disk — a player returning tomorrow is still a stranger to the controls.

On its own that would teach the first player of the morning and nobody else,
since a cabinet runs all day. So `note_idle()` clears the flag when the results
card sat untouched for 30 s, on the assumption the last player wandered off.
**It is a heuristic**, wrong in both directions sometimes; it fails harmlessly
either way and the alternative is a tutorial almost nobody sees. It is not a
real session boundary and should not be read as one.

Two things that cost time here and are worth not repeating:

- **`set_anchors_preset()` does not resolve a Control's rect until the next
  layout pass.** The countdown numerals set their pivot and centring straight
  after it, against a rect that was still zero-sized, so they scaled about the
  screen corner and flew off it — created and freed exactly on schedule, just
  never anywhere visible. They now set `size`, `position` and `pivot_offset`
  explicitly.
- **Headless at `--fixed-fps 60` is not real time.** It runs unthrottled, so
  the countdown's 2.5 s of game time passes in about 3 ms of wall clock. Any
  test timing a card with `Time.get_ticks_msec()` measures nothing; the suite
  accumulates `get_process_delta_time()` instead.

### The river launches, and nothing happens until it has

It does not start at 204 px/s, it gets there over **three seconds**, on a
`smoothstep` from rest. **The game proper waits for it**: the pad director,
the hazards, chime spawning and the wind all stand down until the river is up
to speed, and the difficulty curve and every hazard debut clock measure from
`play_time()` — seconds of play — rather than from the gun, so the gentle
first minute is a real first minute of play.

That gate is not only taste. Chimes drift at a fraction of the current, so one
released at the gun visibly **hung** at the top of the screen waiting for the
water to catch up. The soak suite asserts the whole run-up stays quiet. Dropped straight into full speed the game reads as
starting mid-sentence: you are already in the current with no sense of having
been taken by it. A straight ramp would arrive at cruise with a visible corner
on it, so the ease matters as much as the ramp.

`current_speed()` is `cruise_speed() * launch_factor()`, and the split is
load-bearing: "how fast is the water moving" and "where is the difficulty
curve" are different questions, and the suite asks the second one of a game
whose clock has barely started. Fold them together and the curve becomes
unmeasurable. Hornets read neither — they fly, so they do not stall on the
start line.

### Two different promises about a hazard

These look redundant and they are not. Collapsing them loses the second one:

| | asks | guaranteed by |
|---|---|---|
| **reaction floor** | can a hazard I *know* be dodged? | ≥ 0.40 s on screen at top airspeed |
| **debut ramp** | can a hazard I have *never seen* be learned? | ≥ 0.90 s for the first ones |

A hornet on its debut used to fly at ~261 px/s — about 0.67 s on screen. That
clears the floor comfortably and was still too fast the first time, which is
what Neo reported. The player's clock does not start when the hazard appears;
it starts when they work out what it is.

So each hazard eases in from **its own debut** rather than from the global
curve: the first ones are slow, arrive further apart so they can be met one at
a time, and reach their real pace over the following forty seconds. The heron
gets the longer end of this (1.45 s of ring, against 0.95 s before), because
jumping does not save you from a dive — the ring *is* the dodge, and the
shortest warning in the game was landing on the dive players had least idea
how to read.

### Both hazards fly, and that is load-bearing

The jumpable hazard was a driftwood log for one round. It was wrong twice over:
a 56 px solid sweeping down a lane passed straight **over** the lily pads,
which is nonsense to look at, and it made draw order a permanent fight.

Putting it in the air removes the problem rather than disguising it. Nothing
above the water touches the pads, so the ordering stops being something to
manage and becomes the statement of the rule:

| | drawn |
|---|---|
| jumping | **player over the hazard** — clearing it looks like clearing it |
| grounded | **hazard over the player** — which is what being hit looks like |

Two traps live here, and both have already been sprung:

- **Godot's `z_index` on a child is relative to its parent.** `hazard.tscn`
  carried its own `z_index = 25` on top of the `Hazards` container's 25, so
  hazards resolved to **50** and drew over the airborne player — the rule
  shipped inverted while the whole suite passed, because the constants in
  `wind_leaf.gd` were right and only the scene was wrong. The layer belongs to
  the container; a hazard carries none of its own.
- **A hornet flies at its own airspeed, not the river's.** That is not
  tidiness. Tied to the current, a hazard at 480 px/s arrives in 0.38 s, under
  the reaction floor the suite enforces — it was rejected on exactly that. A
  flying thing has no reason to care how fast the water runs, so the warning
  stays inside human reaction time however wild the river gets. It is
  therefore *slower* than the late river, which is correct: it holds its line
  while the current tears past beneath it.

**The shake tops out around 10° of roll** with lateral sway, a **vertical
judder** and a scale dip — the judder being the one
that changes its character, because side-to-side alone is what *rattling*
looks like, and a thing being pulled under moves down as well and fights it.
The player sways with it: a pad thrashing under a character standing perfectly
still reads as two unrelated objects sharing a screen. That sway is written to
the sprite's own offset and never to the player's position, which the hop tween
and the recovery bob already drive.

Those numbers have been up and down: ±15° was called too weak, ±30° too much,
and this is a third of the latter — slightly *below* the version that was too
weak. That is deliberate. The shake no longer carries the warning alone: the
judder, the dip, the warmer red and the wider ripple all post-date the ±15°
version and all remain, and at this amplitude the **colour and the ripple
lead** while the motion supports. If it ever reads too subtle, raise these
three numbers rather than re-adding amplitude somewhere else.

**The shake is telegraphed three redundant ways at once** — an accelerating
wobble, a shift toward red, and a widening ripple — because it has to read on a
scuffed screen, from a few feet back, to someone who may not separate red from
green. The heron's warning is a **ring that tightens on its mark**, not a dark
blob: a dark blob on dark water is exactly the thing nobody sees coming.

### Controls: moving costs two inputs

- **`act` alone** → jump in place, airborne ~0.32 s. Its only purpose is the
  hang time, which is how a hornet passes under you.
- **`act` while holding a direction** → hop to that lane, 0.26 s plus a 0.10 s
  cooldown. Enough weight that the river cannot be crossed by drumming the
  stick, small enough not to feel sticky. A 0.16 s input buffer means a press
  during a hop is honoured on landing.
- **A direction alone moves nothing — but it still turns you.** The character
  faces wherever the stick points, hop or no hop. Without that she stared
  upstream while the player was plainly asking to go left, and the controls
  felt unhooked from the character even though they were working correctly.
  Mechanically, moving still costs two inputs: that is the change that makes
  everything else harder, and the gentle first minute exists to absorb it.

### Mashing tires her legs

Neo: *"in case someone spams jumps"* — add fatigue. The reason it needed doing
is arithmetic. A jump keeps her in the air 0.32 s, a hornet only hits a player
standing on the pad, and a press made mid-air is buffered for the landing. So
drumming the button kept her airborne **76 %** of the time with no thought at
all, which made the hang time a shield rather than a dodge.

Every jump in place now costs fatigue (0.24) and every hop a little (0.06);
standing on a pad rests it at 0.45/s. **Below 0.70 nothing changes.** Past it
the jump gets lower and shorter and the beat before the next one stretches,
from 0.10 s toward 0.45 s. A masher is past it in under two seconds and ends
up in the air **36 %** of the time. It never locks out — a tired jump is
still a jump, because a dead button while a hornet comes down reads as the game
cheating. The arc visibly shrinks, and that is the only sign: there is **no
bar**. Neo: *"Keep the fatigue thingy hidden thats just a just incase."* It is
a guard against mashing, not something an honest player should ever have to
watch, and the suite asserts the stamina bar stays hidden in Riverleap.

Two things the measurement decided rather than the first guess:

- **The free allowance has to cover busy honest play.** The first numbers
  (0.25 per jump, 0.14 per hop, free below 0.50) taxed the skilled bots, which
  reached 0.64. Their peaks, logged action by action, were a jump followed
  0.4 s later by a second one because the first went early, and runs of hops
  while several pads went at once. Retuned with the free line at 0.60, a full
  suite run still found one at 0.65 — two hornets down one lane, three quick
  jumps, about 0.63 by arithmetic — so the line is 0.70. `riverleap_test.gd`
  asserts every skilled run stays under it, so a later tuning pass cannot
  quietly make the ordinary game harder.
- **Hops cannot carry the weight.** Late in a run the skilled bot hops eight
  times in five seconds, close to the rate of someone hammering left-right, so
  any hop cost heavy enough to stop hop-mashing would tax real play. Hop-mashing
  is left mostly alone, and that is acceptable because it is a weak shield where
  jump-mashing was a strong one: it puts her on a pad in one lane or the other
  half the time, and sinking pads and herons do not care how often she jumps.

### How the director chooses which pad falls

Random, **with the player's position as a veto rather than a bias.**

`_pick_shake_lane()` builds a list of every lane whose pad is currently
`STABLE` *and* which passes `_leaves_escape_route()`, then picks **uniformly at
random** among them. The escape check is the player-aware half: it looks at the
three lanes reachable in one hop — `_lane-1`, `_lane`, `_lane+1` — and requires
at least one of them, other than the lane about to shake, to still be available
(pad safe *and* no heron diving on it).

So it never aims at the player and never spares them either. **Their own lane
is exactly as likely as any other.** The only thing it refuses is a choice that
would leave them nowhere to go. That is why a run can be unlucky but not
unwinnable, and why a frame-perfect bot never dies: that is the guarantee
working, not a bug.

### The river comes for you, more so as it goes

`_pick_shake_lane()` used to pick uniformly among eligible lanes, so your own
pad was a flat **1 in 5** for a whole run and most of it was watching other
pads sink somewhere else -- pretty, and not very threatening. It now ramps to
**2 in 3** by the end, from *exactly* the uniform share, so the opening is the
draw it replaced rather than an approximation of it:

```gdscript
var own := lerpf(1.0 / float(candidates.size()), OWN_LANE_SHARE, _intensity)
```

The eligibility rule needed no change -- a lane the player cannot escape from
was never a candidate -- but **the time did**. `SHAKE_TELEGRAPH` bottoms out at
0.30 s, which is fine for a pad across the row and is an unreactable eviction
notice under your own feet, where it has to cover a reaction *plus* the 0.26 s
the hop itself takes. Your own pad now always gets at least
`OWN_TELEGRAPH_FLOOR` (0.60 s). Uniform selection had hidden that behind a
1-in-5 chance; at 2-in-3 it would have been the whole late game, and
unsurvivable.

One mercy the design gets for free: once your pad goes you are in the water,
and that lane is not `STABLE` -- so not a candidate -- for a couple of seconds.
The share can rise all it likes; the duty cycle caps how often it can actually
happen.

### The director never corners you

The oldest guarantee in the game, and now the easiest to break: **two**
directors place things, and each one checking the rule alone is not enough — a
heron on one lane plus two pads shaking on the others leaves the player
choosing between drowning and being hit. So both ask the same question,
`_lane_available()`: the pad holds *and* nothing is diving on it.

A hornet does **not** disqualify a lane. A lane with a hornet coming down it is
still somewhere you can stand, because you can jump it — that is the entire
reason jumping in place is a verb. A dive takes its lane away from everyone, so
it is only allowed when the player is still left a lane they can reach in one
hop and actually stand on.

### Lives and scoring

Five lives, tracked internally in **halves**: a hazard takes 2, going in the
water takes 1. Water staying a half keeps the original forgiveness for the
mistake beginners make constantly, and reserves the real cost for the things
you are meant to be dodging. Losing one brings a flash, a camera kick, the
chain, and a 1.1 s mercy window so a single hornet cannot cost three lives.

Score is two halves:

- **Chimes** — +80 × a chain multiplier stepping up every three chimes to ×5.
  Splashing costs 150 **and** the chain, so water hurts twice.
- **Survival** — paid per second and **scaled by intensity**, 20/s early rising
  to 85/s late. The last thirty seconds of a good run are worth more than the
  first two minutes, which is what gives a skilled player something to chase.

**Open question, not solved here:** an endless game produces unbounded scores.
Measured runs land between ~5,000 and ~19,000, against the **2,500–4,500** band
the eight games were tuned into for a shared high-score table. `par_score` stays
as a nominal 1,800 for the shell's sake; settle it when the card draw returns.

### The river

Everything scrolls, in one direction, at a fraction of one number:
`CURRENT_START` → `CURRENT_END` in `wind_leaf.gd`, now **68 → 240 px/s** —
opening at double the old river's 34, because "an aggressive river, not just a
calm one" was the literal ask. `LAYER_SPEEDS` in the same file is the whole
parallax stack:

| Layer | × current |
|---|---|
| treeline, past the bank | 0.35 |
| water depth | 0.38 |
| water surface | 0.45 |
| water glints | 0.60 |
| river litter | 0.50 |
| speed streaks | 1.25 |
| bank, waterline, bank props | 1.00 |

Different speeds in the **same** direction is the oldest depth cue in 2D, and
it is what sells travelling rather than sliding. Nothing in the scene sets its
own speed any more.

### Two scroll bugs worth never repeating

**`ScrollingTexture` and `ScrollingProps` disagreed on what a positive number
meant.** The texture one advances a `region_rect` offset, which slides content
*up*; the props one adds to `position.y`, which moves children *down*. Both
were set to `(0, 46)`, so the grass and the shoreline crawled backwards past
the trees standing on them, at 2.8 px/frame each way. It survived a soak run
and three rounds of screenshots; it took a player to say the grass looked
wrong. `ScrollingTexture` now negates internally so **positive Y means down**
everywhere, and `tests/soak_test.gd` drives both scrollers and fails if they
ever disagree again.

**Freezing the water to stop a pixel-snap tick made it look dead.** The real
culprit the round before had been the three-frame flipbook jumping 3px four
times a second, not slow drift. A surface that does not move at all reads as a
sticker over the river. The base layer moves again; the measured frame-to-frame
change over the water went 3.9 (frozen) → 17 early → 21 late, and the curve is
*flat*, which is the difference between flowing and strobing.

Three things about the surface are worth not undoing:

- **No mark spans the tile.** The first water tile drew a full-width dark line
  every 12 rows out of a 32px tile. Continuous lines read as corrugated metal;
  32 is not divisible by 12, so the pattern also broke at every seam; and the
  three "shimmer" frames each shifted the bands 3px at 4fps, so the stripes
  teleported four times a second. It is now one 64px tile of broken streaks and
  soft mottling, seam-checked numerically, with **no flipbook at all**.
- **The base layer is pinned at zero, not merely slow.** Textures snap a whole
  pixel at a time under nearest filtering, and one game pixel is three on
  screen at 1080p, so a surface creeping at 4 px/s ticks visibly once a quarter
  second. Anything slow here either does not move or twinkles while it does.
  Life comes from `WaterGlints` drifting over the top, the twinkling glint
  field, and the litter.
- **The shoreline ends in alpha, not in a colour.** Three attempts: a straight
  vertical cut; sand so wide and bright it read as a dirt path; then shallows
  drawn as an opaque rectangle, which simply moved the straight edge a few
  pixels right. The tile now fades out across its last third and the river
  shows through, and `BankLeft`/`BankRight` stop *short* of the fade — when
  they did not, the fade revealed grass and hid the cut rather than removing it.

`src/core/scrolling_props.gd` exists because `ScrollingTexture` scrolls a
`region_rect`, so anything parented to it never moves: that is why the trees
used to stand perfectly still on a bank racing past them. It carries
hand-placed children and wraps them; the litter and the speed streaks use the
same node.

### Selling speed

The techniques here are the standard ones, and they were researched rather than
guessed: **camera distance is the strongest lever** (widening the field of view,
or equivalently moving the camera closer, is repeatedly cited as the simplest
effective speed cue), **shake should be small and event-driven** rather than
constant, **peripheral motion** is where speed is read, and **you fake speed
rather than raising it**, because raising real velocity breaks balance. So
`CROSSING_SECONDS` and the difficulty bands have never moved.

Beyond the parallax: **streaks** stretch and brighten with the current and are
**weighted toward the banks**, because peripheral motion is where speed is read
and the middle of the river is where the player is reading pads. **Chimes
arrive twice as often** by the end. `src/core/game_camera.gd` supplies a 1.06
push-in; it zooms *in* rather than out because zooming out would shrink a
character already called too small twice. `max_zoom = 1.0` turns it off and the
measured pixel-fidelity cost is in that file.

**The shake had to be rebuilt.** The first attempt was ±1 *game* pixel at 7 Hz
and rounded, which at 3× screen scale snapped three screen pixels at a time,
dozens of times a second, across the whole world. Neo called it an earthquake
and he was right. Two things fix it: a third of a game pixel is exactly one
screen pixel, so working in fractions and **never rounding** lands in the one-
to-two screen pixels a light shake is supposed to be; and a constant sine is
the wrong shape, so most of the shake now arrives as **bursts that decay**
(`kick()` on a landing, a sinking pad, a splash) with only a trace continuous.
Measured after: peak offset 1.15 screen px, largest per-frame step 0.45 px.
`shake_scale = 0.0` turns all of it off, which constant shake should always
allow.

### The wake

The pads and the player hold their screen position, so without something else
the river slides past them and they read as moored rather than travelling. Each
pad and the player shed **foam that streams downstream and fades**, more often
and further as the current rises. It is the cue that says "this is moving
through the water", and it is why the pads did not need to be rebuilt into a
streaming row to stop looking anchored.

The crossing meter also left the top-right corner, where at 77×7 px it was
small enough to finish a run without noticing, and became a band across the
top with a marker riding the fill.

### The hop has a pose

The jump has drawn frames — crouch, airborne, land, per facing, drawn with the
rest of the girl in the island style — and is also **posed** in
`src/core/player_controller.gd` — `start_jump()`, `set_jump_progress()`,
`land()`, `cancel_jump()`. It lives on the shared controller, not in Riverleap,
so any later game that jumps gets the same weight:

- the jump clip held on the frame that matches the arc, because a tucked,
  hem-up pose reads as airborne where a looping walk reads as running on the
  spot;
- stretched while climbing and while dropping, neutral at the apex, which is
  where a real body is least deformed;
- a lean into the direction of travel, peaking at the apex;
- the shadow shrinking and fading — the only thing telling the player how high
  they are;
- a hard squash on touchdown recovering over 0.17 s. **This is the part that
  sells the weight**, and it is the one to protect if anything here is tuned;
- a few warm motes kicked up at the feet on take-off and landing.

Before there were jump frames it posed from **one walk clip, mirrored**,
because Neo's two side walk sets were not mirrors of each other and posing
from each gave a stride hopping one way and none hopping the other. The island
redraw makes the right set the left set mirrored, so that cannot recur.

The arc went from 11 px to 18 px at the same time. At 11 the hop was a slide
with a shadow: a quarter of a second is not long enough for a pose to register
unless the movement under it is legible too.

Left side-on after a hop, the character used to stay that way indefinitely,
which read as having stopped caring about the far bank. Half a second after the
last hop they turn back upstream.

### The pads

They are drawn at the size they appear: 64×52, `DRAWN_SCALE` 1.0 in `leaf.gd`,
with the shake, sink and rise all scaled relative to it. They were 32×26 at 2×
until the art pass in §5, when their doubled pixels turned out to be most of
why Riverleap looked like a different game from the other two.

`wind_leaf/leaf_*.png` is a cartoon lily pad: a flat green oval with a wedge
notch, an outline, a light crescent top-left, a shadow crescent bottom-right
and a cartoon shine. It used to have radial veins and a breathing rim
highlight; Neo: *"the pads look weird ... it looks kinda too realistic for
this game."* The notch is mechanical, not decorative — it gives
the pad an orientation, so the wobble that warns you it is about to sink reads
as rotation instead of as a shimmer. Four float frames carry a highlight round
the rim; three sink frames tip it under. Pads start on a random frame, because
five pads drawing the same frame at the same instant read as one object
repeated five times.

**The pads ride one swell.** Each is given a wave phase a fifth of a cycle from
its neighbours, so the bob reads as a single swell crossing the river rather
than five pads twitching on their own timers -- which is what a random phase
gave. The soak suite asserts the phases stay distinct and that they show up as
real spread in where the pads sit.

**And she rides it.** Neo: *"the player should follow the subtle movement of
the pads too."* While she stands on a pad her sprite takes the pad's bob, sway
and all, so she floats with it instead of hanging still while it moves under
her. The swell is accumulated in **game time** now: it used to read the wall
clock, which barely advances in the unthrottled test runs (so the suite saw a
pad that never moved) and would have jumped phase under slow motion. The suite
holds her on a pad and asserts the pad really bobs and she never strays more
than 0.6 px from it.

**The glint does not travel.** It used to walk around the rim across the four
frames, which at 4 fps is a full lap a second: a loading spinner, and that is
exactly what it looked like. The light now sits top-left like everything else
lit in this scene and the frames animate the *shape* instead.

The float cycle also runs up to 3.2× faster while a pad is shaking. That is a
*fourth* warning cue on top of the wobble, the colour shift and the widening
ripple — all four stay, because this is the only thing the game ever asks the
player to read in a hurry.

### The weakness that was answered, and what is left of it

This section used to read: *"stripped of decoration this is one binary choice —
left or right — repeated for a full minute,"* with five candidate answers and
the note that nothing was committed until it had been played. It was played.
The endless redesign took **three** of the five: intensify rather than fill
(the curve), a second verb (jump in place), and threats that are not pads
(logs, herons). Two are still open and still unclaimed:

1. **Make chimes the game, not the sprinkles.** If they spawned in chosen lanes
   and the chain required consecutive pickups, every hop becomes *routing* —
   which lane do I want to be in three seconds from now — rather than a
   reaction. This is the strongest remaining idea, and it is the one that would
   reward planning instead of reflexes.
2. **Leaf variety**: one that sinks on landing, one that springs you two lanes.

### How hard it actually is

Measured by the soak bot, which reacts in 3 frames with perfect information,
run against a copy of itself slowed to human reaction lag.

Re-measured after the curve was stretched, the row dropped and regen sped up.
**Three trials per lag**, means in brackets; read them as bands, since the
spread within one lag is wider than the gap between some of them.

| Bot reaction lag | Survives | Score |
|---|---|---|
| 50 ms (frame-perfect) | **never dies** (capped at 7 min) | — |
| 133 ms (expert, anticipating) | 245–312 s (276) | 17k–22k |
| 216 ms (average human) | 225–252 s (241) | 13k–16k |
| 300 ms (slow) | 98–158 s (118) | 4k–8k |
| no input at all | ~77 s | ~2.9k |

The target was a beginner at roughly two minutes, against ~90 s before, and the
mean landed at 118 s. The expert band went **up** (212–238 s → 245–312 s)
rather than down, which is the point: the climb got longer, the game did not
get flatter. Each round of easing has lifted the expert band most, which makes
sense — a player who reads hazards well gains most from anything that buys
reading time.

**The guarantee is instantaneous, not predictive, and that limit is real.**
`_leaves_escape_route()` is evaluated against where the player is standing when
a pad is chosen; nothing can evaluate it against where they might hop next. Over
long runs the bot does occasionally hop into a corner — diagnosed precisely as
`lane=0, pads=[SHAKING, SHAKING, STABLE, GONE, GONE]`, landed that same frame,
with a safe lane two hops away that it had just moved away from. Both pads were
telegraphing before the hop, so the information was on screen; it moved toward
the edge on stale information and ran out of room against the wall.

The suite therefore asserts that the **directors never create** a corner, and
ignores the third of a second after a landing. Asserting a flat zero would be
asserting something the code does not promise, and the first bad hop would have
blamed the director for it.

Two things worth reading off that table. **A perfect reactor never dying is not
a bug** — it is exactly what a strict never-corner guarantee promises, and it
means the skill ceiling is set by human reaction rather than by a wall. And
**every trial at every lag has recorded zero cornered frames**, through every
round of tuning, which is the number that actually matters: the game got much
faster without ever becoming unfair.

---

## 7. Acorn Storm (`acorn_storm`) — *dodge, catch*

Stand in a clearing under an oak in a gale. Things fall out of the canopy.
Acorns hurt; sunfruit is the only thing keeping you alive.

**The bar is always going down.** It drains slowly at first and faster the
longer you last, catching sunfruit is the only way to put anything back, and
the run ends when it empties. There is no clock and no round.

### Why the bar replaced a sixty-second round

The parked version of this game was a fixed round with a score, and it had a
hole in it: **fruit was optional**. Dodging alone was a perfectly good
strategy, so the "catch" half of a dodge-and-catch game never mattered — you
could play the whole minute without once choosing to go somewhere.

A draining bar makes fruit the thing keeping you alive rather than the thing
adding to a number. Every design consequence below follows from that one
change, and the biggest is this: **an unreachable fruit now costs a life, not
some points.** Whether the player could physically have got there moved from a
nicety to the single most important property in the game, and it is the first
thing `tests/acorn_test.gd` asserts.

It is also the second game to take a fail state, for the reason §6 gives: it
is what a good player is for. The compromise is the same — a gentle opening.

### The bar, exactly

| | effect |
|---|---|
| time passing | drains at `lerp(0.0085, 0.082, intensity)` per second |
| catching sunfruit | `+0.092`, up to `×1.35` on a full combo |
| taking an acorn | `−0.14`, plus a 0.55 s stun and the lost points |

Starts at 0.68, not full: a bar that opens at 100% gives the first fruit
nothing to do, and the player learns what fruit is **for** by watching it move.

The stun is the worse half of a hit. You cannot catch while you are seeing
stars, so the drain carries on and the fruit that was going to save you lands
somewhere you are not. A hit costs more than a hit.

It uses the HUD's **continuous meter**, not the segmented heart bar Riverleap
uses — a drain reads as a falling fill, and five discrete chunks would hide
exactly the slow slide the game is about — with a leaf icon beside it so the
bar never needs a word.

### The game was getting smaller as it got harder

The first version of this section called the shrinking reachable area the
reason "the late game is hard". That was wrong, and it is the most useful
mistake in this document.

Fruit must land within walking reach, and reach is `speed x (fall - reaction)`,
so every cut to the fall time also cut the circle the player worked in:

| | fall | reach | mean trip |
|---|---|---|---|
| early | 1.60 s | 120 px | **62 px** |
| mid | 1.27 s | 90 px | 50 px |
| late | 0.95 s | 60 px | **37 px** |

In a field 388 px wide the late game was a shuffle inside a 98 px circle. The
game got *smaller* as it got harder -- which is why it played flat, and why
the sprint button never mattered. **Every check in the suite passed the whole
time**, because every fruit really was reachable: reachability was never the
problem, and nothing was measuring size.

Two changes fix it, and they are really one. The gale **carries the player
too** (`SPEED`, 92 to 185 px/s), which is what lets the fall drop to 0.85 s
without the field collapsing. And the distance roll is **directed**: an
exponent that falls with intensity drags the mean out toward the edge of what
is reachable, so late fruit is a committed run rather than a drift.

Reach itself cannot be made to rise, which is worth knowing before anyone
tries again: a reaction costs a flat 0.30 s whatever happens, so a 0.85 s fall
leaves 0.55 s of travel against 1.30 s early. No sane walking speed covers a
handicap that size -- chasing one put the player at 240 px/s across a 388 px
field. Biasing *within* the circle does what enlarging it could not.

Mean trip now runs **66 74 78 77**, and `tests/acorn_test.gd` asserts that the
second half of a run beats the first.

### A safety clamp quietly herded the player into the wall

The second distribution bug in this game, and the same shape as the first.

A sunfruit's spot was a uniform direction **clamped** into `FIELD`. A clamp
maps a whole half-plane of directions onto the boundary, so with the player
against the right wall: half of every roll got flattened, the mean landing x
came out at **409 against a field centre of 240**, and **every** accepted spot
was in the outer quarter of the field. One drift to an edge and the rest of
the run happened there -- which is exactly how Neo described it.

Two fixes, because they do different jobs. Candidates outside the field are
now **rejected and resampled** rather than clamped, which stops the pile-up;
and the direction is **pulled toward the centre** in proportion to how far
off-centre the player is (`CENTRE_PULL`), which is what actually brings them
back. Rejection alone would only stop the game pushing outward.

Worth generalising: **a clamp is not a neutral safety net.** It does not drop
the out-of-range cases, it piles them all on the limit, and the result is a
distribution with a spike exactly where nobody looks. Both of this game's
distribution bugs -- the shrinking bubble and this one -- were invisible for
the same reason: every test measured a *distance from the player*, and none
measured *where on the field things actually land*.

### Fall time is the number everything hangs off

`lerp(1.60, 0.95, intensity)` seconds from the canopy to the ground.

A player walks at 92 px/s, and before they have reacted they have not moved,
so the radius they can actually cover is

```
reach(fall) = 92 × (fall − 0.30)        # 0.30 s is a slow human's reaction
```

which is **120 px early and 60 px late**, in a clearing 388 px wide. The
fraction of the field you can get to collapses as the run goes on, and that —
not "more acorns" — is why the late game is hard.

Three rules fall straight out of it:

- **Sunfruit lands within reach, every time.** Chosen from the player's
  position, at a distance between 26 px (or it is not a trip worth making) and
  `reach × 0.82` (the margin pays for the diagonal, the field clamp, and
  nobody running in a straight line). In the open field it would land wherever
  it liked, the player would watch most of it fall, and the bar would empty
  through no decision of theirs.
- **Acorns aim at where you will BE** — your position carried forward by a
  quarter of your own travel early and most of it late — and are then
  scattered by a random offset that shrinks from 74 px to 18 px. The scatter
  is what makes standing still survivable at the start and fatal at the end:
  a stationary player is hit whenever the roll lands inside the acorn's
  14 px, about 4% of throws early and about 60% late.

  The first version threw into a *ring* around the player whose inner radius
  never went below the hit radius, so a player who never moved could not be
  hit **at all** — the exact opposite of the rule it was written for. Nothing
  in a screenshot shows that; the suite found it by running a motionless bot
  for 45 seconds and reporting zero hits.
- **Except when that would corner you.** Before an acorn is placed, the
  director samples the disc the player can reach — including the spot they are
  already standing on, because staying put is an escape and the one good
  players use most — and asks whether any of it is clear of everything
  arriving at about that moment. If not, it picks again, up to twelve times,
  reaching slightly further out each time. Being cornered is this game's
  version of Riverleap's whole row going under at once: not difficulty, an
  unwinnable frame.

  **The question is asked when the acorn is thrown, and only then.** Asked
  again every frame of its flight it answers "no" as a matter of arithmetic —
  a fifth of a second before it lands there is nowhere anyone could get to,
  which is what a hazard *is* rather than a failure to leave a way out. The
  first version of the test asked per frame and reported dead ends that were
  simply acorns about to land on a player who had not moved.

- **And never stacked on a sunfruit.** A hot ring drawn over a gold disc says
  "danger" and "take it" about the same square of grass, and a player cannot
  act on that. A placement that would stack the two is passed over when there
  is any other — a preference, not a refusal, because an acorn aims at the
  player and a player standing on a fruit has to be a target like anywhere
  else. Measured at 2% of frames; the suite fails above 4%.

### The first sunfruit lands before the first acorn

Always. "Gold is good" has to be learned before "red hurts", or the first
lesson the game teaches costs a life. The first acorns also fall 38% slower
and come singly, easing off across the first fourteen seconds of play.

### Two marks, and they differ by shape

An **open ticked ring** for an acorn, a **filled gold disc** for sunfruit.
Both tighten onto the spot as the thing falls, so the mark is the warning and
the clock at once.

Colour is the second cue, never the first. Riverleap's dive marker was redrawn
twice to learn that — and the greyscale test is the one that means anything,
because a cabinet screen gets scuffed and some players do not see red.

### High octane without a scrolling world

Riverleap gets its pace from a river moving at 480 px/s. This game is played
standing still in a clearing, so the ground cannot move — a clearing that
scrolled would read as a conveyor belt. Everything that moves here is **wind**:

- the canopy sways harder and faster as the gale builds
- dappled shade travels through the leaves across the ground
- torn leaves blow across the field, their speed driven by the same number
- gusts every `lerp(4.4, 1.3, intensity)` seconds shove the camera's **zoom**,
  not its position — what a gust has to read as is forward pressure, and a
  camera that shook would read as an impact
- a squirrel pops out of the canopy above each acorn as it is thrown, so the
  eye has somewhere to go before the mark appears

### How hard it actually is

Raised twice more after shipping, both times on "still too easy".

**The curve first.** Full pressure now arrives inside 90 s rather than past
three minutes, with five acorns in the air instead of four, thrown faster and
aimed tighter. Six at once was tried and backed off: at that density there was
no safe route to a sunfruit, chasing stopped paying for itself, and the game
slid back toward "just dodge" -- the exact failure the draining bar exists to
fix. **Density has a ceiling set by the fruit having to stay worth going for.**

**Then the rate, not the curve.** Fruit, acorns and the drain all climb
together at the top end, so there is more to do every second and less room to
coast. Moving them in step is the point: the drain alone would be harsher
without being busier, and the fruit alone would be easier. The ratio between
supply and drain is preserved, so a flawless player still cannot be killed by
arithmetic.

Bots at three reaction times, five runs each, chasing fruit and dodging:

| reaction | mean | worst run | at launch |
|---|---|---|---|
| 133 ms | 84 s | 71 s | 200 s+ (never died) |
| 216 ms | 63 s | 51 s | 188 s |
| 300 ms | 49 s | 40 s | 123 s |

A 300 ms player is a stranger who has not worked out the controls. They get
about fifty seconds here against **126 s in Riverleap** -- the two games are
deliberately not equally hard, and the normalised table accounts for it
through each game's own `PAR_SECONDS` rather than by matching their lengths.

**A perfect reactor does not die**, and that is what the two guarantees above
promise: fruit always lands within reach, and there is always somewhere to
stand. The ceiling is human reaction, not a wall. Riverleap has the same
property for the same reason.

Two notes on measuring it, both of which cost a round:

- **One run is an anecdote.** The first measurement had a 133 ms bot dying
  sooner than a 300 ms one. With five runs per lag it still did, until the bot
  stopped re-choosing its target every frame — a bot that dithers dithers
  *worse* the faster it reacts, which is a fact about the bot and nothing at
  all about the game. A player picks a fruit and goes; the bot now does too,
  and the ordering came out monotonic.
- **The bot is not a player.** It knows every landing spot exactly and to the
  millisecond. The lag models reaction, not reading a field, so treat these as
  an upper bound on an equivalent human.

### Par moves with the difficulty, and that coupling is easy to miss

`PAR_SECONDS` is what the letter on the results card is cut from. Making the
game harder without moving it silently regrades everybody: at the old par of
120 s a strong 90 s run came out a **C**, which reads as the rank being
broken rather than as the game being hard.

| run | par 120 | par 75 |
|---|---|---|
| 60 s | C | C |
| 90 s | **C** | B |
| 120 s | B | **A** |
| 150 s | B | **S** |

**Anything that changes how long a run lasts has to move this too.**

### Scoring

70 per sunfruit at ×1, up to ×4 on a chain of twelve; a hit costs 60 and the
chain. Survival pays `lerp(6, 26, intensity)` per second, so the last half
minute of a long run is worth more than its first two.

The reported number is the sum. The **normalised** 0–1000 that goes alongside
it is computed from how long the bar was held up, against a 75 s par — see
§5, *Endless games are compared on how long you lasted*.

### What the pictures caught that the tests could not

Four things, in one round, none of which any assertion would have noticed:

- **The clearing read as a pond.** Its texture was wide flat hard-edged
  ellipses, which is what a lily pad looks like from above — a shape this
  project has drawn before and should have recognised. Short grass strokes at
  low contrast fixed it, and killed the visible tile seam as a side effect:
  there is no shape large enough for the eye to match across the join.
- **Both ground marks were washed out.** Their alpha ramped up from 0.45 as
  the thing fell, which put the warning at its faintest exactly when it is
  needed — the hot ring came out muddy brown over the grass and the gold disc
  came out a pale sage blob, which is word for word the failure Riverleap's
  dive marker had twice. They now start at 0.82.
- **The shade layer had turned the clearing into soup**, dark enough that the
  player and both marks had to fight to be seen against it.
- **The intro slides drew the figure under the ground marks**, because a slide
  figure defaults to z 0 while a real faller carries its own 4 and 40. The
  slide teaching the draw-order rule was showing it backwards, and on one
  slide the character was entirely hidden inside a gold disc.

Which is the same lesson Riverleap recorded and worth repeating: **use the
picture for what it looks like and the test for what happened.** Neither
substitutes for the other, and this round needed both in opposite directions
again — the pictures caught four things 175 passing checks did not, and the
tests caught an un-hittable player that looked perfectly fine.

---

## 8. Hush Meadow (`hush_meadow`) — *forage*

A meadow that slides down the screen and off the bottom while you work it, and
carries you with it. Endless; the run ends when the **nerve meter** fills.

Game three, and the first one restored from the parked eight rather than built
from nothing. What came back was `PatrolBird` — a drawn cone of sight,
suspicion as a slow fill, and a fix for a facing twitch — and one line from the
old header, flagged there as the important one and never actually load-bearing:
**dew only appears once you are standing inside a grass patch**. Everything
else, including the five-section meadow and the following camera, was thrown
away.

### The two decisions the rest falls out of

**The meadow scrolls, and she rides it.** Grass drifts down and leaves, so the
patch you are standing in has a few seconds left in it — and so do you, because
standing still rides you to the bottom edge. Cover is a route, not a den, and
the meadow is a current to walk against. It is also what keeps this game from
being Acorn Storm with different sprites — that one is a bounded field you move
around inside, and so was the parked version of this one.

**Nerve rises always, and only pickups bring it down.** Standing in grass
nearly freezes the rise; it never lowers it. Hiding buys time and never
progress, so a player who only hides loses slowly rather than living forever —
which is the hole every "cover restores you" stealth design has.

Together they make one loop:

> run to a patch → hidden, the rise freezes → dew reveals *because* you are
> inside → collect it, nerve drops → the patch is already sliding off → cross
> open ground to the next one, exposed, with a cone sweeping toward you.

Structurally this is Acorn Storm's loop — a meter that runs out on its own and
a pickup that is the only thing holding it back — which is the part of that
game that works. What is new is that the pickup is **somewhere you have to go**
rather than something that comes to you.

| state | nerve |
|---|---|
| open ground, unseen | +0.022/s → +0.070/s |
| inside a bird's cone | **+0.42/s** |
| inside grass | +0.016/s — frozen, never lowered |
| below the bottom of the screen | **+0.75/s** — overrides grass and cones |
| dew collected | −0.42 |
| petal collected | −0.09 |
| spotted | +0.18, a swoop, a stun, −100 points |

Note what the two ends of the open rate do to the value of cover: early,
hiding is worth about 1.4× standing in the open; late it is worth 4.4×. Cover
mattering **more** as the meadow runs out of it falls out of those two numbers
rather than needing a rule of its own.

### The meadow is spaced, not counted

The director held a target *number* of live patches for a round, and it does
not work. Each new patch is planted above the last, so the queue stretches
hundreds of pixels off the top of the screen and most of the quota sits
somewhere nobody can see: a target of **seven measured as 2.2 patches actually
on the field**, and lowering it to three changed almost nothing.

Density in **space** is the right control for a scrolling world — the river
works the same way. `PATCH_GAP` runs **46 px → 136 px** of meadow between
stands of grass: 4.2 patches on the field early, 2.6 late, and cover from 69 px
away from an average spot to 150 px.

It was 52 → 128 while the meadow ran at 18 → 52 px/s, and the gap had to move
with the scroll, because patches **arrive** at `scroll / gap` per second. When
the scroll slowed to 16 → 38 for the change below, the old gap starved the
meadow — late dew worth 0.98× the open rise — and even at 100 the bots found 9 %
less dew per second than before, which is exactly how far arrivals had fallen.
46 → 92 put arrivals back where they were. Then the scroll went to 16 → 56
(below) and the same reasoning ran the other way: faster ground at the same
spacing delivered half as much cover again per second, the late supply check
read 2.0× where it had read 1.36×, and runs got longer — the opposite of what
a faster meadow is for. 136 keeps late arrivals at 0.41/s and lets the speed
show up as cover further apart.

### Where the late game's pressure is allowed to come from

Not from the meter and not from the meadow being sparser still, because both
are capped by an arithmetic floor: **the dew on offer has to be worth more
nerve per second than the open meadow costs**, at every point on the curve, or
a run ends on a sum rather than on anything the player did. That check sat at
**0.97×** once and would have shipped exactly that game.

Birds were the obvious remaining lever and they are a trap. Going from five to
seven does shorten runs — but it shortens the *foraging* run and lengthens the
*hiding* one, because crossing open ground is precisely what birds punish. It
pays the cautious player and undoes the thing the design is for. Birds stayed
at **1 → 5**.

**Until the pebble could shoo them.** That argument holds while the only answer
to a bird is to wait it out. Once the button sends a bird off the meadow (see
below), more birds is more to *do*, not more to wait for, and birds became the
lever after all: **3 → 8**, faster on their rounds (30 → 54 px/s). The
open-ground rise came *down* at the late end at the same time (0.085 → 0.060).
At the higher rise the late game was a wall made of arithmetic — cover thinning
faster than dew could keep up — and every run hit it at about the same time
whether the birds were handled or not, so a button that halved the spottings
added only 15 % to a run. Birds decide the late game now.

### The guarantee, with a second half

Every game here rejects a placement that would corner the player. This one's
version is harder, because cover **expires**:

> there is always a patch she can reach at walking pace, minus a slow human's
> reaction time, that will **still be on the field when she arrives**, and that
> is not currently inside a cone.

Reaching it is a walk, plus a wait for anything not on the field yet. She and
the patches ride the same meadow, so relative to the grass she is only ever
walking: distance over `WALK`. But the field stops her at its top edge, so a
patch still above it is not a short walk away — it is a wait at that edge for
the meadow to bring it down. `reach_time()` takes the longer of the two.

That second term is not the old interception coming back; for anything already
on the field it is zero. It is what the first distance-only version missed, and
the bot found it the hard way: it walked up to the top edge to wait for grass
that had not arrived, which is where birds come in, and died in ten seconds.

The floor is checked **every frame**, not only while topping the meadow up,
and that distinction is the whole fix. Late on the meadow holds three patches,
so the quota is met while all three are behind her, under an eye, or about to
go over the edge: the count is fine and there is nowhere to go. It measured as
a 2.03 s dead end before the check moved.

### She rides the meadow, and the bottom edge bites

Neo, after playing it: *"the player does not follow the scrolling, rather goes
up along with the camera — I think this is a bug."* It was. `_scroll_world()`
moved patches, props, blockers, pickups and birds, the camera is fixed, and the
player was not in the list — so the ground slid out from under a figure pinned
to the screen and grass passed through her like scenery. Things on the ground
move with the ground. `hush_test.gd` now checks she moves exactly as far as a
patch does, and it was verified by deleting the one line that carries her.

The fix Neo chose has a second half. Carried, a player who never touches the
stick drifts to the bottom, so the bottom became the meadow's one boundary:
**below the bottom of the screen, nerve rises at 0.75/s** — nearly twice what a
bird's eye costs, in grass or out, because riding a patch off the bottom and
sitting in it is exactly the safe corner this design removes. The HUD's edge
alarm comes on from the first frame over and the first time in a run says KEEP
UP once. One push of the stick brings her back.

It began as a wall 28 px *above* the bottom of the screen, which read as an
invisible fence in the middle of the grass. Neo asked for it to sit *"a little
offscreen, but the player still gets punished for doing so"*. The line is now
the bottom of the screen itself, and the meadow can carry her up to `OVERHANG`
(16 px) past it — her feet go out of view, her head and shoulders do not. The
line is worked out every frame from the camera's zoom (`edge_y()`), because the
camera pushes in as the meadow speeds up: the bottom of the screen is y 270 at
the gun and about 254 late. A fixed line would be offscreen early and in plain
view late. Cover counts as lasting until it reaches that same line, since being
over the edge outranks being in grass.

This closed a real hole. Standing still used to be free — fresh cover arrived
on its own — and now it costs ground, which is the relationship Riverleap has
with its river and the reason Neo keeps citing that game as the one that feels
right.

What changed with it, and why each number moved:

- **`WALK` 70 → 85 → 95, `SCROLL` 18 → 52 became 16 → 38, then 16 → 56.**
  Before, standing still on screen meant being lifted up through the meadow
  for free at the scroll speed, so her approach to new cover — which always
  arrives from the top — was walk *plus* scroll: 122 px/s late. Riding takes
  that lift away. 16 → 38 was the first cut; Neo then asked for the scrolling
  to get faster as time goes on, and it had crept up so evenly nobody noticed.
  It now more than triples across a run (about 32 px/s at a minute, 45 at two,
  50 at three), with the walk raised to 95 so the late headway is still 39.
- **`MERCY_SECONDS` 1.1 → 1.6.** After a spotting the bird swoops onto her, then
  flies back along its lane. While she was pinned to the screen the meadow's
  drift separated them during her mercy window; once they rode it together, a
  bird whose lane ran the way she fled followed her with its cone on her and
  caught her again the moment mercy ran out — 0.65 s of movement after the
  stun, 55 px, inside a 78 px cone. Found in a traced run that died at 13 s.
- **The bottom edge costs a stranger something.** A player who touches nothing
  lasts **7.7 seconds** once the meadow is up to speed, against 35 s before the
  meadow carried her (and 6.2 while the wall sat 28 px higher). That is the
  direct price of the rule Neo chose, and it is the one number here that runs
  against the gentle-opening principle in §5. The alarm and KEEP UP are what
  stand between a confused first-timer and it. If it proves harsh at the
  cabinet, `NERVE_OVER_EDGE` is the single knob.

### The button shoos a bird

There was a sprint: the button made her 1.75× faster while stamina lasted, and
was loud enough that a nearby bird came to look. Neo: *"remove sprint, it makes
it so weird … and then just figure out another use for the button."* It became
a pebble that landed ahead of her, and any bird that heard it went to look —
true to the genre, and, in Neo's words a round later, *"the button isn't that
useful now so that people can just ignore it exists."* He was right, and the
measurement agreed: the difficulty table was a bot that never pressed it.

Now it **shoos**. With a bird within 120 px the pebble flies at it (0.22 s,
homing, so a moving bird is not a miss) and the bird takes fright: its cone
folds, it flies up and off the meadow, and its place on the patrol stays empty
for **9 s**. One pebble every **3 s**, so a player using the button keeps about
three birds away. With no bird in reach it is still the old distraction.

Four things made it matter rather than merely work, and each was measured:

- **The bird flinches when she throws, not when the stone lands.** From the
  "?" to the "!" is 0.2 s; a save that has to fit a human's reaction *and* a
  flight inside that is a save nobody ever makes. A flinching bird stops
  noticing her, and stops counting as watching her — counted as watching, the
  meter kept draining at the seen rate through the whole flight, and the
  button halved spottings while cutting time-watched not at all.
- **The other birds do not come to look.** They did at first, because a bird
  taking off is exactly what a bird would investigate — and the spot is always
  within a pebble's reach of her, so every shoo pulled the flock, cones first,
  onto her. A forager that used the button lived 68 s against 92 s for one that
  never did.
- **The auto-aim picks the bird that is about to cost her:** one already
  suspicious first, then one whose cone is swinging her way, then the nearest.
  Nearest alone threw at the bird beside her while a different one turned and
  spotted her.
- **The button announces itself.** While a pebble is ready, the bird a press
  would hit wears a white reticle. A button that has to be discovered is a
  button that gets ignored.

Being spotted costs more too (0.18 → 0.25), because birds are now the threat
and the button is the answer to the threat. The controls slide says
**shoo**; the cone slide teaches it: *stay out of it, or pebble them away.*

### The hawk at a minute and a half

Neo: *"I think the third game is not challenging enough … starting like after
1.5 minutes,"* and then, before anything was built: *"it doesn't have to be a
new mechanic. Maybe a new challenge or a new obstacle that the player meets …
we need to brainstorm what that is first."* Four were put to him — a hunting
hawk, a farm dog that follows her scent, an owl on a post sweeping a long slow
gaze, a flock of crows crossing the meadow in a band — and he chose the hawk.

At **90 s of play** a toast says A HAWK IS HUNTING and its shadow starts
circling the meadow. Every **10 s, down to 5 s** over the next 75, it hunts:

- a red strike ring — Riverleap's dive mark, so a player who has met one has
  met both — **follows** her, pale and wide, for 0.6 s (1.6 s on the first
  hunt, which is the lesson);
- then it **locks** where she is, turns solid, tightens over **0.85 s** and
  rides the meadow from there; a locked mark never chases;
- the hawk comes down through it. Inside the 50 px ring, in the open, she is
  **snatched**: 0.32 nerve, a stun, the mercy that follows a spotting, −150.
  In grass, or out of the ring, it misses (+40).
- from 110 s a second ring drops where she is heading; from 150 s a third, to
  her side — the obvious way out is the one already taken.

The pebble is no answer (it is too high), so the hawk asks what nothing else in
the game asks: *where is the nearest grass right now, and can I get there in a
second?* — and the quickest way out of a ring is often straight across a cone.
It never starts while she is stunned or under mercy, and it has its own random
stream, so the meadow before it arrives is the same meadow with it or without.

**The first draft was a hawk in name only.** At 0.7 s + 1.0 s and a 42 px ring,
a bot reacting in 133 ms was never once caught, and runs went on *longer* with
the hawk than without, because hiding from it walked the bot into grass with
dew in it. It is tighter now — out of a ring from its centre takes 0.45 s at
walking pace, plus a slow human's 0.30 s, inside the 0.85 s lock — and comes
more often and in twos and threes. What it costs a quick player is not
snatches but the foraging time spent getting out of its way; the average one
loses both.

**Measured**, on paired seeds (the same meadow with and without the hawk, the
same run until 90 s): at 216 ms, of the runs that reached it, the rest of the
run went from **27 s to 13 s**. Pooled over thirty runs with the button, a run
went from 83 s (median 90) to **76 s (median 76)**, and `PAR_SECONDS` came down
from 80 to **75**. The bot needed one lesson of its own first: it hid from the
hawk in whatever grass it was in, rode that grass off the bottom of the screen
and lost three times more nerve to the edge than the hawk would ever have
taken. It only stays in, or runs to, grass that will still be clear of the edge
when the hawk comes down.

### Two things that were invisible until somebody looked

**Dew in an overlapped patch never revealed.** The reveal compared the patch
against the one `patch_at()` returns, and `patch_at()` answers with the first
match. Patches overlap, so wherever two stands of grass touched, the single
rule this game is built on failed silently. It is asked of each patch now.

**A patch holding dew has to be visible from outside it.** Dew is invisible
until you are inside, so with nothing marking which patch is worth entering
there is no way to *choose* one — and since the meadow carries fresh cover to
you anyway, the best play is to stand still and let it arrive. The first
marker shaded the cover disc, which lies under thirty-odd blades at 58 % alpha
on dark green and could not be seen at all. It is a pale mote **above** the
grass now, gold for the prize. What it says is that something is there, never
what: walking in is still the only way to find out.

### How hard it actually is

Neo, after the island restyle: *"I think it's too easy and too low pace."* So
the meadow is faster (**28 → 72 px/s**, was 16 → 56, with the walk raised from
95 to 112 so the late headway is still about 40 px/s), the gentle opening is
25 s rather than 45, and the birds are the ones described above.

Bots at three reaction times, **thirty runs each way**, one forager that uses
the button and one that never touches it:

| | mean | median | spotted / min |
|---|---|---|---|
| uses the button | 83 s | 90 s | 2.7 |
| never presses it | 56 s | 56 s | 4.5 |

The suite's own smaller tables (six runs a column) averaged 73 s across four
full runs for the forager with the button. `PAR_SECONDS` is **80**, between
the two — down from 120 — and par is the player who uses the button, because
that is the game now.

Before this round the table was a bot that never threw a pebble, measured
over sixty runs at a pooled 120 s. That history is why the measurements are
large: eighteen runs swung 119 s to 136 s on one unchanged build, and the
comparison that was stable was rates, not survival.

Reaction time matters less here than in either other game, and that is honest
rather than a tuning failure: nothing in this game has to be dodged on reflex.
What it costs you is route planning — which patch, by which line, past which
cone.

The strategy claim is measured on **dew per second**, not on how long a run
lasted. Survival time cannot carry it: six pairs of whole runs on one unchanged
build gave hiding 61 s / 87 s / 96 s against foraging 137 s / 102 s / 88 s, so
the claim came out true, false and true on the same code. Dew rate is stable
and is the claim anyway, since dew is the only thing that lowers the meter:
foraging finds **0.183 dew/s against hiding's 0.056** (0.177 against 0.062
before riding — a hider who rides her patch to the edge now pays for it).

---

## 9. Riverstrike (`riverstrike`) — *clean*

She walks the near bank; five lanes of current carry trash across the river,
left to right; the button throws a hook **straight up her column**. Endless;
the run ends when the river **clouds over**.

Game four, and the second brought back from the parked eight — in name and
core only. Neo asked for *"a complete rework of this. Like the only thing that
should stay: fishing concept,"* then narrowed it: *"not fishing but hook. the
core mechanic stays the same as the last time. but maybe not avoiding plastic
bottles cus that seems a lil weird."* What stayed is the parked game's one good
idea, in three parts:

- **Standing in the right place IS aiming.** One stick, one button, no aim
  fighting the walk, readable from across a room.
- **The hook takes time to travel**, so anything moving has to be *led*.
- **One throw through a row catches the whole row**, which is the moment
  worth chasing.

Everything else is new, the art included.

### Why the trash is the target

The parked game made bottles the hazard you shot around. Neo was right that it
was weird: a game about a river worth cleaning should not make its litter the
thing to leave alone. So **trash is the target, every kind of it, and no kind of
it ever stops the hook or costs a point** — the suite holds that as *bottles are
never the hazard*, for every kind.

What you aim *around* is now fish. A hook that reaches one stops there, the
fish darts and swims on unharmed, and the hook hangs for 0.9 s before it can be
reeled in. A fish costs time and nothing else: no points, no murk, never
caught, never scored. Their whole job is to take a column away for a moment,
which turns "throw under the trash" into "throw under the trash, *there*".

| | |
|---|---|
| bottle, can, bag | 40 each, one hook |
| tyre | 100; the first hook loosens it and carries on, the second lands it |
| a line of *n* on one throw | each item × *n* — DOUBLE, TRIPLE, QUAD, CLEAN SWEEP |
| fish | stops the hook at its lane; nearer trash already on the hook is kept |
| golden bottle | nothing (see §5, *The rare golden prize*) |

### The river clouds

The meter is how clear the river is, in **twelfths**, so a notch is something a
player can count. It is the parked lore's gift, "a river clear enough to look
in", made into the fail state.

| | murk |
|---|---|
| a light item drifts off the far side | +1 notch |
| a tyre drifts off | +2 notches |
| the golden drifts off | nothing |
| a single catch | nothing |
| each item past the first on one throw | −¼ notch |
| twelve notches | the river clouds over; the run ends |

It is shown three ways that say the same thing: the clarity meter (a water-drop
icon), the alarm from three-quarters, and a **silt layer** that thickens a
notch at a time. The silt sits **above the fish and below the trash**, so a
muddy river hides fish and never hides trash. When the fish are gone from view,
the aim line's stop mark still says where one is.

**A single catch is keeping up; a line is getting ahead.** The first draft
cleared a quarter notch for *every* catch, and a bot that caught four in five
sat in equilibrium for the full three minutes. Half a notch per extra item did
the same through lines alone. A quarter per extra item is a slow recovery that
has to be earned.

### Leading, and lines

The hook rises at 380 px/s and reels in at 720, so a miss to the far lip is home
in about 0.7 s. Late, with the current at 92 px/s, a throw needs about **7 px of
lead in the near lane and 38 px in the far one** — and the far lanes are the
last to open (three lanes in use at the gun, five late). The lead ticks show,
on each lane in use, where an item has to be *now* for a throw *now* to catch
it.

Lines arrive pre-slanted: a farther lane's item sits upstream by exactly the
extra time the hook takes to reach it. The consequence is stronger than it
looks: **a slanted line shares one catching column at every moment**, so any
throw that takes one of its items takes the whole row. A first version of the
suite tried to measure whether "waiting for a line" paid, and both bots scored
identically, because there is nothing to wait for. The check now asserts the
structure instead: every line the river sends comes up whole. Mixed lines were
2 px crooked until it did — each item had been given its own offscreen margin,
and a can's is narrower than a bottle's.

### The promise: no fish escorts trash off the river

**Every item keeps 0.6 s of clear throws in its last 2.0 s** before its
catching column passes the downstream end of the bank. A tyre, which takes two
hooks, keeps 1.6 s of its last 3.5 s. A fish or a school that would take that
away is not let in. An arrival is placed only if she could catch it from where
she stands, after a 0.3 s reaction. Trash is never screened out of reach; it
is only ever lost to a player who was somewhere else.

Items and fish move in straight lines, so the throws one fish screens form a
single interval, and the game solves the promise **exactly** (`screen_span()`)
rather than sampling it. The suite checks it every frame with its own fine
sampling — two methods, so agreement means something — and with no exemptions.

**The snag used to be the exemption, and it was a hole.** In the first draft a
hooked fish shot ahead at 1.8× for half a second. It really left its line, so
the check skipped the 0.6 s after every snag. The shift outlasted the skip: a
fish that had darted 20 px went on to cross other items' last stretches where
the director had never agreed to it. Now the dart is the **sprite's**, a flick
ahead and back, and the fish itself never leaves its line. The suite asserts
that directly: on a run driven carelessly, so it snags often, every fish and
every piece of trash is exactly where its straight line says, to a hundredth of
a pixel, every frame.

### The curve

Gentle for 30 s up to 0.30, then a 30 s time constant. Two light items are
already drifting in the near lanes at GO, so there is something to catch within
seconds.

| reads the curve | gun → late |
|---|---|
| current | 24 → 92 px/s |
| time between arrivals | 3.2 → 0.9 s |
| lanes in use | 3 → 5, near first |
| arrivals that are a line | 10 % (pairs) → 45 % (up to four) |
| tyres | none for 20 s, then up to 30 % |
| fish alive | 1 → 5, drawn to the near lanes 20 % → 65 % |
| fish speed | 26 → 58 px/s, either way |
| schools of 4–6 | from 60 s, every 16 → 8 s |

Late, the river brings **2.1 items a second: more than single throws can take
(1.2) and less than lines can (2.25).** Lining up a row stops being a bonus and
becomes how you keep the river clear. The suite holds those three numbers as
arithmetic.

### How hard it actually is

The first draft was not hard at all: **every bot, at every reaction time,
lasted the whole three-minute cap.** It took five changes, each measured:

1. Only lines clear the river (above).
2. The curve's time constant went from 60 s to 30 s. The bots had been
   throwing barely half as often as the hook allows.
3. The late gap went from 1.1 s to 0.9 s.
4. The late current went from 78 to 92 px/s. That makes the far lanes' lead
   about a fifth longer, and the lead is this game's skill.
5. Fish went from four at most to five, drawn harder to the near lanes. Before
   this, a player who never looked at fish met one only twice a minute.

The bots changed too. They had been leading to the pixel. Here, unlike the
other three games, **the skill is the lead, not the reaction**: everything is
telegraphed seconds ahead. So each tier misjudges a lead by a share of it — 12
%, 22 % and 32 % at 133, 216 and 300 ms — plus a pixel and a half of
unsteadiness, and gives a fish 6 px of berth the way a person aims *around*
one.

Sixty runs, twenty per tier:

| | mean | median |
|---|---|---|
| 133 ms | 128 s | 131 s |
| 216 ms | 121 s | 114 s |
| 300 ms | 109 s | 105 s |
| pooled | **119 s** | **114 s** |

`PAR_SECONDS` is **110**, a little under them, because the bot plans every
throw from perfect knowledge of where everything will be and a person reading
the river by eye does not.

Other numbers from the suite:

- Aiming around fish meets one 0.7 times a minute; throwing without looking
  meets one 4.3 times.
- A player who never touches the controls lasts about 38 s.
- A *beginner* bot (300 ms, misjudging every lead by half, blind to fish) gets
  48 s at best out of the opening. Without the gentle stretch it gets 32 s.

### Controls

Stick walks the bank; up and down do nothing, and a diagonal walks at full
pace. The button throws; one hook at a time, fixed where she stood when it
left. While the hook is out, the short bar at the top left fills back up as it
comes home.

### What the pictures caught

**No slide finished its story.** The opening card's slides each tell one: a
line comes up and "x3" shows; a hook meets a fish, is let go and comes home;
a bag drifts off and the river clouds. The first draft told them in 3.2 s
loops on slides that are up for 2.2 s, timed off the card's running clock. So
every slide opened somewhere in the middle and was cut before its point; the
escape slide never once showed anything escape. Every check passed, because
each one called the slide at the moments it was asking about. Each story now
starts when its slide appears, fits inside it, and holds its last moment
through the fade. The clouding on that slide was a flat grey box and is now
the game's own silt across the river. The suite holds both halves: each story
opens at its beginning, and reaches its point inside the slide.

---

## 10. Testing

```
tools/run_tests.sh          # or GODOT=/path/to/godot tools/run_tests.sh
```

One suite per game, discovered automatically — `tools/run_tests.sh` runs every
`tests/*_test.tscn` and sums their exit codes, so adding a game means adding a
file rather than editing the script. They stand on `tests/soak_base.gd`, which
holds the parts that are not about any particular game: check counting,
reporting, input synthesis, frame pumping, and `effective_z()`.

That split happened when the second game arrived. With eight coming, a hundred
checks copied eight times would have drifted apart within a round.

### What Riverleap's suite holds

`tests/riverleap_test.gd`, 101 checks. It used to prove that the game could be
**finished**; Riverleap is endless, so that property no longer exists and six
others took its place:

- **The opening is survivable** — a competent bot must last ≥ 45 s. This is
  "gentle first minute" turned into an assertion, and it is what fails if a
  later tuning pass makes the opening brutal.
- **A run does end** — a bot that never touches the controls must lose all five
  lives and report exactly once. Losing is the endless loop's only exit.
- **Mashing tires her, and nothing else does** — mashing the button must drop
  her time in the air from about 76 % to under 45 % without ever reaching
  zero, and every skilled bot run must stay under the fatigue that changes
  anything. The first half was verified by setting the costs to zero (73 %
  airborne after four seconds); the second caught two tunings taxing ordinary
  play, at 0.64 and 0.65. The mashing is done with the river held in its
  launch: the first version let her fall in, the water rested her legs, and on
  4.6 it read fatigue 0.38 at the end of a mash that had worked perfectly.
- **Hazards can be reacted to** — measured on standalone hazards at the worst
  case the game can produce: a hornet at its top airspeed must be on
  screen ≥ 0.40 s before it strikes, and a heron's ring must be up for its
  **full** telegraph. A hazard that cannot be dodged is the single worst thing
  this redesign could ship and it is invisible in a screenshot.
- **The player is never cornered** — asserted every frame of a driven run,
  computed in the test from the pads and hazards rather than asked of the game,
  so a bug in the game's own version of that question cannot hide behind it.
- **Jumping puts you over the hazard** — and standing puts it over you. The
  test resolves **effective** z by walking the parent chain, because that rule
  shipped inverted once while the constants it is built from were all correct:
  only the scene was wrong, and a constants check passes happily on the broken
  build. Verified by re-breaking it and watching this fail.
- **A hit knocks you into the water, and costs one life, not two.** Whether
  someone was thrown off a pad is a question about state over time, which a
  screenshot of one frame cannot answer — and the mercy window that stops the
  following splash charging again is easy to break and invisible until a
  player counts their hearts.

Plus the curve's shape, and the regressions this game has already had, because
a bug that got through once will get through again. Newer: the own-lane share
at both ends of the curve, and that every own-pad shake leaves a safe
neighbour **and** enough warning to reach it -- computed in the test from the
row, not by asking the game.

### What Acorn Storm's suite holds

`tests/acorn_test.gd`. Its first assertion is the one the file exists for:

- **Every sunfruit is reachable** — measured from where the player was standing
  when it spawned, at *walking* pace, minus a slow human's reaction time, and
  sampled across the whole curve because the reachable radius shrinks with the
  fall time and the failure would only appear late. The sprint is deliberately
  not in that calculation: a guarantee that depends on stamina the player may
  already have spent is not a guarantee.
- **The player is never cornered** — checked at the moment each acorn is
  thrown, over a hundred throws across five points on the curve, and
  **computed in the test** from the field rather than by calling the game's
  own `escape_exists()`. A test that asks the game whether the game is right
  cannot catch the game being wrong; Riverleap's suite records the same
  reasoning for the same check. It also counts how many placements the
  director *rejected*: a flood of them would mean the field is so crowded that
  the escape rule is throttling the game rather than protecting the player,
  which passes the cornering check while breaking the game.
- **Fruit can outpace the drain** — at four points on the curve, the fruit on
  offer must be worth more bar per second than the drain takes. Without this a
  run could end on arithmetic rather than on anything the player did, and no
  other check would notice.
- **The first sunfruit lands before the first acorn**, over repeated runs.
- **The mean trip grows across a run.** Measured per intensity band and pooled
  into halves, because a dozen fruit a band differ by several pixels on noise
  alone -- a strict band-over-band rule failed on a 4% wobble while the run as
  a whole was 23% up. This is the check that would have caught the shrinking
  bubble, and it did not exist because nothing was asking about size.
- **The two marks are rarely stacked** on the same patch of grass, since a
  ring over a disc is a square the player cannot read.
- **A motionless player gets hit.** Not asserted directly, but the idle run's
  reported hit count is what exposed an aim rule that could not touch somebody
  standing still.
- **Ignoring fruit is fatal** — a bot that dodges perfectly and never catches
  anything must die, and a bot that chases must last meaningfully longer. This
  is the assertion that the parked version of this game would have failed, and
  the whole reason the bar exists.
- **The drain is gentle and then it is not** — asserted as a shape across the
  curve, not as two numbers.
- The launch stays quiet, draw order resolves correctly up the parent chain, a
  run ends exactly once, and the card is skipped on a replay.

Both suites run bots at **133 / 216 / 300 ms of reaction lag**, because a bot
that reacts on the frame a thing spawns measures a game a machine plays rather
than the one a person does.

### What Hush Meadow's suite holds

`tests/hush_test.gd`. Its first assertion is the one the file exists for:

- **Reachable, surviving, unwatched cover always exists** — the scroller's
  version of "never cornered", and strictly harder than either other game's
  because cover **expires**. Computed in the test from the patches, the scroll
  rate and the cones: a walk to the patch, or a wait for one not yet on the
  field, whichever is longer. A
  momentary gap is allowed and a long one is not: the instant a patch crosses
  the bottom edge there can honestly be a beat with nothing usable, and
  asserting zero gaps would report dead ends on a game that has none. It also
  counts the director's **rescue** placements, because a flood of them means
  the meadow is too sparse to play and the floor is propping the game up
  rather than protecting the player.
- **Dew only shows in cover**, and only to somebody actually inside the patch
  holding it. This is the rule the whole game hangs off, and the check caught
  it failing wherever two patches overlapped.
- **The concealment rect is never smaller than what is drawn.** Written
  against the clump sprite's real size rather than against the constants, and
  it immediately caught grass drawn 32 px above centre inside a rect that hid
  26 — six pixels of what looked like cover that was decoration. Anywhere that
  looks like cover has to be cover; the other way round is a game that lies to
  the player at the only moment it matters.
- **Dew can outpace the nerve rise**, at four points on the curve, or a run
  ends on arithmetic rather than on anything the player did. It sat at 0.97×
  once.
- **Hiding is not a strategy** — measured on **dew per second**, not on how
  long runs lasted, and the reason why is its own lesson below.
- **A hovering bird's facing does not twitch**, which is a regression test for
  a bug the restored file already carried a fix for.
- **Cover gets further away across a run** — probed from fixed points, because
  the forage bot walks toward the nearest patch by definition and so cannot
  measure one.
- **She rides the meadow** — after a second, she has moved exactly as far as a
  patch has. The regression test for Neo's report, and the reason the suite's
  reach maths may treat her as only walking. Verified by deleting the line that
  carries her: it fails with the bug's own description.
- **The edge bites, a little offscreen** — the ground just above the bottom of
  the screen is free; past it the meadow carries her at least a few pixels and
  at most `OVERHANG`, nerve rises well above a bird's rate, the alarm is on,
  and pushing up brings her back. The bottom of the screen is worked out in
  the test from the camera's zoom, not asked of the game. Verified by setting
  the overhang to zero and the over-edge rate to the seen rate.
- **There is no sprint** — the button held while walking moves her at exactly
  `WALK`. Verified by switching sprint back on: 166 px/s.
- **A pebble shoos a bird** — a bird in reach is marked; pressed through real
  input, the pebble hits it mid-spotting, she is not spotted, the bird leaves
  the patrol, and its place stays empty until `BIRD_AWAY` has passed.
- **A pebble turns a head** — with no bird in reach it is still a
  distraction: a bird within earshot flies to where it landed with its cone on
  it, and a second throw is refused until it recharges. Verified by taking the
  `investigate()` call out.
- **The hawk** — it waits until 90 s; a following mark sits on her and a locked
  one stays put, rides the meadow and tightens; in the open inside the ring she
  is snatched for `HAWK_NERVE`, in grass or outside she is not; a slow player
  can get out of a locked ring from its centre in time; the pebble finds
  nothing to throw at; and on sixteen paired seeds at 216 ms the hawk takes at
  least a fifth off the late game (it takes about half). Verified by breaking
  each: an early hawk, a locked mark that keeps following, grass that does not
  hide, a hawk that never hunts.
- **The button is worth pressing** — eight pairs of bots, each pair played on
  the **same seeded meadow**, one using the button and one not; spottings per
  minute over the opening minute must fall by at least a quarter (they fall by
  three quarters). Unpaired, this check could not tell a working pebble from a
  broken one: with the pebble deliberately doing nothing, six random pairs
  still read 3.3 against 5.1. Paired, a pebble that does nothing makes two
  identical runs, and the check fails — verified that way.
- **The card shows what it says** — the cone slide's bird faces the girl and
  the dew slide's dew is revealed, built inside a card that is really in the
  tree. Both were broken and found by a capture, not a check; verified
  against the old card, which fails both.
- **The art is pixel art** — every large layer's mean run, measured on the
  imported texture. Acorn Storm's suite holds the same check for its two.
- Plus the curve, the two ground layers staying on different periods and
  rates, grass drawing over a concealed player, a cone being on her long
  enough to react to, the golden being catchable, and a run ending once.

The bots carry more judgement than they did, and each piece was added because a
traced death showed the bot doing something no person would: it re-decides
when over the edge (after its reaction time, as a person notices the alarm),
never walks *down* to a patch that will carry it off the bottom, keeps a berth
from birds rather than only from where they are looking, and does not wait at
the top edge for grass that has not arrived. Without them the difficulty table
measured a bot sitting on the edge. The forager presses the button the way a
sensible player would: at a bird already suspicious of it, one whose cone is
about to reach it, or one whose cone lies across its route — a reaction time
after the threat appears. An earlier version threw at any bird nearby and was
empty-handed when one turned on it. `FORAGE_BARE` forages the same way and
never presses the button.

### What Riverstrike's suite holds

`tests/riverstrike_test.gd`. Its first assertion is the one the file exists for:

- **No fish escorts trash off the river** — every frame of a 110-second run,
  with no exemptions. The run is driven *carelessly*, so the hook meets fish
  often. It checks three things:
  - every item before its last stretch keeps its floor of clear throws,
    sampled in the test against the game's exact answer;
  - every arrival could be caught from where she stood when it came;
  - every fish and every piece of trash is exactly on its straight line.

  Verified three ways: by admitting fish unchecked, by giving the startle a real
  burst of speed, and by spawning trash late in the bank's reach with no
  catchability check.
- **Bottles are never the hazard** — every kind of trash is taken by a passing
  hook, never stops it, never costs a point, and never keeps the hook from what
  lies beyond it. Verified by making bottles stop the hook.
- **Leading is required** — late, in the far lane, a throw from under an item
  misses and a throw led by the hook's travel catches it. Verified with an
  instant hook.
- **One throw takes a line**, and scores each item times the line.
  **Every line the river sends comes up whole**: over a driven run, the items
  of each line share one catching column to within a pixel, in neighbouring
  lanes. Verified by letting the hook stop at its first catch, by not
  multiplying, and by spawning lines unslanted.
- **A fish stops the hook, and it costs time.** Nearer trash comes up, farther
  trash does not, and the fish survives. Nothing is lost but time — **timed
  against a real miss** (a snag in the middle lane has the hook home in 1.17 s;
  a miss to the far lip takes 0.72 s), not against the game's own constant. The
  first version compared it to that constant, and setting the let-go to zero
  passed. Verified by letting the hook through, and with no let-go.
- **The river clouds and clears** — a light item one notch, a tyre two, the
  golden none; a single catch nothing; a line of three half a notch. A tyre
  takes two hooks.
- **The pace is arithmetic before it is play** — early arrivals well under
  what single throws clear; late ones above it and under what lines clear.
- **How hard it is** — the aiming bot at three reaction times, each with its own
  lead judgement, against `PAR_SECONDS`. Under it:
  - a run must end;
  - a **beginner** gets 45 s out of the opening. A competent bot could not carry
    this check: it outlasted the floor on a river that started at full pace,
    which is how the first version passed with the gentle stretch removed.
  - on six paired seeds, aiming around fish at least halves the snags.
- **The golden scores nothing**, and does not count toward the line it comes
  up in. Written when the docs, not a check, found it worth 500 points.
- **Every slide finishes its story** — each opens at its beginning and reaches
  its point inside the 2.2 s it is up, with the slide opened mid-way through the
  card's clock as every real slide after the first is. Found by the pictures;
  verified with the first draft's timings and with the running clock.
- **The card shows what it says** — on the line slide each item is under the
  column on the frame the hook reaches its lane, watched through the hook
  sprite rather than asked of the slant formula. The fish slide's hook never
  passes the fish, and no caption runs through her.
- Plus the contract, the curve, a quiet launch, the surface running in step with
  the trash, draw order (fish < silt < glints < trash < hook < her), she walks
  only the bank, the hook going straight up and fixed where it was thrown, the
  golden being catchable, and the art being pixel art.

All 35 sabotages went through a small harness that applies one, runs only the
checks it should trip, and restores the file. Five got past the checks meant
to catch them at first, and each of those checks was strengthened until it
caught its sabotage. The
suite reads the game's constants once: `get_script_constant_map()` builds a
fresh dictionary on every call, and asking it inside the bots' planning loop
made a single 100-second run take over ten minutes. Cached, the whole suite
takes 40 s.

### A suite for loading

`tests/loading_test.gd` holds the three things "the animations keep working
while it loads" needs: no script outside `Loader` changes scene (a source
scan, because the obvious line in a new game's replay handler works, passes
that game's suite, and freezes the screen); a two-second frame moves the card's
clocks by no more than `MAX_STEP`; and a real load of Riverleap keeps the
curtain up and showing several poses of the running girl, warms every texture
under `assets/game/`, and the card shows nothing until the curtain is entirely
gone. Each was verified by breaking it: no cap, a synchronous load with no
curtain, and a card that lifts the curtain without settling or starts while it
is still fading.

Its waits are wall-clock waits, because the curtain and the settle measure the
machine. For the same reason the two suites that time the intro card now time
it from the moment it **opens**: under `--fixed-fps` a quarter of a wall second
of settling is dozens of game seconds, and timed from `play()` every card
"took" thirty.

### And a third suite, for what sits between them

`tests/cabinet_test.gd` holds the properties that belong to no single game, so
neither game's suite can: every minigame folder yields exactly one reachable
game and nothing that is not a game is picked up; every game's root extends
`MiniGame`, reports a non-empty `id` that no other game shares, and declares a
positive `par_score`; and the boot scene in `project.godot` is one of them, so a
rename cannot quietly leave the project opening a blank window.

Eight notes that cost real time to learn:

- **A screenshot is not a substitute for an assertion, and vice versa.** This
  round needed both, in opposite directions. The inverted draw order was
  invisible to 65 passing checks and obvious in one capture; the knockback
  looked broken in six captures and was proved correct by one assertion. Use
  the picture for *what it looks like* and the test for *what happened*.
- **GDScript lambdas capture local variables by VALUE.** A counter
  incremented inside a `signal.connect(func(): n += 1)` callback stays zero
  outside it, which is indistinguishable from a signal that never fired. The
  suites count into an Array, whose reference is captured. This has now been
  walked into twice: the second time it was a `var ended := false` set by a
  `finished` handler, which did not fail anything — it just ran every bot for
  its full time limit and turned a ninety-second suite into a ten-minute one.
- **A headless Godot whose main scene fails to parse does not exit — it
  spins.** Two "runs" of the new suite burned fifteen minutes each at 99% CPU
  and produced an empty log, which looks exactly like a slow machine or a hung
  test, and sent two rounds of fixes at problems that were not there. The
  script had never run at all. Two habits come out of it: pipe the engine's
  output to a file **unfiltered** (a `grep` in the pipeline buffers everything
  until the process ends, and it never ends), and syntax-check a new script
  with `--check-only --script` before running it, ignoring the autoload
  identifiers that check cannot see. The suite itself now prints each step as
  it starts, so a hang names itself.
- **GDScript type inference is a parse error, not a warning.** `for ring in
  [1.0, 0.72, 0.42]` makes `ring` a Variant, every expression built from it
  untyped, and the whole script fails to load — taking the scene's script with
  it. That was the actual cause of the spin above.
- **Passing checks do not mean the thing is any good.** Acorn Storm shipped
  with every assertion green and was no fun, because the suite proved fruit
  was always *reachable* and nothing asked whether the player ever had to
  *move*. The game halved the ground it used over a run and no test noticed,
  because no test was about size. Assertions cover the properties somebody
  thought to name -- when something feels wrong and everything passes, the
  missing check is usually the whole answer.
- **A measurement needs enough of the thing to measure.** Own-pad shakes are
  rate-limited by the game itself: once your pad goes you are in the water and
  that lane cannot be picked again for a couple of seconds. Three short
  windows yielded eight samples, and the first instinct -- top the player's
  lives up so they survive -- changed nothing, because lives were never the
  limit. Find the real limit before working around the wrong one.
- **Lag models reacting, not tracking -- and a lagged bot cannot stand
  still.** Four rounds went into a flaky "can a prize be caught" check that
  came out 1/4, 2/4, 4/4 at random. The prize was fine. A bot with 216 ms of
  lag gets its "stop" command 23 px after it should have stopped, and its
  correction equally late, so it orbits a 24 px catch radius and collection --
  which is tested on the landing frame alone -- becomes a coin flip. It was
  measured within **2.1 px** of a prize collecting nothing. A person tracks a
  falling object and waits under it. Lag belongs on reactions to new
  information; whether a slow player can get there in time is a separate
  question that `reach()` already answers.
- **Do not route a test through a heuristic it is not testing.** The same
  check also failed because the chase bot *abandoned* the prize in its last
  half second: margin shrinks as a target nears the ground, so an ordinary
  sunfruit out-ranked it at the worst moment. Three attempts went into fixing
  the bot before the obvious point landed -- the bot was never the thing under
  test, and the check now walks straight at the prize.
- **A game with no difficulty measurement cannot be tuned, only guessed at.**
  Riverleap went four rounds without one: its bot reacted instantly, so "too
  steep" could not be turned into a number. The first real measurement showed
  it was never especially lethal -- a 216 ms bot survived the whole cap, and a
  300 ms stranger lasted more than twice as long as in Acorn Storm. The
  complaint was about the *ramp*, not the ceiling, and without the numbers the
  obvious fix would have been to lower a ceiling that was not the problem.
  **"Too hard" and "ramps too fast" are different complaints.**
- **Syntax-check a new test before running it, every time.** This document
  already says a headless Godot whose main scene fails to parse spins forever
  instead of exiting. It happened again anyway -- five minutes of a pegged CPU
  and an empty log -- because a new constant collided with one already in the
  file. The lesson was written down and still not applied; `--check-only
  --script` costs a second.
- **A suite that prints an engine error and passes is lying to you.** The
  results card dereferenced a null viewport on *every* replay press, in both
  4.6 and 4.7, for several rounds. Nothing failed, for two compounding
  reasons: no test drove the end-of-run path at all -- every suite instances
  its game as a CHILD, and the card only appears when the game is the running
  scene -- and even when an error is printed, the exit code only reflects the
  check tally. `tools/run_tests.sh` now fails the run on any engine error,
  and `tests/cabinet_test.gd` drives the card for every game.
- **A test of a teardown has to tear something down.** The first version of
  that card test pressed the button and passed with the bug deliberately
  restored, because the card stayed parented to the test node: nothing was
  destroyed, so `get_viewport()` was fine. The handler now removes the card
  from the tree, as a scene reload does, and re-breaking the fix fails the
  run. **Verify a regression test by re-breaking the thing it is for** --
  otherwise it is a test of the happy path wearing a bug report's name.
- **Ask a guarantee at the moment it is made.** The cornering check started
  out sampling every frame and reported dead ends on a game that had none: an
  acorn a fifth of a second from landing leaves nobody anywhere to go, by
  arithmetic. Two rounds went into "fixing" that before the question turned
  out to be the wrong one. A guarantee is about a decision, so test it where
  the decision is taken.
- **A harness that stands an object up alone can hide what it does in place.**
  Acorn Storm's intro slides were checked by building the card on its own and
  screenshotting it, which looked right. Over the actual game the player
  character stands at the centre of the clearing — directly under the card's
  text, making a third figure on a slide whose whole point is two. Nothing saw
  it until there was a key that switched games and the card came up over a
  running scene.
- **A measurement of the director must not be cut short by the game.** Three
  of Acorn Storm's checks jump the clock to the end of the curve and then
  count what spawns; left alone, the bar empties partway through and the game
  stops spawning, so the sample is diluted by seconds of nothing. They pin the
  bar open while they measure. A sample that quietly stops being a sample is
  the same class of bug as a test that passes for the wrong reason.
- **The bot has to hold the stick a frame before it presses the button.**
  `_unhandled_input` reads the direction with `Input.is_action_pressed` at the
  instant the `act` event arrives, so a hold and a press on the same frame comes
  out as a jump in place and the bot never leaves its lane — a suite that passes
  while testing nothing.

- **Synthetic input must be a parsed `InputEventAction`.** `Input.action_press()`
  only sets the polled state and never reaches `_unhandled_input`, so the hop —
  which is read by event — would go silently untested.
- **A visual pass is not optional.** Render it under `xvfb-run` and look at it.
  Assertions caught none of: the invisible target ring, grey fireflies, a
  heading printed over a card, a missing stamina bar, vignette banding, or the
  jump pose being too small to see. Under `xvfb-run` the frame rate is not
  pinned, so target a moment by polling for state, not by counting frames, and
  the process may not exit cleanly after `get_tree().quit()` — the screenshots
  are still written, so capture in the background and reap it.

- **Put the lag on the decision, not on the steering.** A bot whose whole
  steering vector is delayed is not a slow player, it is a bad walker, and it
  produced a difficulty table reading 47 s / 59 s / 35 s across *rising*
  reaction times — pure noise. A person tracks what they chose continuously;
  the delay is in noticing there is something new to choose. Worse, a bot that
  re-decides every frame turns lag into **commitment**: the laggier bot stuck
  with one target longer and so played *better*. It re-decides only when its
  target is gone, it has arrived, or something is looking at it.
- **A delayed decision can name something that is already gone.** The lag
  queue holds node references, and a reaction time is easily long enough for
  the dew it named to be collected. Assigning a freed instance into a typed
  `Node2D` throws at the assignment, and passing one to a typed *parameter*
  throws at the call — so `is_instance_valid()` inside the callee is too late.
  Both read as every bot "surviving" 0.0 seconds.
- **Pick the quantity that is stable, not the one that sounds like the
  claim.** "Hiding is not a strategy" is naturally a statement about how long
  runs last — and six pairs of whole runs on one unchanged build gave hiding
  61 s / 87 s / 96 s against foraging 137 s / 102 s / 88 s. The claim came out
  true, false and true on the same code, and two rounds of tuning went into
  chasing that variance. Dew per second is stable, and since dew is the only
  thing that lowers the meter it is the same claim. **If a measurement swings
  more than the effect you are tuning, stop tuning and change the
  measurement.**
- **A sample that is skipped is a sample that is biased.** The "cover gets
  further away" probe returned infinity when nothing was in range and the
  caller skipped it — which threw away exactly the frames the late meadow is
  made of, so the measurement only ever saw the moments cover happened to be
  near. A meadow that doubles its distance to cover measured flat at 93 px
  against 90 px. The worst case has to be *recorded* as a number, not dropped.
- **Check the syntax, then run only if it passed.** This document already says
  twice that a headless Godot whose main scene fails to parse spins at 99 %
  CPU on an empty log. It happened a third time, in the same session that
  wrote the second warning down — because the check and the run went into one
  shell line, the check printed its failure, and the run started anyway. A
  safeguard that does not gate anything is not a safeguard. `tools/` now has
  the two in the right order.
- **Verify an anchor before you edit on it.** Three scripted edits in a row
  aborted on a string that did not match, each one costing a full suite run to
  notice. Read the file, then edit.

- **Compare against a baseline measured the same way.** "Runs got 30 %
  shorter" meant nothing until the unchanged build was checked out into a
  worktree and run through the identical instrumentation. That comparison
  overturned the first explanation (the bots had lived in the upper half of the
  field all along) and pointed at the real one.
- **Rates per unit time are stable where run lengths are not.** Ten runs per
  reaction time swung ±25 s, enough that a strictly faster walk measured
  *worse*. Watched-seconds, spottings, dew and edge-time per 100 s of survival
  were steady across every sample and said the riding meadow was nearly the
  same game as before -- and the one rate that had moved, dew, named the cause:
  arrivals had fallen with the scroll.
- **Trace the deaths before tuning the numbers.** Every early death was printed
  frame by frame, and none was what it looked like from the summary. One was
  the bot oscillating on the edge, one was a missing term in the game's own
  reach maths (a patch above the field is a wait, not a walk), and one was a
  mercy window that a change of reference frame had quietly shortened.
- **A change of reference frame moves things far from where you changed it.**
  Carrying the player was one line. It also removed a free lift toward new
  cover, starved the meadow of arrivals once the scroll slowed, made a
  distance-only reach wrong at the top edge, and took away the drift that used
  to separate a swooping bird from her during mercy. Each surfaced as a
  measurement or a trace, never as a failing check.
- **The spin happened a fourth time.** A scratch scene copied into a baseline
  worktree called a function the old code did not have, and a headless Godot
  sat at 99 % CPU for the full ten-minute timeout. `run_tests.sh` gates its own
  suites; anything run by hand needs the same `--check-only` first.
- **A cold import cache is not a failure.** On a fresh clone the first import
  errors because the theme loads before its fonts exist, so every suite passed
  and the run said FAILED. `run_tests.sh` now warms a cold cache with one
  unjudged import; the judged one still reports anything that stays broken.
- **A signal connected after it fires never fires.** Two intro-card slides set
  their subject up with `node.ready.connect(...)` on the line after adding the
  node to a slide that was already in the tree. Adding it ran `_ready()` and
  emitted `ready` on the spot, so the connection was a line late: the cone
  slide's bird looked away from the girl and the dew slide never showed its
  dew. Nothing errors, nothing warns. Check `is_node_ready()` first.
- **When you take a feature away, check what the bot was doing with it.**
  Removing Hush Meadow's sprint made runs *longer*, by a quarter. The bot had
  sprinted at every full-stick move, and sprinting made nearby birds come and
  look at her; it was being spotted twice as often as it needed to be, and par
  had been set against that. Spottings per 100 s halved the moment the sprint
  went, and par went back to where it was before.

---

## 11. Parked, not cancelled

All present in `main` at `876d449` and restorable with
`git checkout 876d449 -- <path>`:

- **Four minigames.** Echo Hollow (walk a remembered pattern), Firefly Lantern
  (your multiplier is how little light you have left), Temple Bell (rhythm,
  then rhythm while running errands), Crow Watch (defend a field whose tally
  only goes down). Riverleap, Acorn Storm and Hush Meadow have come back, and
  so has Riverstrike — in name and core only (§9); its parked version, where
  you led a fish and bottles blocked the bolt, is still at `876d449`.
- **The shell**: slot-machine card draw, attract screen with idle states,
  results screen with a rank stamp.
- **The lore**: eight gifts, seventeen cutscenes as data (`src/data/lore.gd`),
  and a finale with three endings chosen by score.
- **Scoring across games**: all eight were tuned into one 2,500–4,500 band so a
  shared high-score table records skill rather than which cards you were dealt.
  This matters again the moment a second game returns.
- QRIS payment seam, session logging, backend leaderboard, cabinet hardware.
