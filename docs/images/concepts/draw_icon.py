"""AstroHunter's icon, drawn: a star above a dip. Two variants, A (a light curve) and B (a bending field)."""
import math, random
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 4096            # drawn large, then scaled down to 1024 for smooth edges
K = S / 1024

def squircle(size, inset, n=5.0):
    m = Image.new("L", (size, size), 0); d = ImageDraw.Draw(m)
    c = size / 2; r = c - inset; pts = []
    for i in range(720):
        t = 2 * math.pi * i / 720
        x = abs(math.cos(t)) ** (2 / n) * r * (1 if math.cos(t) >= 0 else -1)
        y = abs(math.sin(t)) ** (2 / n) * r * (1 if math.sin(t) >= 0 else -1)
        pts.append((c + x, c + y))
    d.polygon(pts, fill=255); return m

def radial(size, centre, r0, r1, c0, c1):
    im = Image.new("RGB", (size, size), c1); px = im.load()
    step = 8
    d = ImageDraw.Draw(im)
    for y in range(0, size, step):
        for x in range(0, size, step):
            t = min(1, max(0, (math.hypot(x - centre[0], y - centre[1]) - r0) / (r1 - r0)))
            col = tuple(int(c0[i] + (c1[i] - c0[i]) * t) for i in range(3))
            d.rectangle([x, y, x + step, y + step], fill=col)
    return im.filter(ImageFilter.GaussianBlur(step))

def glow(layer, radius):
    return ImageChops.add(layer, layer.filter(ImageFilter.GaussianBlur(radius)))

def star(base, cx, cy, r):
    # A soft halo, the disc with a warm limb, and four fine diffraction spikes.
    halo = Image.new("RGB", base.size, (0, 0, 0)); d = ImageDraw.Draw(halo)
    for i in range(30, 0, -1):
        f = i / 30; rr = r * (1 + 2.6 * f)
        a = int(60 * (1 - f) ** 2)
        d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=(int(a * 0.9), int(a * 0.62), int(a * 0.3)))
    halo = halo.filter(ImageFilter.GaussianBlur(r * 0.35))
    base = ImageChops.add(base, halo)
    spikes = Image.new("RGB", base.size, (0, 0, 0)); d = ImageDraw.Draw(spikes)
    for (dx, dy) in ((1, 0), (0, 1)):
        L = r * 2.25; w = r * 0.05
        for s in (-1, 1):
            tip = (cx + dx * s * L, cy + dy * s * L)
            side = (-dy * w, dx * w)
            d.polygon([(cx + side[0], cy + side[1]), tip, (cx - side[0], cy - side[1])], fill=(255, 226, 170))
    base = ImageChops.add(base, spikes.filter(ImageFilter.GaussianBlur(K * 2.5)))
    disc = Image.new("RGB", base.size, (255, 200, 115)); d = ImageDraw.Draw(disc)
    for i in range(40, 0, -1):
        f = i / 40; rr = r * f
        col = (255, int(250 - 50 * f), int(235 - 120 * f))
        d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=col)
    mask = Image.new("L", base.size, 0); ImageDraw.Draw(mask).ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)
    base.paste(disc, (0, 0), mask.filter(ImageFilter.GaussianBlur(K)))
    return base

def planet(base, cx, cy, r, sky):
    m = Image.new("L", base.size, 0); ImageDraw.Draw(m).ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)
    base.paste(Image.new("RGB", base.size, sky), (0, 0), m.filter(ImageFilter.GaussianBlur(K * 0.8)))
    return base

def curve(points, width, colour, size, blur):
    core = Image.new("RGB", (size, size), (0, 0, 0)); d = ImageDraw.Draw(core)
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        steps = max(1, int(math.hypot(x1 - x0, y1 - y0) / (width * 0.2)))
        for j in range(steps):
            x = x0 + (x1 - x0) * j / steps; y = y0 + (y1 - y0) * j / steps
            d.ellipse([x - width / 2, y - width / 2, x + width / 2, y + width / 2], fill=colour)
    soft = core.filter(ImageFilter.GaussianBlur(blur)).point(lambda v: int(v * 0.55))
    return ImageChops.add(core.filter(ImageFilter.GaussianBlur(K * 0.6)), soft)

def background():
    bg = radial(S, (S / 2, S * 0.4), 0, S * 0.72, (20, 33, 74), (5, 9, 22))
    d = ImageDraw.Draw(bg); rnd = random.Random(7)
    for _ in range(34):
        x, y = rnd.uniform(0.14, 0.86) * S, rnd.uniform(0.12, 0.88) * S
        if abs(x - S / 2) < S * 0.2 and y < S * 0.62: continue
        r = rnd.choice((1.2, 1.6, 2.2)) * K; a = rnd.randint(110, 220)
        d.ellipse([x - r, y - r, x + r, y + r], fill=(a, a, min(255, a + 20)))
    return bg

AMBER = (242, 163, 58)
SKY = (9, 14, 32)

def variant_a():
    """A light curve, flat, with one clean dip under the star; the planet crosses the star's lower half."""
    im = background()
    cx, cy, r = S / 2, S * 0.395, S * 0.105
    im = star(im, cx, cy, r)
    im = planet(im, cx - r * 0.42, cy + r * 0.38, r * 0.3, SKY)
    left, right, base_y, depth, half = S * 0.2, S * 0.8, S * 0.715, S * 0.085, S * 0.13
    pts = []
    for i in range(160):
        x = left + (right - left) * i / 159
        u = (x - cx) / half
        y = base_y + (depth * 0.5 * (1 + math.cos(math.pi * u)) if abs(u) < 1 else 0)
        pts.append((x, y))
    im = ImageChops.add(im, curve(pts, S * 0.016, AMBER, S, S * 0.012))
    return im

def variant_b():
    """A field of lines that bends under the star, deepest nearest to it: a dip in the fabric around a mass."""
    im = background()
    cx, cy, r = S / 2, S * 0.36, S * 0.1
    im = star(im, cx, cy, r)
    im = planet(im, cx - r * 0.42, cy + r * 0.38, r * 0.3, SKY)
    for k in range(5):
        y0 = S * (0.6 + 0.05 * k); depth = S * (0.1 - 0.016 * k); width = S * (0.14 + 0.03 * k)
        fade = 1 - 0.17 * k
        pts = [(x, y0 + depth * math.exp(-((x - cx) / width) ** 2)) for x in [S * 0.19 + S * 0.62 * i / 159 for i in range(160)]]
        col = tuple(int(c * fade) for c in AMBER)
        im = ImageChops.add(im, curve(pts, S * (0.011 - 0.0012 * k), col, S, S * 0.008))
    return im

for name, make in (("A", variant_a), ("B", variant_b)):
    art = make()
    mask = squircle(S, S * 0.098)
    tile = Image.new("RGBA", (S, S), (0, 0, 0, 0)); tile.paste(art, (0, 0), mask)
    # A thin light edge, as macOS tiles have.
    edge = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ring = ImageChops.subtract(mask, squircle(S, S * 0.098 + K * 3)); edge.paste((255, 255, 255, 40), (0, 0), ring)
    tile = Image.alpha_composite(tile, edge)
    tile.resize((1024, 1024), Image.LANCZOS).save(f"/tmp/ahwork/icon/icon-{name}.png")
    print(name, "ok")
