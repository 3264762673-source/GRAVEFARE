"""Deterministic local texture generator for the V2 monastery hall (V2-HALLFIX).

Run from the project root with the project venv:
    .venv/bin/python assets/v2_hall/source/gen_textures.py
Writes tileable PNGs into assets/v2_hall/textures/. No network, no external sources; every
texture comes from seeded numpy noise, so reruns reproduce the same bytes.
"""
import os

import numpy as np
from PIL import Image

OUT = os.path.join(os.path.dirname(__file__), "..", "textures")


def fnoise(n, beta, rng, m=None):
    """Tileable fractal noise in [0, 1] (spectral synthesis, periodic by construction)."""
    m = m or n
    w = rng.standard_normal((m, n))
    fy = np.fft.fftfreq(m)[:, None]
    fx = np.fft.fftfreq(n)[None, :]
    f = np.sqrt(fx * fx + fy * fy)
    f[0, 0] = 1.0
    out = np.real(np.fft.ifft2(np.fft.fft2(w) / f ** beta))
    out -= out.min()
    return out / max(out.max(), 1e-6)


def normal_from_height(h, strength):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * strength
    n = np.stack([-dx, dy, np.ones_like(h)], -1)  # OpenGL (Y+) convention
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return ((n * 0.5 + 0.5) * 255).astype(np.uint8)


def save(arr, name):
    arr = np.asarray(arr)
    if arr.dtype != np.uint8:
        arr = (np.clip(arr, 0, 1) * 255).astype(np.uint8)
    Image.fromarray(arr).save(os.path.join(OUT, name), optimize=True)


def masonry(n, size_m, rows, widths, rng, joint_m, bevel_m, warp_m):
    """Running-bond slab layout on a torus. Returns slab id, distance to joint (m)."""
    px = size_m / n
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float64)
    wx = (fnoise(n, 1.6, rng) - 0.5) * 2 * warp_m / px
    wy = (fnoise(n, 1.6, rng) - 0.5) * 2 * warp_m / px
    x = (xx + wx) * px % size_m
    y = (yy + wy) * px % size_m
    heights = np.array(rows, float)
    heights *= size_m / heights.sum()
    edges_y = np.concatenate([[0], np.cumsum(heights)])
    ids = np.zeros((n, n), int)
    dist = np.full((n, n), 9.0)
    sid = 0
    for r in range(len(heights)):
        band = (y >= edges_y[r]) & (y < edges_y[r + 1])
        dyr = np.minimum(y - edges_y[r], edges_y[r + 1] - y)
        ws = rng.uniform(widths[0], widths[1], 64)
        cum = np.cumsum(ws)
        k = int(np.searchsorted(cum, size_m)) + 1
        ws = ws[:k] * size_m / cum[k - 1]
        ex = np.concatenate([[0], np.cumsum(ws)])
        off = rng.uniform(0, size_m)
        xr = (x - off) % size_m
        idx = np.clip(np.searchsorted(ex, xr, side="right") - 1, 0, k - 1)
        dxr = np.minimum(xr - ex[idx], ex[idx + 1] - xr)
        ids = np.where(band, sid + idx, ids)
        dist = np.where(band, np.minimum(dxr, dyr), dist)
        sid += k
    return ids, dist, sid


def stone(n, size_m, rows, widths, seed, base, spread, joint_m, bevel_m, warp_m):
    rng = np.random.default_rng(seed)
    ids, dist, count = masonry(n, size_m, rows, widths, rng, joint_m, bevel_m, warp_m)
    tone = rng.uniform(-spread, spread, count)
    hue = rng.uniform(-0.02, 0.02, count)
    broad = fnoise(n, 1.9, rng)
    fine = fnoise(n, 0.9, rng)
    pits = fnoise(n, 0.5, rng)
    lum = base + tone[ids] + (broad - 0.5) * 0.08 + (fine - 0.5) * 0.06
    joint = dist < joint_m * 0.5
    edge = np.clip((dist - joint_m * 0.5) / bevel_m, 0, 1)
    lum = lum * (0.82 + 0.18 * edge)
    lum = np.where(joint, base * 0.45 + (fine - 0.5) * 0.04, lum)
    lum -= np.clip(pits - 0.82, 0, 1) * 0.6  # small chips and pores
    rgb = np.stack([lum * (1.04 + hue[ids]), lum * 1.0, lum * (0.94 - hue[ids])], -1)
    height = np.where(joint, 0.0, 0.55 + 0.45 * np.sqrt(edge)) + (fine - 0.5) * 0.12 - np.clip(pits - 0.82, 0, 1)
    rough = np.where(joint, 0.95, 0.62 + (broad - 0.5) * 0.25 + (fine - 0.5) * 0.1)
    return rgb, height, rough


