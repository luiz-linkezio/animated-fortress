#!/usr/bin/env python3
"""Offline look test: poses the game's own dwarf part sprites. Output is derived from
vanilla art, so prototype/out is never committed. Run: python3 look.py [game_dir]"""
import math, os, sys
from pathlib import Path
from PIL import Image, ImageDraw

GAME = Path(sys.argv[1] if len(sys.argv) > 1 else
            "~/.local/share/Steam/steamapps/common/Dwarf Fortress").expanduser()
IMG = GAME / "data/vanilla/vanilla_creatures_graphics/graphics/images"
PAGES = {"B": "dwarf/dwarf_body", "W": "dwarf/dwarf_wearables", "H": "dwarf/dwarf_hair", "X": "wieldables"}
sheets = {k: Image.open(IMG / f"{v}.png").convert("RGBA") for k, v in PAGES.items()}
S = 32
W, H, OX, OY = 96, 56, 32, 20  # per-dwarf canvas and where its 32x32 tile sits

def cell(page, x, y, w=1):
    return sheets[page].crop((x * S, y * S, (x + w) * S, (y + 1) * S))

# name: (limb, [(page, x, y), ...]) in draw order. "r" is the dwarf's right (screen left).
def dwarf(helm=None, torso=None, legs=False, boots=False, beard=(4, 6), face=4, weapon=None, shield=False):
    p = [("sh_r", [("B", 3, 1)]), ("hand_r", [("B", 2, 1)]), ("leg_r", [("B", 1, 1)]), ("foot_r", [("B", 0, 1)]),
         ("leg_l", [("B", 7, 1)]), ("foot_l", [("B", 8, 1)]), ("torso", [("B", 4, 1)]), ("sh_l", [("B", 5, 1)]),
         ("head", [("B", face, 0)]), ("hand_l", [("B", 6, 1)])]
    add = dict(p)
    if legs:
        add["leg_r"].append(("W", 2, 4)); add["leg_l"].append(("W", 2, 5))
    if boots:
        add["foot_r"].append(("W", 2, 15)); add["foot_l"].append(("W", 2, 14))
    if torso:
        add["torso"].append(("W", *torso))
        if torso == (2, 9):
            add["torso"].insert(1, ("W", 2, 6)); add["sh_r"].append(("W", 2, 7)); add["sh_l"].append(("W", 2, 8))
    add["head"].append(("W", *helm) if helm else ("H", 2, 7))
    add["head"].append(("H", *beard))
    return p, weapon, shield

def shift(dst, img, dx, dy):
    dst.alpha_composite(img, (OX + dx, OY + dy))

def rotate(img, deg, pivot):
    """Nearest-neighbour rotation done at 8x so 1px lines survive (cheap RotSprite)."""
    if not deg:
        return img
    big = img.resize((img.width * 8, img.height * 8), Image.NEAREST)
    big = big.rotate(deg, Image.NEAREST, center=(pivot[0] * 8, pivot[1] * 8))
    return big.resize(img.size, Image.NEAREST)

def hand_centre(part):
    x0, y0, x1, y1 = cell("B", part, 1).getbbox()
    return (x0 + x1) // 2, (y0 + y1) // 2

