"""What a picture of a window shows, measured: used by scripts/macos12/check.sh on the probe's pictures (2x, with alpha).

look.py lights <png> [<centre pt>]   each traffic light a whole disc, on one line (at that height from the top)
look.py corners <png> [<radius pt>]  nothing square past the window's rounded corners
look.py dialog <png> [<radius pt>]   a dialog's card: text over its buttons, round corners, no light rim in them
look.py same <png> <png>             the two pictures are the same, but for a dither's few levels
Prints what it found; exits 1 when something is wrong."""
import sys
from PIL import Image, ImageChops


def window(path):
    im = Image.open(path).convert("RGBA")
    box = im.split()[-1].point(lambda v: 255 if v > 250 else 0).getbbox()
    if box is None:
        sys.exit("nothing in the picture: a locked or sleeping screen draws no windows")
    return im, box


def lights(path, centre=None):
    im, (x0, y0, _, _) = window(path)
    c = im.crop((x0, y0, x0 + 200, y0 + 130)).convert("RGB")
    px = c.load()
    # The ground just over the lights: a floating sidebar has a darker strip above it. An inactive window's grey discs, as a
    # test copy's are, differ from it by 39 at the least (the Library's).
    above = 8 if centre is None else round(centre * 2) - 16
    row = sorted(px[x, above] for x in range(6, 190))
    base = row[len(row) // 2]
    ink = lambda p: sum(abs(p[i] - base[i]) for i in range(3)) > 24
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


def dialog(path, radius=16.0):
    im, (x0, y0, x1, y1) = window(path)
    px = im.load()
    base = px[(x0 + x1) // 2, y0 + 12][:3]
    ok = corners(path, radius)
    rim = 0
    for cx, cy, dx, dy in ((x0, y0, 1, 1), (x1 - 1, y0, -1, 1), (x0, y1 - 1, 1, -1), (x1 - 1, y1 - 1, -1, -1)):
        rim += sum(1 for j in range(40) for i in range(40)
                   if px[cx + dx * i, cy + dy * j][3] > 200 and sum(abs(px[cx + dx * i, cy + dy * j][k] - base[k]) for k in range(3)) > 150)
    # Rows with ink, above the buttons (the card's last 75 pt).
    rows = sum(1 for y in range(y0 + 20, y1 - 150)
               if any(sum(abs(px[x, y][k] - base[k]) for k in range(3)) > 150 for x in range(x0 + 60, x1 - 60, 2)))
    print(f"  {(x1 - x0) / 2:.0f}x{(y1 - y0) / 2:.0f} pt, {rows / 2:.0f} pt of icon and text, {rim} light pixels in the corners")
    return ok and rim == 0 and rows > 60


def same(path, other):
    a, b = window(path)[0], window(other)[0]
    if a.size != b.size:
        print(f"  {a.size} and {b.size}")
        return False
    apart = ImageChops.difference(a.convert("RGB"), b.convert("RGB")).point(lambda v: 255 if v > 8 else 0).getbbox()
    if apart:
        print(f"  they differ in x {apart[0] / 2:.0f}-{apart[2] / 2:.0f}, y {apart[1] / 2:.0f}-{apart[3] / 2:.0f} pt of the picture")
    return apart is None


if __name__ == "__main__":
    what, path = sys.argv[1], sys.argv[2]
    if what == "same":
        sys.exit(0 if same(path, sys.argv[3]) else 1)
    extra = float(sys.argv[3]) if len(sys.argv) > 3 else None
    good = lights(path, extra) if what == "lights" else dialog(path, extra or 16.0) if what == "dialog" else corners(path, extra or 10.0)
    sys.exit(0 if good else 1)