def flagstone():
    rgb, h, r = stone(1024, 3.0, [0.75, 0.6, 0.85, 0.7, 0.6], (0.55, 1.1), 11,
                      0.30, 0.07, 0.018, 0.05, 0.012)
    save(rgb, "v2_flagstone_albedo.png")
    save(normal_from_height(h, 9.0), "v2_flagstone_normal.png")
    save(r, "v2_flagstone_roughness.png")


def ashlar():
    rgb, h, r = stone(512, 1.5, [0.3, 0.28, 0.32, 0.3, 0.3], (0.45, 0.85), 23,
                      0.42, 0.06, 0.012, 0.035, 0.006)
    save(rgb, "v2_ashlar_albedo.png")
    save(normal_from_height(h, 7.0), "v2_ashlar_normal.png")
    save(r * 0.9 + 0.08, "v2_ashlar_roughness.png")


def iron():
    n = 512
    rng = np.random.default_rng(37)
    yy, xx = np.mgrid[0:n, 0:n] / n  # one texture = 1 m, plates 0.5 m
    u = (xx * 2) % 1.0
    v = (yy * 2) % 1.0
    d = np.minimum(np.minimum(u, 1 - u), np.minimum(v, 1 - v))
    seam = d < 0.012
    rivet = np.zeros((n, n), bool)
    for k in np.linspace(0.1, 0.9, 5):
        for cu, cv in [(k, 0.05), (k, 0.95), (0.05, k), (0.95, k)]:
            rivet |= (u - cu) ** 2 + (v - cv) ** 2 < 0.018 ** 2
    rust = fnoise(n, 1.7, rng)
    grain = fnoise(n, 0.7, rng)
    scratch = np.abs(np.sin((xx * 3 + yy * 40 + fnoise(n, 1.5, rng) * 2) * 9)) > 0.995
    lum = 0.30 + (grain - 0.5) * 0.08
    rgb = np.stack([lum, lum * 0.98, lum * 1.02], -1)
    rmask = np.clip((rust - 0.55) * 3, 0, 1)[..., None]
    rgb = rgb * (1 - rmask) + np.array([0.32, 0.17, 0.09]) * rmask
    rgb[seam] *= 0.45
    rgb[rivet] = rgb[rivet] * 0.6 + 0.18
    rgb[scratch] += 0.12
    h = np.where(seam, 0.0, 0.6) + rivet * 0.4 + (grain - 0.5) * 0.05
    save(rgb, "v2_iron_albedo.png")
    save(normal_from_height(h, 6.0), "v2_iron_normal.png")
    save(np.clip(0.38 + rmask[..., 0] * 0.45 + (grain - 0.5) * 0.1 + seam * 0.3, 0, 1), "v2_iron_roughness.png")


def carpet():
    n = 512  # one texture spans the 2.6 m runner width
    rng = np.random.default_rng(41)
    yy, xx = np.mgrid[0:n, 0:n] / n
    weave = (np.sin(xx * n * np.pi * 0.5) * np.sin(yy * n * np.pi * 0.5)) * 0.03
    fuzz = fnoise(n, 0.6, rng)
    wear = fnoise(n, 1.8, rng)
    rgb = np.zeros((n, n, 3)) + np.array([0.36, 0.05, 0.05])
    # diamond medallions in the field
    du = np.abs(((xx - 0.5) * 2.6 / 0.65) % 1.0 - 0.5) + np.abs((yy * 2.6 / 0.65) % 1.0 - 0.5)
    field = (xx > 0.14) & (xx < 0.86)
    rgb[field & (du < 0.32)] = [0.25, 0.03, 0.04]
    rgb[field & (np.abs(du - 0.36) < 0.025)] = [0.55, 0.38, 0.12]
    for a, b in [(0.05, 0.11), (0.89, 0.95)]:
        band = (xx > a) & (xx < b)
        rgb[band] = [0.58, 0.42, 0.14]
        rgb[band & (np.abs(((yy * 2.6 / 0.18) % 1.0) - 0.5) < 0.12)] = [0.2, 0.05, 0.04]
    edge = (xx < 0.03) | (xx > 0.97)
    rgb[edge] = [0.12, 0.03, 0.03]
    rgb *= (0.92 + (fuzz - 0.5) * 0.25 + weave)[..., None]
    centre = np.exp(-((xx - 0.5) / 0.22) ** 2)
    rgb = rgb * (1 - (centre * np.clip(wear - 0.4, 0, 1) * 0.35)[..., None]) + (centre * 0.03)[..., None]
    save(rgb, "v2_carpet_albedo.png")


