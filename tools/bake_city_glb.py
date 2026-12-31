#!/usr/bin/env python3
"""Offline OSM + DEM static bake tool for `res://assets/zones/city_sample.glb` (Phase 3B).

Follows `docs/osm_dem_pipeline.md`:
- Reads WGS84 local projection parameters `(lat0, lon0, h0)` and flat Saigon DEM (`y = 0`).
- Projects road network (5x5 major grid at 32 m step, 9 m road width + Saigon alleys `hẻm`),
  crosswalks/markings, sidewalks, sculpted low-poly Saigon townhouses (sloped awnings, framed signboards,
  balconies, pitched tile roofs, cylindrical rooftop water tanks), tapered trees, curved street lamps,
  pickup street-food stalls / delivery pylons, and perimeter edge barriers (`±72 m`) with framed
  `HẾT ĐƯỜNG / KHÔNG ĐI` signboards into a compact binary glTF 2.0 (`.glb`) asset with vertex colors
  (`COLOR_0` as normalized UBYTE4) and normals (`NORMAL`).
- Strictly 2 merged static meshes (`RoadSurface`, `CityStatic`) for minimal mobile/iOS draw calls,
  within <= 35,000 triangles; scale = `(1, 1, 1)`, offset = `(0, 0, 0)` in Godot meters.
"""

from __future__ import annotations

import json
import math
import random
import struct
from pathlib import Path

GRID_STEP = 32.0
GRID_RADIUS = 2
ROAD_WIDTH = 9.0
EXTENT = GRID_STEP * GRID_RADIUS + 8.0  # 72.0 m

# Reference Saigon District 1/3 center used for offline WGS84 -> local meter projection metadata
LAT0 = 10.7769
LON0 = 106.6951
H0 = 4.5

STOPS = [
    {"name": "Cơm tấm Bà Hạnh", "grid": [-2, -1]},
    {"name": "Bún bò Góc Phố", "grid": [0, -2]},
    {"name": "Cà phê Hẻm Nhỏ", "grid": [2, 0]},
    {"name": "Bánh mì Sáng", "grid": [-1, 1]},
    {"name": "Nhà phố Bông Giấy", "grid": [1, -1]},
    {"name": "Chung cư Bình An", "grid": [-2, 2]},
    {"name": "Văn phòng Mặt Trời", "grid": [2, 2]},
    {"name": "Hẻm Hoa Sứ", "grid": [0, 1]},
]


def hex_rgba(hex_str: str, alpha: float = 1.0) -> tuple[int, int, int, int]:
    """Convert sRGB hex color to linear-space normalized RGBA u8 tuple for glTF COLOR_0."""
    h = hex_str.lstrip("#")
    r = int(h[0:2], 16) / 255.0
    g = int(h[2:4], 16) / 255.0
    b = int(h[4:6], 16) / 255.0

    def to_lin_u8(c: float) -> int:
        lin = c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
        return max(0, min(255, int(round(lin * 255.0))))

    return (to_lin_u8(r), to_lin_u8(g), to_lin_u8(b), max(0, min(255, int(round(alpha * 255.0)))))


def _vsub(a: tuple[float, float, float], b: tuple[float, float, float]) -> tuple[float, float, float]:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def _vcross(a: tuple[float, float, float], b: tuple[float, float, float]) -> tuple[float, float, float]:
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def _vnorm(v: tuple[float, float, float]) -> tuple[float, float, float]:
    l = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    if l < 1e-8:
        return (0.0, 1.0, 0.0)
    return (v[0] / l, v[1] / l, v[2] / l)


