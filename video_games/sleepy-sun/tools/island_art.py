"""The island style: every sprite in the three games, drawn chunky.

Two rounds of direction from Neo shaped this file.

First: *"its beautiful but it looks too AI. My artstyle is from the google
island games so make it similar to that."* The reference is the 16-bit JRPG
look of Google's Doodle Champion Island Games. Its broad TRAITS, never its
sprites, characters or places: daylight colour, an outline on every object,
flat cel shading lit from one side, ground that is mostly one colour with
hand-placed marks, small sturdy characters.

Then: *"The art style is too girlish now. Do a major revamp so its more low
res and more pixel, but not too low res. Make it still very fun and very
aesthetic."* The first island pass was drawn one texel per game pixel, with
pastel colours, round bubbly shapes, a big-headed chibi with blushing cheeks,
cartoon shines and pink flowers. Pretty, and not what was asked for.

So this pass changes three things:

  * **Chunkier pixels.** Everything is drawn at half size and doubled
    (`PX = 2`): one art pixel is a 2x2 block on the 480x270 screen, so the
    world reads at about 240x135 -- the density of a GBA game. Lower than
    before and plainly pixel art, still enough to draw a face. Change `PX` to
    1 to go back to the fine grid.
  * **Bolder colour.** Deeper greens and blues with more contrast between the
    three tones, darker outlines, and no pastel. Flowers are white, yellow and
    red; nothing is pink but Neo's own girl's top.
  * **A sturdier girl.** A smaller head for her body, simple dot eyes, no
    blush, no sparkle in the eye. Still Neo's design: long brown hair with a
    fringe, top, red neckerchief, gold medal, blue skirt, brown shoes.

Everything is drawn by rule or typed as pixel grids; nothing is sampled from
noise. It runs LAST in make_placeholders.main() and overwrites what it draws.
Canvas sizes are unchanged wherever a game, a hit area or a test depends on
them. The ones that changed are decorative (the squirrel, the pebble, the
reticle) and the player, who is now 32x48 so a 16x24 drawing of her fits.
"""

from __future__ import annotations

import math
import random

from PIL import Image

PX = 2                     # game pixels per art pixel
CLEAR = (0, 0, 0, 0)
N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))

# --------------------------------------------------------------------- palette
#
# One palette for all three games, so they read as one place. Each material is
# a base, a lit and a dark tone and its own outline -- a darker shade of
# itself for scenery, the near-black character ink for anything you interact
# with, so a pickup or a hazard always stands out from the ground.

INK = (30, 22, 38, 255)

GRASS = {"base": (84, 172, 64, 255), "lit": (130, 204, 82, 255),
         "dark": (58, 140, 58, 255), "ink": (38, 106, 52, 255),
         "line": (22, 70, 40, 255)}
MEADOW = {"base": (104, 168, 60, 255), "lit": (150, 198, 78, 255),
          "dark": (74, 136, 56, 255), "ink": (50, 104, 48, 255),
          "line": (30, 72, 38, 255)}
WATER = {"base": (40, 124, 216, 255), "lit": (86, 170, 240, 255),
         "deep": (28, 90, 186, 255), "foam": (236, 248, 255, 255),
         "line": (18, 56, 132, 255)}
SAND = {"base": (238, 204, 124, 255), "dark": (204, 156, 88, 255),
        "lit": (252, 228, 168, 255)}
LEAF = {"base": (62, 160, 70, 255), "lit": (114, 202, 86, 255),
        "dark": (36, 118, 62, 255), "line": (14, 58, 40, 255)}
TREE = {"base": (44, 134, 68, 255), "lit": (94, 180, 78, 255),
        "dark": (26, 96, 60, 255), "line": (12, 48, 36, 255)}
WOOD = {"base": (158, 96, 52, 255), "lit": (204, 140, 80, 255),
        "dark": (108, 62, 38, 255)}
STONE = {"base": (146, 148, 166, 255), "lit": (196, 200, 214, 255),
         "dark": (96, 98, 124, 255)}
GOLD = {"base": (252, 196, 48, 255), "lit": (255, 238, 150, 255),
        "dark": (204, 132, 28, 255)}
WHITE = (255, 255, 255, 255)
FLOWERS = [(255, 255, 255, 255), (255, 214, 60, 255), (226, 62, 52, 255)]


# ----------------------------------------------------------------- the kit

def blank(w: int, h: int) -> Image.Image:
    return Image.new("RGBA", (w, h), CLEAR)


def up(img: Image.Image) -> Image.Image:
    """Art pixels to game pixels."""
    return img.resize((img.width * PX, img.height * PX), Image.NEAREST)


