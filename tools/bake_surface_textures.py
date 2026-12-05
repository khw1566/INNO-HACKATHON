"""Bake seamless material maps for the Godot asset palette."""

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


OUTPUT = Path(__file__).resolve().parents[1] / "assets" / "materials"
SIZE = 512


def periodic_noise(rng, columns, rows):
    grid = rng.random((rows, columns))
    x = np.arange(SIZE) * columns / SIZE
    y = np.arange(SIZE) * rows / SIZE
    ix, iy = x.astype(int), y.astype(int)
    fx, fy = x - ix, y - iy
    fx = fx * fx * (3 - 2 * fx)
    fy = (fy * fy * (3 - 2 * fy))[:, None]
    top = grid[iy[:, None], ix] * (1 - fx) + grid[iy[:, None], (ix + 1) % columns] * fx
    bottom = grid[(iy[:, None] + 1) % rows, ix] * (1 - fx) + grid[(iy[:, None] + 1) % rows, (ix + 1) % columns] * fx
    return top * (1 - fy) + bottom * fy


def save_map(filename, *channels):
    pixels = np.clip(np.stack(channels, axis=-1) * 255, 0, 255).astype(np.uint8)
    Image.fromarray(pixels).save(OUTPUT / filename, optimize=True)


def bake_enamel():
    rng = np.random.default_rng(481)
    coarse = periodic_noise(rng, 7, 7)
    flecks = periodic_noise(rng, 87, 92)
    wear = periodic_noise(rng, 31, 37)
    scratches = Image.new("L", (SIZE, SIZE))
    brush = ImageDraw.Draw(scratches)
    for _ in range(130):
        x, y = rng.integers(0, SIZE, size=2)
        length = rng.integers(3, 32)
        height = rng.integers(-5, 6)
        value = int(rng.integers(70, 245))
        for tile_x in (-SIZE, 0, SIZE):
            for tile_y in (-SIZE, 0, SIZE):
                start = (int(x + tile_x), int(y + tile_y))
                brush.line([start, (start[0] + int(length), start[1] + int(height))], fill=value)
    scratches = np.asarray(scratches) / 255
    pits = np.clip((0.62 * wear + 0.28 * coarse + 0.24 * flecks - 0.80) * 8.0, 0, 1)
    chips = np.maximum(pits, scratches * (0.4 + coarse * 0.6))
    save_map("enamel_wear.png", 0.42 * coarse + 0.23 * flecks + 0.16,
             chips, 0.28 + 0.24 * coarse + 0.13 * flecks)


def bake_wood():
    rng = np.random.default_rng(8704)
    broad = periodic_noise(rng, 3, 14)
    fibers = periodic_noise(rng, 4, 104)
    cracks = periodic_noise(rng, 8, 160)
    x, y = np.meshgrid(np.arange(SIZE) / SIZE, np.arange(SIZE) / SIZE)
    center_x, center_y = 0.32, 0.63
    dx = (x - center_x + 0.5) % 1.0 - 0.5
    dy = (y - center_y + 0.5) % 1.0 - 0.5
    knot = np.exp(-((dx / 0.082) ** 2 + (dy / 0.031) ** 2))
    growth = np.sin(2 * np.pi * (y * 27 + broad * 0.65 + knot * 1.8))
    tone = (0.78 + 0.19 * broad + 0.10 * fibers + 0.047 * growth
            - 0.24 * knot - np.maximum(0, cracks - 0.83) * 0.75)
    save_map("pallet_wood.png", tone, tone * 0.97, tone * 0.90)


def bake_cardboard():
    rng = np.random.default_rng(326)
    cloud = periodic_noise(rng, 7, 7)
    pulp = periodic_noise(rng, 76, 101)
    fibers = periodic_noise(rng, 18, 180)
    dirt = np.clip((cloud * 0.75 + fibers * 0.25 - 0.67) * 2.1, 0, 1)
    tone = 0.84 + pulp * 0.105 + fibers * 0.045 - dirt * 0.22
    save_map("cardboard_fiber.png", tone, tone * 0.99, tone * 0.96)


def bake_canvas():
    rng = np.random.default_rng(651)
    x, y = np.meshgrid(np.arange(SIZE) / SIZE, np.arange(SIZE) / SIZE)
    grain = periodic_noise(rng, 125, 135)
    stains = periodic_noise(rng, 10, 9)
    warp = np.cos(2 * np.pi * x * 64)
    weft = np.cos(2 * np.pi * y * 64)
    interlace = np.cos(np.pi * x * 64) * np.cos(np.pi * y * 64)
    fabric = 0.78 + 0.14 * stains + 0.10 * grain + (warp + weft + interlace * (warp - weft)) * 0.042
    save_map("sack_canvas.png", fabric, fabric * 0.98, fabric * 0.91)


def bake_mechanical_surfaces():
    rng = np.random.default_rng(1191)
    rubber_cloud = periodic_noise(rng, 9, 12)
    grain = periodic_noise(rng, 167, 156)
    dirt_cells = periodic_noise(rng, 32, 27)
    dust = np.clip((0.64 * rubber_cloud + 0.36 * dirt_cells - 0.56) * 2.6, 0, 1)
    save_map("rubber_detail.png", 0.33 + 0.22 * rubber_cloud + 0.29 * grain,
             dust, 0.65 + 0.22 * rubber_cloud + 0.08 * grain)

    oxide = periodic_noise(rng, 8, 13)
    streak = periodic_noise(rng, 84, 5)
    fine = periodic_noise(rng, 143, 69)
    wear = periodic_noise(rng, 49, 27)
    abrasion = np.clip((0.57 * streak + 0.28 * wear + 0.15 * fine - 0.66) * 4, 0, 1)
    save_map("steel_abrasion.png", 0.28 + 0.33 * oxide + 0.22 * fine,
             abrasion, 0.34 + 0.29 * oxide + 0.16 * (1 - streak))


def bake_vegetation():
    rng = np.random.default_rng(727)
    canopy = periodic_noise(rng, 9, 11)
    leaf_clusters = periodic_noise(rng, 43, 39)
    specks = periodic_noise(rng, 135, 117)
    leaf = 0.66 + 0.19 * canopy + 0.14 * leaf_clusters + 0.065 * specks
    leaf -= np.maximum(0, 0.29 - leaf_clusters) * 0.43
    save_map("foliage_cluster.png", leaf * 0.95, leaf, leaf * 0.91)

    x, _ = np.meshgrid(np.arange(SIZE) / SIZE, np.arange(SIZE) / SIZE)
    twist = periodic_noise(rng, 8, 4)
    ridges = periodic_noise(rng, 31, 7)
    grain = periodic_noise(rng, 115, 54)
    fissures = 0.5 + 0.5 * np.cos(2 * np.pi * (x * 19 + twist * 1.45))
    height = 0.46 * ridges + 0.35 * fissures ** 0.42 + 0.19 * grain
    shade = 0.51 + 0.49 * height
    save_map("tree_bark.png", shade, shade * 0.96, shade * 0.89)
    nx = (np.roll(height, 1, axis=1) - np.roll(height, -1, axis=1)) * 2.8
    ny = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 2.8
    length = np.sqrt(nx ** 2 + ny ** 2 + 1.0)
    save_map("tree_bark_normal.png", 0.5 + 0.5 * nx / length,
             0.5 + 0.5 * ny / length, 0.5 + 0.5 / length)


if __name__ == "__main__":
    OUTPUT.mkdir(parents=True, exist_ok=True)
    bake_enamel()
    bake_wood()
    bake_cardboard()
    bake_canvas()
    bake_mechanical_surfaces()
    bake_vegetation()