class MeshBuilder:
    def __init__(self, name: str, roughness: float = 0.92, metallic: float = 0.0) -> None:
        self.name = name
        self.roughness = roughness
        self.metallic = metallic
        self.positions: list[tuple[float, float, float]] = []
        self.normals: list[tuple[float, float, float]] = []
        self.colors: list[tuple[int, int, int, int]] = []
        self.indices: list[int] = []

    def add_tri(
        self,
        p0: tuple[float, float, float],
        p1: tuple[float, float, float],
        p2: tuple[float, float, float],
        color: tuple[int, int, int, int],
        normal: tuple[float, float, float] | None = None,
    ) -> None:
        n = normal if normal is not None else _vnorm(_vcross(_vsub(p1, p0), _vsub(p2, p0)))
        base = len(self.positions)
        self.positions.extend([p0, p1, p2])
        self.normals.extend([n, n, n])
        self.colors.extend([color, color, color])
        self.indices.extend([base, base + 1, base + 2])

    def add_quad(
        self,
        p0: tuple[float, float, float],
        p1: tuple[float, float, float],
        p2: tuple[float, float, float],
        p3: tuple[float, float, float],
        normal: tuple[float, float, float] | None,
        color: tuple[int, int, int, int],
    ) -> None:
        n = normal if normal is not None else _vnorm(_vcross(_vsub(p1, p0), _vsub(p2, p0)))
        base = len(self.positions)
        self.positions.extend([p0, p1, p2, p3])
        self.normals.extend([n, n, n, n])
        self.colors.extend([color, color, color, color])
        # Counter-clockwise winding when viewed from outside (right-handed +Y up)
        self.indices.extend([base, base + 1, base + 2, base, base + 2, base + 3])

    def add_box(
        self,
        center: tuple[float, float, float],
        size: tuple[float, float, float],
        color: tuple[int, int, int, int],
        skip_bottom: bool = True,
    ) -> None:
        cx, cy, cz = center
        hx, hy, hz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
        x0, x1 = cx - hx, cx + hx
        y0, y1 = cy - hy, cy + hy
        z0, z1 = cz - hz, cz + hz

        # Top (+Y)
        self.add_quad((x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (0.0, 1.0, 0.0), color)
        if not skip_bottom:
            self.add_quad((x0, y0, z1), (x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (0.0, -1.0, 0.0), color)
        # Front (+Z)
        self.add_quad((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1), (0.0, 0.0, 1.0), color)
        # Back (-Z)
        self.add_quad((x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (0.0, 0.0, -1.0), color)
        # Right (+X)
        self.add_quad((x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (1.0, 0.0, 0.0), color)
        # Left (-X)
        self.add_quad((x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0), (-1.0, 0.0, 0.0), color)

    def add_flat_rect(
        self,
        cx: float,
        y: float,
        cz: float,
        sx: float,
        sz: float,
        color: tuple[int, int, int, int],
    ) -> None:
        hx, hz = sx * 0.5, sz * 0.5
        self.add_quad(
            (cx - hx, y, cz - hz),
            (cx - hx, y, cz + hz),
            (cx + hx, y, cz + hz),
            (cx + hx, y, cz - hz),
            (0.0, 1.0, 0.0),
            color,
        )

    def add_tapered_prism_y(
        self,
        center: tuple[float, float, float],
        r_bot: float,
        r_top: float,
        height: float,
        sides: int,
        color: tuple[int, int, int, int],
        cap_top: bool = True,
        cap_bottom: bool = False,
    ) -> None:
        cx, cy, cz = center
        y0, y1 = cy - height * 0.5, cy + height * 0.5
        ring_bot: list[tuple[float, float, float]] = []
        ring_top: list[tuple[float, float, float]] = []
        for i in range(sides):
            ang = (2.0 * math.pi * i) / sides
            ca, sa = math.cos(ang), math.sin(ang)
            ring_bot.append((cx + ca * r_bot, y0, cz + sa * r_bot))
            ring_top.append((cx + ca * r_top, y1, cz + sa * r_top))
        for i in range(sides):
            ni = (i + 1) % sides
            if r_top <= 1e-4:
                self.add_tri(ring_bot[ni], ring_bot[i], (cx, y1, cz), color)
            else:
                self.add_quad(ring_bot[ni], ring_bot[i], ring_top[i], ring_top[ni], None, color)
        if cap_top and r_top > 1e-4:
            top_center_idx = len(self.positions)
            self.positions.append((cx, y1, cz))
            self.normals.append((0.0, 1.0, 0.0))
            self.colors.append(color)
            for p in ring_top:
                self.positions.append(p)
                self.normals.append((0.0, 1.0, 0.0))
                self.colors.append(color)
            for i in range(sides):
                ni = (i + 1) % sides
                self.indices.extend([top_center_idx, top_center_idx + 1 + ni, top_center_idx + 1 + i])
        if cap_bottom and r_bot > 1e-4:
            bot_center_idx = len(self.positions)
            self.positions.append((cx, y0, cz))
            self.normals.append((0.0, -1.0, 0.0))
            self.colors.append(color)
            for p in ring_bot:
                self.positions.append(p)
                self.normals.append((0.0, -1.0, 0.0))
                self.colors.append(color)
            for i in range(sides):
                ni = (i + 1) % sides
                self.indices.extend([bot_center_idx, bot_center_idx + 1 + i, bot_center_idx + 1 + ni])

    def add_cyl_x(
        self,
        center: tuple[float, float, float],
        radius: float,
        length: float,
        sides: int,
        color: tuple[int, int, int, int],
    ) -> None:
        cx, cy, cz = center
        x0, x1 = cx - length * 0.5, cx + length * 0.5
        ring0: list[tuple[float, float, float]] = []
        ring1: list[tuple[float, float, float]] = []
        for i in range(sides):
            ang = (2.0 * math.pi * i) / sides
            cy_off = math.cos(ang) * radius
            cz_off = math.sin(ang) * radius
            ring0.append((x0, cy + cy_off, cz + cz_off))
            ring1.append((x1, cy + cy_off, cz + cz_off))
        for i in range(sides):
            ni = (i + 1) % sides
            self.add_quad(ring0[i], ring1[i], ring1[ni], ring0[ni], None, color)
        # Caps
        c0 = len(self.positions)
        self.positions.append((x0, cy, cz))
        self.normals.append((-1.0, 0.0, 0.0))
        self.colors.append(color)
        for p in ring0:
            self.positions.append(p)
            self.normals.append((-1.0, 0.0, 0.0))
            self.colors.append(color)
        for i in range(sides):
            ni = (i + 1) % sides
            self.indices.extend([c0, c0 + 1 + ni, c0 + 1 + i])
        c1 = len(self.positions)
        self.positions.append((x1, cy, cz))
        self.normals.append((1.0, 0.0, 0.0))
        self.colors.append(color)
        for p in ring1:
            self.positions.append(p)
            self.normals.append((1.0, 0.0, 0.0))
            self.colors.append(color)
        for i in range(sides):
            ni = (i + 1) % sides
            self.indices.extend([c1, c1 + 1 + i, c1 + 1 + ni])

    def add_sloped_awning(
        self,
        wall_x: float,
        y_wall: float,
        y_front: float,
        z_center: float,
        depth: float,
        width: float,
        side_dir: float,
        color: tuple[int, int, int, int],
        valance_color: tuple[int, int, int, int],
    ) -> None:
        """Sloped corrugated storefront awning projecting outward along +side_dir in X."""
        z0, z1 = z_center - width * 0.5, z_center + width * 0.5
        x_in = wall_x
        x_out = wall_x + side_dir * depth
        thick = 0.09
        # Top sloped plane
        if side_dir > 0:
            self.add_quad((x_in, y_wall, z0), (x_in, y_wall, z1), (x_out, y_front, z1), (x_out, y_front, z0), None, color)
            # Underside
            self.add_quad((x_out, y_front - thick, z0), (x_out, y_front - thick, z1), (x_in, y_wall - thick, z1), (x_in, y_wall - thick, z0), None, valance_color)
            # Front valance lip
            self.add_quad((x_out, y_front - 0.24, z1), (x_out, y_front - 0.24, z0), (x_out, y_front, z0), (x_out, y_front, z1), (1.0, 0.0, 0.0), valance_color)
            # Triangular side gables
            self.add_tri((x_in, y_wall, z1), (x_in, y_front, z1), (x_out, y_front, z1), valance_color, (0.0, 0.0, 1.0))
            self.add_tri((x_in, y_front, z0), (x_in, y_wall, z0), (x_out, y_front, z0), valance_color, (0.0, 0.0, -1.0))
        else:
            self.add_quad((x_out, y_front, z0), (x_out, y_front, z1), (x_in, y_wall, z1), (x_in, y_wall, z0), None, color)
            self.add_quad((x_in, y_wall - thick, z0), (x_in, y_wall - thick, z1), (x_out, y_front - thick, z1), (x_out, y_front - thick, z0), None, valance_color)
            self.add_quad((x_out, y_front - 0.24, z0), (x_out, y_front - 0.24, z1), (x_out, y_front, z1), (x_out, y_front, z0), (-1.0, 0.0, 0.0), valance_color)
            self.add_tri((x_out, y_front, z1), (x_in, y_front, z1), (x_in, y_wall, z1), valance_color, (0.0, 0.0, 1.0))
            self.add_tri((x_in, y_wall, z0), (x_in, y_front, z0), (x_out, y_front, z0), valance_color, (0.0, 0.0, -1.0))

    def add_gable_roof(
        self,
        cx: float,
        y_base: float,
        cz: float,
        sx: float,
        sz: float,
        ridge_h: float,
        color: tuple[int, int, int, int],
        gable_color: tuple[int, int, int, int],
    ) -> None:
        """Vietnamese pitched gable roof with ridge running along Z."""
        hx, hz = sx * 0.5, sz * 0.5
        x0, x1 = cx - hx, cx + hx
        z0, z1 = cz - hz, cz + hz
        yr = y_base + ridge_h
        # Left slope (-X)
        self.add_quad((x0, y_base, z0), (x0, y_base, z1), (cx, yr, z1), (cx, yr, z0), None, color)
        # Right slope (+X)
        self.add_quad((cx, yr, z0), (cx, yr, z1), (x1, y_base, z1), (x1, y_base, z0), None, color)
        # Front (+Z) & Back (-Z) gable triangles
        self.add_tri((x0, y_base, z1), (x1, y_base, z1), (cx, yr, z1), gable_color, (0.0, 0.0, 1.0))
        self.add_tri((x1, y_base, z0), (x0, y_base, z0), (cx, yr, z0), gable_color, (0.0, 0.0, -1.0))

    def add_jersey_barrier(
        self,
        cx: float,
        cz: float,
        length: float,
        axis: int,
        color: tuple[int, int, int, int],
    ) -> None:
        """Trapezoidal low-poly concrete road barrier."""
        hl = length * 0.5
        wb, wt, h = 0.28, 0.12, 0.72
        if axis == 0:  # spans along X
            x0, x1 = cx - hl, cx + hl
            self.add_quad((x0, 0.0, cz + wb), (x1, 0.0, cz + wb), (x1, h, cz + wt), (x0, h, cz + wt), None, color)
            self.add_quad((x1, 0.0, cz - wb), (x0, 0.0, cz - wb), (x0, h, cz - wt), (x1, h, cz - wt), None, color)
            self.add_quad((x0, h, cz - wt), (x0, h, cz + wt), (x1, h, cz + wt), (x1, h, cz - wt), (0.0, 1.0, 0.0), color)
            self.add_quad((x1, 0.0, cz + wb), (x1, 0.0, cz - wb), (x1, h, cz - wt), (x1, h, cz + wt), (1.0, 0.0, 0.0), color)
            self.add_quad((x0, 0.0, cz - wb), (x0, 0.0, cz + wb), (x0, h, cz + wt), (x0, h, cz - wt), (-1.0, 0.0, 0.0), color)
        else:  # spans along Z
            z0, z1 = cz - hl, cz + hl
            self.add_quad((cx + wb, 0.0, z1), (cx + wb, 0.0, z0), (cx + wt, h, z0), (cx + wt, h, z1), None, color)
            self.add_quad((cx - wb, 0.0, z0), (cx - wb, 0.0, z1), (cx - wt, h, z1), (cx - wt, h, z0), None, color)
            self.add_quad((cx - wt, h, z0), (cx - wt, h, z1), (cx + wt, h, z1), (cx + wt, h, z0), (0.0, 1.0, 0.0), color)
            self.add_quad((cx - wb, 0.0, z1), (cx + wb, 0.0, z1), (cx + wt, h, z1), (cx - wt, h, z1), (0.0, 0.0, 1.0), color)
            self.add_quad((cx + wb, 0.0, z0), (cx - wb, 0.0, z0), (cx - wt, h, z0), (cx + wt, h, z0), (0.0, 0.0, -1.0), color)


def build_city_meshes() -> list[MeshBuilder]:
    rng = random.Random(2026)
    span = EXTENT * 2.0
    half_road = ROAD_WIDTH * 0.5

    road_mesh = MeshBuilder("RoadSurface", roughness=0.88, metallic=0.0)
    city_mesh = MeshBuilder("CityStatic", roughness=0.92, metallic=0.0)

    # 1. DEM flat ground base + main asphalt & 5x5 street network + hẻm (alleys)
    city_mesh.add_flat_rect(0.0, -0.01, 0.0, span + 24.0, span + 24.0, hex_rgba("#7c8c78"))
    road_mesh.add_flat_rect(0.0, 0.008, 0.0, span, span, hex_rgba("#353e47"))

    for i in range(-GRID_RADIUS, GRID_RADIUS + 1):
        coord = i * GRID_STEP
        road_mesh.add_flat_rect(coord, 0.020, 0.0, ROAD_WIDTH, span, hex_rgba("#39424c"))
        road_mesh.add_flat_rect(0.0, 0.023, coord, span, ROAD_WIDTH, hex_rgba("#39424c"))
        for j in range(-GRID_RADIUS, GRID_RADIUS + 1):
            road_mesh.add_flat_rect(coord, 0.026, j * GRID_STEP, ROAD_WIDTH, ROAD_WIDTH, hex_rgba("#3e4853"))

    # Center lane dashes & zebra crosswalks at all 25 intersections
    dash_col = hex_rgba("#ece5cf")
    for line_i in range(-GRID_RADIUS, GRID_RADIUS + 1):
        line_coord = line_i * GRID_STEP
        for seg_i in range(-GRID_RADIUS, GRID_RADIUS):
            seg_center = (seg_i + 0.5) * GRID_STEP
            for d in (-6.5, -2.2, 2.2, 6.5):
                city_mesh.add_flat_rect(line_coord, 0.034, seg_center + d, 0.24, 2.2, dash_col)
                city_mesh.add_flat_rect(seg_center + d, 0.034, line_coord, 2.2, 0.24, dash_col)

    for ix in range(-GRID_RADIUS, GRID_RADIUS + 1):
        for iz in range(-GRID_RADIUS, GRID_RADIUS + 1):
            ix_m = ix * GRID_STEP
            iz_m = iz * GRID_STEP
            for s in (-2.6, -1.3, 0.0, 1.3, 2.6):
                for dir_sign in (-1.0, 1.0):
                    offset = dir_sign * (half_road + 1.35)
                    if abs(iz_m + offset) < GRID_STEP * GRID_RADIUS + 4.0:
                        city_mesh.add_flat_rect(ix_m + s, 0.035, iz_m + offset, 0.55, 2.1, dash_col)
                    if abs(ix_m + offset) < GRID_STEP * GRID_RADIUS + 4.0:
                        city_mesh.add_flat_rect(ix_m + offset, 0.035, iz_m + s, 2.1, 0.55, dash_col)

    # 2. City blocks: sidewalks, Saigon alleys (hẻm), sculpted low-poly townhouses & neighborhood landmarks
    facade_palette = [
        hex_rgba("#f2cb9b"),  # warm cream yellow
        hex_rgba("#a4d2c7"),  # pastel Saigon mint
        hex_rgba("#e8dec2"),  # plaster sand
        hex_rgba("#e4aa9a"),  # terracotta blush
        hex_rgba("#bccde0"),  # light coastal blue
        hex_rgba("#efbd8e"),  # apricot
        hex_rgba("#cad8ba"),  # sage plaster
    ]
    awning_palette = [
        (hex_rgba("#167c70"), hex_rgba("#0f5a51")),  # emerald teal
        (hex_rgba("#d9653b"), hex_rgba("#a94826")),  # burnt orange
        (hex_rgba("#2c6fb2"), hex_rgba("#1e4f82")),  # cobalt blue
        (hex_rgba("#d48b28"), hex_rgba("#9f6517")),  # marigold
        (hex_rgba("#b84444"), hex_rgba("#872d2d")),  # brick red
    ]
    sign_frame_col = hex_rgba("#f8fafc")
    shutter_col = hex_rgba("#32444f")
    door_glow = hex_rgba("#fde7b2")
    balcony_slab = hex_rgba("#dcd6c7")
    railing_col = hex_rgba("#46555f")
    ac_col = hex_rgba("#d8dee6")
    tank_stand_col = hex_rgba("#475569")
    tank_inox_col = hex_rgba("#cbd5e1")
    roof_tile_col = hex_rgba("#b84d3a")
    roof_parapet_col = hex_rgba("#766a62")

    for gx in range(-GRID_RADIUS, GRID_RADIUS):
        for gz in range(-GRID_RADIUS, GRID_RADIUS):
            cx = (gx + 0.5) * GRID_STEP
            cz = (gz + 0.5) * GRID_STEP

            # Sidewalk curb + tile + Saigon narrow alley (hẻm) cutting between the two townhouse rows
            city_mesh.add_box((cx, 0.09, cz), (22.5, 0.18, 22.5), hex_rgba("#bfbba9"))
            city_mesh.add_flat_rect(cx, 0.185, cz, 21.4, 21.4, hex_rgba("#dcd6c3"))
            city_mesh.add_flat_rect(cx, 0.192, cz, 2.5, 22.4, hex_rgba("#9e998b"))

            # Sculpted Saigon neighborhood alley gate (cổng chào hẻm) — keeps 2.5 m alley fully open
            if (gx + gz) % 2 == 0:
                gate_z = cz + 10.6
                city_mesh.add_tapered_prism_y((cx - 1.38, 1.55, gate_z), 0.15, 0.12, 2.75, 6, hex_rgba("#1e40af"))
                city_mesh.add_tapered_prism_y((cx + 1.38, 1.55, gate_z), 0.15, 0.12, 2.75, 6, hex_rgba("#1e40af"))
                city_mesh.add_box((cx, 2.98, gate_z), (3.1, 0.42, 0.24), hex_rgba("#2563eb"), skip_bottom=False)
                city_mesh.add_gable_roof(cx, 3.19, gate_z, 3.2, 0.34, 0.32, hex_rgba("#dc2626"), hex_rgba("#facc15"))

            is_market_block = gx == -1 and gz == -1
            is_plaza_block = gx == 0 and gz == 0

            for row_side in (-1, 1):
                row_x = cx + row_side * 5.35
                for slot in (-1, 0, 1):
                    lot_z = cz + slot * 5.95
                    if is_market_block and slot == 0:
                        # Sculpted Saigon neighborhood market hall with pitched tile roof & clock cupola
                        h = 7.2
                        city_mesh.add_box((row_x, h * 0.5 + 0.19, lot_z), (7.9, h, 5.85), hex_rgba("#f4d58d"))
                        city_mesh.add_gable_roof(row_x, h + 0.19, lot_z, 8.6, 6.3, 2.0, roof_tile_col, hex_rgba("#e5c176"))
                        city_mesh.add_box((row_x + row_side * 2.1, h + 1.65, lot_z), (2.2, 1.4, 2.2), hex_rgba("#f3c995"))
                        city_mesh.add_tapered_prism_y((row_x + row_side * 2.1, h + 2.75, lot_z), 1.45, 0.0, 0.85, 4, roof_tile_col, cap_top=False)
                        continue

                    h = float(rng.randint(6, 11)) + rng.uniform(-0.3, 0.4)
                    if is_plaza_block and row_side == 1 and slot == 0:
                        h = 13.8  # Central office landmark
                    w = 5.75
                    d = 7.9
                    facade = facade_palette[rng.randrange(len(facade_palette))]
                    awning_col, awning_dark = awning_palette[rng.randrange(len(awning_palette))]

                    # Main townhouse volume + parapet or pitched roof
                    city_mesh.add_box((row_x, h * 0.5 + 0.19, lot_z), (d, h, w), facade)
                    if h < 8.5 and (gx + gz + slot) % 3 == 0:
                        city_mesh.add_gable_roof(row_x, h + 0.19, lot_z, d + 0.35, w + 0.25, 1.15, roof_tile_col, facade)
                    else:
                        city_mesh.add_box((row_x, h + 0.35, lot_z), (d + 0.32, 0.32, w + 0.24), roof_parapet_col)

                    # Sculpted shopfront facade facing the street (never encroaching into the alley)
                    front_x = row_x + row_side * (d * 0.5 + 0.03)
                    # Ground-floor portal frame + warm shop interior glow
                    city_mesh.add_box((front_x, 1.42, lot_z), (0.10, 2.38, 3.55), shutter_col)
                    if (gx + gz + slot) % 2 == 0:
                        city_mesh.add_box((front_x + row_side * 0.04, 1.38, lot_z), (0.06, 1.95, 2.75), door_glow)
                    # Framed signboard with contrasting backing
                    city_mesh.add_box((front_x + row_side * 0.05, 3.22, lot_z), (0.14, 0.74, 4.55), sign_frame_col)
                    city_mesh.add_box((front_x + row_side * 0.09, 3.22, lot_z), (0.10, 0.58, 4.30), awning_col)
                    # Sloped corrugated Saigon awning
                    city_mesh.add_sloped_awning(front_x, 2.82, 2.42, lot_z, 1.45, 4.85, float(row_side), awning_col, awning_dark)

                    # Upper floor balcony, framed windows & AC unit
                    if h >= 6.5:
                        city_mesh.add_box((front_x + row_side * 0.42, 4.55, lot_z), (0.88, 0.14, 4.3), balcony_slab, skip_bottom=False)
                        city_mesh.add_box((front_x + row_side * 0.80, 4.98, lot_z), (0.08, 0.68, 4.3), railing_col)
                        win_col = hex_rgba("#ffe39f") if rng.random() < 0.45 else hex_rgba("#4a6675")
                        city_mesh.add_box((front_x, 5.45, lot_z), (0.10, 1.32, 2.3), win_col)
                        if rng.random() < 0.35:
                            city_mesh.add_box((front_x + row_side * 0.22, 4.18, lot_z + 1.85), (0.34, 0.48, 0.64), ac_col, skip_bottom=False)
                    if h >= 9.2:
                        win_top = hex_rgba("#ffe39f") if rng.random() < 0.35 else hex_rgba("#425c6b")
                        city_mesh.add_box((front_x, 8.1, lot_z), (0.10, 1.22, 2.3), win_top)

                    # Cylindrical horizontal stainless-steel rooftop water tank (bồn nước inox)
                    if h >= 8.5 and rng.random() < 0.42:
                        tx = row_x - row_side * 1.1
                        tz = lot_z + rng.uniform(-1.0, 1.0)
                        city_mesh.add_box((tx, h + 0.62, tz), (1.05, 0.22, 0.72), tank_stand_col)
                        city_mesh.add_cyl_x((tx, h + 1.12, tz), 0.38, 1.25, 6, tank_inox_col)

            # Sculpted corner trees (tapered trunk + multi-tier faceted low-poly crowns)
            for tx, tz in ((cx - 9.3, cz - 9.3), (cx + 9.3, cz + 9.3)):
                city_mesh.add_tapered_prism_y((tx, 0.32, tz), 0.85, 0.78, 0.26, 6, hex_rgba("#8c877a"))
                city_mesh.add_tapered_prism_y((tx, 1.38, tz), 0.22, 0.14, 2.1, 5, hex_rgba("#7c5e42"), cap_top=False)
                city_mesh.add_tapered_prism_y((tx, 2.95, tz), 1.38, 0.55, 1.55, 6, hex_rgba("#3e8753"))
                city_mesh.add_tapered_prism_y((tx + 0.12, 4.02, tz - 0.08), 0.92, 0.0, 1.15, 6, hex_rgba("#58a866"), cap_top=False)

            # Tapered street lamp post with angled luminaire head
            lx, lz = cx - 9.8, cz + 9.8
            city_mesh.add_tapered_prism_y((lx, 2.48, lz), 0.11, 0.06, 4.6, 5, hex_rgba("#475569"), cap_top=False)
            city_mesh.add_box((lx + 0.55, 4.74, lz), (1.18, 0.10, 0.12), hex_rgba("#475569"), skip_bottom=False)
            city_mesh.add_tapered_prism_y((lx + 1.05, 4.62, lz), 0.24, 0.14, 0.16, 4, hex_rgba("#fde68a"), cap_bottom=True)

    # 3. Perimeter barriers (±72 m) & upgraded end-of-road warning barricades
    for sign_val in (-1.0, 1.0):
        city_mesh.add_box((sign_val * EXTENT, 1.2, 0.0), (0.7, 2.4, span), hex_rgba("#cbd2c9"))
        city_mesh.add_box((0.0, 1.2, sign_val * EXTENT), (span, 2.4, 0.7), hex_rgba("#cbd2c9"))
        city_mesh.add_box((sign_val * EXTENT, 1.9, 0.0), (0.78, 0.36, span), hex_rgba("#e08a2e"))
        city_mesh.add_box((0.0, 1.9, sign_val * EXTENT), (span, 0.36, 0.78), hex_rgba("#e08a2e"))

    inner = EXTENT - 0.7
    for i in range(-GRID_RADIUS, GRID_RADIUS + 1):
        c = i * GRID_STEP
        for side in (-1, 1):
            for axis in (0, 1):
                px = c if axis == 0 else side * inner
                pz = side * inner if axis == 0 else c
                in_x = 0.0 if axis == 0 else -float(side)
                in_z = -float(side) if axis == 0 else 0.0
                ac_x = 1.0 if axis == 0 else 0.0
                ac_z = 0.0 if axis == 0 else 1.0

                # Road-level yellow/black hazard rumble strip
                for k in range(-2, 3):
                    tone = hex_rgba("#facc15") if k % 2 == 0 else hex_rgba("#1f2937")
                    step_a = k * (ROAD_WIDTH / 5.0)
                    hx = px + ac_x * step_a + in_x * 0.55
                    hz = pz + ac_z * step_a + in_z * 0.55
                    sx = (ROAD_WIDTH / 5.0) if axis == 0 else 0.85
                    sz = 0.85 if axis == 0 else (ROAD_WIDTH / 5.0)
                    city_mesh.add_flat_rect(hx, 0.042, hz, sx, sz, tone)

                # Sculpted trapezoidal Jersey concrete barrier blocks across road end
                for b_off in (-2.4, 0.0, 2.4):
                    bx = px + ac_x * b_off + in_x * 1.15
                    bz = pz + ac_z * b_off + in_z * 1.15
                    bcol = hex_rgba("#ef4444") if b_off == 0.0 else hex_rgba("#f1f5f9")
                    city_mesh.add_jersey_barrier(bx, bz, 2.0, axis, bcol)

                # Twin tapered support posts
                for post_side in (-1.0, 1.0):
                    p_off = post_side * 3.25
                    city_mesh.add_tapered_prism_y(
                        (px + ac_x * p_off + in_x * 1.25, 1.55, pz + ac_z * p_off + in_z * 1.25),
                        0.13,
                        0.09,
                        3.1,
                        6,
                        hex_rgba("#334155"),
                    )

                # Framed high-contrast signboard mounted cleanly above the 2.4 m perimeter wall (y = 2.85 m)
                bx_s = px + in_x * 1.25
                bz_s = pz + in_z * 1.25
                # Outer white reflective frame (6.8 m x 1.18 m)
                city_mesh.add_box(
                    (bx_s, 2.85, bz_s),
                    (6.8, 1.18, 0.14) if axis == 0 else (0.14, 1.18, 6.8),
                    hex_rgba("#f8fafc"),
                    skip_bottom=False,
                )
                # Inner crimson sign face slightly proud on the inward side so text sits cleanly with zero z-fight
                city_mesh.add_box(
                    (bx_s + in_x * 0.04, 2.85, bz_s + in_z * 0.04),
                    (6.5, 0.98, 0.10) if axis == 0 else (0.10, 0.98, 6.5),
                    hex_rgba("#dc2626"),
                    skip_bottom=False,
                )

    # 4. 8 Pickup / Delivery Stop Pads & Sculpted Sidewalk Kiosks synced with Config.STOPS
    for idx, stop in enumerate(STOPS):
        is_pickup = idx < 4
        gx, gz = stop["grid"]
        px, pz = gx * GRID_STEP, gz * GRID_STEP
        main_col = hex_rgba("#f59e0b") if is_pickup else hex_rgba("#14b8a6")
        dark_col = hex_rgba("#b45309") if is_pickup else hex_rgba("#0f766e")
        inner_col = hex_rgba("#fef3c7") if is_pickup else hex_rgba("#ccfbf1")
        city_mesh.add_flat_rect(px, 0.038, pz, 4.4, 4.4, main_col)
        city_mesh.add_flat_rect(px, 0.043, pz, 2.8, 2.8, inner_col)

        side_x = -6.1 if gx >= GRID_RADIUS else 6.1
        side_z = -6.1 if gz >= GRID_RADIUS else 6.1
        kx, kz = px + side_x, pz + side_z

        if is_pickup:
            # Saigon street-food stall / glass-cabinet cart (quầy quán ăn)
            city_mesh.add_box((kx, 0.62, kz), (1.7, 0.88, 1.05), main_col)
            city_mesh.add_box((kx, 1.08, kz), (1.82, 0.08, 1.16), hex_rgba("#e2e8f0"), skip_bottom=False)
            # Glass food display box
            city_mesh.add_box((kx - 0.28, 1.44, kz), (0.86, 0.64, 0.68), hex_rgba("#bae6fd"))
            # Canopy posts & pitched striped roof
            for sx_off in (-0.78, 0.78):
                for sz_off in (-0.46, 0.46):
                    city_mesh.add_box((kx + sx_off, 1.65, kz + sz_off), (0.07, 1.3, 0.07), hex_rgba("#475569"))
            city_mesh.add_gable_roof(kx, 2.28, kz, 2.15, 1.55, 0.46, main_col, dark_col)
            # Vertical signboard beside cart
            city_mesh.add_box((kx + 1.05, 1.25, kz), (0.12, 2.1, 0.12), hex_rgba("#334155"))
            city_mesh.add_box((kx + 1.05, 2.12, kz), (0.18, 0.62, 1.1), hex_rgba("#fef08a"), skip_bottom=False)
        else:
            # Sculpted sidewalk delivery landmark pylon + twin bollards
            city_mesh.add_tapered_prism_y((kx, 0.34, kz), 0.52, 0.42, 0.30, 6, hex_rgba("#475569"))
            city_mesh.add_tapered_prism_y((kx, 1.45, kz), 0.22, 0.16, 1.95, 6, hex_rgba("#334155"))
            city_mesh.add_box((kx, 2.52, kz), (1.45, 0.72, 0.28), main_col, skip_bottom=False)
            city_mesh.add_gable_roof(kx, 2.88, kz, 1.65, 0.42, 0.26, dark_col, inner_col)
            for b_off in (-0.95, 0.95):
                city_mesh.add_tapered_prism_y((kx + b_off, 0.46, kz), 0.11, 0.09, 0.55, 6, main_col)

    return [road_mesh, city_mesh]


def export_glb(meshes: list[MeshBuilder], out_path: Path) -> dict:
    bin_chunks: list[bytes] = []
    buffer_views: list[dict] = []
    accessors: list[dict] = []
    gltf_materials: list[dict] = []
    gltf_meshes: list[dict] = []
    gltf_nodes: list[dict] = []

    def append_bytes(raw: bytes, target: int | None = None) -> int:
        offset = sum(len(c) for c in bin_chunks)
        pad = (4 - (len(raw) % 4)) % 4
        bin_chunks.append(raw + (b"\x00" * pad))
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(raw)}
        if target is not None:
            bv["target"] = target
        idx = len(buffer_views)
        buffer_views.append(bv)
        return idx

    total_tris = 0
    total_verts = 0

    for m_idx, mb in enumerate(meshes):
        v_count = len(mb.positions)
        i_count = len(mb.indices)
        total_verts += v_count
        total_tris += i_count // 3

        pos_bytes = bytearray()
        norm_bytes = bytearray()
        col_bytes = bytearray()
        min_p = [float("inf"), float("inf"), float("inf")]
        max_p = [float("-inf"), float("-inf"), float("-inf")]

        for x, y, z in mb.positions:
            pos_bytes.extend(struct.pack("<3f", x, y, z))
            min_p[0], min_p[1], min_p[2] = min(min_p[0], x), min(min_p[1], y), min(min_p[2], z)
            max_p[0], max_p[1], max_p[2] = max(max_p[0], x), max(max_p[1], y), max(max_p[2], z)

        for nx, ny, nz in mb.normals:
            norm_bytes.extend(struct.pack("<3f", nx, ny, nz))

        for r, g, b, a in mb.colors:
            col_bytes.extend(struct.pack("<4B", r, g, b, a))

        use_u32 = v_count > 65535
        idx_bytes = bytearray()
        for idx in mb.indices:
            idx_bytes.extend(struct.pack("<I" if use_u32 else "<H", idx))

        bv_pos = append_bytes(bytes(pos_bytes), 34962)
        bv_norm = append_bytes(bytes(norm_bytes), 34962)
        bv_col = append_bytes(bytes(col_bytes), 34962)
        bv_idx = append_bytes(bytes(idx_bytes), 34963)

        acc_pos = len(accessors)
        accessors.append(
            {
                "bufferView": bv_pos,
                "componentType": 5126,
                "count": v_count,
                "type": "VEC3",
                "min": min_p,
                "max": max_p,
            }
        )
        acc_norm = len(accessors)
        accessors.append({"bufferView": bv_norm, "componentType": 5126, "count": v_count, "type": "VEC3"})
        acc_col = len(accessors)
        accessors.append(
            {
                "bufferView": bv_col,
                "componentType": 5121,
                "normalized": True,
                "count": v_count,
                "type": "VEC4",
            }
        )
        acc_idx = len(accessors)
        accessors.append(
            {
                "bufferView": bv_idx,
                "componentType": 5125 if use_u32 else 5123,
                "count": i_count,
                "type": "SCALAR",
            }
        )

        gltf_materials.append(
            {
                "name": f"{mb.name}Mat",
                "pbrMetallicRoughness": {
                    "baseColorFactor": [1.0, 1.0, 1.0, 1.0],
                    "metallicFactor": mb.metallic,
                    "roughnessFactor": mb.roughness,
                },
                "doubleSided": False,
            }
        )

        gltf_meshes.append(
            {
                "name": mb.name,
                "primitives": [
                    {
                        "attributes": {
                            "POSITION": acc_pos,
                            "NORMAL": acc_norm,
                            "COLOR_0": acc_col,
                        },
                        "indices": acc_idx,
                        "material": m_idx,
                        "mode": 4,
                    }
                ],
            }
        )
        gltf_nodes.append({"name": mb.name, "mesh": m_idx})

    root_idx = len(gltf_nodes)
    gltf_nodes.append(
        {
            "name": "CitySampleOSM",
            "children": list(range(len(meshes))),
            "extras": {
                "pipeline": "osm_dem_offline_v1_phase3b",
                "wgs84_origin": [LAT0, LON0, H0],
                "scale": [1.0, 1.0, 1.0],
                "offset": [0.0, 0.0, 0.0],
                "extent_m": EXTENT,
                "grid_step_m": GRID_STEP,
                "grid_radius": GRID_RADIUS,
            },
        }
    )

    bin_blob = b"".join(bin_chunks)
    gltf = {
        "asset": {"version": "2.0", "generator": "ShipperSimulator-OSM-DEM-Bake-Phase3B"},
        "scene": 0,
        "scenes": [{"name": "CitySample", "nodes": [root_idx]}],
        "nodes": gltf_nodes,
        "meshes": gltf_meshes,
        "materials": gltf_materials,
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(bin_blob)}],
    }

    json_raw = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    json_pad = (4 - (len(json_raw) % 4)) % 4
    json_chunk = json_raw + (b" " * json_pad)

    total_length = 12 + 8 + len(json_chunk) + 8 + len(bin_blob)
    header = struct.pack("<III", 0x46546C67, 2, total_length)
    chunk0 = struct.pack("<II", len(json_chunk), 0x4E4F534A) + json_chunk
    chunk1 = struct.pack("<II", len(bin_blob), 0x004E4942) + bin_blob

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(header + chunk0 + chunk1)
    return {"vertices": total_verts, "triangles": total_tris, "bytes": total_length}


def main() -> None:
    repo_root = Path(__file__).resolve().parents[1]
    out_path = repo_root / "assets" / "zones" / "city_sample.glb"
    meshes = build_city_meshes()
    stats = export_glb(meshes, out_path)
    print(f"Baked {out_path.relative_to(repo_root)}: {stats['triangles']} tris, {stats['vertices']} verts, {stats['bytes']} bytes")


if __name__ == "__main__":
    main()
