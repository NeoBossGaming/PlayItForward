"""The island style: every sprite in the three games, redrawn.

Neo, after the river had been brought in line with the other two games:

    "Actually can you do a big revamp to the artstyle of the game, its
    beautiful but it looks too AI. My artstyle is from the google island games
    so make it similar to that"

What read as "AI" was not any one sprite. It was the method: every large layer
was a noise field cut into zones, every sprite was shaded by a formula, and the
palette was dark and muddy so that nothing could look wrong. Fine, even, and
anonymous -- the look of something nobody decided.

The reference is the 16-bit JRPG look of Google's Doodle Champion Island
Games. This borrows its broad TRAITS, never its sprites, characters or places:

  * BRIGHT, saturated daylight. Grass is green, water is blue, sand is sand.
  * A dark OUTLINE on every object and character, so each one reads as a
    thing someone drew rather than a patch of texture.
  * FLAT cel shading: a base tone, one highlight band on the side the light
    comes from (top-left, everywhere), one shadow band opposite. No gradients,
    no dithering, no noise.
  * Ground that is mostly EMPTY flat colour, with a handful of hand-designed
    marks -- a tuft, a flower, a wave curl -- placed on a jittered grid so
    they are spread evenly without lining up.
  * Chibi characters: a big head, a short body, readable from across a room.

Everything here is drawn by rule or by hand-typed pixel grids. Nothing is
sampled from noise. It runs LAST in make_placeholders.main(), so it overwrites
every file it draws; the earlier functions stay as the record of how each
sprite used to be made.

Sizes are unchanged from the previous art -- the games, their tests and their
hit areas were all tuned against these canvases -- with one deliberate
exception: the player, who is now drawn at the scale she is shown at.
"""

from __future__ import annotations

import math
import random

from PIL import Image

CLEAR = (0, 0, 0, 0)
N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))

# --------------------------------------------------------------------- palette
#
# One palette for all three games, so they read as one place. Every material
# is a base, a lit and a dark tone and its own outline -- a darker shade of
# itself for scenery, the near-black character ink for anything you interact
# with, so a pickup or a hazard always stands out from the ground it is on.

INK = (46, 30, 52, 255)            # characters, pickups, hazards

GRASS = {"base": (104, 196, 76, 255), "lit": (150, 222, 98, 255),
         "dark": (74, 166, 70, 255), "ink": (46, 128, 62, 255),
         "line": (34, 98, 56, 255)}
MEADOW = {"base": (96, 186, 88, 255), "lit": (140, 212, 104, 255),
          "dark": (70, 158, 82, 255), "ink": (44, 122, 72, 255),
          "line": (32, 92, 62, 255)}
WATER = {"base": (58, 156, 226, 255), "lit": (106, 194, 244, 255),
         "deep": (40, 118, 206, 255), "foam": (236, 250, 255, 255),
         "line": (28, 84, 168, 255)}
SAND = {"base": (250, 222, 150, 255), "dark": (226, 182, 112, 255),
        "lit": (255, 240, 194, 255)}
LEAF = {"base": (84, 190, 84, 255), "lit": (150, 226, 104, 255),
        "dark": (48, 146, 74, 255), "line": (24, 86, 58, 255)}
TREE = {"base": (58, 158, 78, 255), "lit": (112, 204, 96, 255),
        "dark": (36, 120, 74, 255), "line": (20, 74, 56, 255)}
WOOD = {"base": (176, 112, 64, 255), "lit": (214, 152, 92, 255),
        "dark": (128, 78, 48, 255)}
STONE = {"base": (164, 168, 186, 255), "lit": (208, 214, 228, 255),
         "dark": (118, 120, 146, 255)}
GOLD = {"base": (255, 204, 64, 255), "lit": (255, 244, 170, 255),
        "dark": (214, 146, 36, 255)}
FLOWERS = [(255, 255, 255, 255), (255, 228, 92, 255), (255, 150, 186, 255)]


# ----------------------------------------------------------------- the kit

def blank(w: int, h: int) -> Image.Image:
    return Image.new("RGBA", (w, h), CLEAR)