def draw(spec, pose):
    parts, weapon, shield = spec
    out = Image.new("RGBA", (W, H))
    shift(out, cell("B", 8, 0), pose.get("root", (0, 0))[0], 0)  # shadow stays on the ground
    rx, ry = pose.get("root", (0, 0))
    def offset(name):
        x, y = pose.get(name, (0, 0))
        return (rx + x, y) if name.startswith(("foot", "leg")) else (rx + x, ry + y)
    over = []  # raised weapon goes on top, or the head hides the whole windup
    for name, layers in parts:
        dx, dy = offset(name)
        for page, x, y in layers:
            shift(out, cell(page, x, y), dx, dy)
        if name == "hand_r" and weapon is not None:
            # LARGE_IMAGE: two cells, the right one lines up with the creature tile.
            hx, hy = hand_centre(2)
            big = Image.new("RGBA", (96, 96))
            big.alpha_composite(cell("X", 0, weapon, 2), (0, 32))
            big = rotate(big, pose.get("weapon", 0), (32 + hx, 32 + hy))
            at = (OX + dx - 32, OY + dy - 32)
            blade = Image.new("RGBA", (W, H))
            blade.paste(big, at)
            if pose.get("weapon", 0) < -20:
                over.append(blade)
            else:
                out.alpha_composite(blade)
            if pose.get("smear"):
                fx = Image.new("RGBA", (W, H))
                d = ImageDraw.Draw(fx)
                cx, cy = OX + dx + hx, OY + dy + hy
                for r, a in ((13, 230), (12, 170), (11, 90)):
                    d.arc((cx - r, cy - r, cx + r, cy + r), 165, 268, fill=(255, 250, 225, a * pose["smear"] // 255))
                over.append(fx)
    for layer in over:
        out.alpha_composite(layer)
    if shield:
        dx, dy = offset("hand_l")
        shift(out, cell("X", 7, 24), dx, dy)
    return out

def walk(i):
    """8 frames. Feet step alternately, hips bob, arms counter-swing."""
    t = i / 8 * 2 * math.pi
    s, c = math.sin(t), math.cos(t)
    r = lambda v: int(math.floor(v + .5))
    lift_r, lift_l = max(0, c), max(0, -c)
    bob = -1 if i % 4 in (2, 3) else 0
    pose = {"root": (0, bob),
            "foot_r": (r(-3 * s), -r(3 * lift_r)), "leg_r": (r(-1.5 * s), -r(1.5 * lift_r)),
            "foot_l": (r(3 * s), -r(3 * lift_l)), "leg_l": (r(1.5 * s), -r(1.5 * lift_l)),
            "hand_r": (r(2 * s), -r(abs(s))), "sh_r": (r(s), 0),
            "hand_l": (r(-2 * s), -r(abs(s))), "sh_l": (r(-s), 0),
            "weapon": r(6 * s)}
    if i % 4 in (0, 1):
        pose["head"] = (0, 1 if bob else 0)
    return pose

def pose(root=(0, 0), hand=(0, 0), angle=0, head=(0, 0), off=(0, 0), front=0):
    return {"root": root, "hand_r": hand, "sh_r": (hand[0] // 2, hand[1] // 2), "weapon": angle,
            "head": head, "hand_l": off, "sh_l": (off[0] // 2, off[1] // 2),
            "foot_r": (front, 0), "leg_r": (front // 2, 0)}

# anticipation, hold, smear, impact, hold, recover. Weapon angle: positive is counter-clockwise
# (the head of the weapon points up-left, so negative raises it back over the shoulder).
ATTACK = [pose(), pose((1, 0), (0, -4), -12), pose((2, 0), (0, -7), -24, (1, 0), (-1, 0)),
          pose((2, -1), (0, -9), -32, (1, 0), (-1, 0)), pose((2, -1), (0, -9), -32, (1, 0), (-1, 0)),
          pose((0, -1), (0, -6), -5, front=-1), pose((-3, 1), (-3, 0), 65, (-1, 1), (2, 0), -3),
          pose((-3, 1), (-3, 1), 75, (-1, 1), (2, 0), -3), pose((-3, 1), (-3, 1), 72, (-1, 1), (2, 0), -3),
          pose((-2, 0), (-2, 0), 40, front=-2), pose((-1, 0), (-1, 0), 15), pose()]
ATTACK[6]["smear"], ATTACK[7]["smear"] = 255, 110
DURATION = [3, 1, 1, 1, 3, 1, 1, 1, 3, 1, 1, 4]

def attack(tick):
    return ATTACK[TIMELINE[tick % len(TIMELINE)]]

def shake(tick, side=1):
    """Fallback for any action without its own animation: a light tremble, then a pause."""
    t = tick % 16
    return {"root": (side * (1 if t % 2 else -1), 0) if t < 6 else (0, 0)}

ANIMATIONS = {"walk": lambda tick: walk(tick // 2 % 8), "attack": attack, "mine": attack}

def animate(action, tick):
    """New game actions need no code to be visible: they land on shake()."""
    return ANIMATIONS.get(action, shake)(tick)

CAST = [  # label, action, dwarf
    ("walk", "walk", dwarf(boots=True, torso=(2, 18), beard=(4, 9), face=5)),
    ("walk armed", "walk", dwarf(helm=(2, 0), torso=(2, 9), legs=True, boots=True, weapon=7, shield=True)),
    ("attack", "attack", dwarf(helm=(2, 0), torso=(2, 9), legs=True, boots=True, weapon=7, shield=True)),
    ("mine", "mine", dwarf(boots=True, torso=(2, 18), beard=(4, 3), face=6, weapon=13)),
]
UNKNOWN = dwarf(boots=True, torso=(2, 18), beard=(4, 5), face=7)
TARGET = dwarf(boots=True, torso=(2, 18), beard=(4, 1), face=4)
TIMELINE = [f for f, n in enumerate(DURATION) for _ in range(n)]

def frame(tick):
    img = Image.new("RGBA", (W * (len(CAST) + 1), H + 10), (96, 84, 68, 255))
    d = ImageDraw.Draw(img)
    for n, (label, action, spec) in enumerate(CAST):
        img.alpha_composite(draw(spec, animate(action, tick)), (n * W, 0))
        d.text((n * W + 24, H - 2), label, fill=(230, 225, 210))
    x = len(CAST) * W
    target = draw(TARGET, shake(tick, -1)).transpose(Image.FLIP_LEFT_RIGHT)  # faces the actor
    img.alpha_composite(target, (x - 12, 0))
    img.alpha_composite(draw(UNKNOWN, animate("something-new", tick)), (x + 12, 0))
    d.text((x + 24, H - 2), "unknown", fill=(230, 225, 210))
    return img

if __name__ == "__main__":
    out = Path(__file__).with_name("out"); out.mkdir(exist_ok=True)
    n = math.lcm(16, len(TIMELINE))
    frames = [frame(t).resize((W * (len(CAST) + 1) * 4, (H + 10) * 4), Image.NEAREST) for t in range(n)]
    frames[0].save(out / "look.gif", save_all=True, append_images=frames[1:], duration=60, loop=0)
    strip = Image.new("RGBA", (W * (len(CAST) + 1), (H + 10) * len(DURATION)))
    starts = [TIMELINE.index(i) for i in range(len(DURATION))]
    for row, t in enumerate(starts):
        strip.paste(frame(t), (0, row * (H + 10)))
    strip.resize((strip.width * 3, strip.height * 3), Image.NEAREST).save(out / "strip.png")
    # self-check: the rest pose must reproduce an unmodified composite, and limbs must really move
    rest = draw(CAST[0][2], {})
    assert rest.tobytes() == draw(CAST[0][2], walk(0) | {k: (0, 0) for k in walk(0) if k != "weapon"}).tobytes()
    assert draw(CAST[0][2], walk(2)).tobytes() != rest.tobytes()
    assert animate("not-a-real-action", 1) == shake(1) != animate("walk", 1)
    print("ok", out / "look.gif")
