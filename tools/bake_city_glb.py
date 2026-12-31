#!/usr/bin/env python3
"""Offline OSM + DEM static bake tool for `res://assets/zones/city_sample.glb`.

Follows `docs/osm_dem_pipeline.md`:
- Reads WGS84 local projection parameters `(lat0, lon0, h0)` and flat Saigon DEM (`y = 0`).
- Projects road network (5x5 major grid at 32 m step, 9 m road width + Saigon alleys `hẻm`),
  crosswalks/markings, sidewalks, low-poly Saigon townhouses (awnings, balconies, rooftop water tanks),
  landmarks (trees, street lamps, corner markers), stop pads/kiosks, and perimeter edge barriers (`±72 m`)
  into a compact binary glTF 2.0 (`.glb`) asset with vertex colors (`COLOR_0`) and normals (`NORMAL`).
- Zero runtime XML/DEM parsing on mobile; scale = `(1, 1, 1)`, offset = `(0, 0, 0)` in Godot meters.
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


def hex_rgba(hex_str: str, alpha: float = 1.0) -> tuple[float, float, float, float]:
    h = hex_str.lstrip("#")
    r = int(h[0:2], 16) / 255.0
    g = int(h[2:4], 16) / 255.0
    b = int(h[4:6], 16) / 255.0
    # Convert sRGB hex color to linear RGB for glTF 2.0 COLOR_0 vertex color attribute
    def to_lin(c: float) -> float:
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    return (to_lin(r), to_lin(g), to_lin(b), alpha)


class MeshBuilder:
    def __init__(self, name: str, roughness: float = 0.92, metallic: float = 0.0) -> None:
        self.name = name
        self.roughness = roughness
        self.metallic = metallic
        self.positions: list[tuple[float, float, float]] = []
        self.normals: list[tuple[float, float, float]] = []
        self.colors: list[tuple[float, float, float, float]] = []
        self.indices: list[int] = []

    def add_quad(
        self,
        p0: tuple[float, float, float],
        p1: tuple[float, float, float],
        p2: tuple[float, float, float],
        p3: tuple[float, float, float],
        normal: tuple[float, float, float],
        color: tuple[float, float, float, float],
    ) -> None:
        base = len(self.positions)
        self.positions.extend([p0, p1, p2, p3])
        self.normals.extend([normal, normal, normal, normal])
        self.colors.extend([color, color, color, color])
        # Counter-clockwise winding when viewed from outside (right-handed +Y up)
        self.indices.extend([base, base + 1, base + 2, base, base + 2, base + 3])

    def add_box(
        self,
        center: tuple[float, float, float],
        size: tuple[float, float, float],
        color: tuple[float, float, float, float],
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
        color: tuple[float, float, float, float],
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

    def add_prism_y(
        self,
        center: tuple[float, float, float],
        radius: float,
        height: float,
        sides: int,
        color: tuple[float, float, float, float],
    ) -> None:
        cx, cy, cz = center
        y0, y1 = cy - height * 0.5, cy + height * 0.5
        ring_bot: list[tuple[float, float, float]] = []
        ring_top: list[tuple[float, float, float]] = []
        for i in range(sides):
            ang = (2.0 * math.pi * i) / sides
            px = cx + math.cos(ang) * radius
            pz = cz + math.sin(ang) * radius
            ring_bot.append((px, y0, pz))
            ring_top.append((px, y1, pz))
        for i in range(sides):
            ni = (i + 1) % sides
            ang_mid = (2.0 * math.pi * (i + 0.5)) / sides
            nx, nz = math.cos(ang_mid), math.sin(ang_mid)
            self.add_quad(ring_bot[ni], ring_bot[i], ring_top[i], ring_top[ni], (nx, 0.0, nz), color)
        # Top cap fan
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


def build_city_meshes() -> list[MeshBuilder]:
    rng = random.Random(2026)
    span = EXTENT * 2.0
    half_road = ROAD_WIDTH * 0.5

    road_mesh = MeshBuilder("RoadSurface", roughness=0.88, metallic=0.0)
    city_mesh = MeshBuilder("CityStatic", roughness=0.93, metallic=0.0)

    # 1. DEM flat ground base + main asphalt & 5x5 street network + hẻm (alleys)
    city_mesh.add_flat_rect(0.0, -0.01, 0.0, span + 24.0, span + 24.0, hex_rgba("#7d8c7c"))
    road_mesh.add_flat_rect(0.0, 0.008, 0.0, span, span, hex_rgba("#353e47"))

    for i in range(-GRID_RADIUS, GRID_RADIUS + 1):
        coord = i * GRID_STEP
        road_mesh.add_flat_rect(coord, 0.020, 0.0, ROAD_WIDTH, span, hex_rgba("#39424c"))
        road_mesh.add_flat_rect(0.0, 0.023, coord, span, ROAD_WIDTH, hex_rgba("#39424c"))
        # Intersection box highlight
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

    # 2. City blocks: sidewalks, Saigon alleys (hẻm), low-poly townhouses & neighborhood landmarks
    facade_palette = [
        hex_rgba("#f3c995"),
        hex_rgba("#9fd0c4"),
        hex_rgba("#e9dfbe"),
        hex_rgba("#e5a596"),
        hex_rgba("#b8cbe0"),
        hex_rgba("#f0b887"),
        hex_rgba("#c8d7b8"),
    ]
    awning_palette = [
        hex_rgba("#167c70"),
        hex_rgba("#d9653b"),
        hex_rgba("#2c6fb2"),
        hex_rgba("#d48b28"),
        hex_rgba("#b84444"),
    ]

    for gx in range(-GRID_RADIUS, GRID_RADIUS):
        for gz in range(-GRID_RADIUS, GRID_RADIUS):
            cx = (gx + 0.5) * GRID_STEP
            cz = (gz + 0.5) * GRID_STEP

            # Sidewalk curb + tile + Saigon narrow alley (hẻm) cutting between the two townhouse rows
            city_mesh.add_box((cx, 0.09, cz), (22.5, 0.18, 22.5), hex_rgba("#bfbba9"))
            city_mesh.add_flat_rect(cx, 0.185, cz, 21.4, 21.4, hex_rgba("#dcd6c3"))
            city_mesh.add_flat_rect(cx, 0.192, cz, 2.5, 22.4, hex_rgba("#9e998b"))
            # Alley entrance archway / hẻm gate landmark on south side of central blocks
            if (gx + gz) % 2 == 0:
                gate_z = cz + 10.6
                city_mesh.add_box((cx - 1.25, 1.55, gate_z), (0.24, 2.75, 0.24), hex_rgba("#1d4ed8"))
                city_mesh.add_box((cx + 1.25, 1.55, gate_z), (0.24, 2.75, 0.24), hex_rgba("#1d4ed8"))
                city_mesh.add_box((cx, 2.95, gate_z), (2.9, 0.42, 0.28), hex_rgba("#2563eb"))

            # Landmarks: Market hall in block (-1, -1) and Corner Clock/Office tower in block (1, 0)
            is_market_block = gx == -1 and gz == -1
            is_plaza_block = gx == 0 and gz == 0

            for row_side in (-1, 1):
                row_x = cx + row_side * 5.35
                for slot in (-1, 0, 1):
                    lot_z = cz + slot * 5.95
                    if is_market_block and slot == 0:
                        # Mini Saigon neighborhood market roof landmark
                        h = 7.4
                        city_mesh.add_box((row_x, h * 0.5 + 0.19, lot_z), (7.9, h, 5.85), hex_rgba("#f4d58d"))
                        city_mesh.add_box((row_x, h + 0.45, lot_z), (8.4, 0.55, 6.2), hex_rgba("#b84444"))
                        city_mesh.add_box((row_x + row_side * 2.2, h + 1.25, lot_z), (3.2, 1.1, 3.2), hex_rgba("#f3c995"))
                        continue

                    h = float(rng.randint(6, 11)) + rng.uniform(-0.3, 0.4)
                    if is_plaza_block and row_side == 1 and slot == 0:
                        h = 13.8  # Central office landmark
                    w = 5.75
                    d = 7.9
                    facade = facade_palette[rng.randrange(len(facade_palette))]
                    awning_col = awning_palette[rng.randrange(len(awning_palette))]
                    city_mesh.add_box((row_x, h * 0.5 + 0.19, lot_z), (d, h, w), facade)
                    city_mesh.add_box((row_x, h + 0.37, lot_z), (d + 0.35, 0.36, w + 0.25), hex_rgba("#756860"))

                    front_x = row_x + row_side * (d * 0.5 + 0.04)
                    city_mesh.add_box((front_x, 1.45, lot_z), (0.12, 2.45, 3.3), hex_rgba("#2c3c46"))
                    city_mesh.add_box((front_x + row_side * 0.05, 3.05, lot_z), (0.16, 0.68, 4.4), awning_col)
                    city_mesh.add_box((front_x + row_side * 0.85, 2.62, lot_z), (1.75, 0.14, 4.9), awning_col, skip_bottom=False)

                    if h >= 6.5:
                        city_mesh.add_box((front_x + row_side * 0.45, 4.55, lot_z), (0.95, 0.16, 4.3), hex_rgba("#d9d4c7"), skip_bottom=False)
                        city_mesh.add_box((front_x + row_side * 0.86, 4.98, lot_z), (0.10, 0.72, 4.3), hex_rgba("#46555f"))
                        win_col = hex_rgba("#ffe39f") if rng.random() < 0.45 else hex_rgba("#4a6675")
                        city_mesh.add_box((front_x, 5.45, lot_z), (0.10, 1.35, 2.2), win_col)
                    if h >= 9.2:
                        win_top = hex_rgba("#ffe39f") if rng.random() < 0.35 else hex_rgba("#425c6b")
                        city_mesh.add_box((front_x, 8.1, lot_z), (0.10, 1.25, 2.2), win_top)
                    if rng.random() < 0.45:
                        tx = row_x - row_side * 1.1
                        tz = lot_z + rng.uniform(-1.1, 1.1)
                        city_mesh.add_box((tx, h + 0.62, tz), (1.1, 0.24, 0.8), hex_rgba("#475569"))
                        city_mesh.add_box((tx, h + 1.12, tz), (1.22, 0.76, 0.76), hex_rgba("#cbd5e1"))

            # Corner trees & street lamp
            for tx, tz in ((cx - 9.3, cz - 9.3), (cx + 9.3, cz + 9.3)):
                city_mesh.add_box((tx, 0.33, tz), (1.45, 0.28, 1.45), hex_rgba("#8c877a"))
                city_mesh.add_prism_y((tx, 1.42, tz), 0.22, 2.2, 6, hex_rgba("#7c5e42"))
                city_mesh.add_prism_y((tx, 2.95, tz), 1.28, 1.65, 7, hex_rgba("#478f5b"))
                city_mesh.add_prism_y((tx + 0.2, 3.95, tz - 0.12), 0.88, 1.2, 7, hex_rgba("#61ab6e"))

            lx, lz = cx - 9.8, cz + 9.8
            city_mesh.add_box((lx, 2.49, lz), (0.16, 4.6, 0.16), hex_rgba("#475569"))
            city_mesh.add_box((lx + 0.55, 4.71, lz), (1.2, 0.12, 0.14), hex_rgba("#475569"), skip_bottom=False)
            city_mesh.add_box((lx + 1.0, 4.61, lz), (0.36, 0.12, 0.24), hex_rgba("#fde68a"), skip_bottom=False)

    # 3. Perimeter barriers (±72 m) & end-of-road warning stripes/boards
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
                for k in range(-2, 3):
                    tone = hex_rgba("#facc15") if k % 2 == 0 else hex_rgba("#1f2937")
                    step_a = k * (ROAD_WIDTH / 5.0)
                    hx = px + ac_x * step_a + in_x * 0.5
                    hz = pz + ac_z * step_a + in_z * 0.5
                    sx = (ROAD_WIDTH / 5.0) if axis == 0 else 0.9
                    sz = 0.9 if axis == 0 else (ROAD_WIDTH / 5.0)
                    city_mesh.add_box((hx, 0.04, hz), (sx, 0.05, sz), tone)
                for post_side in (-1.0, 1.0):
                    p_off = post_side * (ROAD_WIDTH * 0.5 + 0.4)
                    city_mesh.add_box(
                        (px + ac_x * p_off + in_x * 1.2, 1.1, pz + ac_z * p_off + in_z * 1.2),
                        (0.18, 2.2, 0.18),
                        hex_rgba("#334155"),
                    )
                city_mesh.add_box(
                    (px + in_x * 1.2, 2.6, pz + in_z * 1.2),
                    (ROAD_WIDTH * 0.8, 0.9, 0.14) if axis == 0 else (0.14, 0.9, ROAD_WIDTH * 0.8),
                    hex_rgba("#dc2626"),
                    skip_bottom=False,
                )

    # 4. 8 Pickup / Delivery Stop Pads & Sidewalk Kiosks synced with Config.STOPS
    for idx, stop in enumerate(STOPS):
        is_pickup = idx < 4
        gx, gz = stop["grid"]
        px, pz = gx * GRID_STEP, gz * GRID_STEP
        main_col = hex_rgba("#f59e0b") if is_pickup else hex_rgba("#14b8a6")
        inner_col = hex_rgba("#fef3c7") if is_pickup else hex_rgba("#ccfbf1")
        city_mesh.add_flat_rect(px, 0.038, pz, 4.4, 4.4, main_col)
        city_mesh.add_flat_rect(px, 0.043, pz, 2.8, 2.8, inner_col)

        side_x = -6.1 if gx >= GRID_RADIUS else 6.1
        side_z = -6.1 if gz >= GRID_RADIUS else 6.1
        kx, kz = px + side_x, pz + side_z
        city_mesh.add_box((kx, 1.34, kz), (0.22, 2.3, 0.22), hex_rgba("#334155"))
        city_mesh.add_box((kx, 2.54, kz), (1.55, 0.72, 0.24), main_col, skip_bottom=False)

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
            col_bytes.extend(struct.pack("<4f", r, g, b, a))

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
        accessors.append({"bufferView": bv_col, "componentType": 5126, "count": v_count, "type": "VEC4"})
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
                "pipeline": "osm_dem_offline_v1",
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
        "asset": {"version": "2.0", "generator": "ShipperSimulator-OSM-DEM-Bake-Phase3A"},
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