def cel(mask, base, lit, dark, line, hi=1, lo=2, outer=True):
    """Fill a boolean mask the island way: three flat tones and a line.

    The light comes from the top-left. A pixel is LIT if stepping `hi` pixels
    toward the light leaves the shape, DARK if stepping `lo` pixels away from
    it does -- which draws a thin highlight crescent and a thicker shadow
    crescent that follow any silhouette, with no gradient anywhere.

    `outer` puts the 1px line just outside the mask (the canvas needs a pixel
    of margin); otherwise the mask's own edge pixels become the line.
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
    """Membership test for an ellipse, sampled at pixel centres."""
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


def scatter(rng, w, h, n, margin=2):
    """`n` points spread over a w x h tile on a jittered grid.

    Random points clump and leave holes, and a regular grid is the pattern the
    eye finds first. One point per cell, placed anywhere inside its cell, is
    how a person dots marks across a field: even, never aligned.
    """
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
    """A flat blob made of overlapping circles, drawn wrapping on a tile.

    This is how the ground gets its few large shapes -- a lighter patch of
    grass, a darker pool -- with a crisp edge someone could have traced,
    rather than a noise contour.
    """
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


def recolour(img, mapping):
    px = img.load()
    for y in range(img.height):
        for x in range(img.width):
            c = px[x, y]
            if c in mapping:
                px[x, y] = mapping[c]
    return img


def mirror(img):
    return img.transpose(Image.FLIP_LEFT_RIGHT)


# ------------------------------------------------------------- pixel grids
#
# Characters are typed as grids of letters and assembled from parts, then
# outlined AFTER assembly: a pixel is line if it touches the outside, or if it
# belongs to a part drawn over another (an arm over the shirt, the skirt over
# the legs). That one rule gives the inner lines a hand-drawn sprite has
# without drawing any of them.

class Rig:
    def __init__(self, w, h, ink, line=INK):
        self.w, self.h, self.ink, self.line = w, h, ink, line
        self.c = [[None] * w for _ in range(h)]
        self.z = [[-1] * w for _ in range(h)]
        self.lined = {}

    def put(self, rows, ox, oy, z, lined=True):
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
                    continue
                z = self.z[y][x]
                edge = ch == "x"
                for a, b in N4:
                    X, Y = x + a, y + b
                    if not (0 <= X < self.w and 0 <= Y < self.h) or self.c[Y][X] is None:
                        edge = True
                    elif self.lined.get(z) and self.z[Y][X] < z:
                        edge = True
                px[x, y] = self.line if edge else self.ink[ch]
        return img


def grid_sprite(rows, ink, line=INK):
    w = max(len(r) for r in rows)
    return Rig(w, len(rows), ink, line).put([r.ljust(w, ".") for r in rows], 0, 0, 0).render()


# ================================================================== the girl
#
# Neo's own design, kept exactly: long brown hair with a fringe, a pink top, a
# red neckerchief, a gold medal on her chest, a blue pleated skirt and brown
# shoes. What changes is the drawing -- a chibi build with a big head, an
# outline, and flat light-and-shadow -- and the scale: she was a 32x32 sprite
# blown up 1.5x, so her pixels were half again the size of everyone else's.
# Now one texel is one game pixel, like every other sprite in the project.

GIRL_INK = {
    "h": (130, 78, 44, 255), "H": (184, 120, 64, 255), "j": (92, 52, 34, 255),
    "f": (255, 222, 186, 255), "F": (236, 180, 146, 255),
    "e": (44, 34, 64, 255), "w": (255, 255, 255, 255), "m": (200, 88, 92, 255),
    "k": (255, 160, 160, 255),
    "p": (252, 138, 180, 255), "P": (218, 96, 148, 255), "q": (255, 190, 216, 255),
    "r": (232, 58, 66, 255), "R": (172, 34, 52, 255),
    "g": (255, 204, 64, 255), "G": (210, 144, 36, 255), "y": (255, 244, 170, 255),
    "b": (72, 112, 232, 255), "B": (46, 72, 176, 255), "c": (124, 166, 252, 255),
    "o": (250, 250, 252, 255), "O": (206, 210, 226, 255),
    "n": (136, 84, 52, 255), "N": (96, 58, 40, 255),
}
GIRL_W, GIRL_H = 24, 40
GIRL_SOLE = 39          # bottom row of the shoes when she stands

HEAD_DOWN = [
    ".......hhhhhhhhhh.......",
    ".....hhhhHHHHhhhhhh.....",
    "....hhhHHHhhhhhhhhhh....",
    "...hhhHHhhhhhhhhhhhhh...",
    "...hhHhhhhhhhhhhhhhhh...",
    "..hhhhhhhhhhhhhhhhhhhh..",
    "..hhhhhhjhhhhhhjhhhhhh..",
    "..hhhhhjfjhhhhjffjhhhh..",
    "..hhhhjfffjhhjffffjhhh..",
    "..hhhfffffffffffffffhh..",
    "..hhhffwefffffffwefFhh..",
    "..hhhffeefffffffeeFFhh..",
    "..hhhffeefffffffeeFFhh..",
    "..hhhfkkffffffffkkFhhh..",
    "..hhhhfffffmmffffFhhhh..",
    "...hhhhFfffffffFFhhhh...",
    "....hhhhFFFFFFFhhhhh....",
]
HAIR_DOWN = [            # the long hair, seen falling behind her shoulders
    "..hhhh............hhhh..",
    "..hhhh............hhhj..",
    "..hhhh............hhhj..",
    "..hhhh............hhhj..",
    "..hhhh............hhhj..",
    "..hhhh............jhhj..",
    "...hhj............jhh...",
    "...hj..............jh...",
]
TORSO_DOWN = [           # neckerchief, and the medal she won
    "..rrrrrrrr..",
    "pqrRRrrRRrPp",
    "pqppRggRppPp",
    "pqppgyggpPPp",
    "pqppgggGpPPp",
    "ppppGggGPPPp",
    ".ppppGGPPPP.",
]
SKIRT = [
    "..cbbbbbbbbbbb..",
    ".ccbbBbbBbbBbbb.",
    ".cbbbBbbBbbBbbb.",
    "cbbbbBbbBbbBbbbb",
    "BBBBBBBBBBBBBBBB",
]
ARM_NEAR = ["ppp", "pqp", "fff", "fff", "fff"]
ARM_FAR = ["PPP", "PPP", "fFF", "fFF", "FFF"]

HEAD_UP = [
    ".......hhhhhhhhhh.......",
    ".....hhhhHHHHhhhhhh.....",
    "....hhhHHHhhhhhhhhhh....",
    "...hhhHHhhhhhhhhhhhhh...",
    "...hhHhhhhhhhhhhhhhhh...",
    "..hhhhhhhhhhhhhhhhhhhh..",
    "..hhhhhhhhhhhhhhhhhhjh..",
    "..hhhhhhhhhhhhhhhhhhjh..",
    "..hhhhhhhhhhhhhhhhhjhh..",
    "..hhhhhhhhhhhhhhhhhjhh..",
    "..hhhhhhhhhhhhhhhhhhjh..",
    "..hhhhhhhhhhhhhhhhhhjh..",
    "..hhhhhhhhhhhhhhhhhjhh..",
    "..hhhhhhhhhhhhhhhhhjhh..",
    "..hhhhhhhhhhhhhhhhjjhh..",
    "...hhhhhhhhhhhhhhhjhh...",
    "....hhhhhhhhhhhhhhhh....",
]
HAIR_UP = [              # from behind, the hair falls OVER her back
    "....hhhhhhhhhhhjhh....",
    ".....hhhhhhhhhhjh.....",
    "......hhhhhhhhjh......",
    "......hhhhhhhhjh......",
    ".......hhhhhhjh.......",
    ".......hhjhhjhj.......",
]
TORSO_UP = [
    "..rrrrrrrr..",
    "pqrrrrrrrrPp",
    "pqppppppppPp",
    "pqpppppppPPp",
    "pqpppppppPPp",
    "pppppppPPPPp",
    ".pppppPPPPP.",
]

HEAD_LEFT = [
    ".......hhhhhhhhhh.......",
    ".....hhhHHHHhhhhhhh.....",
    "....hhHHHhhhhhhhhhhh....",
    "...hhHHhhhhhhhhhhhhhh...",
    "..hhHhhhhhhhhhhhhhhhhh..",
    "..hhhhhhhhhhhhhhhhhhhh..",
    ".hhhhhhhhhhhhhhhhhhhhh..",
    ".hhjhhhhjhhhhhhhhhhhhh..",
    ".hjffjfffjhhhhhhhhhhhh..",
    ".fffffffffhhhhhhhhhhhh..",
    ".fffwefffffhhhhhhhhhhh..",
    "ffffeeffffjfhhhhhhhhhh..",
    ".fffeefffjFfhhhhhhhhhh..",
    ".ffkkffffjFhhhhhhhhhhh..",
    "..mffffffFhhhhhhhhhhhh..",
    "...ffFFFFhhhhhhhhhhhh...",
    ".....FFFhhhhhhhhhhhh....",
]
HAIR_LEFT = [            # down her back, which is on the right
    "..........hhhhhhhj..",
    "..........hhhhhhhj..",
    "...........hhhhhhj..",
    "...........hhhhhj...",
    "...........hhhhhj...",
    "............hhhj....",
    "............hjhj....",
]
TORSO_LEFT = [
    "..rrrrrrp...",
    ".rrRrrrppp..",
    "rRRpppppPPp.",
    "ygppppppPPp.",
    "ggppppppPPp.",
    "GGpppppPPPp.",
    ".pppppPPPP..",
]
SKIRT_LEFT = [
    "..cbbbbbbbbbb...",
    ".ccbBbbBbbBbbb..",
    ".cbbBbbBbbBbbbb.",
    "cbbbBbbBbbBbbbbb",
    "BBBBBBBBBBBBBBBB",
]
ARM_SIDE = ["ppp", "pPP", "ffF", "ffF", "fff"]


def _leg(rig, x, top, sole, z, far=False, toe=0, lined=True):
    """One leg from under the hem to the sole; `toe` points the shoe."""
    skin, sock, shoe = ("F", "O", "N") if far else ("f", "o", "n")
    for y in range(top, sole - 2):
        rig.put([skin * 4], x, y, z, lined)
    rig.put([sock * 4], x, sole - 2, z, lined)
    for y in (sole - 1, sole):
        rig.put([shoe * (4 + abs(toe))], x - (abs(toe) if toe < 0 else 0), y, z, lined)


def girl(view, bob=0, legs=((0, 0), (0, 0)), arms=(0, 0), lift=0, flare=0, squash=0):
    """One frame. `legs` is (dx, sole lift) per leg, `arms` a dy per arm,
    `bob` moves the upper body, `lift` the whole figure, `flare` lifts the hem
    and `squash` sinks the body into the legs."""
    rig = Rig(GIRL_W, GIRL_H, GIRL_INK)
    sole = GIRL_SOLE - lift
    top = 8 + bob + squash - lift
    if view == "down":
        hair, head, torso, skirt, tx, sx = HAIR_DOWN, HEAD_DOWN, TORSO_DOWN, SKIRT, 6, 4
    elif view == "up":
        hair, head, torso, skirt, tx, sx = HAIR_UP, HEAD_UP, TORSO_UP, SKIRT, 6, 4
    else:
        hair, head, torso, skirt, tx, sx = HAIR_LEFT, HEAD_LEFT, TORSO_LEFT, SKIRT_LEFT, 6, 4
    torso_y = top + 16
    skirt_y = torso_y + 6 - (1 if squash else 0)
    hem = skirt_y + 4
    (d0, s0), (d1, s1) = legs
    if view == "left":
        _leg(rig, 10 + d1, hem - 1, sole - s1, 0, far=True, toe=-1)
        _leg(rig, 9 + d0, hem - 1, sole - s0, 1, toe=-1)
    else:
        _leg(rig, 7 - d0, hem - 1, sole - s0, 0, lined=False)
        _leg(rig, 13 + d1, hem - 1, sole - s1, 0, lined=False)
    if view == "down":
        rig.put(hair, 0, top + 13, 2)
    if flare:
        skirt = [skirt[0]] + [r[0] * flare + r + r[-1] * flare for r in skirt[1:]]
        sx -= flare
    rig.put(skirt, sx, skirt_y, 3)
    rig.put(torso, tx, torso_y, 4)
    if view == "left":
        rig.put(hair, 1, top + 14, 5)
        rig.put(ARM_SIDE, 10 + arms[0], torso_y + 1 + arms[1], 7)
    else:
        near, far = (ARM_FAR, ARM_NEAR) if view == "up" else (ARM_NEAR, ARM_FAR)
        rig.put(near, 3, torso_y + 1 + arms[0], 7)
        rig.put(far, 18, torso_y + 1 + arms[1], 7)
    if view == "up":
        rig.put(hair, 1, top + 16, 8)
    rig.put(head, 0, top, 9)
    return rig.render()


def player(save):
    """Idle, a four-frame walk and a three-frame jump, for each facing.

    Right is the left set mirrored: Neo's original two side sets were drawn
    separately and never quite matched, which is why the old jump had to be
    mirrored in code. Drawn once, they cannot disagree.
    """
    for view in ("down", "up", "left"):
        side = view == "left"
        frames = {"idle": [girl(view)]}
        if side:
            steps = [dict(legs=((-2, 0), (2, 1)), arms=(-1, 0)), dict(bob=-1),
                     dict(legs=((2, 1), (-2, 0)), arms=(1, 0)), dict(bob=-1)]
        else:
            steps = [dict(legs=((0, 0), (0, 2)), arms=(1, -1)), dict(bob=-1),
                     dict(legs=((0, 2), (0, 0)), arms=(-1, 1)), dict(bob=-1)]
        frames["walk"] = [girl(view, **kw) for kw in steps]
        # crouch, airborne (lifted clear of the cell floor, hem up, feet
        # tucked), land (deepest fold, widest stance)
        frames["jump"] = [
            girl(view, squash=2, legs=((0, 0), (0, 0)) if side else ((1, 0), (1, 0))),
            girl(view, lift=3, flare=1,
                 legs=((-2, 2), (2, 3)) if side else ((1, 2), (1, 2)),
                 arms=(0, -2) if side else (-2, -2)),
            girl(view, squash=3, flare=1,
                 legs=((-1, 0), (1, 0)) if side else ((2, 0), (2, 0))),
        ]
        names = [view, "right"] if side else [view]
        for name in names:
            flip = name == "right"
            for kind, imgs in frames.items():
                for i, img in enumerate(imgs):
                    img = mirror(img) if flip else img
                    if kind == "idle":
                        save(img, f"player/idle_{name}.png")
                    else:
                        save(img, f"player/{kind}_{name}_{i}.png")

    # Her shadow: one flat oval at the size it is drawn, under her feet.
    img = blank(20, 8)
    m = mask_of(20, 8, ellipse(10, 4, 10, 4))
    px = img.load()
    for y in range(8):
        for x in range(20):
            if m[y][x]:
                px[x, y] = (24, 40, 56, 120)
    save(img, "ui/shadow_small.png")


# ================================================================ parts kit
#
# For sprites built from shapes rather than typed: each part is a polygon or
# ellipse mask, cel-filled and outlined on its own, then stacked back to
# front. A part drawn over another keeps its outline, which is exactly the
# inner line a hand-drawn sprite has where a wing crosses a body.

def shape_mask(w, h, draw):
    from PIL import ImageDraw
    m = Image.new("L", (w, h), 0)
    draw(ImageDraw.Draw(m))
    px = m.load()
    return [[px[x, y] > 0 for x in range(w)] for y in range(h)]


def part(w, h, draw, tones, line=INK, hi=1, lo=2):
    return cel(shape_mask(w, h, draw), tones["base"], tones.get("lit"),
               tones.get("dark"), line, hi=hi, lo=lo)


def stack(w, h, *layers):
    img = blank(w, h)
    for layer in layers:
        img.alpha_composite(layer)
    return img


# ================================================================ Riverleap

WAVES = [[".ff.", "f..f"], ["lll"], [".fff.", "f...f"], ["ll.ll"],
         [".ff..", "f..ff"], [".lll.", "l...l"]]
TUFTS = [["d.d", ".d."], ["d.d.d", ".d.d."], ["l..", "d.d", ".d."],
         [".l.l", "d.d.", ".d.."]]
SPRIGS = [["y"], ["w.w", ".y."]]


def grass_tile(seed, W, H, tones, tufts=18, flowers=5, patches=3, flower_ink=None):
    """Flat grass: one base, a few lighter patches, tufts and flowers.

    The tufts are what make it grass and the empty base is what makes it
    calm. Champion Island's fields are mostly a single green with a mark every
    so often -- the opposite of the speckle this replaced.
    """
    rng = random.Random(seed)
    img = Image.new("RGBA", (W, H), tones["base"])
    patch = tuple(int(a * 0.7 + b * 0.3) for a, b in zip(tones["base"], tones["lit"]))
    for _ in range(patches):
        size = rng.uniform(7, 12)
        wrapped_blob(img, rng.uniform(0, W), rng.uniform(0, H),
                     blob_lobes(rng, size, 3, 0.6), patch)
    ink = {"d": tones["ink"], "l": tones["lit"]}
    for x, y in scatter(rng, W, H, tufts):
        stamp(img, rng.choice(TUFTS), x, y, ink)
    fl = flower_ink or FLOWERS
    for x, y in scatter(rng, W, H, flowers, margin=3):
        petal = rng.choice(fl)
        stamp(img, rng.choice(SPRIGS), x, y,
              {"w": petal, "y": (255, 226, 80, 255) if petal != fl[1] else (255, 255, 255, 255)})
    return img


def river_surface(save):
    rng = random.Random(9100)
    S = 192
    img = Image.new("RGBA", (S, S), WATER["base"])
    mid = tuple((a + b) // 2 for a, b in zip(WATER["base"], WATER["lit"]))
    for _ in range(3):
        wrapped_blob(img, rng.uniform(0, S), rng.uniform(0, S),
                     blob_lobes(rng, rng.uniform(7, 11), 3, 0.4), mid)
    ink = {"l": WATER["lit"], "f": WATER["foam"]}
    for i, (x, y) in enumerate(scatter(rng, S, S, 36)):
        stamp(img, WAVES[i % len(WAVES)], x, y, ink)
    save(img, "shared/water.png")

    # Depth: a few big flat pools of deeper blue at one alpha, on a 256 tile
    # against the surface's 192 -- the two-period rule, kept.
    D = 256
    img = blank(D, D)
    for _ in range(5):
        wrapped_blob(img, rng.uniform(0, D), rng.uniform(0, D),
                     blob_lobes(rng, rng.uniform(16, 26), 5, 0.5),
                     (24, 84, 176, 48))
    save(img, "shared/water_depth.png")

    # Sun sparkle: short white dashes fixed in place, each off, half or full
    # in a frame -- nothing translates between frames.
    G = 128
    dashes = [(x, y, rng.randrange(2, 5), rng.uniform(0, math.tau))
              for x, y in scatter(rng, G, G, 26)]
    for frame in range(4):
        img = blank(G, G)
        px = img.load()
        phase = frame / 4.0 * math.tau
        for x, y, length, offset in dashes:
            pulse = 0.5 + 0.5 * math.sin(phase + offset)
            a = 255 if pulse > 0.75 else (150 if pulse > 0.45 else 0)
            for i in range(length if a else 0):
                px[(x + i) % G, y] = (255, 255, 255, a)
        save(img, "shared/water_glints_%d.png" % frame)

    img = blank(32, 32)
    px = img.load()
    for rx, ry, a in ((14, 9, 210), (9, 5, 120)):
        m = mask_of(32, 32, ellipse(16, 16, rx, ry))
        for y in range(32):
            for x in range(32):
                if m[y][x] and not all(0 <= x + p < 32 and 0 <= y + q < 32 and m[y + q][x + p]
                                       for p, q in N4):
                    px[x, y] = (214, 242, 255, a)
    save(img, "shared/ripple.png")


def river_banks(save):
    save(grass_tile(9200, 32, 128, GRASS, tufts=10, flowers=3, patches=2),
         "village/ground_0.png")

    # The waterline, read left to right: grass, its darker lip, a strip of
    # sand, a line of white foam, a band of bright shallows. A wavy edge
    # whose period is the tile's, so it tiles.
    EW, EH = 24, 96
    img = blank(EW, EH)
    px = img.load()
    shallows = (150, 220, 250, 150)
    for y in range(EH):
        t = y / float(EH) * math.tau
        lip = int(round(9.0 + 2.0 * math.sin(2.0 * t) + 1.0 * math.sin(3.0 * t + 1.0)))
        sand = 3 + (1 if math.sin(5.0 * t) > 0.3 else 0)
        for x in range(EW):
            if x < lip:
                px[x, y] = GRASS["base"]
            elif x == lip:
                px[x, y] = GRASS["line"]
            elif x <= lip + sand:
                px[x, y] = SAND["dark"] if x == lip + sand else SAND["base"]
            elif x == lip + sand + 1:
                px[x, y] = WATER["foam"]
            elif x <= lip + sand + 4:
                px[x, y] = shallows
    rng = random.Random(9250)
    ink = {"d": GRASS["ink"], "l": GRASS["lit"]}
    for y in range(6, EH, 24):
        stamp(img, rng.choice(TUFTS[:2]), rng.randrange(0, 3), y + rng.randrange(6), ink)
    save(img, "shared/bank_edge.png")

    # The forest beyond the banks: rows of rounded canopy, each lit on its top
    # left and lined underneath, overlapping like fish scales. Opaque, and
    # tiled vertically on a 32px period.
    TW, TH = 24, 32
    img = Image.new("RGBA", (TW, TH), TREE["dark"])
    px = img.load()
    r = 7.0
    centres = [(4, 3), (16, 3), (10, 11), (22, 11), (-2, 11), (4, 19), (16, 19),
               (10, 27), (22, 27), (-2, 27)]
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
                if d > r - 1.0 and y + 0.5 > cy - 2:
                    px[x, y] = TREE["line"]
                elif math.hypot(x + 0.5 - cx + 2.0, y + 0.5 - cy + 2.0) > r - 0.5:
                    px[x, y] = TREE["lit"] if y + 0.5 < cy else TREE["base"]
                elif math.hypot(x + 0.5 - cx - 2.0, y + 0.5 - cy - 2.5) > r - 0.5:
                    px[x, y] = TREE["dark"]
                else:
                    px[x, y] = TREE["base"]
    save(img, "village/treeline.png")

    # A bank tree, seen from above: a puffy crown of five or six clumps, each
    # outlined, lit top-left, with a few leaf-clump arcs inside and a flat
    # shadow cast down-right.
    TW = 40
    lobes = [ellipse(20, 19, 11, 11), ellipse(12, 15, 8, 8), ellipse(28, 14, 8, 8),
             ellipse(13, 25, 8, 7), ellipse(27, 26, 8, 7), ellipse(20, 9, 7, 6)]
    crown = union(*lobes)
    shadow = mask_of(TW, TW, lambda x, y: crown(x - 3, y - 3) and not crown(x, y))
    img = blank(TW, TW)
    px = img.load()
    for y in range(TW):
        for x in range(TW):
            if shadow[y][x]:
                px[x, y] = (20, 60, 44, 110)
    img.alpha_composite(cel(mask_of(TW, TW, crown), TREE["base"], TREE["lit"],
                            TREE["dark"], TREE["line"], hi=2, lo=3))
    ink = {"d": TREE["dark"], "l": TREE["lit"]}
    for rows, x, y in (([".d.d", "d.d."], 22, 20), (["d..d", ".dd."], 12, 22),
                       (["l..l", ".ll."], 11, 11), (["d..d", ".dd."], 26, 12)):
        stamp(img, rows, x, y, ink, wrap=False)
    save(img, "village/tree.png")

    reed = {"g": (96, 184, 76, 255), "G": (60, 134, 66, 255),
            "t": (184, 110, 62, 255), "T": (136, 76, 46, 255),
            "u": (224, 156, 100, 255)}
    rig = Rig(16, 40, reed, line=(40, 58, 40, 255))
    rig.put(["ggG"] * 30, 3, 10, 0)
    rig.put(["ggG"] * 24, 9, 16, 0)
    rig.put(["g"] * 4, 4, 0, 0)
    rig.put(["g"] * 4, 10, 6, 0)
    head = ["tut", "tuT", "tuT", "ttT", "ttT", "ttT", "ttT", "tTT"]
    rig.put(["." + r + "." for r in head], 2, 3, 2)
    rig.put(["." + r + "." for r in head], 8, 9, 2)
    rig.put(["...gg", "..ggG", ".ggG.", "ggG..", "gG...", "gG..."], 4, 30, 1)
    save(rig.render(), "decor/reed.png")


def lily_pads(save):
    """Cartoon lily pads -- Neo: "the pads look weird ... it looks kinda too
    realistic for this game."

    The old pad had radial veins, a rim highlight that breathed and a fixed
    specular glint: a rendering of a leaf. This is a drawing of one. A flat
    green oval with a notch, an outline, one light crescent top-left, one
    shadow crescent bottom-right and a cartoon shine. Same 64x52 canvas and
    the same footprint, so every landing rule is unchanged.
    """
    W, H = 64, 52
    CX, CY, RX = 32.0, 26.0, 29.0

    def pad_mask(ry, shrink=1.0):
        rx, ry = RX * shrink, ry * shrink

        def inside(x, y):
            dx, dy = (x + 0.5 - CX) / rx, (y + 0.5 - CY) / ry
            if dx * dx + dy * dy > 1.0:
                return False
            ang = math.atan2(dy, dx)
            return not (abs(ang) < 0.22 and dx > 0.05)        # the notch
        return mask_of(W, H, inside)

    def shine(img, ry, shrink=1.0, colour=(222, 250, 190, 255)):
        px = img.load()
        for ang in (-2.55, -2.45, -2.35, -2.25):
            x = int(CX + math.cos(ang) * RX * shrink * 0.62)
            y = int(CY + math.sin(ang) * ry * shrink * 0.55)
            px[x, y] = colour
            px[x, y + 1] = colour
        dot_x = int(CX + math.cos(-1.95) * RX * shrink * 0.62)
        dot_y = int(CY + math.sin(-1.95) * ry * shrink * 0.55)
        px[dot_x, dot_y] = colour

    for f in range(4):
        ry = 20.0 + math.sin(f / 4.0 * math.tau)
        img = cel(pad_mask(ry), LEAF["base"], LEAF["lit"], LEAF["dark"],
                  LEAF["line"], hi=2, lo=4)
        shine(img, ry)
        save(img, "wind_leaf/leaf_%d.png" % f)

    for f in range(3):
        t = (f + 1) / 3.0

        def sunk(c):
            mix = 0.5 * t
            return tuple(int(c[i] * (1 - mix) + WATER["deep"][i] * mix)
                         for i in range(3)) + (int(255 * (1.0 - 0.4 * t)),)
        img = cel(pad_mask(20.0, 1.0 - 0.4 * t), sunk(LEAF["base"]),
                  sunk(LEAF["lit"]), sunk(LEAF["dark"]), sunk(LEAF["line"]),
                  hi=2, lo=4)
        save(img, "wind_leaf/leaf_sink_%d.png" % f)


def river_pickups(save):
    chime = {"w": WOOD["base"], "W": WOOD["lit"], "v": WOOD["dark"],
             "s": (222, 234, 246, 255), "S": (164, 182, 206, 255),
             "y": (255, 222, 96, 255), "c": (120, 80, 56, 255)}
    rig = Rig(32, 32, chime)
    rig.put(["cc"] * 4, 15, 0, 0)
    rig.put(["WWWWWWWWWWWWWWWWWWWWWW", "wwwwwwwwwwwwwwwwwwwwwv",
             "wwwwwwwwwwwwwwwwwwwwvv", "vvvvvvvvvvvvvvvvvvvvvv"], 5, 3, 2)
    for i, x in enumerate((7, 14, 21)):
        n = 11 + 3 * i
        rig.put(["sSS"] * n + ["yyy", "yyy"], x, 7, 1)
    save(rig.render(), "wind_leaf/chime.png")

    # The golden chime: a gold medallion with four long rays and four short.
    S = 52
    c = S / 2.0

    def burst(d):
        for i in range(8):
            ang = i * math.pi / 4.0
            reach = 23 if i % 2 == 0 else 15
            w = 3.2 if i % 2 == 0 else 2.4
            tip = (c + math.cos(ang) * reach, c + math.sin(ang) * reach)
            left = (c + math.cos(ang + 1.57) * w, c + math.sin(ang + 1.57) * w)
            right = (c + math.cos(ang - 1.57) * w, c + math.sin(ang - 1.57) * w)
            d.polygon([left, tip, right], fill=255)

    rays = part(S, S, burst, {"base": (255, 236, 150, 255), "lit": (255, 252, 222, 255)},
                line=(222, 150, 40, 255))
    disc = part(S, S, lambda d: d.ellipse([c - 11, c - 11, c + 10, c + 10], fill=255),
                GOLD, line=INK, hi=2, lo=3)
    img = stack(S, S, rays, disc)
    px = img.load()
    for x, y in ((21, 20), (22, 19), (23, 19), (20, 21), (20, 22)):
        px[x, y] = (255, 255, 255, 255)
    save(img, "wind_leaf/chime_gold.png")


def river_hazards(save):
    # The hornet: striped, big-eyed, wings out. Still a hornet -- yellow and
    # black is the one colour pair every player already reads as "don't".
    W, H = 26, 20
    wings = part(W, H, lambda d: (d.ellipse([1, 2, 10, 9], fill=255),
                                  d.ellipse([15, 2, 24, 9], fill=255)),
                 {"base": (232, 248, 255, 200), "lit": (255, 255, 255, 230)},
                 line=(110, 150, 190, 255))
    body = part(W, H, lambda d: d.ellipse([7, 6, 18, 17], fill=255),
                {"base": (255, 206, 52, 255), "lit": (255, 236, 140, 255),
                 "dark": (226, 150, 30, 255)}, hi=1, lo=2)
    head = part(W, H, lambda d: d.ellipse([9, 1, 16, 7], fill=255),
                {"base": (70, 52, 70, 255)}, line=INK)
    img = stack(W, H, wings, body, head)
    px = img.load()
    for y in (10, 13):
        for x in range(8, 18):
            if px[x, y][3] and px[x, y] != INK:
                px[x, y] = (52, 38, 56, 255)
    for x, y in ((11, 3), (14, 3)):
        px[x, y] = (255, 255, 255, 255)
    px[12, 18] = INK
    px[13, 18] = INK
    px[11, 0] = INK
    px[14, 0] = INK
    save(img, "wind_leaf/hornet.png")

    # The heron, from above, wings spread, legs trailing.
    W, H = 28, 34
    heron = {"base": (150, 178, 214, 255), "lit": (200, 220, 244, 255),
             "dark": (104, 128, 174, 255)}
    wing = part(W, H, lambda d: (d.polygon([(13, 12), (1, 9), (0, 14), (4, 20), (13, 20)], fill=255),
                                 d.polygon([(14, 12), (26, 9), (27, 14), (23, 20), (14, 20)], fill=255)),
                {"base": (118, 146, 192, 255), "lit": (176, 200, 232, 255),
                 "dark": (84, 104, 150, 255)})
    body = part(W, H, lambda d: d.ellipse([9, 9, 18, 26], fill=255), heron, hi=1, lo=2)
    neck = part(W, H, lambda d: d.ellipse([10, 3, 17, 11], fill=255),
                {"base": (236, 242, 250, 255), "dark": (190, 204, 224, 255)})
    legs = part(W, H, lambda d: (d.rectangle([11, 25, 12, 31], fill=255),
                                 d.rectangle([15, 25, 16, 31], fill=255)),
                {"base": (255, 170, 60, 255)})
    img = stack(W, H, legs, wing, body, neck)
    px = img.load()
    for y in range(0, 3):
        px[13, y] = (255, 176, 56, 255)
        px[14, y] = (230, 130, 40, 255)
    px[12, 6] = INK
    px[15, 6] = INK
    save(img, "wind_leaf/heron.png")

    # Where the heron will strike: a bold red ring with four ticks, lined both
    # sides, round a dim pool. Hazard red, so it is never mistaken for a pad.
    S = 40
    c = S / 2.0
    img = blank(S, S)
    px = img.load()
    red, red_lit = (255, 86, 60, 255), (255, 150, 110, 255)
    for y in range(S):
        for x in range(S):
            d = math.hypot(x + 0.5 - c, y + 0.5 - c)
            if d <= 12.5:
                px[x, y] = (26, 40, 70, 90)
            elif d <= 13.5 or 17.5 < d <= 18.5:
                px[x, y] = INK
            elif d <= 17.5:
                px[x, y] = red_lit if (x + 0.5 - c) + (y + 0.5 - c) < -12 else red
    for ang in range(4):
        a = ang * math.pi / 2.0
        for r in (18.5, 19.5):
            for side in (-1, 0, 1):
                x = int(c + math.cos(a) * r + math.sin(a) * side * 1.5)
                y = int(c + math.sin(a) * r - math.cos(a) * side * 1.5)
                if 0 <= x < S and 0 <= y < S:
                    px[x, y] = red if r < 19 and side == 0 else INK
    save(img, "wind_leaf/dive_shadow.png")


def river_decor(save):
    x = INK
    fly = {"x": x, "a": (130, 180, 220, 230), "w": (232, 248, 255, 190),
           "c": (64, 214, 232, 255), "C": (30, 150, 196, 255)}
    img = blank(16, 10)
    stamp(img, [
        ".....aa..aa.....",
        "....awwaawwa....",
        ".xx..awwawwa....",
        "xccxxxxxxxxxxx..",
        "xcCccccccccccCx.",
        ".xxxxxxxxxxxxx..",
        ".....awwawwa....",
        "....awwaawwa....",
        ".....aa..aa.....",
    ], 0, 0, fly, wrap=False)
    save(img, "decor/dragonfly.png")

    leaf = {"x": (120, 64, 30, 255), "l": (255, 214, 96, 255),
            "g": (244, 158, 54, 255), "G": (206, 106, 40, 255)}
    img = blank(10, 8)
    stamp(img, [
        "..xxxx....",
        ".xlllgxx..",
        "xlgggggGx.",
        "xgxxxxxxxx",
        "xggggGGGx.",
        ".xGGGGxx..",
        "..xxxx....",
    ], 0, 0, leaf, wrap=False)
    save(img, "decor/driftleaf.png")

    twig = {"x": (84, 50, 34, 255), "W": WOOD["lit"], "w": WOOD["base"]}
    img = blank(14, 6)
    stamp(img, [
        "........xxx...",
        "xxxxxxxxxWWx..",
        "xWWWWWWWWWwwxx",
        "xwwwwwwwwwwwwx",
        ".xxxxxxxxxxxx.",
    ], 0, 0, twig, wrap=False)
    save(img, "decor/twig.png")

    foam = {"f": (255, 255, 255, 230), "l": (190, 232, 252, 170)}
    img = blank(20, 6)
    stamp(img, [
        "......ffff..........",
        "..fffffffffff..ff...",
        ".ffffffffffffffff...",
        "..llllllllllllll....",
        ".....llll...........",
    ], 0, 0, foam, wrap=False)
    save(img, "decor/foam.png")

    img = blank(30, 3)
    px = img.load()
    for i in range(30):
        px[i, 1] = (240, 250, 255, 210 if 5 <= i < 25 else 100)
    save(img, "decor/streak.png")

    img = blank(6, 4)
    stamp(img, ["......", ".lwwl.", "..ll..", "......"], 0, 0,
          {"w": (255, 255, 255, 255), "l": (200, 236, 255, 255)}, wrap=False)
    save(img, "decor/glint.png")


def riverleap(save):
    river_surface(save)
    river_banks(save)
    lily_pads(save)
    river_pickups(save)
    river_hazards(save)
    river_decor(save)



# =============================================================== Acorn Storm

FALLEN = [(244, 158, 54, 255), (232, 96, 56, 255), (255, 206, 80, 255)]


def acorn_ground(save):
    rng = random.Random(9300)
    S = 160
    # No dirt patches: on a 160px tile across a 480px screen, anything that
    # distinct repeats three times in a row and the grid shows at once.
    img = grass_tile(9301, S, S, GRASS, tufts=30, flowers=0, patches=4)
    # Fallen leaves -- a little autumn under the oaks.
    for i, (x, y) in enumerate(scatter(rng, S, S, 14, margin=4)):
        c = FALLEN[i % len(FALLEN)]
        stamp(img, rng.choice([["cc", ".c"], [".c", "cc"], ["cc"]]), x, y, {"c": c})
    save(img, "acorn_storm/clearing.png")

    # Dappled shade drifting through the leaves: flat pools at one alpha.
    D = 224
    img = blank(D, D)
    for _ in range(9):
        wrapped_blob(img, rng.uniform(0, D), rng.uniform(0, D),
                     blob_lobes(rng, rng.uniform(10, 20), 5, 0.6), (18, 72, 50, 54))
    save(img, "acorn_storm/canopy_shade.png")

    # The canopy along the top: rows of rounded leaf clumps, the lowest row
    # hanging in an uneven scalloped edge with a flat shadow under it. 512
    # wide and not tiled, so no repeat for the eye to find.
    W, H = 512, 76
    img = blank(W, H)
    px = img.load()
    clumps = []
    for row, (y0, r, step) in enumerate(((6, 12, 18), (22, 12, 19), (40, 11, 17))):
        x = -rng.uniform(0, step)
        while x < W + r:
            clumps.append((x, y0 + rng.uniform(-3, 4 + row * 3), r + rng.uniform(-2, 2)))
            x += step + rng.uniform(-3, 3)
    for cx, cy, r in clumps:              # the shadow they throw
        for y in range(int(cy), min(H, int(cy + r + 7))):
            for x in range(max(0, int(cx - r)), min(W, int(cx + r) + 1)):
                if math.hypot(x + 0.5 - cx, y + 0.5 - cy - 5) <= r and px[x, y][3] == 0:
                    px[x, y] = (16, 56, 40, 90)
    for cx, cy, r in sorted(clumps, key=lambda c: c[1]):
        for y in range(max(0, int(cy - r) - 1), min(H, int(cy + r) + 2)):
            for x in range(max(0, int(cx - r) - 1), min(W, int(cx + r) + 2)):
                d = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
                if d > r:
                    continue
                if d > r - 1.0:
                    px[x, y] = TREE["line"]
                elif math.hypot(x + 0.5 - cx + 2.5, y + 0.5 - cy + 2.5) > r - 0.5:
                    px[x, y] = TREE["lit"]
                elif math.hypot(x + 0.5 - cx - 2.5, y + 0.5 - cy - 3.0) > r - 0.5:
                    px[x, y] = TREE["dark"]
                else:
                    px[x, y] = TREE["base"]
    for x in range(W):                    # solid above the first row
        for y in range(0, 6):
            if px[x, y][3] == 0 or px[x, y] == TREE["line"]:
                px[x, y] = TREE["dark"]
    # A few acorns hanging in the leaves, so it is obviously an oak.
    acorn_small = {"c": WOOD["dark"], "a": (232, 168, 84, 255), "x": INK}
    for x, y in scatter(rng, W, 30, 9, margin=10):
        stamp(img, [".xx.", "xccx", "xaax", ".xx."], x, y + 18, acorn_small, wrap=False)
    save(img, "acorn_storm/canopy.png")


ACORN_INK = {"c": (140, 88, 52, 255), "C": (100, 60, 38, 255), "k": (180, 122, 72, 255),
             "a": (236, 170, 86, 255), "A": (198, 124, 56, 255), "l": (255, 214, 140, 255),
             "s": (96, 62, 40, 255), "w": (255, 255, 255, 255)}


def acorn_items(save):
    acorn = [
        "........xx........",
        "........sx........",
        "....xxxxsxxxx.....",
        "...xkckckckcCx....",
        "..xkckckckckcCx...",
        "..xccccccccCCCx...",
        "..xxxxxxxxxxxxx...",
        "...xalaaaaaaAx....",
        "...xlwaaaaaaAx....",
        "...xlaaaaaaAAx....",
        "...xaaaaaaaAAx....",
        "....xaaaaaAAx.....",
        "....xaaaaAAAx.....",
        ".....xaaAAAx......",
        "......xxAAx.......",
        "........xx........",
    ]
    img = blank(18, 18)
    stamp(img, acorn, 0, 1, dict(ACORN_INK, x=INK), wrap=False)
    save(img, "acorn_storm/acorn.png")

    fruit = {"o": (255, 150, 40, 255), "O": (226, 102, 32, 255), "l": (255, 206, 110, 255),
             "w": (255, 255, 255, 255), "g": (110, 200, 80, 255), "G": (60, 140, 64, 255),
             "s": (120, 76, 44, 255), "x": INK}
    sunfruit = [
        ".........xxx......",
        "........xsxggx....",
        ".....xxxxsgggGx...",
        "....xooooxxxxx....",
        "...xowloooooOx....",
        "..xolwooooooOOx...",
        "..xoloooooooOOx...",
        "..xooooooooOOOx...",
        "..xooooooooOOOx...",
        "..xoooooooOOOOx...",
        "...xoooooOOOOx....",
        "....xOOOOOOOx.....",
        ".....xxxxxxx......",
    ]
    img = blank(18, 18)
    stamp(img, sunfruit, 0, 2, fruit, wrap=False)
    save(img, "acorn_storm/sunfruit.png")

    gold = {"c": GOLD["dark"], "C": (176, 112, 30, 255), "k": GOLD["base"],
            "a": GOLD["base"], "A": GOLD["dark"], "l": GOLD["lit"],
            "s": (150, 96, 40, 255), "w": (255, 255, 255, 255), "x": INK}
    img = blank(20, 20)
    stamp(img, acorn, 1, 2, gold, wrap=False)
    save(img, "acorn_storm/prize.png")

    # The two ground marks keep their shapes -- a ring with four ticks says
    # "something hard is landing here", a filled disc says "catch this" --
    # and gain the outline everything else has.
    S = 34
    c = S / 2.0
    img = blank(S, S)
    px = img.load()
    red, red_lit = (255, 86, 60, 255), (255, 150, 110, 255)
    for y in range(S):
        for x in range(S):
            d = math.hypot(x + 0.5 - c, y + 0.5 - c)
            if 10.0 < d <= 11.0 or 14.0 < d <= 15.0:
                px[x, y] = INK
            elif 11.0 < d <= 14.0:
                px[x, y] = red_lit if (x + 0.5 - c) + (y + 0.5 - c) < -10 else red
    for ang in range(4):
        a = ang * math.pi / 2.0 + math.pi / 4.0
        for r in (15.0, 16.0):
            for side in (-1, 0, 1):
                x = int(c + math.cos(a) * r + math.sin(a) * side)
                y = int(c + math.sin(a) * r - math.cos(a) * side)
                if 0 <= x < S and 0 <= y < S:
                    px[x, y] = red if (r < 15.5 and side == 0) else INK
    save(img, "acorn_storm/mark_danger.png")

    img = blank(S, S)
    px = img.load()
    for y in range(S):
        for x in range(S):
            d = math.hypot(x + 0.5 - c, y + 0.5 - c)
            if d <= 13.0:
                px[x, y] = (255, 224, 110, 150)
            elif d <= 15.0:
                px[x, y] = (255, 236, 150, 255) if (x + 0.5 - c) + (y + 0.5 - c) < -8 else GOLD["base"]
            elif d <= 16.0:
                px[x, y] = INK
    save(img, "acorn_storm/mark_good.png")

    img = blank(22, 16)
    img.alpha_composite(part(22, 16, lambda d: d.ellipse([1, 2, 20, 14], fill=255),
                             STONE, hi=2, lo=3))
    stamp(img, ["d..", ".dd"], 12, 8, {"d": STONE["dark"]}, wrap=False)
    save(img, "acorn_storm/rock.png")

    squirrel = {"r": (214, 124, 64, 255), "R": (168, 88, 48, 255), "l": (240, 170, 104, 255),
                "c": (255, 232, 200, 255), "e": INK, "x": INK}
    img = blank(16, 14)
    stamp(img, [
        ".........xxx....",
        "..xx....xrrrx...",
        ".xrrx..xrlllrx..",
        ".xrlrx.xrrRRrx..",
        "..xrlrxxrrrRRx..",
        "..xrrRRxxxrRx...",
        "...xrRRrexrcx...",
        "...xrrrrrrrcx...",
        "....xrrrrRrcx...",
        "....xrrRRRRx....",
        ".....xRxxRx.....",
        ".....xx..xx.....",
    ], 0, 1, squirrel, wrap=False)
    save(img, "acorn_storm/squirrel.png")

    # A flash, tinted in code: a white star with a stepped halo.
    S = 24
    c = S / 2.0
    img = blank(S, S)
    px = img.load()
    for y in range(S):
        for x in range(S):
            dx, dy = x + 0.5 - c, y + 0.5 - c
            d = math.hypot(dx, dy)
            star = min(abs(dx), abs(dy)) < 1.6 and d < 11.5
            diag = abs(abs(dx) - abs(dy)) < 1.2 and d < 8.0
            if d < 4.5:
                px[x, y] = (255, 255, 255, 255)
            elif star or diag:
                px[x, y] = (255, 255, 255, 220)
            elif d < 7.0:
                px[x, y] = (255, 255, 255, 120)
    save(img, "acorn_storm/burst.png")


def acorn_storm(save):
    acorn_ground(save)
    acorn_items(save)


# =============================================================== Hush Meadow

def hush_ground(save):
    rng = random.Random(9500)
    S = 176
    img = grass_tile(9501, S, S, MEADOW, tufts=34, flowers=12, patches=5,
                     flower_ink=[(255, 255, 255, 255), (255, 228, 92, 255),
                                 (255, 150, 186, 255), (196, 170, 255, 255)])
    save(img, "hush_meadow/meadow.png")

    # Sunlit patches drifting over the meadow -- LIGHT, never dark. The cover
    # under each clump is a dark oval, and that is the one dark oval the
    # meadow may have: a dark cloud shadow drifting past looked exactly like
    # somewhere to hide.
    D = 240
    img = blank(D, D)
    for _ in range(5):
        wrapped_blob(img, rng.uniform(0, D), rng.uniform(0, D),
                     blob_lobes(rng, rng.uniform(14, 24), 5, 0.55), (214, 246, 150, 34))
    save(img, "hush_meadow/meadow_shade.png")


def tall_grass(seed, W=28, H=34):
    """A clump of tall grass to hide in.

    One solid mound with a jagged crown of blade tips, a darker row of taller
    tips behind it, and a few blade strokes inside -- the way a 16-bit tuft is
    drawn. The first try outlined nine separate blades and turned into a
    thicket of lines (a mean run of 2px, the busiest thing on screen) when this
    is the thing the player must find at a glance.
    """
    rng = random.Random(seed)

    def crown(peaks, top, valley, inset):
        """A polygon whose top edge zigzags through `peaks` blade tips."""
        xs = [inset + (W - 1 - 2 * inset) * i / float(peaks * 2) for i in range(peaks * 2 + 1)]
        pts = [(inset, H - 1)]
        for i, x in enumerate(xs):
            if i % 2:
                pts.append((x + rng.uniform(-1.2, 1.2), rng.uniform(top, top + 5)))
            else:
                pts.append((x, rng.uniform(valley, valley + 3)))
        pts.append((W - 1 - inset, H - 1))
        return lambda d: d.polygon(pts, fill=255)

    back = part(W, H, crown(3, 3, 13, 3), {"base": MEADOW["dark"]},
                line=MEADOW["line"])
    front = part(W, H, crown(4, 11, 17, 1),
                 {"base": MEADOW["base"], "lit": MEADOW["lit"], "dark": MEADOW["dark"]},
                 line=MEADOW["line"], hi=1, lo=3)
    img = stack(W, H, back, front)
    px = img.load()
    for x in range(W):                      # a flat line of ground at the root
        if px[x, H - 1][3]:
            px[x, H - 1] = MEADOW["line"]
    return img


def hush_items(save):
    for i in range(3):
        save(tall_grass(9600 + i), "hush_meadow/grass_%d.png" % i)

    # The cover disc is tinted in code; this is only its shape -- a crisp
    # oval, where the old one dissolved into a dithered edge.
    img = blank(64, 44)
    px = img.load()
    m = mask_of(64, 44, ellipse(32, 22, 31.5, 21.5))
    for y in range(44):
        for x in range(64):
            if m[y][x]:
                px[x, y] = (255, 255, 255, 255)
    save(img, "hush_meadow/grass_cover.png")

    bird = {"b": (92, 116, 196, 255), "B": (64, 82, 156, 255), "l": (140, 166, 232, 255),
            "c": (240, 236, 226, 255), "o": (255, 164, 56, 255), "e": INK,
            "w": (255, 255, 255, 255), "x": INK}
    up = [
        ".........oo.........",
        "........xoox........",
        ".......xbbbbx.......",
        "......xblbbbBx......",
        "......xbewbebx......",
        "......xbbbbbBx......",
        "...xx.xbcccbBx.xx...",
        "..xllxxbccccBxxBBx..",
        ".xlbbbxbccccBxbbBBx.",
        "xlbbbbxbccccBxbbbBBx",
        "xbbbbbxbcccBBxbbbbBx",
        "xbbbBxxbbbbBBxxbBBBx",
        ".xbBx.xbbbbBBx.xBBx.",
        "..xx..xbbbbBBx..xx..",
        "......xbbbbBBx......",
        ".......xbbBBx.......",
        "......xbbxxBBx......",
        ".....xbbx..xBBx.....",
        ".....xxx....xxx.....",
    ]
    down = [
        ".........oo.........",
        "........xoox........",
        ".......xbbbbx.......",
        "......xblbbbBx......",
        "......xbewbebx......",
        "......xbbbbbBx......",
        "......xbcccbBx......",
        ".....xxbccccBxx.....",
        "....xlbbccccBbBx....",
        "...xlbbxccccBxbBx...",
        "..xlbbbxcccBBxbbBx..",
        ".xlbbbxxbbbbBxxbbBx.",
        ".xbbbx.xbbbbBx.xbBx.",
        "xbbbx..xbbbbBx..xBBx",
        "xxxx...xbbbbBx...xxx",
        ".......xbbBBx.......",
        "......xbbxxBBx......",
        ".....xbbx..xBBx.....",
        ".....xxx....xxx.....",
    ]
    for i, rows in enumerate((up, down)):
        img = blank(20, 22)
        stamp(img, rows, 0, 2, bird, wrap=False)
        save(img, "hush_meadow/bird_%d.png" % i)

    drop = [
        ".....x.....",
        "....xbx....",
        "....xbx....",
        "...xbbbx...",
        "...xbbbx...",
        "..xbwbbbx..",
        ".xbwlbbbBx.",
        ".xbllbbbBx.",
        ".xbbbbbBBx.",
        ".xbbbbBBBx.",
        "..xbBBBBx..",
        "...xxxxx...",
    ]
    save_drop = lambda ink, rel: (lambda img: (stamp(img, drop, 0, 1, ink, wrap=False), save(img, rel)))(blank(11, 14))
    save_drop({"b": (120, 206, 250, 255), "B": (64, 150, 226, 255), "l": (200, 240, 255, 255),
               "w": (255, 255, 255, 255), "x": (30, 70, 140, 255)}, "hush_meadow/dew.png")
    save_drop({"b": GOLD["base"], "B": GOLD["dark"], "l": GOLD["lit"],
               "w": (255, 255, 255, 255), "x": INK}, "hush_meadow/dew_gold.png")

    img = blank(11, 11)
    stamp(img, [
        "...........",
        "....xxx....",
        "...xpppx...",
        "..xplppPx..",
        "..xpppPPx..",
        "...xpPPx...",
        "....xPx....",
        ".....x.....",
    ], 0, 1, {"p": (255, 170, 204, 255), "P": (232, 118, 164, 255),
              "l": (255, 224, 236, 255), "x": (172, 70, 112, 255)}, wrap=False)
    save(img, "hush_meadow/petal.png")

    # The dew mote: the one cross in the meadow -- it marks a patch with dew
    # in it, and nothing else may share the shape.
    img = blank(11, 11)
    stamp(img, [
        ".....w.....",
        ".....w.....",
        ".....w.....",
        "....lwl....",
        "...lwwwl...",
        "wwwwwwwwwww",
        "...lwwwl...",
        "....lwl....",
        ".....w.....",
        ".....w.....",
        ".....w.....",
    ], 0, 0, {"w": (255, 255, 255, 255), "l": (255, 255, 255, 150)}, wrap=False)
    save(img, "hush_meadow/mote.png")

    img = blank(7, 6)
    stamp(img, [
        ".xxxx..",
        "xlssSx.",
        "xssSSSx",
        "xsSSSSx",
        ".xxxxx.",
    ], 0, 0, {"s": STONE["base"], "S": STONE["dark"], "l": STONE["lit"], "x": INK},
        wrap=False)
    save(img, "hush_meadow/pebble.png")

    W, H = 30, 22
    hedge = union(ellipse(9, 13, 8, 8), ellipse(20, 12, 9, 9), ellipse(15, 8, 7, 6),
                  ellipse(15, 15, 11, 6))
    img = cel(mask_of(W, H, lambda x, y: hedge(x, y) and y < H - 1),
              TREE["base"], TREE["lit"], TREE["dark"], TREE["line"], hi=2, lo=3)
    stamp(img, ["d..d", ".dd."], 17, 13, {"d": TREE["dark"]}, wrap=False)
    stamp(img, ["l.l", ".l."], 8, 8, {"l": TREE["lit"]}, wrap=False)
    for x, y in ((11, 11), (21, 9)):
        img.load()[x, y] = (255, 120, 150, 255)
    save(img, "hush_meadow/hedge.png")

    img = blank(24, 18)
    img.alpha_composite(part(24, 18, lambda d: d.ellipse([1, 3, 22, 16], fill=255),
                             STONE, hi=2, lo=3))
    stamp(img, ["d..", ".dd"], 13, 10, {"d": STONE["dark"]}, wrap=False)
    save(img, "hush_meadow/rock.png")


def hush_meadow(save):
    hush_ground(save)
    hush_items(save)


def vignette(save):
    """Champion Island has no vignette -- daylight does not darken toward the
    corners -- and in flat colour a vignette can only be a hard ring, which
    read as a frame drawn round the field. Left in the HUD, empty."""
    save(blank(480, 270), "ui/vignette.png")


def draw_all(save):
    player(save)
    riverleap(save)
    acorn_storm(save)
    hush_meadow(save)
    vignette(save)