def fit(img: Image.Image, w: int, h: int) -> Image.Image:
    """Doubled art onto a canvas of the size the game expects, centred. Odd
    canvases get the spare game pixel on the right and bottom."""
    big = up(img)
    out = blank(w, h)
    out.alpha_composite(big.crop((0, 0, min(w, big.width), min(h, big.height))),
                        (max(0, (w - big.width) // 2), max(0, (h - big.height) // 2)))
    return out


def cel(mask, base, lit, dark, line, hi=1, lo=1, outer=True):
    """Fill a boolean mask the island way: three flat tones and a line.

    The light comes from the top-left. A pixel is LIT if stepping `hi` pixels
    toward the light leaves the shape, DARK if stepping `lo` pixels away from
    it does -- a highlight crescent and a shadow crescent that follow any
    silhouette, with no gradient anywhere. `outer` puts the line just outside
    the mask (leave a pixel of margin); otherwise the mask's edge becomes it.
    """
    h, w = len(mask), len(mask[0])

    def inside(x, y):
        return 0 <= x < w and 0 <= y < h and mask[y][x]

    img = blank(w, h)
    px = img.load()
    pad = 0 if outer else 1
    for y in range(h):
        for x in range(w):
            if not inside(x, y):
                if outer and line and any(inside(x + a, y + b) for a, b in N4):
                    px[x, y] = line
                continue
            if not outer and not all(inside(x + a, y + b) for a, b in N4):
                px[x, y] = line
            elif dark and not inside(x + lo + pad, y + lo + pad):
                px[x, y] = dark
            elif lit and not inside(x - hi - pad, y - hi - pad):
                px[x, y] = lit
            else:
                px[x, y] = base
    return img


def mask_of(w, h, inside):
    return [[bool(inside(x, y)) for x in range(w)] for y in range(h)]


def ellipse(cx, cy, rx, ry):
    def test(x, y):
        dx, dy = (x + 0.5 - cx) / rx, (y + 0.5 - cy) / ry
        return dx * dx + dy * dy <= 1.0
    return test


def union(*tests):
    return lambda x, y: any(t(x, y) for t in tests)


def stamp(img, rows, x0, y0, ink, wrap=True):
    """Draw a hand-typed pixel grid. '.' is transparent."""
    px = img.load()
    W, H = img.size
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch == ".":
                continue
            X, Y = x0 + x, y0 + y
            if wrap:
                X, Y = X % W, Y % H
            elif not (0 <= X < W and 0 <= Y < H):
                continue
            px[X, Y] = ink[ch]


def scatter(rng, w, h, n, margin=1):
    """`n` points over a tile on a jittered grid: one per cell, anywhere in
    it. Even like marks a person dots across a field, never lined up."""
    cols = max(1, round(math.sqrt(n * w / float(h))))
    rows = max(1, round(n / float(cols)))
    cw, ch = w / float(cols), h / float(rows)
    pts = []
    for r in range(rows):
        for c in range(cols):
            pts.append((int(c * cw + rng.uniform(margin, max(margin, cw - margin))),
                        int(r * ch + rng.uniform(margin, max(margin, ch - margin)))))
    rng.shuffle(pts)
    return pts


def wrapped_blob(img, cx, cy, lobes, colour):
    """A flat blob of overlapping circles, wrapping on a tile: the ground's
    few large shapes, with an edge someone could have traced."""
    px = img.load()
    W, H = img.size
    reach = max(abs(dx) + r for dx, dy, r in lobes) + 1
    reach_y = max(abs(dy) + r for dx, dy, r in lobes) + 1
    for y in range(int(cy - reach_y), int(cy + reach_y) + 1):
        for x in range(int(cx - reach), int(cx + reach) + 1):
            if any((x + 0.5 - cx - dx) ** 2 + (y + 0.5 - cy - dy) ** 2 <= r * r
                   for dx, dy, r in lobes):
                px[x % W, y % H] = colour


def blob_lobes(rng, size, count=4, squash=0.7):
    lobes = [(0.0, 0.0, size)]
    for _ in range(count):
        ang = rng.uniform(0, math.tau)
        d = rng.uniform(0.4, 0.9) * size
        lobes.append((math.cos(ang) * d, math.sin(ang) * d * squash,
                      rng.uniform(0.45, 0.75) * size))
    return lobes


def mirror(img):
    return img.transpose(Image.FLIP_LEFT_RIGHT)


def shape_mask(w, h, draw):
    from PIL import ImageDraw
    m = Image.new("L", (w, h), 0)
    draw(ImageDraw.Draw(m))
    px = m.load()
    return [[px[x, y] > 0 for x in range(w)] for y in range(h)]


def part(w, h, draw, tones, line=INK, hi=1, lo=1):
    return cel(shape_mask(w, h, draw), tones["base"], tones.get("lit"),
               tones.get("dark"), line, hi=hi, lo=lo)


def stack(w, h, *layers):
    img = blank(w, h)
    for layer in layers:
        img.alpha_composite(layer)
    return img


# ------------------------------------------------------------- pixel grids
#
# Characters and small things are typed as grids of letters. The outline is
# added OUTSIDE the fill after everything is assembled (so a grid is drawn
# with a pixel of margin), and where a part marked `lined` lies over another
# part, its own edge pixel becomes line too -- the skirt's hem over the legs,
# a wing across a body. That gives the inner lines a hand-drawn sprite has
# without drawing them.

class Rig:
    def __init__(self, w, h, ink, line=INK):
        self.w, self.h, self.ink, self.line = w, h, ink, line
        self.c = [[None] * w for _ in range(h)]
        self.z = [[-1] * w for _ in range(h)]
        self.lined = {}

    def put(self, rows, ox, oy, z, lined=False):
        self.lined[z] = lined
        for y, row in enumerate(rows):
            for x, ch in enumerate(row):
                if ch == ".":
                    continue
                X, Y = ox + x, oy + y
                if 0 <= X < self.w and 0 <= Y < self.h:
                    self.c[Y][X] = ch
                    self.z[Y][X] = z
        return self

    def render(self):
        img = blank(self.w, self.h)
        px = img.load()
        for y in range(self.h):
            for x in range(self.w):
                ch = self.c[y][x]
                if ch is None:
                    if any(0 <= x + a < self.w and 0 <= y + b < self.h
                           and self.c[y + b][x + a] is not None for a, b in N4):
                        px[x, y] = self.line
                    continue
                z = self.z[y][x]
                edge = ch == "x"
                if self.lined.get(z):
                    for a, b in N4:
                        X, Y = x + a, y + b
                        if 0 <= X < self.w and 0 <= Y < self.h \
                                and self.c[Y][X] is not None and self.z[Y][X] < z:
                            edge = True
                px[x, y] = self.line if edge else self.ink[ch]
        return img


def pix(rows, ink, line=INK):
    """A typed sprite, outlined outside its fill."""
    w = max(len(r) for r in rows)
    return Rig(w, len(rows), ink, line).put([r.ljust(w, ".") for r in rows], 0, 0, 0).render()


# ================================================================== the girl
#
# 16x24 art pixels, shown at 32x48. Neo's design, drawn sturdier: the head is
# about two-fifths of her height (it was nearly half), the eyes are one pixel wide and
# two tall, and there is no blush and no sparkle -- the cuteness that read as
# "girlish" lived in exactly those three things.

GIRL_INK = {
    "h": (112, 64, 36, 255), "H": (160, 100, 54, 255), "j": (74, 40, 28, 255),
    "f": (248, 208, 168, 255), "F": (216, 158, 122, 255),
    "e": (30, 22, 38, 255),
    "p": (222, 74, 126, 255), "P": (164, 42, 92, 255), "q": (244, 124, 162, 255),
    "r": (222, 46, 52, 255), "R": (150, 24, 40, 255),
    "g": (252, 196, 48, 255), "G": (196, 128, 26, 255), "y": (255, 238, 150, 255),
    "b": (52, 92, 210, 255), "B": (30, 56, 146, 255), "c": (96, 142, 240, 255),
    "n": (122, 72, 40, 255), "N": (80, 46, 28, 255),
}
GIRL_W, GIRL_H = 16, 24
GIRL_SOLE = 22             # bottom row of the shoes; row 23 is their outline

HEAD_DOWN = [
    ".....hhhh.....",
    "..hhHHhhhhhh..",
    ".hHHhhhhhhhhh.",
    ".hhhjhhhhjhhh.",
    ".hhffffffffhh.",
    ".hhfeffffefhh.",
    ".hhfeffffeFhh.",
    ".hhhffffFFhhh.",
    "..hhhFFFFhhh..",
]
HAIR_DOWN = [               # falling behind her shoulders
    ".hh..........hh.",
    ".hh..........hh.",
    ".hj..........jh.",
]
TORSO_DOWN = [
    ".rrrrrr.",
    "qrrRRrrP",
    "qppggpPP",
    "qpgyggPP",
    "pppGGPPP",
]
SKIRT = [
    "cbbbbbbbbbbB",
    "cbBbbBbbBbbB",
    "BBBBBBBBBBBB",
]
ARM_NEAR = ["pp", "pq", "ff", "ff", "fF"]
ARM_FAR = ["PP", "PP", "fF", "fF", "FF"]

HEAD_UP = [
    ".....hhhh.....",
    "..hhHHhhhhhh..",
    ".hHHhhhhhhjhh.",
    ".hhhhhhhhhjhh.",
    ".hhhhhhhhjhhh.",
    ".hhhhhhhhjhhh.",
    ".hhhhhhhhhjhh.",
    ".hhhhhhhhhjhh.",
    "..hhhhhhhjhh..",
]
HAIR_UP = [
    ".hhhhhjhh.",
    "..hhhhjh..",
    "..hhhhjh..",
    "...hjhj...",
]
TORSO_UP = [
    ".rrrrrr.",
    "qrrrrrrP",
    "qppppppP",
    "qppppPPP",
    "pppppPPP",
]

HEAD_LEFT = [
    ".....hhhhh....",
    "..hhHHhhhhhh..",
    ".hHHhhhhhhhhh.",
    ".hjhhjhhhhhhh.",
    ".fffffhhhhhhh.",
    "ffefffjhhhhhh.",
    ".fefffjhhhhhh.",
    ".ffffFhhhhhhh.",
    "..FFFhhhhhhh..",
]
HAIR_LEFT = [               # down her back, which is on the right
    "hhhhj",
    "hhhhj",
    ".hhhj",
    ".hhj.",
]
TORSO_LEFT = [
    "rrrr..",
    "rRpppP",
    "gpppPP",
    "GpppPP",
    "ppPPPP",
]
SKIRT_LEFT = [
    "cbbbbbbbbB",
    "cbBbbBbbBB",
    "BBBBBBBBBB",
]
ARM_SIDE = ["pp", "pP", "fF", "fF", "ff"]


def _leg(rig, x, top, sole, z, far=False, toe=0):
    """One leg from under the hem to the sole; `toe` points the shoe."""
    skin, shoe, toe_ink = ("F", "N", "N") if far else ("f", "n", "N")
    for y in range(top, sole - 1):
        rig.put([skin * 2], x, y, z)
    for y in (sole - 1, sole):
        w = 2 + abs(toe)
        rig.put([shoe * (w - 1) + toe_ink], x - (abs(toe) if toe < 0 else 0), y, z)


def girl(view, bob=0, legs=((0, 0), (0, 0)), arms=(0, 0), squash=0, flare=0):
    """One frame. `legs` is (dx, sole lift) per leg, `arms` a dy per arm,
    `bob` moves the upper body, `flare` lifts the hem and `squash` sinks the
    body into the legs."""
    rig = Rig(GIRL_W, GIRL_H, GIRL_INK)
    sole = GIRL_SOLE
    top = 1 + bob + squash
    side = view == "left"
    head = {"down": HEAD_DOWN, "up": HEAD_UP, "left": HEAD_LEFT}[view]
    torso = {"down": TORSO_DOWN, "up": TORSO_UP, "left": TORSO_LEFT}[view]
    skirt = SKIRT_LEFT if side else SKIRT
    torso_y = top + 9
    skirt_y = torso_y + 5 - (1 if squash > 1 else 0)
    hem = skirt_y + 3
    (d0, s0), (d1, s1) = legs
    if side:
        _leg(rig, 8 + d1, hem - 1, sole - s1, 0, far=True, toe=-1)
        _leg(rig, 7 + d0, hem - 1, sole - s0, 1, toe=-1)
    else:
        _leg(rig, 5 - d0, hem - 1, sole - s0, 0)
        _leg(rig, 9 + d1, hem - 1, sole - s1, 0)
    if view == "down":
        rig.put(HAIR_DOWN, 0, top + 8, 2)
    if flare:
        skirt = [r[0] * flare + r + r[-1] * flare for r in skirt]
    rig.put(skirt, (3 if side else 2) - flare, skirt_y, 3, lined=True)
    rig.put(torso, 5 if side else 4, torso_y, 4)
    if side:
        rig.put(HAIR_LEFT, 9, top + 8, 5)
        rig.put(ARM_SIDE, 7 + arms[0], torso_y + 1 + arms[1], 7)
    else:
        near, far = (ARM_FAR, ARM_NEAR) if view == "up" else (ARM_NEAR, ARM_FAR)
        rig.put(near, 2, torso_y + 1 + arms[0], 7)
        rig.put(far, 12, torso_y + 1 + arms[1], 7)
    if view == "up":
        rig.put(HAIR_UP, 3, top + 9, 8)
    rig.put(head, 1, top, 9)
    return rig.render()


def player(save):
    """Idle, a four-frame walk and a three-frame jump for each facing. Right is
    the left set mirrored, so the two side sets cannot disagree."""
    for view in ("down", "up", "left"):
        side = view == "left"
        frames = {"idle": [girl(view)]}
        if side:
            steps = [dict(legs=((-2, 0), (2, 1)), arms=(-1, 0)), dict(bob=-1),
                     dict(legs=((2, 1), (-2, 0)), arms=(1, 0)), dict(bob=-1)]
        else:
            steps = [dict(legs=((0, 0), (0, 1)), arms=(1, -1)), dict(bob=-1),
                     dict(legs=((0, 1), (0, 0)), arms=(-1, 1)), dict(bob=-1)]
        frames["walk"] = [girl(view, **kw) for kw in steps]
        # crouch / airborne (feet tucked, hem up, arms up) / land
        frames["jump"] = [
            girl(view, squash=1),
            girl(view, flare=1, legs=((-1, 1), (1, 1)) if side else ((1, 1), (1, 1)),
                 arms=(0, -1) if side else (-1, -1)),
            girl(view, squash=2, flare=1,
                 legs=((-1, 0), (1, 0)) if side else ((1, 0), (1, 0))),
        ]
        for name in ([view, "right"] if side else [view]):
            for kind, imgs in frames.items():
                for i, img in enumerate(imgs):
                    img = up(mirror(img) if name == "right" else img)
                    save(img, f"player/idle_{name}.png" if kind == "idle"
                         else f"player/{kind}_{name}_{i}.png")

    img = blank(10, 4)
    m = mask_of(10, 4, ellipse(5, 2, 5, 2))
    px = img.load()
    for y in range(4):
        for x in range(10):
            if m[y][x]:
                px[x, y] = (20, 34, 48, 130)
    save(up(img), "ui/shadow_small.png")


# ================================================================ Riverleap
#
# Everything below is drawn in ART pixels -- half the size it is shown -- and
# doubled on the way out by up() or fit().

WAVES = [[".ff.", "f..f"], ["lll"], ["ll.l"], [".ll.", "l..l"], ["ff"]]
TUFTS = [["d.d", ".d."], ["d.d.d", ".d.d."], ["l.l", "d.d"], ["d..", ".dd"]]


def grass_tile(seed, W, H, tones, tufts=18, flowers=4, patches=3, flower_ink=None):
    """Grass: one flat green, a few patches a shade lighter, and tufts and
    flowers dotted on a jittered grid. Denser than the first island pass --
    the texture of the marks is what makes a tile read as 16-bit ground."""
    rng = random.Random(seed)
    img = Image.new("RGBA", (W, H), tones["base"])
    patch = tuple(int(a * 0.65 + b * 0.35) for a, b in zip(tones["base"], tones["lit"]))
    for _ in range(patches):
        wrapped_blob(img, rng.uniform(0, W), rng.uniform(0, H),
                     blob_lobes(rng, rng.uniform(3.5, 6), 3, 0.6), patch)
    ink = {"d": tones["ink"], "l": tones["lit"]}
    for x, y in scatter(rng, W, H, tufts):
        stamp(img, rng.choice(TUFTS), x, y, ink)
    fl = flower_ink or FLOWERS
    for i, (x, y) in enumerate(scatter(rng, W, H, flowers, margin=2)):
        petal = fl[i % len(fl)]
        stamp(img, ["w.w", ".y."] if i % 2 else ["w", "y"], x, y,
              {"w": petal, "y": (255, 226, 80, 255) if petal != fl[1] else WHITE})
    return img


def river_surface(save):
    rng = random.Random(9100)
    S = 96
    img = Image.new("RGBA", (S, S), WATER["base"])
    mid = tuple(int(a * 0.6 + b * 0.4) for a, b in zip(WATER["base"], WATER["lit"]))
    for _ in range(3):
        wrapped_blob(img, rng.uniform(0, S), rng.uniform(0, S),
                     blob_lobes(rng, rng.uniform(4, 6), 3, 0.4), mid)
    ink = {"l": WATER["lit"], "f": WATER["foam"]}
    for i, (x, y) in enumerate(scatter(rng, S, S, 30)):
        stamp(img, WAVES[i % len(WAVES)], x, y, ink)
    save(up(img), "shared/water.png")

    # Depth: a few big pools of deeper blue at one alpha, on a 256 tile against
    # the surface's 192 -- the two-period rule, kept.
    D = 128
    img = blank(D, D)
    for _ in range(5):
        wrapped_blob(img, rng.uniform(0, D), rng.uniform(0, D),
                     blob_lobes(rng, rng.uniform(8, 13), 5, 0.5), (20, 70, 168, 54))
    save(up(img), "shared/water_depth.png")

    # Sun sparkle: short white dashes fixed in place, each off, half or full
    # in a frame -- nothing translates between frames.
    G = 64
    dashes = [(x, y, rng.randrange(1, 3), rng.uniform(0, math.tau))
              for x, y in scatter(rng, G, G, 22)]
    for frame in range(4):
        img = blank(G, G)
        px = img.load()
        phase = frame / 4.0 * math.tau
        for x, y, length, offset in dashes:
            pulse = 0.5 + 0.5 * math.sin(phase + offset)
            a = 255 if pulse > 0.75 else (150 if pulse > 0.45 else 0)
            for i in range(length if a else 0):
                px[(x + i) % G, y] = (255, 255, 255, a)
        save(up(img), "shared/water_glints_%d.png" % frame)

    img = blank(16, 16)
    px = img.load()
    for rx, ry, a in ((7, 4.5, 220), (4, 2.5, 140)):
        m = mask_of(16, 16, ellipse(8, 8, rx, ry))
        for y in range(16):
            for x in range(16):
                if m[y][x] and not all(0 <= x + p < 16 and 0 <= y + q < 16 and m[y + q][x + p]
                                       for p, q in N4):
                    px[x, y] = (220, 244, 255, a)
    save(up(img), "shared/ripple.png")


def river_banks(save):
    save(up(grass_tile(9200, 16, 64, GRASS, tufts=10, flowers=2, patches=1)),
         "village/ground_0.png")

    # The waterline, left to right: grass, its dark lip, sand, one line of
    # foam, a band of bright shallows at one alpha. Wavy on the tile's own
    # period, so it tiles.
    EW, EH = 12, 48
    img = blank(EW, EH)
    px = img.load()
    shallows = (140, 210, 250, 150)
    for y in range(EH):
        t = y / float(EH) * math.tau
        lip = int(round(4.0 + 1.2 * math.sin(2.0 * t) + 0.6 * math.sin(3.0 * t + 1.0)))
        for x in range(EW):
            if x < lip:
                px[x, y] = GRASS["base"]
            elif x == lip:
                px[x, y] = GRASS["line"]
            elif x <= lip + 2:
                px[x, y] = SAND["dark"] if x == lip + 2 else SAND["base"]
            elif x == lip + 3:
                px[x, y] = WATER["foam"]
            elif x <= lip + 5:
                px[x, y] = shallows
    ink = {"d": GRASS["ink"], "l": GRASS["lit"]}
    for y in (4, 20, 36):
        stamp(img, ["d.d", ".d."], 0, y, ink)
    save(up(img), "shared/bank_edge.png")

    # The forest beyond the banks: rows of rounded canopy overlapping like
    # scales, lit top-left, lined underneath. Opaque, tiled vertically.
    TW, TH = 12, 16
    img = Image.new("RGBA", (TW, TH), TREE["dark"])
    px = img.load()
    r = 3.6
    centres = [(2, 2), (8, 2), (5, 6), (11, 6), (-1, 6), (2, 10), (8, 10),
               (5, 14), (11, 14), (-1, 14)]
    drawn = sorted(((cx, cy + k * TH) for cx, cy in centres for k in (-1, 0, 1)),
                   key=lambda c: c[1])
    for cx, cy in drawn:
        for y in range(int(cy - r) - 1, int(cy + r) + 2):
            if not 0 <= y < TH:
                continue
            for x in range(int(cx - r) - 1, int(cx + r) + 2):
                if not 0 <= x < TW:
                    continue
                d = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
                if d > r:
                    continue
                if d > r - 1.0 and y + 0.5 > cy - 1:
                    px[x, y] = TREE["line"]
                elif math.hypot(x + 0.5 - cx + 1.2, y + 0.5 - cy + 1.2) > r - 0.4:
                    px[x, y] = TREE["lit"] if y + 0.5 < cy else TREE["base"]
                else:
                    px[x, y] = TREE["base"]
    save(up(img), "village/treeline.png")

    # A bank tree from above: a crown of clumps, outlined, lit top-left, with
    # a flat shadow cast down-right.
    TW = 20
    crown = union(ellipse(10, 9.5, 5.5, 5.5), ellipse(6, 7.5, 4, 4), ellipse(14, 7, 4, 4),
                  ellipse(6.5, 12.5, 4, 3.5), ellipse(13.5, 13, 4, 3.5), ellipse(10, 4.5, 3.5, 3))
    img = blank(TW, TW)
    px = img.load()
    for y in range(TW):
        for x in range(TW):
            if crown(x - 2, y - 2) and not crown(x, y):
                px[x, y] = (16, 52, 40, 120)
    img.alpha_composite(cel(mask_of(TW, TW, crown), TREE["base"], TREE["lit"],
                            TREE["dark"], TREE["line"], hi=1, lo=2))
    stamp(img, ["d.d", ".d."], 11, 10, {"d": TREE["dark"]}, wrap=False)
    stamp(img, ["l.l"], 5, 6, {"l": TREE["lit"]}, wrap=False)
    save(up(img), "village/tree.png")

    reed = {"g": (90, 176, 70, 255), "t": (176, 104, 56, 255), "T": (128, 72, 42, 255),
            "u": (216, 148, 92, 255)}
    save(up(pix([
        "........",
        "..g.....",
        ".tut....",
        ".tuT....",
        ".ttT..g.",
        ".ttT.tu.",
        ".tTT.tT.",
        "..g..tT.",
        "..g..tT.",
        "..g...g.",
        "..g...g.",
        "..g...g.",
        "..gg..g.",
        "..g.g.g.",
        "..g..gg.",
        "..g...g.",
        "..g...g.",
        "..g...g.",
        "..g...g.",
        "........",
    ], reed, line=(30, 52, 32, 255))), "decor/reed.png")


def lily_pads(save):
    """Cartoon lily pads at the chunky scale: a flat oval with a notch, an
    outline, a light crescent top-left and a shadow crescent bottom-right.
    Same 64x52 canvas and footprint, so every landing rule is unchanged."""
    W, H = 32, 26
    CX, CY, RX = 16.0, 13.0, 14.5

    def pad_mask(ry, shrink=1.0):
        rx, ry = RX * shrink, ry * shrink

        def inside(x, y):
            dx, dy = (x + 0.5 - CX) / rx, (y + 0.5 - CY) / ry
            if dx * dx + dy * dy > 1.0:
                return False
            return not (abs(math.atan2(dy, dx)) < 0.24 and dx > 0.08)   # the notch
        return mask_of(W, H, inside)

    for f in range(4):
        ry = 10.0 + 0.6 * math.sin(f / 4.0 * math.tau)
        img = cel(pad_mask(ry), LEAF["base"], LEAF["lit"], LEAF["dark"],
                  LEAF["line"], hi=1, lo=2)
        stamp(img, ["l.", ".l"], 8, 7, {"l": (186, 232, 130, 255)}, wrap=False)
        save(up(img), "wind_leaf/leaf_%d.png" % f)

    for f in range(3):
        t = (f + 1) / 3.0

        def sunk(c):
            mix = 0.5 * t
            return tuple(int(c[i] * (1 - mix) + WATER["deep"][i] * mix)
                         for i in range(3)) + (int(255 * (1.0 - 0.4 * t)),)
        img = cel(pad_mask(10.0, 1.0 - 0.4 * t), sunk(LEAF["base"]), sunk(LEAF["lit"]),
                  sunk(LEAF["dark"]), sunk(LEAF["line"]), hi=1, lo=2)
        save(up(img), "wind_leaf/leaf_sink_%d.png" % f)


def river_pickups(save):
    chime = {"w": WOOD["base"], "W": WOOD["lit"], "v": WOOD["dark"],
             "s": (226, 236, 248, 255), "S": (168, 186, 210, 255), "y": GOLD["base"],
             "c": (110, 70, 46, 255)}
    save(up(pix([
        "................",
        ".......cc.......",
        "..WWWWWWWWWWWW..",
        "..wwwwwwwwwwwv..",
        "...s...s...s....",
        "...s...s...s....",
        "...s...s...S....",
        "...y...s...S....",
        "...y...s...S....",
        ".......y...S....",
        ".......y...y....",
        "...........y....",
        "................",
    ], chime)), "wind_leaf/chime.png")

    # The golden chime: a gold medallion with four long rays and four short.
    S = 26
    c = S / 2.0

    def burst(d):
        for i in range(8):
            ang = i * math.pi / 4.0
            reach = 12 if i % 2 == 0 else 8
            w = 1.8 if i % 2 == 0 else 1.3
            tip = (c + math.cos(ang) * reach, c + math.sin(ang) * reach)
            left = (c + math.cos(ang + 1.57) * w, c + math.sin(ang + 1.57) * w)
            right = (c + math.cos(ang - 1.57) * w, c + math.sin(ang - 1.57) * w)
            d.polygon([left, tip, right], fill=255)

    rays = part(S, S, burst, {"base": (255, 232, 130, 255)}, line=(214, 140, 30, 255))
    disc = part(S, S, lambda d: d.ellipse([c - 5.5, c - 5.5, c + 4.5, c + 4.5], fill=255),
                GOLD, line=INK, hi=1, lo=1)
    img = stack(S, S, rays, disc)
    img.load()[10, 10] = WHITE
    save(up(img), "wind_leaf/chime_gold.png")


def river_hazards(save):
    # The hornet, from above: striped, wings out. Yellow and black is the one
    # pair every player already reads as "don't".
    save(fit(pix([
        ".............",
        "..ww.kkk.ww..",
        ".wwwwkekwwww.",
        ".wwwyyyyywww.",
        "..ww.kkk.ww..",
        "....yyyyY....",
        "....kkkkk....",
        ".....yyY.....",
        "......k......",
        ".............",
    ], {"w": (226, 244, 255, 210), "k": (40, 30, 44, 255), "e": WHITE,
        "y": (252, 200, 40, 255), "Y": (214, 140, 24, 255)}), 26, 20),
        "wind_leaf/hornet.png")

    # The heron: pale, wings spread, legs trailing. No yellow and no stripes,
    # so it is never mistaken for the hornet.
    save(up(pix([
        "..............",
        "......oo......",
        "......ww......",
        ".....wewe.....",
        "......ww......",
        "......gg......",
        "..b..gggG..b..",
        ".bb.ggggGG.bB.",
        ".bbbggggGGbbB.",
        ".bbbbgggGGbBB.",
        "..bbbgggGGBB..",
        "....ggggGG....",
        ".....gggG.....",
        "......gG......",
        ".....o..o.....",
        ".....o..o.....",
        "..............",
    ], {"o": (255, 160, 40, 255), "w": (240, 244, 250, 255), "e": INK,
        "g": (168, 190, 222, 255), "G": (118, 140, 184, 255),
        "b": (128, 152, 200, 255), "B": (88, 108, 158, 255)})), "wind_leaf/heron.png")

    # Where the heron will strike: a bold red ring, lined both sides, with
    # four reticle ticks, round a dim pool.
    S = 20
    c = S / 2.0
    img = blank(S, S)
    px = img.load()
    red, red_lit = (240, 70, 50, 255), (255, 140, 100, 255)
    for y in range(S):
        for x in range(S):
            d = math.hypot(x + 0.5 - c, y + 0.5 - c)
            if d <= 6.0:
                px[x, y] = (24, 36, 70, 96)
            elif d <= 7.0 or 8.8 < d <= 9.8:
                px[x, y] = INK
            elif d <= 8.8:
                px[x, y] = red_lit if (x + 0.5 - c) + (y + 0.5 - c) < -6 else red
    for x, y in ((9, 0), (10, 0), (9, 19), (10, 19), (0, 9), (0, 10), (19, 9), (19, 10)):
        px[x, y] = red
    save(up(img), "wind_leaf/dive_shadow.png")


def river_decor(save):
    save(fit(pix([
        "...a..a.",
        "xccxxxxx",
        "...a..a.",
    ], {"a": (200, 236, 255, 220), "x": (40, 130, 170, 255), "c": (70, 220, 236, 255)},
        line=(20, 60, 90, 255)), 16, 10), "decor/dragonfly.png")
    save(fit(pix([
        ".....",
        ".lg..",
        ".ggG.",
        "..GG.",
        ".....",
    ], {"l": (255, 210, 90, 255), "g": (236, 150, 50, 255), "G": (196, 96, 36, 255)},
        line=(110, 58, 28, 255)), 10, 8), "decor/driftleaf.png")
    save(fit(pix([
        ".......",
        ".WWWww.",
        ".......",
    ], {"W": WOOD["lit"], "w": WOOD["base"]}, line=(80, 46, 30, 255)), 14, 6),
        "decor/twig.png")
    img = blank(10, 3)
    stamp(img, ["..ffff....", ".ffffffff.", "..llllll.."], 0, 0,
          {"f": (255, 255, 255, 230), "l": (180, 226, 250, 170)}, wrap=False)
    save(fit(img, 20, 6), "decor/foam.png")
    img = blank(15, 1)
    for i in range(15):
        img.load()[i, 0] = (240, 250, 255, 210 if 2 <= i < 13 else 100)
    save(fit(img, 30, 3), "decor/streak.png")
    img = blank(3, 2)
    stamp(img, ["ww.", ".ll"], 0, 0, {"w": WHITE, "l": (200, 236, 255, 255)}, wrap=False)
    save(up(img), "decor/glint.png")


def riverleap(save):
    river_surface(save)
    river_banks(save)
    lily_pads(save)
    river_pickups(save)
    river_hazards(save)
    river_decor(save)


# =============================================================== Acorn Storm

FALLEN = [(236, 150, 50, 255), (214, 82, 46, 255), (250, 200, 70, 255)]


def acorn_ground(save):
    rng = random.Random(9300)
    S = 80
    # No dirt patches: on a 160px tile across a 480px screen, anything that
    # distinct repeats three times in a row and the grid shows at once.
    img = grass_tile(9301, S, S, GRASS, tufts=34, flowers=0, patches=3)
    for i, (x, y) in enumerate(scatter(rng, S, S, 10, margin=2)):
        stamp(img, rng.choice([["c"], ["cc"], ["c", "c"]]), x, y, {"c": FALLEN[i % 3]})
    save(up(img), "acorn_storm/clearing.png")

    # Dappled shade drifting through the leaves: flat pools at one alpha.
    D = 112
    img = blank(D, D)
    for _ in range(8):
        wrapped_blob(img, rng.uniform(0, D), rng.uniform(0, D),
                     blob_lobes(rng, rng.uniform(5, 10), 5, 0.6), (14, 64, 44, 60))
    save(up(img), "acorn_storm/canopy_shade.png")

    # The oak canopy along the top: three rows of leaf clumps, the lowest an
    # uneven scalloped edge with a flat shadow under it. Not tiled.
    W, H = 256, 38
    img = blank(W, H)
    px = img.load()
    clumps = []
    for row, (y0, r, step) in enumerate(((3, 6.5, 10), (11, 6.5, 10), (20, 6, 9))):
        x = -rng.uniform(0, step)
        while x < W + r:
            clumps.append((x, y0 + rng.uniform(-1.5, 2 + row * 1.5), r + rng.uniform(-1, 1)))
            x += step + rng.uniform(-2, 2)
    for cx, cy, r in clumps:
        for y in range(int(cy), min(H, int(cy + r + 4))):
            for x in range(max(0, int(cx - r)), min(W, int(cx + r) + 1)):
                if math.hypot(x + 0.5 - cx, y + 0.5 - cy - 2.5) <= r and px[x, y][3] == 0:
                    px[x, y] = (12, 50, 36, 100)
    for cx, cy, r in sorted(clumps, key=lambda c: c[1]):
        for y in range(max(0, int(cy - r) - 1), min(H, int(cy + r) + 2)):
            for x in range(max(0, int(cx - r) - 1), min(W, int(cx + r) + 2)):
                d = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
                if d > r:
                    continue
                if d > r - 1.0:
                    px[x, y] = TREE["line"]
                elif math.hypot(x + 0.5 - cx + 1.5, y + 0.5 - cy + 1.5) > r - 0.4:
                    px[x, y] = TREE["lit"]
                elif math.hypot(x + 0.5 - cx - 1.5, y + 0.5 - cy - 1.8) > r - 0.4:
                    px[x, y] = TREE["dark"]
                else:
                    px[x, y] = TREE["base"]
    for x in range(W):
        for y in range(0, 3):
            px[x, y] = TREE["dark"]
    for x, y in scatter(rng, W, 14, 12, margin=4):
        stamp(img, ["cc", "aa"], x, y + 10, {"c": WOOD["dark"], "a": (232, 168, 84, 255)},
              wrap=False)
    save(up(img), "acorn_storm/canopy.png")


def acorn_items(save):
    acorn = [
        ".........",
        "....s....",
        "..ccccc..",
        ".ckckckc.",
        ".CCCCCCC.",
        "..alaaA..",
        "..aaaAA..",
        "...aAA...",
        ".........",
    ]
    ink = {"c": (138, 86, 50, 255), "C": (98, 58, 36, 255), "k": (180, 122, 72, 255),
           "a": (236, 168, 84, 255), "A": (196, 120, 54, 255), "l": (255, 216, 150, 255),
           "s": (96, 62, 40, 255)}
    save(up(pix(acorn, ink)), "acorn_storm/acorn.png")
    gold = {"c": GOLD["dark"], "C": (170, 104, 24, 255), "k": GOLD["base"],
            "a": GOLD["base"], "A": GOLD["dark"], "l": GOLD["lit"], "s": (150, 96, 40, 255)}
    save(fit(pix(acorn, gold), 20, 20), "acorn_storm/prize.png")
    save(up(pix([
        ".........",
        ".....gg..",
        "....s....",
        "..ooooo..",
        ".olooooO.",
        ".oloooOO.",
        ".ooooOOO.",
        "..oOOOO..",
        ".........",
    ], {"o": (255, 144, 36, 255), "O": (220, 96, 30, 255), "l": (255, 208, 120, 255),
        "g": (100, 190, 70, 255), "s": (110, 70, 40, 255)})), "acorn_storm/sunfruit.png")

    # The two ground marks keep their shapes -- a ring with ticks says
    # "something hard lands here", a filled disc says "catch this".
    S = 17
    c = S / 2.0
    img = blank(S, S)
    px = img.load()
    red, red_lit = (240, 70, 50, 255), (255, 140, 100, 255)
    for y in range(S):
        for x in range(S):
            d = math.hypot(x + 0.5 - c, y + 0.5 - c)
            if 4.6 < d <= 5.6 or 7.2 < d <= 8.2:
                px[x, y] = INK
            elif 5.6 < d <= 7.2:
                px[x, y] = red_lit if (x + 0.5 - c) + (y + 0.5 - c) < -5 else red
    for x, y in ((2, 2), (14, 2), (2, 14), (14, 14)):
        px[x, y] = red
    save(fit(img, 34, 34), "acorn_storm/mark_danger.png")

    img = blank(S, S)
    px = img.load()
    for y in range(S):
        for x in range(S):
            d = math.hypot(x + 0.5 - c, y + 0.5 - c)
            if d <= 6.2:
                px[x, y] = (255, 224, 110, 150)
            elif d <= 7.4:
                px[x, y] = GOLD["lit"] if (x + 0.5 - c) + (y + 0.5 - c) < -4 else GOLD["base"]
            elif d <= 8.4:
                px[x, y] = INK
    save(fit(img, 34, 34), "acorn_storm/mark_good.png")

    rock = part(11, 8, lambda d: d.ellipse([1, 1, 9, 6], fill=255), STONE, hi=1, lo=1)
    save(up(rock), "acorn_storm/rock.png")

    save(up(pix([
        "...........",
        "..r....rr..",
        ".rrr..rllr.",
        ".err..rrlr.",
        "..rrcrrrr..",
        "..rrcrrR...",
        "..R..R.....",
        "...........",
    ], {"r": (206, 116, 58, 255), "R": (156, 82, 44, 255), "l": (236, 166, 100, 255),
        "c": (255, 230, 196, 255), "e": INK})), "acorn_storm/squirrel.png")

    # A flash, tinted in code: a white star with a stepped halo.
    S = 12
    c = S / 2.0
    img = blank(S, S)
    px = img.load()
    for y in range(S):
        for x in range(S):
            dx, dy = x + 0.5 - c, y + 0.5 - c
            d = math.hypot(dx, dy)
            if d < 2.2:
                px[x, y] = WHITE
            elif min(abs(dx), abs(dy)) < 0.8 and d < 5.8:
                px[x, y] = (255, 255, 255, 220)
            elif d < 3.6:
                px[x, y] = (255, 255, 255, 120)
    save(up(img), "acorn_storm/burst.png")


def acorn_storm(save):
    acorn_ground(save)
    acorn_items(save)


# =============================================================== Hush Meadow

def hush_ground(save):
    rng = random.Random(9500)
    S = 88
    save(up(grass_tile(9501, S, S, MEADOW, tufts=38, flowers=10, patches=4,
                       flower_ink=[WHITE, (255, 214, 60, 255), (226, 62, 52, 255),
                                   (130, 160, 255, 255)])), "hush_meadow/meadow.png")

    # Sunlit patches drifting over the meadow -- LIGHT, never dark. The cover
    # under each clump is a dark oval and must be the only dark oval here: a
    # dark cloud shadow drifting past looked exactly like somewhere to hide.
    D = 120
    img = blank(D, D)
    for _ in range(5):
        wrapped_blob(img, rng.uniform(0, D), rng.uniform(0, D),
                     blob_lobes(rng, rng.uniform(7, 12), 5, 0.55), (210, 240, 140, 34))
    save(up(img), "hush_meadow/meadow_shade.png")


def tall_grass(seed, W=14, H=17):
    """A clump of tall grass to hide in: a solid mound with a jagged crown of
    blade tips and a darker row of taller tips behind it. Bold, few shapes --
    the first island clump outlined nine separate blades and was the busiest
    thing on the screen, when it is the thing the player must find at a
    glance."""
    rng = random.Random(seed)

    def crown(peaks, top, valley, inset):
        xs = [inset + (W - 1 - 2 * inset) * i / float(peaks * 2) for i in range(peaks * 2 + 1)]
        pts = [(inset, H - 1)]
        for i, x in enumerate(xs):
            pts.append((x + (rng.uniform(-0.6, 0.6) if i % 2 else 0.0),
                        rng.uniform(top, top + 2) if i % 2 else rng.uniform(valley, valley + 1.5)))
        pts.append((W - 1 - inset, H - 1))
        return lambda d: d.polygon(pts, fill=255)

    back = part(W, H, crown(3, 1, 6, 2), {"base": MEADOW["dark"]}, line=MEADOW["line"])
    front = part(W, H, crown(3, 6, 9, 1),
                 {"base": MEADOW["base"], "lit": MEADOW["lit"], "dark": MEADOW["dark"]},
                 line=MEADOW["line"], hi=1, lo=1)
    img = stack(W, H, back, front)
    px = img.load()
    for x in range(W):
        if px[x, H - 1][3]:
            px[x, H - 1] = MEADOW["line"]
    return img


def hush_items(save):
    for i in range(3):
        save(up(tall_grass(9600 + i)), "hush_meadow/grass_%d.png" % i)

    # The cover disc is tinted in code; this is only its shape.
    img = blank(32, 22)
    px = img.load()
    m = mask_of(32, 22, ellipse(16, 11, 15.8, 10.8))
    for y in range(22):
        for x in range(32):
            if m[y][x]:
                px[x, y] = WHITE
    save(up(img), "hush_meadow/grass_cover.png")

    bird = {"b": (70, 96, 186, 255), "B": (46, 64, 140, 255), "l": (120, 150, 228, 255),
            "c": (236, 232, 220, 255), "o": (255, 156, 40, 255), "e": WHITE}
    frames = ([
        "..........",
        "....oo....",
        "...bbbb...",
        "...ebbe...",
        ".l.bccB.B.",
        "lbbbccBBBB",
        ".bbbccBBB.",
        "...bccB...",
        "....bB....",
        "...bb.B...",
        "..........",
    ], [
        "..........",
        "....oo....",
        "...bbbb...",
        "...ebbe...",
        "...bccB...",
        "..lbccBB..",
        ".lbbccBBB.",
        ".bb.cc.BB.",
        "....bB....",
        "...bb.B...",
        "..........",
    ])
    for i, rows in enumerate(frames):
        save(fit(pix(rows, bird), 20, 22), "hush_meadow/bird_%d.png" % i)

    drop = [
        ".....",
        "..b..",
        ".bwb.",
        ".bbB.",
        ".bBB.",
        "..B..",
        ".....",
    ]
    save(fit(pix(drop, {"b": (100, 196, 250, 255), "B": (44, 132, 220, 255), "w": WHITE},
                 line=(24, 64, 140, 255)), 11, 14), "hush_meadow/dew.png")
    save(fit(pix(drop, {"b": GOLD["base"], "B": GOLD["dark"], "w": WHITE}), 11, 14),
         "hush_meadow/dew_gold.png")

    # A petal on the wind: buttercup yellow.
    save(fit(pix([
        ".....",
        ".yy..",
        ".yYY.",
        "..YY.",
        ".....",
    ], {"y": (255, 220, 70, 255), "Y": (232, 166, 30, 255)}, line=(150, 96, 20, 255)),
        11, 11), "hush_meadow/petal.png")

    # The dew mote: the one cross in the meadow -- it marks a patch with dew in
    # it, and nothing else may share the shape. Unlined; tinted in code.
    img = blank(5, 5)
    stamp(img, ["..w..", "..w..", "wwwww", "..w..", "..w.."], 0, 0, {"w": WHITE}, wrap=False)
    save(fit(img, 11, 11), "hush_meadow/mote.png")

    save(up(pix([
        "....",
        ".sS.",
        ".SS.",
        "....",
    ], {"s": STONE["lit"], "S": STONE["dark"]})), "hush_meadow/pebble.png")

    W, H = 15, 11
    hedge = union(ellipse(4.5, 6.5, 4, 4), ellipse(10, 6, 4.5, 4.5), ellipse(7.5, 4, 3.5, 3),
                  ellipse(7.5, 7.5, 5.5, 3))
    img = cel(mask_of(W, H, lambda x, y: hedge(x, y) and 0 < x < W - 1 and 0 < y < H - 1),
              TREE["base"], TREE["lit"], TREE["dark"], TREE["line"], hi=1, lo=1)
    img.load()[5, 5] = (226, 62, 52, 255)
    img.load()[10, 4] = (226, 62, 52, 255)
    save(up(img), "hush_meadow/hedge.png")

    rock = part(12, 9, lambda d: d.ellipse([1, 1, 10, 7], fill=255), STONE, hi=1, lo=1)
    save(up(rock), "hush_meadow/rock.png")

    # The mark on the bird a press would hit: four white corners on ink.
    img = blank(8, 8)
    stamp(img, ["ww....ww", "w......w", "........", "........", "........", "........",
                "w......w", "ww....ww"], 0, 0, {"w": WHITE}, wrap=False)
    lined = blank(8, 8)
    lp, ip = lined.load(), img.load()
    for y in range(8):
        for x in range(8):
            if ip[x, y][3] == 0 and any(0 <= x + a < 8 and 0 <= y + b < 8 and ip[x + a, y + b][3]
                                        for a, b in N4):
                lp[x, y] = INK
    lined.alpha_composite(img)
    save(fit(lined, 17, 17), "hush_meadow/target.png")


def hawk_art(save):
    """The hawk that hunts the meadow from a minute and a half in.

    Its strike mark is the same symbol as Riverleap's heron dive -- a hot red
    ring lined in ink on both sides, with four reticle ticks, round a dim pool
    -- so a player who has learned one has learned both. Drawn so the red ring
    sits on the hawk's catch radius (42 game px) at scale 1, which is the
    scale the mark tightens to the instant the hawk comes down.
    """
    S = 48
    c = S / 2.0
    img = blank(S, S)
    px = img.load()
    red, red_lit = (240, 70, 50, 255), (255, 140, 100, 255)
    for y in range(S):
        for x in range(S):
            d = math.hypot(x + 0.5 - c, y + 0.5 - c)
            if d <= 17.5:
                px[x, y] = (24, 30, 40, 70)
            elif d <= 18.5 or 20.5 < d <= 21.5:
                px[x, y] = INK
            elif d <= 20.5:
                px[x, y] = red_lit if (x + 0.5 - c) + (y + 0.5 - c) < -14 else red
    for i in range(4):
        a = i * math.pi / 2.0
        for r in (21.5, 22.5):
            for side in (-1, 0, 1):
                x = int(c + math.cos(a) * r + math.sin(a) * side)
                y = int(c + math.sin(a) * r - math.cos(a) * side)
                if 0 <= x < S and 0 <= y < S:
                    px[x, y] = red if side == 0 else INK
    save(up(img), "hush_meadow/hawk_mark.png")

    # Diving, seen from above, nose up (the game rotates it along its dive):
    # wings swept back, a pale belly, a yellow hooked beak.
    save(up(pix([
        "....................",
        ".........yy.........",
        "........hhhh........",
        "........hwwh........",
        "..b.....bccb.....b..",
        ".bbb...bbccbb...bbb.",
        "..bbbbbbbccbbbbbbb..",
        "...bbbbbBccBbbbbb...",
        "....BBBBBccBBBBB....",
        "......BBbccbBB......",
        "........bccb........",
        "........bbbb........",
        ".......bb..bb.......",
        "......bB....Bb......",
        "....................",
    ], {"b": (150, 96, 54, 255), "B": (102, 62, 38, 255), "c": (240, 222, 180, 255),
        "h": (120, 78, 46, 255), "w": (240, 222, 180, 255), "y": (255, 196, 48, 255)})),
        "hush_meadow/hawk.png")

    # Its shadow on the meadow while it circles: flat, one alpha, no outline --
    # a shape on the grass, not a thing in it.
    img = blank(24, 16)
    stamp(img, [
        "........................",
        "...........ss...........",
        "..........ssss..........",
        ".s........ssss........s.",
        ".sss.....ssssss.....sss.",
        "..ssssssssssssssssssss..",
        "...ssssssssssssssssss...",
        ".....ssssssssssssss.....",
        "........ssssssss........",
        "..........ssss..........",
        "..........ssss..........",
        ".........ss..ss.........",
        "........ss....ss........",
        "........................",
    ], 0, 1, {"s": (18, 40, 30, 80)}, wrap=False)
    save(up(img), "hush_meadow/hawk_shadow.png")


def hush_meadow(save):
    hush_ground(save)
    hush_items(save)
    hawk_art(save)


# =============================================================== Riverstrike
#
# "Clean the river": the trash is what you hook, so it is drawn as a pickup --
# bright, outlined in the character ink -- and the fish are what you aim around,
# so they are drawn UNDER the water: muted slate, a navy line, never the ink.

def riverstrike_items(save):
    ink = {"g": (96, 196, 150, 255), "l": (196, 244, 214, 255), "G": (52, 134, 110, 255),
           "c": (226, 62, 52, 255)}
    bottle = [
        "............",
        ".lllllll....",
        ".gggggggggc.",
        ".gggggggggc.",
        ".GGGGGGG....",
        "............",
    ]
    save(fit(pix(bottle, ink), 24, 14), "riverstrike/bottle.png")
    gold = {"g": GOLD["base"], "l": GOLD["lit"], "G": GOLD["dark"], "c": (255, 255, 255, 255)}
    save(fit(pix([
        "............",
        ".lllllll....",
        ".ggwwwggggc.",
        ".ggwwwggggc.",
        ".GGGGGGG....",
        "............",
    ], dict(gold, w=WHITE)), 24, 14), "riverstrike/bottle_gold.png")
    save(fit(pix([
        "........",
        ".srrrrs.",
        ".srwwrs.",
        ".srrrrs.",
        ".sRRRRs.",
        "........",
    ], {"s": (206, 212, 226, 255), "r": (226, 70, 60, 255), "w": WHITE,
        "R": (160, 40, 40, 255)}), 16, 14), "riverstrike/can.png")
    save(fit(pix([
        "...........",
        "..ww...ww..",
        "..w.....w..",
        ".wwwwwwwww.",
        ".wllwwwwwB.",
        ".wlwwwwwBB.",
        ".wwwwwwBBB.",
        "..BBBBBBB..",
        "...........",
    ], {"w": (232, 238, 248, 255), "l": WHITE, "B": (176, 188, 210, 255)}), 22, 18),
        "riverstrike/bag.png")

    # The heavy one: a tyre, two hooks. Loosened, it wears the first hook's
    # rope -- one more to go.
    W, H = 13, 11
    ring = lambda x, y: ellipse(6.5, 5.5, 5.6, 4.6)(x, y) and not ellipse(6.5, 5.5, 2.4, 1.8)(x, y)
    tyre = cel(mask_of(W, H, ring), (70, 70, 84, 255), (130, 132, 150, 255),
               (44, 44, 56, 255), INK, hi=1, lo=1)
    save(fit(tyre, 26, 22), "riverstrike/tyre.png")
    loose = tyre.copy()
    stamp(loose, ["...r.....", "..rr.....", ".rr......"], 2, 1,
          {"r": (240, 196, 80, 255)}, wrap=False)
    save(fit(loose, 26, 22), "riverstrike/tyre_loose.png")

    # Fish, from above, nose right; the game flips them. Two frames of tail.
    fish = {"b": (70, 108, 138, 255), "l": (118, 156, 184, 255), "f": (48, 80, 110, 255),
            "e": (16, 30, 52, 255)}
    frames = ([
        "...............",
        ".t.....fff.....",
        ".tt..llllllll..",
        "..tbbbbbbbbbeb.",
        ".tt..bbbbbbbb..",
        ".t.....fff.....",
        "...............",
    ], [
        "...............",
        "..t....fff.....",
        "..tt.llllllll..",
        "...tbbbbbbbbeb.",
        "..tt.bbbbbbbb..",
        "..t....fff.....",
        "...............",
    ])
    for i, rows in enumerate(frames):
        save(up(pix(rows, dict(fish, t=fish["f"]), line=(18, 40, 70, 255))),
             "riverstrike/fish_%d.png" % i)

    save(fit(pix([
        ".....",
        "..s..",
        "..s..",
        "s.s..",
        "sss..",
        ".....",
    ], {"s": (214, 224, 238, 255)}), 10, 12), "riverstrike/hook.png")
    save(up(pix([
        "..........",
        "........w.",
        ".......w..",
        "......w...",
        ".....w....",
        "....w.....",
        "...w......",
        "..rrw.....",
        "..rrw.....",
        ".ww.......",
        "..........",
    ], {"w": WOOD["base"], "r": (210, 212, 226, 255)})), "riverstrike/rod.png")

    # Where an item has to be now for a throw now to catch it: a small notch.
    save(fit(pix([
        ".......",
        ".wwwww.",
        "..www..",
        "...w...",
        ".......",
    ], {"w": (255, 240, 190, 255)}), 14, 10), "riverstrike/lead_tick.png")

    marks = {
        "mark_trash": [".......", ".w.....", ".ww....", ".www...", ".ww....", ".w.....", "......."],
        "mark_heavy": [".......", "w..w...", "ww.ww..", "wwwwww.", "ww.ww..", "w..w...", "......."],
        "mark_school": [".......", "...w...", "..www..", ".w.w.w.", "w..w..w", ".......", "......."],
    }
    for name, rows in marks.items():
        save(fit(pix(rows, {"w": (255, 236, 160, 255)}), 14, 14), "riverstrike/%s.png" % name)
    save(fit(pix([
        ".......",
        "...b...",
        "..b.b..",
        "...b...",
        ".b...b.",
        "b.b.b.b",
        ".b...b.",
    ], {"b": (190, 232, 255, 255)}, line=(30, 70, 120, 255)), 14, 14), "riverstrike/mark_fish.png")

    # What escaping trash leaves behind: a brown plume, flat, one alpha.
    img = blank(12, 12)
    m = mask_of(12, 12, union(ellipse(6, 6.5, 4.5, 3.5), ellipse(4, 4.5, 2.5, 2.5),
                              ellipse(8, 4, 2.5, 2.2)))
    px = img.load()
    for y in range(12):
        for x in range(12):
            if m[y][x]:
                px[x, y] = (120, 100, 60, 170)
    save(up(img), "riverstrike/plume.png")


def riverstrike_ground(save):
    rng = random.Random(9800)
    # Silt: the river clouding over. Opaque here; the game shows it at one
    # alpha per notch of murk, so a clear river shows none of it.
    S = 80
    img = Image.new("RGBA", (S, S), (108, 98, 62, 255))
    for _ in range(6):
        wrapped_blob(img, rng.uniform(0, S), rng.uniform(0, S),
                     blob_lobes(rng, rng.uniform(5, 9), 4, 0.5), (132, 118, 72, 255))
    for x, y in scatter(rng, S, S, 14):
        stamp(img, ["dd"], x, y, {"d": (86, 78, 50, 255)})
    save(up(img), "riverstrike/silt.png")

    # The banks: a wider grass tile than Riverleap's 32px strip, which would
    # repeat fifteen times across a bank that runs the width of the screen.
    save(up(grass_tile(9801, 96, 24, GRASS, tufts=14, flowers=4, patches=2)),
         "riverstrike/bank_ground.png")

    # The near waterline, read top to bottom: shallows, a line of foam, sand,
    # the grass lip, grass. The far bank uses it flipped. Wavy on its own
    # period, so it tiles sideways.
    W, H = 48, 12
    img = blank(W, H)
    px = img.load()
    shallows = (140, 210, 250, 150)
    for x in range(W):
        t = x / float(W) * math.tau
        lip = int(round(6.0 + 1.0 * math.sin(2.0 * t) + 0.6 * math.sin(3.0 * t + 1.0)))
        for y in range(H):
            if y < lip - 4:
                continue
            elif y < lip - 2:
                px[x, y] = shallows
            elif y == lip - 2:
                px[x, y] = WATER["foam"]
            elif y < lip + 1:
                px[x, y] = SAND["base"] if y < lip else SAND["dark"]
            elif y == lip + 1:
                px[x, y] = GRASS["line"]
            else:
                px[x, y] = GRASS["base"]
    save(up(img), "riverstrike/bank_lip.png")

    # The far bank's trees: a band of rounded canopy, lit on top, lined below.
    W, H = 80, 12
    img = Image.new("RGBA", (W, H), TREE["dark"])
    px = img.load()
    r = 4.2
    clumps = [(x + rng.uniform(-1, 1), 4.0 + rng.uniform(-1, 1)) for x in range(-4, W + 6, 7)]
    clumps += [(x + rng.uniform(-1, 1), 8.5) for x in range(0, W + 6, 8)]
    for cx, cy in sorted(clumps, key=lambda c: c[1]):
        for y in range(H):
            for x in range(W):
                for wx in (cx - W, cx, cx + W):
                    d = math.hypot(x + 0.5 - wx, y + 0.5 - cy)
                    if d > r:
                        continue
                    if d > r - 1.0 and y + 0.5 > cy:
                        px[x, y] = TREE["line"]
                    elif math.hypot(x + 0.5 - wx + 1.2, y + 0.5 - cy + 1.2) > r - 0.4:
                        px[x, y] = TREE["lit"]
                    else:
                        px[x, y] = TREE["base"]
    save(up(img), "riverstrike/far_trees.png")

    # The meter's icon: a drop of clear water. HUD icons are drawn on the fine
    # grid, like the rest of the HUD's 9px icons.
    img = blank(9, 9)
    stamp(img, [
        "....x....",
        "...xbx...",
        "..xbbbx..",
        ".xbwbbbx.",
        ".xbwbbbx.",
        ".xbbbbBx.",
        "..xbbBx..",
        "...xxx...",
        ".........",
    ], 0, 0, {"x": (24, 64, 140, 255), "b": (110, 196, 250, 255), "B": (60, 140, 220, 255),
              "w": WHITE}, wrap=False)
    save(img, "ui/icon_drop.png")


def riverstrike(save):
    riverstrike_items(save)
    riverstrike_ground(save)


def vignette(save):
    """Champion Island has no vignette -- daylight does not darken toward the
    corners -- and in flat colour a vignette can only be a hard ring. Empty."""
    save(blank(480, 270), "ui/vignette.png")


def draw_all(save):
    player(save)
    riverleap(save)
    acorn_storm(save)
    hush_meadow(save)
    riverstrike(save)
    vignette(save)
