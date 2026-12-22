"""What a picture of a window shows, measured: used by scripts/macos12/check.sh on the probe's pictures (2x, with alpha).

look.py lights <png> [<centre pt>]   each traffic light a whole disc, on one line (at that height from the top)
look.py corners <png> [<radius pt>]  nothing square past the window's rounded corners
Prints what it found; exits 1 when something is wrong."""
import sys
from PIL import Image


def window(path):
    im = Image.open(path).convert("RGBA")
    box = im.split()[-1].point(lambda v: 255 if v > 250 else 0).getbbox()
    return im, box


def lights(path, centre=None):
    im, (x0, y0, _, _) = window(path)
    c = im.crop((x0, y0, x0 + 200, y0 + 130)).convert("RGB")
    px = c.load()
    row = sorted(px[x, 8] for x in range(6, 190))
    base = row[len(row) // 2]
    ink = lambda p: sum(abs(p[i] - base[i]) for i in range(3)) > 40
    seen, found = set(), []
    for y in range(4, 126):
        for x in range(8, 190):
            if (x, y) in seen or not ink(px[x, y]):
                continue
            stack, box, n = [(x, y)], [x, y, x, y], 0
            seen.add((x, y))
            while stack:
                u, v = stack.pop()
                n += 1
                box = [min(box[0], u), min(box[1], v), max(box[2], u), max(box[3], v)]
                for q in ((u + 1, v), (u - 1, v), (u, v + 1), (u, v - 1)):
                    if 0 <= q[0] < 200 and 0 <= q[1] < 130 and q not in seen and ink(px[q]):
                        seen.add(q)
                        stack.append(q)
            w, h = box[2] - box[0] + 1, box[3] - box[1] + 1
            if 20 <= w <= 28 and 12 <= h <= 30 and n > 0.6 * w * h:
                found.append((box[0] / 2, box[1] / 2, w / 2, h / 2))
    found.sort()
    ok = len(found) == 3
    for x, y, w, h in found:
        whole = abs(w - h) <= 0.5
        level = centre is None or abs(y + h / 2 - centre) <= 0.75
        ok = ok and whole and level
        print(f"  light at {x:.1f},{y:.1f}: {w:.1f}x{h:.1f} pt, centre {y + h / 2:.2f}{'' if whole else ' CUT'}{'' if level else ' OFF THE LINE'}")
    if len(found) != 3:
        print(f"  {len(found)} lights, not 3")
    return ok


def corners(path, radius=10.0):
    """Along each corner's diagonal, where the window starts: a rounded corner of r starts 0.293 r in."""
    im, (x0, y0, x1, y1) = window(path)
    a = im.split()[-1].load()
    ok = True
    for name, cx, cy, dx, dy in (("top left", x0, y0, 1, 1), ("top right", x1 - 1, y0, -1, 1),
                                 ("bottom left", x0, y1 - 1, 1, -1), ("bottom right", x1 - 1, y1 - 1, -1, -1)):
        i = 0
        while i < 80 and a[cx + dx * i, cy + dy * i] < 250:
            i += 1
        r = i / 2 / 0.293
        good = abs(r - radius) <= 2.5
        ok = ok and good
        print(f"  {name}: radius {r:.1f} pt{'' if good else ' NOT ' + str(radius)}")
    return ok


if __name__ == "__main__":
    what, path = sys.argv[1], sys.argv[2]
    extra = float(sys.argv[3]) if len(sys.argv) > 3 else None
    good = lights(path, extra) if what == "lights" else corners(path, extra or 10.0)
    sys.exit(0 if good else 1)
