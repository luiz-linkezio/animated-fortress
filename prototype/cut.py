#!/usr/bin/env python3
"""Can the game's finished (flat) sprite be cut into limbs and re-posed, with no layer data?
Compares it against the layered pose from look.py. Writes prototype/out/cut.png."""
from pathlib import Path
from PIL import Image, ImageDraw
import look

# Rest rectangles in the 32x32 tile (numbers only, no art); first match wins, the rest is torso.
BOXES = [("foot_r", (0, 27, 16, 32)), ("foot_l", (16, 27, 32, 32)), ("head", (0, 0, 32, 18)),
         ("hand_r", (0, 18, 11, 27)), ("hand_l", (21, 18, 32, 27)),
         ("leg_r", (11, 24, 16, 27)), ("leg_l", (16, 24, 21, 27))]

def cut(flat, pose):
    """flat: the composite tile as the game would hand it to us (no weapon, shield or shadow)."""
    part = {}
    for y in range(32):
        for x in range(32):
            part[x, y] = next((n for n, (a, b, c, d) in BOXES if a <= x < c and b <= y < d), "torso")
    out = Image.new("RGBA", (look.W, look.H))
    rx, ry = pose.get("root", (0, 0))
    for name in ("hand_r", "leg_r", "foot_r", "leg_l", "foot_l", "torso", "head", "hand_l"):
        piece = Image.new("RGBA", (32, 32))
        for (x, y), n in part.items():
            if n == name:
                piece.putpixel((x, y), flat.getpixel((x, y)))
        dx, dy = pose.get(name, (0, 0))
        dy = dy if name.startswith(("foot", "leg")) else ry + dy
        out.alpha_composite(piece, (look.OX + rx + dx, look.OY + dy))
    return out

def flatten(spec):
    parts = spec[0]
    tile = Image.new("RGBA", (32, 32))
    for _, layers in parts:
        for page, x, y in layers:
            tile.alpha_composite(look.cell(page, x, y))
    return tile

if __name__ == "__main__":
    rows = [("plain", look.PLAIN), ("armed", look.ARMED), ("miner", look.MINER)]
    img = Image.new("RGBA", (64 * 10 + 8, 56 * len(rows)), (96, 84, 68, 255))
    d = ImageDraw.Draw(img)
    for r, (name, spec) in enumerate(rows):
        bare = (spec[0], None, False)
        flat = flatten(spec)
        for i in range(4):
            p = look.walk(i)
            for half, sprite in enumerate((look.draw(bare, p), cut(flat, p))):
                sprite = sprite.copy()
                if half:  # shadow, as in the layered version
                    under = Image.new("RGBA", sprite.size)
                    look.shift(under, look.cell("B", 8, 0), p.get("root", (0, 0))[0], 0)
                    under.alpha_composite(sprite)
                    sprite = under
                img.alpha_composite(sprite.crop((16, 0, 80, 56)), (i * 64 + half * (64 * 5 + 8), r * 56))
    d.line((64 * 4 + 32, 0, 64 * 4 + 32, img.height), fill=(230, 225, 210))
    out = Path(__file__).with_name("out"); out.mkdir(exist_ok=True)
    img.resize((img.width * 5, img.height * 5), Image.NEAREST).save(out / "cut.png")
    # self-check: cutting and not moving anything must give the flat sprite back, pixel for pixel
    rest = cut(flatten(look.PLAIN), {}).crop((look.OX, look.OY, look.OX + 32, look.OY + 32))
    assert rest.tobytes() == flatten(look.PLAIN).tobytes()
    print("ok: left = posed from layers, right = cut from the flat sprite")