def stained_glass():
    # Fills the V2 wall-bay window opening exactly (build_v2_meshes.gd: span 1.6 m, sill 0.9 m,
    # spring 2.0 m, arch radius 1.2 m, apex about 3.13 m): two pointed lancets and a rose oculus
    # set in dark stone tracery. Opaque; u spans x -0.8..0.8 m, v spans y 3.131..0.9 m.
    w, h = 320, 448
    rng = np.random.default_rng(53)
    yy, xx = np.mgrid[0:h, 0:w].astype(float)
    apex = 2.0 + np.sqrt(1.2 ** 2 - 0.4 ** 2)
    x = (xx + 0.5) / w * 1.6 - 0.8
    y = apex - (yy + 0.5) / h * (apex - 0.9)

    def pointed(cx, half, sill, spring, radius):
        straight = (np.abs(x - cx) < half) & (y > sill) & (y <= spring)
        off = radius - half
        left = (x - (cx + off)) ** 2 + (y - spring) ** 2 < radius ** 2
        right = (x - (cx - off)) ** 2 + (y - spring) ** 2 < radius ** 2
        return straight | ((y > spring) & left & right & (np.abs(x - cx) < half))

    inside = pointed(-0.39, 0.29, 1.0, 2.1, 0.5) | pointed(0.39, 0.29, 1.0, 2.1, 0.5)
    inside |= x ** 2 + (y - 2.74) ** 2 < 0.25 ** 2
    pts = np.stack([rng.uniform(0, w, 110), rng.uniform(0, h, 110)], -1)
    d = (xx[..., None] - pts[:, 0]) ** 2 + (yy[..., None] - pts[:, 1]) ** 2
    order = np.sort(d, -1)
    cell = np.argmin(d, -1)
    lead = np.sqrt(order[..., 1]) - np.sqrt(order[..., 0]) < 3.0
    palette = np.array([[0.12, 0.25, 0.85], [0.1, 0.35, 0.95], [0.2, 0.5, 1.0], [0.08, 0.18, 0.6],
                        [0.75, 0.12, 0.1], [0.9, 0.65, 0.2], [0.35, 0.15, 0.6], [0.15, 0.55, 0.75]])
    weights = np.array([0.22, 0.2, 0.14, 0.14, 0.09, 0.07, 0.07, 0.07])
    colour = palette[rng.choice(len(palette), 110, p=weights)]
    shade = 0.75 + 0.25 * fnoise(w, 1.2, rng, h)
    rgb = colour[cell] * shade[..., None]
    rgb[lead] = [0.03, 0.03, 0.035]
    frame = inside & ~np.roll(inside, 4, 0) | inside & ~np.roll(inside, -4, 0) \
        | inside & ~np.roll(inside, 4, 1) | inside & ~np.roll(inside, -4, 1)
    rgb[frame] = [0.03, 0.03, 0.035]
    tracery = (0.09 + 0.05 * fnoise(w, 1.0, rng, h))[..., None] * np.array([1.0, 0.96, 0.92])
    rgb = np.where(inside[..., None], rgb, tracery)
    save(rgb, "v2_glass_albedo.png")


def wet_mask():
    n = 512  # spans 24 m of floor
    rng = np.random.default_rng(67)
    m = fnoise(n, 2.2, rng) * 0.8 + fnoise(n, 1.2, rng) * 0.2
    save(np.stack([m, m, m], -1), "v2_wet_mask.png")


def wax():
    n = 128
    rng = np.random.default_rng(71)
    f = fnoise(n, 1.3, rng)
    rgb = np.stack([0.86 + f * 0.1, 0.8 + f * 0.1, 0.66 + f * 0.08], -1)
    save(rgb, "v2_wax_albedo.png")


def flame():
    # Vertical gradient: white-yellow core at the wick (v = 1) to deep orange at the tip (v = 0).
    n = 64
    v = np.linspace(0, 1, n)[:, None] * np.ones((1, 8))
    rgb = np.stack([np.ones_like(v), 0.35 + 0.6 * v, 0.08 + 0.55 * v ** 3], -1)
    save(rgb, "v2_flame_albedo.png")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    flagstone()
    ashlar()
    iron()
    carpet()
    stained_glass()
    wet_mask()
    wax()
    flame()
    print("V2_HALL_TEXTURES ok")
