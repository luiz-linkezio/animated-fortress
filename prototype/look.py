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

# One step per tile, four strong poses (contact, pass, contact, pass). Right/left are the dwarf's.
def walk(i, stride=3, lift=3):
    contact = i % 2 == 0
    side = -1 if i % 4 in (0, 1) else 1
    if contact:
        return {"foot_r": (side * stride, 0), "leg_r": (side * (stride - 1), 0),
                "foot_l": (-side * stride, 0), "leg_l": (-side * (stride - 1), 0),
                "hand_r": (-side * 2, 0), "sh_r": (-side, 0), "hand_l": (side * 2, 0), "sh_l": (side, 0),
                "weapon": -side * 8}
    up = "l" if side < 0 else "r"
    return {"root": (0, -2), "foot_" + up: (0, -lift), "leg_" + up: (0, -2),
            "hand_r": (0, -1), "hand_l": (0, -1), "head": (0, 1)}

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
DURATION = [3, 1, 1, 1, 3, 1, 1, 1, 3, 1, 1, 1]  # 20ms frames: 0.36s, about the game's attack
TIMELINE = [f for f, n in enumerate(DURATION) for _ in range(n)]
FRAME_MS, LOOP = 20, 80

def attack(age):
    t = age % 40  # one swing, then rest
    return ATTACK[TIMELINE[t]] if t < len(TIMELINE) else {}

def work(age):
    """Generic motion for a known job that has no animation of its own."""
    up = age // 10 % 2
    return {"hand_r": (-1, -3 * up), "hand_l": (1, -3 * (1 - up)), "head": (0, up)}

def shake(age, side=1):
    """Unknown action: tremble once when it starts, never in a loop."""
    return {"root": (side * (1 if age // 2 % 2 else -1), 0)} if age < 12 else {}

ANIMATIONS = {"attack": attack, "mine": attack}
STILL = {"idle", "sleep", "rest"}  # deliberately motionless
WORK = {"craft", "cook", "brew"}   # known jobs, generic motion

def animate(action, age):
    if action in ANIMATIONS:
        return ANIMATIONS[action](age)
    if action in STILL:
        return {}
    return work(age) if action in WORK else shake(age)

PLAIN = dwarf(boots=True, torso=(2, 18), beard=(4, 9), face=5)
ARMED = dwarf(helm=(2, 0), torso=(2, 9), legs=True, boots=True, weapon=7, shield=True)
MINER = dwarf(boots=True, torso=(2, 18), beard=(4, 3), face=6, weapon=13)
OTHER = dwarf(boots=True, torso=(2, 18), beard=(4, 5), face=7)
TARGET = dwarf(boots=True, torso=(2, 18), beard=(4, 1), face=4)

SW, SH, PAD = 8 * S, 3 * 44 + 10, 96

def stamp(img, sprite, x, y):
    img.alpha_composite(sprite, (PAD + x - OX, PAD + y - OY))

def scene(t):
    img = Image.new("RGBA", (SW + 2 * PAD, SH + 2 * PAD), (96, 84, 68, 255))
    d = ImageDraw.Draw(img)
    for gx in range(0, SW + 1, S):
        d.line((PAD + gx, PAD, PAD + gx, PAD + SH), fill=(108, 96, 78))
    for row, ms in enumerate((100, 200)):
        per_tile = ms // FRAME_MS
        dist = t * S // per_tile  # pixels walked; the pose follows distance, not time
        for n, spec in enumerate((PLAIN, ARMED)):
            x = (SW - dist + n * 3 * S) % (SW + S) - S  # art faces west, so walk west
            stamp(img, draw(spec, walk(dist // (S // 2) % 4)), x, row * 44 + 8)
        d.text((PAD + 2, PAD + row * 44), f"walk {ms}ms/tile", fill=(230, 225, 210))
    y = 2 * 44 + 10
    stamp(img, draw(ARMED, animate("attack", t)), 16, y)
    stamp(img, draw(MINER, animate("mine", t)), 72, y)
    stamp(img, draw(OTHER, animate("craft", t)), 124, y)
    stamp(img, draw(TARGET, shake(t, -1)).transpose(Image.FLIP_LEFT_RIGHT), 176, y)
    stamp(img, draw(OTHER, animate("something-new", t)), 204, y)
    for x, label in ((16, "attack"), (72, "mine"), (124, "work"), (186, "unknown")):
        d.text((PAD + x, PAD + SH - 11), label, fill=(230, 225, 210))
    return img.crop((PAD, PAD, PAD + SW, PAD + SH))

def sheet(spec, poses):
    img = Image.new("RGBA", (64 * len(poses), H), (96, 84, 68, 255))
    for n, p in enumerate(poses):
        img.alpha_composite(draw(spec, p).crop((16, 0, 80, H)), (n * 64, 0))
    return img

if __name__ == "__main__":
    out = Path(__file__).with_name("out"); out.mkdir(exist_ok=True)
    frames = []
    for t in range(LOOP):
        small = scene(t)
        both = Image.new("RGBA", (SW * 3, SH * 4), (40, 36, 30, 255))
        both.paste(small.resize((SW * 3, SH * 3), Image.NEAREST), (0, 0))
        both.paste(small, (SW, SH * 3))  # actual size: 4x alone flatters small motions
        frames.append(both)
    frames[0].save(out / "look.gif", save_all=True, append_images=frames[1:], duration=FRAME_MS, loop=0)
    poses = Image.new("RGBA", (256, H * 2))
    for n, spec in enumerate((PLAIN, ARMED)):
        poses.paste(sheet(spec, [walk(i) for i in range(4)]), (0, n * H))
    poses.resize((256 * 8, H * 16), Image.NEAREST).save(out / "walk.png")
    assert walk(0)["foot_r"][0] == -walk(2)["foot_r"][0] and walk(0)["leg_r"][0] == -walk(2)["leg_r"][0]
    assert animate("idle", 0) == {} and animate("sleep", 5) == {}
    assert animate("new-thing", 1) == shake(1) != {} and animate("new-thing", 99) == {}
    assert animate("craft", 10) == work(10)
    assert draw(PLAIN, walk(0)).tobytes() != draw(PLAIN, {}).tobytes()
    print("ok", out / "look.gif")
