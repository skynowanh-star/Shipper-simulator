#!/usr/bin/env python3
"""Offline low-poly static 3D asset baker for Phase 3B (`res://assets/props/*.glb`).

Generates 4 compact, mobile/iOS-friendly glTF 2.0 (`.glb`) packs using stdlib Python only:
- `assets/props/player_bike.glb`: Player scooter, steering/headlamp/phone, 12-sided wheel, cargo box, taillight & static rider parts.
- `assets/props/traffic_vehicles.glb`: Sculpted low-poly AI car & AI scooter+rider (2 surfaces: paintable + vertex-colored).
- `assets/props/street_props.glb`: Sculpted traffic signal pole with sun-visor hoods & CSGT police booth + officer.
- `assets/props/service_stations.glb`: Sculpted gas station, motorbike repair kiosk & boarding house porch.

All meshes use indexed triangles, flat/faceted normals, and normalized UBYTE4 `COLOR_0` vertex colors
for minimal draw calls and zero texture memory overhead on mobile/iOS.
"""

from __future__ import annotations

import json
import math
import struct
from pathlib import Path


def hex_rgba(hex_str: str, alpha: float = 1.0) -> tuple[int, int, int, int]:
    h = hex_str.lstrip("#")
    r = int(h[0:2], 16) / 255.0
    g = int(h[2:4], 16) / 255.0
    b = int(h[4:6], 16) / 255.0

    def to_lin_u8(c: float) -> int:
        lin = c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
        return max(0, min(255, int(round(lin * 255.0))))

    return (to_lin_u8(r), to_lin_u8(g), to_lin_u8(b), max(0, min(255, int(round(alpha * 255.0)))))


WHITE = (255, 255, 255, 255)


def _vsub(a: tuple[float, float, float], b: tuple[float, float, float]) -> tuple[float, float, float]:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def _vcross(a: tuple[float, float, float], b: tuple[float, float, float]) -> tuple[float, float, float]:
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def _vnorm(v: tuple[float, float, float]) -> tuple[float, float, float]:
    l = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    return (0.0, 1.0, 0.0) if l < 1e-8 else (v[0] / l, v[1] / l, v[2] / l)


class PrimitiveBuilder:
    def __init__(self, material_name: str, roughness: float = 0.78, metallic: float = 0.0) -> None:
        self.material_name = material_name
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
        color: tuple[int, int, int, int],
        normal: tuple[float, float, float] | None = None,
    ) -> None:
        n = normal if normal is not None else _vnorm(_vcross(_vsub(p1, p0), _vsub(p2, p0)))
        base = len(self.positions)
        self.positions.extend([p0, p1, p2, p3])
        self.normals.extend([n, n, n, n])
        self.colors.extend([color, color, color, color])
        self.indices.extend([base, base + 1, base + 2, base, base + 2, base + 3])

    def add_box(
        self,
        center: tuple[float, float, float],
        size: tuple[float, float, float],
        color: tuple[int, int, int, int],
        skip_bottom: bool = False,
    ) -> None:
        cx, cy, cz = center
        hx, hy, hz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
        x0, x1 = cx - hx, cx + hx
        y0, y1 = cy - hy, cy + hy
        z0, z1 = cz - hz, cz + hz
        self.add_quad((x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0), color, (0.0, 1.0, 0.0))
        if not skip_bottom:
            self.add_quad((x0, y0, z1), (x0, y0, z0), (x1, y0, z0), (x1, y0, z1), color, (0.0, -1.0, 0.0))
        self.add_quad((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1), color, (0.0, 0.0, 1.0))
        self.add_quad((x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0), color, (0.0, 0.0, -1.0))
        self.add_quad((x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1), color, (1.0, 0.0, 0.0))
        self.add_quad((x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0), color, (-1.0, 0.0, 0.0))

    def add_tapered_box(
        self,
        center: tuple[float, float, float],
        bot_size: tuple[float, float],
        top_size: tuple[float, float],
        height: float,
        color: tuple[int, int, int, int],
        top_offset: tuple[float, float] = (0.0, 0.0),
        skip_bottom: bool = False,
    ) -> None:
        """Frustum/tapered box with rectangular bottom (bx, bz) and top (tx, tz) shifted by top_offset."""
        cx, cy, cz = center
        y0, y1 = cy - height * 0.5, cy + height * 0.5
        bx, bz = bot_size[0] * 0.5, bot_size[1] * 0.5
        tx, tz = top_size[0] * 0.5, top_size[1] * 0.5
        ox, oz = top_offset
        b0 = (cx - bx, y0, cz - bz)
        b1 = (cx - bx, y0, cz + bz)
        b2 = (cx + bx, y0, cz + bz)
        b3 = (cx + bx, y0, cz - bz)
        t0 = (cx + ox - tx, y1, cz + oz - tz)
        t1 = (cx + ox - tx, y1, cz + oz + tz)
        t2 = (cx + ox + tx, y1, cz + oz + tz)
        t3 = (cx + ox + tx, y1, cz + oz - tz)
        self.add_quad(t0, t1, t2, t3, color, (0.0, 1.0, 0.0))
        if not skip_bottom:
            self.add_quad(b1, b0, b3, b2, color, (0.0, -1.0, 0.0))
        self.add_quad(b1, b2, t2, t1, color)  # +Z
        self.add_quad(b3, b0, t0, t3, color)  # -Z
        self.add_quad(b2, b3, t3, t2, color)  # +X
        self.add_quad(b0, b1, t1, t0, color)  # -X

    def add_prism_y(
        self,
        center: tuple[float, float, float],
        r_bot: float,
        r_top: float,
        height: float,
        sides: int,
        color: tuple[int, int, int, int],
        cap_top: bool = True,
        cap_bottom: bool = True,
    ) -> None:
        cx, cy, cz = center
        y0, y1 = cy - height * 0.5, cy + height * 0.5
        rb, rt = [], []
        for i in range(sides):
            a = 2.0 * math.pi * i / sides
            ca, sa = math.cos(a), math.sin(a)
            rb.append((cx + ca * r_bot, y0, cz + sa * r_bot))
            rt.append((cx + ca * r_top, y1, cz + sa * r_top))
        for i in range(sides):
            ni = (i + 1) % sides
            if r_top <= 1e-4:
                self.add_tri(rb[ni], rb[i], (cx, y1, cz), color)
            else:
                self.add_quad(rb[ni], rb[i], rt[i], rt[ni], color)
        if cap_top and r_top > 1e-4:
            tc = len(self.positions)
            self.positions.append((cx, y1, cz))
            self.normals.append((0.0, 1.0, 0.0))
            self.colors.append(color)
            for p in rt:
                self.positions.append(p)
                self.normals.append((0.0, 1.0, 0.0))
                self.colors.append(color)
            for i in range(sides):
                ni = (i + 1) % sides
                self.indices.extend([tc, tc + 1 + ni, tc + 1 + i])
        if cap_bottom and r_bot > 1e-4:
            bc = len(self.positions)
            self.positions.append((cx, y0, cz))
            self.normals.append((0.0, -1.0, 0.0))
            self.colors.append(color)
            for p in rb:
                self.positions.append(p)
                self.normals.append((0.0, -1.0, 0.0))
                self.colors.append(color)
            for i in range(sides):
                ni = (i + 1) % sides
                self.indices.extend([bc, bc + 1 + i, bc + 1 + ni])

    def add_cyl_x(
        self,
        center: tuple[float, float, float],
        radius: float,
        width: float,
        sides: int,
        color: tuple[int, int, int, int],
        cap: bool = True,
    ) -> None:
        cx, cy, cz = center
        x0, x1 = cx - width * 0.5, cx + width * 0.5
        r0, r1 = [], []
        for i in range(sides):
            a = 2.0 * math.pi * i / sides
            dy, dz = math.cos(a) * radius, math.sin(a) * radius
            r0.append((x0, cy + dy, cz + dz))
            r1.append((x1, cy + dy, cz + dz))
        for i in range(sides):
            ni = (i + 1) % sides
            self.add_quad(r0[i], r1[i], r1[ni], r0[ni], color)
        if cap:
            c0 = len(self.positions)
            self.positions.append((x0, cy, cz))
            self.normals.append((-1.0, 0.0, 0.0))
            self.colors.append(color)
            for p in r0:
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
            for p in r1:
                self.positions.append(p)
                self.normals.append((1.0, 0.0, 0.0))
                self.colors.append(color)
            for i in range(sides):
                ni = (i + 1) % sides
                self.indices.extend([c1, c1 + 1 + i, c1 + 1 + ni])

    def add_cyl_z(
        self,
        center: tuple[float, float, float],
        r_front: float,
        r_back: float,
        length: float,
        sides: int,
        color: tuple[int, int, int, int],
    ) -> None:
        cx, cy, cz = center
        z0, z1 = cz - length * 0.5, cz + length * 0.5
        rf, rb = [], []
        for i in range(sides):
            a = 2.0 * math.pi * i / sides
            ca, sa = math.cos(a), math.sin(a)
            rf.append((cx + ca * r_front, cy + sa * r_front, z0))
            rb.append((cx + ca * r_back, cy + sa * r_back, z1))
        for i in range(sides):
            ni = (i + 1) % sides
            self.add_quad(rb[i], rb[ni], rf[ni], rf[i], color)
        # Front cap (-Z)
        cf = len(self.positions)
        self.positions.append((cx, cy, z0))
        self.normals.append((0.0, 0.0, -1.0))
        self.colors.append(color)
        for p in rf:
            self.positions.append(p)
            self.normals.append((0.0, 0.0, -1.0))
            self.colors.append(color)
        for i in range(sides):
            ni = (i + 1) % sides
            self.indices.extend([cf, cf + 1 + ni, cf + 1 + i])
        # Back cap (+Z)
        cb = len(self.positions)
        self.positions.append((cx, cy, z1))
        self.normals.append((0.0, 0.0, 1.0))
        self.colors.append(color)
        for p in rb:
            self.positions.append(p)
            self.normals.append((0.0, 0.0, 1.0))
            self.colors.append(color)
        for i in range(sides):
            ni = (i + 1) % sides
            self.indices.extend([cb, cb + 1 + i, cb + 1 + ni])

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
        hx, hz = sx * 0.5, sz * 0.5
        x0, x1 = cx - hx, cx + hx
        z0, z1 = cz - hz, cz + hz
        yr = y_base + ridge_h
        self.add_quad((x0, y_base, z0), (x0, y_base, z1), (cx, yr, z1), (cx, yr, z0), color)
        self.add_quad((cx, yr, z0), (cx, yr, z1), (x1, y_base, z1), (x1, y_base, z0), color)
        self.add_tri((x0, y_base, z1), (x1, y_base, z1), (cx, yr, z1), gable_color, (0.0, 0.0, 1.0))
        self.add_tri((x1, y_base, z0), (x0, y_base, z0), (cx, yr, z0), gable_color, (0.0, 0.0, -1.0))


class MeshSpec:
    def __init__(self, name: str, primitives: list[PrimitiveBuilder]) -> None:
        self.name = name
        self.primitives = primitives


def export_glb(meshes: list[MeshSpec], out_path: Path, scene_name: str) -> dict:
    bin_chunks: list[bytes] = []
    buffer_views: list[dict] = []
    accessors: list[dict] = []
    gltf_materials: list[dict] = []
    mat_map: dict[tuple[str, float, float], int] = {}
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

    def get_mat(name: str, roughness: float, metallic: float) -> int:
        key = (name, roughness, metallic)
        if key not in mat_map:
            mat_map[key] = len(gltf_materials)
            gltf_materials.append(
                {
                    "name": name,
                    "pbrMetallicRoughness": {
                        "baseColorFactor": [1.0, 1.0, 1.0, 1.0],
                        "metallicFactor": metallic,
                        "roughnessFactor": roughness,
                    },
                    "doubleSided": False,
                }
            )
        return mat_map[key]

    total_tris = 0
    total_verts = 0

    for m_idx, spec in enumerate(meshes):
        prim_entries = []
        for pb in spec.primitives:
            v_count = len(pb.positions)
            i_count = len(pb.indices)
            total_verts += v_count
            total_tris += i_count // 3

            pos_bytes = bytearray()
            norm_bytes = bytearray()
            col_bytes = bytearray()
            min_p = [float("inf"), float("inf"), float("inf")]
            max_p = [float("-inf"), float("-inf"), float("-inf")]

            for x, y, z in pb.positions:
                pos_bytes.extend(struct.pack("<3f", x, y, z))
                min_p[0], min_p[1], min_p[2] = min(min_p[0], x), min(min_p[1], y), min(min_p[2], z)
                max_p[0], max_p[1], max_p[2] = max(max_p[0], x), max(max_p[1], y), max(max_p[2], z)
            for nx, ny, nz in pb.normals:
                norm_bytes.extend(struct.pack("<3f", nx, ny, nz))
            for r, g, b, a in pb.colors:
                col_bytes.extend(struct.pack("<4B", r, g, b, a))

            use_u32 = v_count > 65535
            idx_bytes = bytearray()
            for idx in pb.indices:
                idx_bytes.extend(struct.pack("<I" if use_u32 else "<H", idx))

            bv_pos = append_bytes(bytes(pos_bytes), 34962)
            bv_norm = append_bytes(bytes(norm_bytes), 34962)
            bv_col = append_bytes(bytes(col_bytes), 34962)
            bv_idx = append_bytes(bytes(idx_bytes), 34963)

            acc_pos = len(accessors)
            accessors.append({"bufferView": bv_pos, "componentType": 5126, "count": v_count, "type": "VEC3", "min": min_p, "max": max_p})
            acc_norm = len(accessors)
            accessors.append({"bufferView": bv_norm, "componentType": 5126, "count": v_count, "type": "VEC3"})
            acc_col = len(accessors)
            accessors.append({"bufferView": bv_col, "componentType": 5121, "normalized": True, "count": v_count, "type": "VEC4"})
            acc_idx = len(accessors)
            accessors.append({"bufferView": bv_idx, "componentType": 5125 if use_u32 else 5123, "count": i_count, "type": "SCALAR"})

            mat_idx = get_mat(pb.material_name, pb.roughness, pb.metallic)
            prim_entries.append(
                {
                    "attributes": {"POSITION": acc_pos, "NORMAL": acc_norm, "COLOR_0": acc_col},
                    "indices": acc_idx,
                    "material": mat_idx,
                    "mode": 4,
                }
            )
        gltf_meshes.append({"name": spec.name, "primitives": prim_entries})
        gltf_nodes.append({"name": spec.name, "mesh": m_idx})

    root_idx = len(gltf_nodes)
    gltf_nodes.append({"name": scene_name, "children": list(range(len(meshes)))})

    bin_blob = b"".join(bin_chunks)
    gltf = {
        "asset": {"version": "2.0", "generator": "ShipperSimulator-Phase3B-AssetBaker"},
        "scene": 0,
        "scenes": [{"name": scene_name, "nodes": [root_idx]}],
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
    return {"meshes": len(meshes), "triangles": total_tris, "vertices": total_verts, "bytes": total_length}


# ============================================================================
# 1. Player Scooter & Shipper (`assets/props/player_bike.glb`)
# ============================================================================
def build_player_bike() -> list[MeshSpec]:
    teal = hex_rgba("#125e68")
    teal_dark = hex_rgba("#0c434a")
    trim = hex_rgba("#dce6ec")
    seat_col = hex_rgba("#222831")
    dark_metal = hex_rgba("#313a45")
    alloy = hex_rgba("#b8c4cf")
    rubber = hex_rgba("#1c2026")
    orange = hex_rgba("#f47c20")
    orange_dark = hex_rgba("#c9560e")
    reflect = hex_rgba("#fde047")
    headlamp = hex_rgba("#fef9c3")
    screen = hex_rgba("#2dd4bf")
    jeans = hex_rgba("#243447")
    shoe = hex_rgba("#334155")
    skin = hex_rgba("#f0bf99")
    helmet = hex_rgba("#137570")
    visor = hex_rgba("#1f2937")

    # BikeBody (centered around Visual/Body at (0, 0.55, 0.06))
    body = PrimitiveBuilder("PlayerBikeMat", roughness=0.55, metallic=0.1)
    # Main tapered underbone chassis
    body.add_tapered_box((0.0, -0.04, 0.08), (0.34, 1.18), (0.46, 1.32), 0.30, teal)
    # Step-through floorboard & engine casing
    body.add_box((0.0, -0.18, -0.18), (0.44, 0.08, 0.54), dark_metal)
    body.add_box((0.0, -0.14, 0.08), (0.36, 0.22, 0.42), alloy)
    # Sculpted front leg-shield fairing (tapered, swept forward)
    body.add_tapered_box((0.0, 0.14, -0.54), (0.58, 0.24), (0.48, 0.18), 0.66, teal, top_offset=(0.0, -0.08))
    # Front white trim nose piece
    body.add_tapered_box((0.0, 0.16, -0.66), (0.34, 0.08), (0.24, 0.06), 0.44, trim, top_offset=(0.0, -0.05))
    # Sculpted front mudguard fender over front wheel
    body.add_tapered_box((0.0, -0.01, -0.78), (0.26, 0.46), (0.18, 0.36), 0.14, teal_dark, top_offset=(0.0, 0.03))
    # Contoured 2-step leather seat
    body.add_tapered_box((0.0, 0.20, -0.06), (0.42, 0.78), (0.36, 0.70), 0.16, seat_col)
    # Rear luggage rack & grab rails
    body.add_box((0.0, 0.23, 0.54), (0.56, 0.05, 0.60), dark_metal)
    body.add_box((-0.24, 0.26, 0.34), (0.04, 0.05, 0.36), alloy)
    body.add_box((0.24, 0.26, 0.34), (0.04, 0.05, 0.36), alloy)
    # Rear mudguard + angled license plate bracket
    body.add_tapered_box((0.0, 0.06, 0.74), (0.28, 0.14), (0.34, 0.18), 0.26, teal_dark)
    body.add_box((0.0, -0.04, 0.80), (0.38, 0.22, 0.03), trim)
    # Angled chrome exhaust pipe on right side (+X)
    body.add_cyl_z((0.26, -0.10, 0.34), 0.042, 0.062, 0.78, 8, alloy)
    body.add_box((0.29, -0.09, 0.40), (0.03, 0.08, 0.42), dark_metal)
    # Rear shock springs
    body.add_prism_y((-0.18, -0.04, 0.56), 0.035, 0.035, 0.32, 6, alloy)
    body.add_prism_y((0.18, -0.04, 0.56), 0.035, 0.035, 0.32, 6, alloy)

    # BikeSteering (origin at Visual/Body/Steering (0, 0.5, -0.58))
    steer = PrimitiveBuilder("PlayerBikeMat", roughness=0.55, metallic=0.1)
    # Tapered handlebar cowl & windshield lip
    steer.add_tapered_box((0.0, 0.06, -0.03), (0.36, 0.24), (0.28, 0.18), 0.20, teal)
    steer.add_tapered_box((0.0, 0.17, -0.06), (0.24, 0.05), (0.18, 0.03), 0.12, visor, top_offset=(0.0, 0.03))
    # Swept handlebar tube & rubber grips
    steer.add_cyl_x((0.0, 0.05, 0.03), 0.028, 0.76, 6, alloy)
    steer.add_cyl_x((-0.34, 0.05, 0.03), 0.038, 0.16, 6, rubber)
    steer.add_cyl_x((0.34, 0.05, 0.03), 0.038, 0.16, 6, rubber)
    # Twin side mirrors
    for sx in (-1.0, 1.0):
        steer.add_prism_y((sx * 0.26, 0.15, 0.01), 0.014, 0.014, 0.16, 4, dark_metal)
        steer.add_tapered_box((sx * 0.30, 0.24, 0.01), (0.12, 0.04), (0.14, 0.04), 0.08, dark_metal)
    # Bright headlamp lens
    steer.add_tapered_box((0.0, 0.05, -0.15), (0.22, 0.05), (0.18, 0.04), 0.12, headlamp)
    # Smartphone GPS mount
    steer.add_box((-0.17, 0.14, 0.02), (0.13, 0.20, 0.03), dark_metal)
    steer.add_box((-0.17, 0.14, 0.038), (0.10, 0.16, 0.01), screen)

    # BikeWheel (axle along X, radius 0.36 m, width 0.17 m)
    wheel = PrimitiveBuilder("PlayerBikeMat", roughness=0.68, metallic=0.1)
    wheel.add_cyl_x((0.0, 0.0, 0.0), 0.36, 0.15, 12, rubber)
    wheel.add_cyl_x((0.0, 0.0, 0.0), 0.23, 0.165, 12, alloy)
    wheel.add_cyl_x((0.0, 0.0, 0.0), 0.09, 0.185, 8, dark_metal)
    # 5 radial spokes
    for k in range(5):
        a = 2.0 * math.pi * k / 5.0
        dy, dz = math.cos(a) * 0.13, math.sin(a) * 0.13
        wheel.add_box((0.0, dy, dz), (0.175, 0.045, 0.045), dark_metal)

    # BikeCargo (insulated delivery box at (0, 1.05, 0.58))
    cargo = PrimitiveBuilder("PlayerBikeMat", roughness=0.65, metallic=0.0)
    cargo.add_tapered_box((0.0, -0.02, 0.0), (0.62, 0.54), (0.66, 0.58), 0.46, orange)
    # Overhanging beveled lid
    cargo.add_tapered_box((0.0, 0.24, 0.0), (0.68, 0.60), (0.60, 0.52), 0.09, orange_dark)
    # Corner straps & bright reflective rear strip
    cargo.add_box((0.0, 0.04, 0.29), (0.34, 0.10, 0.03), reflect)
    for sx in (-0.31, 0.31):
        cargo.add_box((sx, 0.0, 0.0), (0.03, 0.44, 0.08), dark_metal)

    # BikeTaillight (white vertex color so mat_taillight controls brake glow)
    tail = PrimitiveBuilder("TaillightMat", roughness=0.4, metallic=0.0)
    tail.add_tapered_box((0.0, 0.0, 0.0), (0.26, 0.06), (0.30, 0.06), 0.11, WHITE)

    # RiderTorso (white vertex color for apply_shirt_material)
    torso = PrimitiveBuilder("ShirtMat", roughness=0.85, metallic=0.0)
    torso.add_tapered_box((0.0, 0.0, 0.0), (0.44, 0.26), (0.54, 0.32), 0.58, WHITE)
    torso.add_prism_y((0.0, 0.32, -0.02), 0.12, 0.10, 0.08, 6, WHITE)

    # RiderArm (white vertex color for apply_shirt_material)
    arm = PrimitiveBuilder("ShirtMat", roughness=0.85, metallic=0.0)
    arm.add_tapered_box((0.0, 0.0, 0.0), (0.14, 0.38), (0.18, 0.42), 0.15, WHITE)

    # RiderLeg (jeans + sneaker)
    leg = PrimitiveBuilder("PlayerBikeMat", roughness=0.88, metallic=0.0)
    leg.add_tapered_box((0.0, 0.04, 0.0), (0.16, 0.22), (0.20, 0.28), 0.42, jeans)
    leg.add_tapered_box((0.0, -0.20, -0.05), (0.16, 0.28), (0.14, 0.22), 0.12, shoe)

    # RiderHips
    hips = PrimitiveBuilder("PlayerBikeMat", roughness=0.88, metallic=0.0)
    hips.add_tapered_box((0.0, 0.0, 0.0), (0.42, 0.30), (0.46, 0.28), 0.22, jeans)

    # RiderHelmet (rounded low-poly dome + face + dark visor + yellow stripe)
    helm = PrimitiveBuilder("PlayerBikeMat", roughness=0.45, metallic=0.05)
    # Face/head base
    helm.add_prism_y((0.0, -0.06, -0.02), 0.13, 0.14, 0.16, 8, skin)
    # Helmet shell (2-tier tapered octagonal dome)
    helm.add_prism_y((0.0, 0.03, 0.0), 0.175, 0.165, 0.14, 8, helmet, cap_top=False)
    helm.add_prism_y((0.0, 0.13, 0.0), 0.165, 0.09, 0.08, 8, helmet)
    # Curved visor & reflective stripe
    helm.add_tapered_box((0.0, -0.01, -0.15), (0.22, 0.06), (0.20, 0.05), 0.09, visor)
    helm.add_box((0.0, 0.175, 0.0), (0.06, 0.025, 0.24), reflect)

    return [
        MeshSpec("BikeBody", [body]),
        MeshSpec("BikeSteering", [steer]),
        MeshSpec("BikeWheel", [wheel]),
        MeshSpec("BikeCargo", [cargo]),
        MeshSpec("BikeTaillight", [tail]),
        MeshSpec("RiderTorso", [torso]),
        MeshSpec("RiderArm", [arm]),
        MeshSpec("RiderLeg", [leg]),
        MeshSpec("RiderHips", [hips]),
        MeshSpec("RiderHelmet", [helm]),
    ]


# ============================================================================
# 2. Traffic AI Vehicles (`assets/props/traffic_vehicles.glb`)
# ============================================================================
def build_traffic_vehicles() -> list[MeshSpec]:
    glass = hex_rgba("#243447")
    bumper = hex_rgba("#2f3944")
    rubber = hex_rgba("#1c2026")
    alloy = hex_rgba("#c2ccd6")
    headlamp = hex_rgba("#fef9c3")
    taillamp = hex_rgba("#ef4444")
    jacket = hex_rgba("#475569")
    pants = hex_rgba("#1e293b")
    skin = hex_rgba("#f0bf99")

    # AiCar (2 surfaces: 0 = paintable shell, 1 = glass/wheels/lights/bumpers; -Z forward)
    car_paint = PrimitiveBuilder("PaintMat", roughness=0.45, metallic=0.12)
    car_trim = PrimitiveBuilder("TrimMat", roughness=0.72, metallic=0.05)

    # Lower tapered body + sloped hood + trunk
    car_paint.add_tapered_box((0.0, 0.56, 0.0), (1.82, 3.92), (1.72, 3.74), 0.56, WHITE)
    # Cabin roof & pillars
    car_paint.add_tapered_box((0.0, 1.12, 0.16), (1.58, 2.22), (1.36, 1.48), 0.58, WHITE, top_offset=(0.0, 0.08))
    # Side mirrors
    car_paint.add_box((-0.94, 0.92, -0.58), (0.14, 0.09, 0.12), WHITE)
    car_paint.add_box((0.94, 0.92, -0.58), (0.14, 0.09, 0.12), WHITE)

    # Angled windshield, rear window & side window bands
    car_trim.add_tapered_box((0.0, 1.10, 0.16), (1.60, 2.12), (1.39, 1.42), 0.46, glass, top_offset=(0.0, 0.08))
    # Front & rear bumpers + grille
    car_trim.add_box((0.0, 0.34, -1.96), (1.78, 0.24, 0.16), bumper)
    car_trim.add_box((0.0, 0.34, 1.96), (1.78, 0.24, 0.16), bumper)
    car_trim.add_box((0.0, 0.56, -1.93), (0.86, 0.18, 0.08), bumper)
    # Headlights & taillights
    for sx in (-0.64, 0.64):
        car_trim.add_box((sx, 0.62, -1.93), (0.34, 0.15, 0.08), headlamp)
        car_trim.add_box((sx, 0.64, 1.93), (0.36, 0.16, 0.08), taillamp)
    # 4 sculpted wheels
    for sx in (-0.86, 0.86):
        for sz in (-1.24, 1.24):
            car_trim.add_cyl_x((sx, 0.34, sz), 0.34, 0.22, 10, rubber)
            car_trim.add_cyl_x((sx, 0.34, sz), 0.19, 0.24, 8, alloy)

    # AiBike (2 surfaces: 0 = paintable fairing + helmet, 1 = wheels/rider/lights; -Z forward)
    bike_paint = PrimitiveBuilder("PaintMat", roughness=0.5, metallic=0.1)
    bike_trim = PrimitiveBuilder("TrimMat", roughness=0.78, metallic=0.05)

    # Fairing, leg shield & helmet dome
    bike_paint.add_tapered_box((0.0, 0.54, 0.08), (0.34, 1.18), (0.44, 1.28), 0.32, WHITE)
    bike_paint.add_tapered_box((0.0, 0.68, -0.50), (0.50, 0.20), (0.42, 0.16), 0.58, WHITE, top_offset=(0.0, -0.06))
    bike_paint.add_prism_y((0.0, 1.74, 0.04), 0.17, 0.11, 0.22, 8, WHITE)

    # Wheels, seat, handlebars, lights & static rider
    for sz in (-0.66, 0.64):
        bike_trim.add_cyl_x((0.0, 0.32, sz), 0.32, 0.14, 10, rubber)
        bike_trim.add_cyl_x((0.0, 0.32, sz), 0.18, 0.155, 8, alloy)
    bike_trim.add_box((0.0, 0.74, 0.06), (0.38, 0.12, 0.72), bumper)
    bike_trim.add_cyl_x((0.0, 1.02, -0.50), 0.025, 0.68, 6, alloy)
    bike_trim.add_box((0.0, 0.98, -0.62), (0.18, 0.11, 0.06), headlamp)
    bike_trim.add_box((0.0, 0.72, 0.72), (0.20, 0.10, 0.06), taillamp)
    # Static rider torso, arms, legs, face
    bike_trim.add_tapered_box((0.0, 1.24, 0.06), (0.42, 0.26), (0.48, 0.30), 0.56, jacket)
    bike_trim.add_box((-0.27, 1.22, -0.18), (0.13, 0.13, 0.42), jacket)
    bike_trim.add_box((0.27, 1.22, -0.18), (0.13, 0.13, 0.42), jacket)
    bike_trim.add_box((-0.20, 0.80, -0.06), (0.16, 0.46, 0.20), pants)
    bike_trim.add_box((0.20, 0.80, -0.06), (0.16, 0.46, 0.20), pants)
    bike_trim.add_prism_y((0.0, 1.62, 0.02), 0.12, 0.12, 0.14, 6, skin)

    return [
        MeshSpec("AiCar", [car_paint, car_trim]),
        MeshSpec("AiBike", [bike_paint, bike_trim]),
    ]


# ============================================================================
# 3. Street Props: Traffic Signal Pole & CSGT Police Booth (`assets/props/street_props.glb`)
# ============================================================================
def build_street_props() -> list[MeshSpec]:
    # TrafficSignalPole (origin at y = 0, axis-0 facing ±Z; rotate 90° for axis-1)
    pole = PrimitiveBuilder("StreetPropsMat", roughness=0.72, metallic=0.15)
    concrete = hex_rgba("#94a3b8")
    steel = hex_rgba("#475569")
    housing = hex_rgba("#1e293b")
    hood = hex_rgba("#0f172a")
    stripe_y = hex_rgba("#facc15")

    # Concrete plinth base + hazard collar
    pole.add_prism_y((0.0, 0.22, 0.0), 0.26, 0.20, 0.44, 6, concrete, cap_bottom=False)
    pole.add_prism_y((0.0, 0.56, 0.0), 0.12, 0.11, 0.24, 6, stripe_y, cap_bottom=False)
    # Tapered octagonal steel post
    pole.add_prism_y((0.0, 2.25, 0.0), 0.105, 0.075, 3.16, 6, steel, cap_bottom=False)
    # Decorative finial cap
    pole.add_prism_y((0.0, 4.18, 0.0), 0.10, 0.02, 0.16, 6, steel)
    # Chamfered signal lamp housing centered at y = 3.55 m
    pole.add_tapered_box((0.0, 3.55, 0.0), (0.42, 0.38), (0.44, 0.40), 1.06, housing)
    # 3 protective sun-visor hoods on both +Z and -Z faces (matching bulbs at y = 3.85, 3.55, 3.25)
    for face in (-1.0, 1.0):
        for ky in (3.85, 3.55, 3.25):
            pole.add_tapered_box(
                (0.0, ky + 0.11, face * 0.27),
                (0.24, 0.15),
                (0.20, 0.12),
                0.04,
                hood,
                skip_bottom=True,
            )

    # PoliceBooth (Vietnamese CSGT octagon booth + static uniformed officer)
    booth = PrimitiveBuilder("StreetPropsMat", roughness=0.72, metallic=0.05)
    csgt_blue = hex_rgba("#1d4ed8")
    csgt_white = hex_rgba("#f1f5f9")
    csgt_glass = hex_rgba("#7dd3fc")
    csgt_roof = hex_rgba("#e2e8f0")
    beacon_blue = hex_rgba("#38bdf8")
    beacon_amber = hex_rgba("#facc15")
    khaki = hex_rgba("#c8a951")
    vest_lime = hex_rgba("#bef264")
    boots = hex_rgba("#1f2937")
    skin = hex_rgba("#f0bf99")

    # Elevated octagonal concrete platform
    booth.add_prism_y((0.0, 0.10, 0.0), 1.08, 1.02, 0.20, 8, concrete, cap_bottom=False)
    # Lower blue booth body + white reflective band
    booth.add_prism_y((0.0, 0.68, 0.0), 0.88, 0.86, 0.96, 8, csgt_blue, cap_bottom=False)
    booth.add_prism_y((0.0, 1.12, 0.0), 0.89, 0.89, 0.14, 8, csgt_white, cap_bottom=False)
    # Wrap-around glass window turret + corner mullions
    booth.add_prism_y((0.0, 1.62, 0.0), 0.80, 0.80, 0.86, 8, csgt_glass, cap_bottom=False)
    for k in range(4):
        a = math.pi * 0.25 + k * math.pi * 0.5
        booth.add_box((math.cos(a) * 0.78, 1.62, math.sin(a) * 0.78), (0.09, 0.90, 0.09), csgt_blue)
    # Overhanging sloped pagoda/octagonal roof + roof beacon
    booth.add_prism_y((0.0, 2.16, 0.0), 1.24, 1.08, 0.18, 8, csgt_roof)
    booth.add_prism_y((0.0, 2.38, 0.0), 1.06, 0.26, 0.28, 8, csgt_blue)
    booth.add_prism_y((0.0, 2.60, 0.0), 0.18, 0.14, 0.18, 8, beacon_blue)
    booth.add_prism_y((0.0, 2.71, 0.0), 0.12, 0.08, 0.06, 8, beacon_amber)

    # Static uniformed CSGT officer standing at (0.0, 0.0, 1.32)
    ox, oz = 0.0, 1.32
    booth.add_box((ox - 0.11, 0.42, oz), (0.15, 0.82, 0.18), khaki)
    booth.add_box((ox + 0.11, 0.42, oz), (0.15, 0.82, 0.18), khaki)
    booth.add_box((ox - 0.11, 0.08, oz + 0.03), (0.16, 0.16, 0.24), boots)
    booth.add_box((ox + 0.11, 0.08, oz + 0.03), (0.16, 0.16, 0.24), boots)
    # Torso with reflective lime traffic vest
    booth.add_tapered_box((ox, 1.12, oz), (0.40, 0.24), (0.46, 0.26), 0.58, khaki)
    booth.add_box((ox, 1.12, oz), (0.44, 0.42, 0.28), vest_lime)
    # Arms
    booth.add_box((ox - 0.29, 1.08, oz), (0.13, 0.48, 0.14), khaki)
    booth.add_box((ox + 0.29, 1.08, oz), (0.13, 0.48, 0.14), khaki)
    # Head & peaked CSGT cap
    booth.add_prism_y((ox, 1.54, oz), 0.13, 0.12, 0.22, 8, skin)
    booth.add_prism_y((ox, 1.69, oz), 0.16, 0.18, 0.10, 8, khaki)
    booth.add_box((ox, 1.64, oz + 0.14), (0.20, 0.03, 0.14), boots)

    return [
        MeshSpec("TrafficSignalPole", [pole]),
        MeshSpec("PoliceBooth", [booth]),
    ]


# ============================================================================
# 4. Roadside Service Stations (`assets/props/service_stations.glb`)
# ============================================================================
def build_service_stations() -> list[MeshSpec]:
    # All 3 kiosks are positioned on the sidewalk at +X = 5.4 (or rotated for room) relative to pad center (0,0,0),
    # with subtle road-level pad at (0, 0.04, 0) and kiosk footprint strictly within x ∈ [4.65, 6.45] so it never
    # blocks the 9 m road ([-4.5, 4.5]) or clips into townhouses (x >= 6.55).
    slate = hex_rgba("#334155")
    white = hex_rgba("#f8fafc")
    concrete = hex_rgba("#cbd5e1")
    rubber = hex_rgba("#1f2937")
    red = hex_rgba("#dc2626")
    red_soft = hex_rgba("#fca5a5")
    yellow = hex_rgba("#facc15")
    blue = hex_rgba("#2563eb")
    blue_soft = hex_rgba("#93c5fd")
    green = hex_rgba("#16a34a")
    green_soft = hex_rgba("#86efac")
    cream = hex_rgba("#fef3c7")
    terracotta = hex_rgba("#c2410c")
    pink_flower = hex_rgba("#ec4899")
    leaf = hex_rgba("#15803d")

    # 1) ServiceGas (TRẠM XĂNG)
    gas = PrimitiveBuilder("ServiceMat", roughness=0.72, metallic=0.08)
    # Subtle road interaction pad
    gas.add_box((0.0, 0.03, 0.0), (4.8, 0.03, 4.8), red, skip_bottom=True)
    gas.add_box((0.0, 0.045, 0.0), (3.1, 0.02, 3.1), red_soft, skip_bottom=True)
    # Sidewalk concrete island at x = 5.55
    gas.add_box((5.55, 0.24, 0.0), (1.75, 0.14, 5.2), concrete, skip_bottom=True)
    # Twin canopy columns
    for sz in (-2.0, 2.0):
        gas.add_prism_y((5.55, 1.85, sz), 0.15, 0.13, 3.1, 6, white, cap_bottom=False)
        gas.add_prism_y((5.55, 0.65, sz), 0.18, 0.17, 0.55, 6, red, cap_bottom=False)
    # Iconic red-and-yellow gas station canopy fascia
    gas.add_box((5.45, 3.48, 0.0), (2.25, 0.42, 5.6), red)
    gas.add_box((5.45, 3.24, 0.0), (2.30, 0.12, 5.66), yellow)
    gas.add_box((5.45, 3.72, 0.0), (2.15, 0.08, 5.45), white)
    # 2 sculpted fuel pumps with screen & hose
    for sz in (-0.78, 0.78):
        gas.add_tapered_box((5.45, 1.05, sz), (0.62, 0.72), (0.54, 0.66), 1.50, white)
        gas.add_box((5.45, 1.86, sz), (0.58, 0.16, 0.70), red)
        gas.add_box((5.14, 1.38, sz), (0.06, 0.36, 0.46), slate)
        gas.add_box((5.14, 0.75, sz), (0.06, 0.52, 0.52), red)
        gas.add_box((5.45, 1.15, sz + 0.38), (0.10, 0.72, 0.08), rubber)

    # 2) ServiceRepair (TIỆM SỬA XE)
    rep = PrimitiveBuilder("ServiceMat", roughness=0.76, metallic=0.08)
    rep.add_box((0.0, 0.03, 0.0), (4.8, 0.03, 4.8), blue, skip_bottom=True)
    rep.add_box((0.0, 0.045, 0.0), (3.1, 0.02, 3.1), blue_soft, skip_bottom=True)
    # Concrete apron + twin awning posts
    rep.add_box((5.55, 0.24, 0.0), (1.75, 0.14, 4.8), concrete, skip_bottom=True)
    for sz in (-1.95, 1.95):
        rep.add_prism_y((4.85, 1.60, sz), 0.09, 0.08, 2.6, 6, slate, cap_bottom=False)
        rep.add_prism_y((6.25, 1.80, sz), 0.09, 0.08, 3.0, 6, slate, cap_bottom=False)
    # Sloped corrugated blue-and-white mechanic awning + signboard
    rep.add_gable_roof(5.55, 2.86, 0.0, 2.05, 4.8, 0.45, blue, white)
    rep.add_box((4.78, 3.02, 0.0), (0.14, 0.56, 4.2), blue)
    rep.add_box((4.70, 3.02, 0.0), (0.04, 0.36, 3.8), white)
    # Red rolling mechanic tool chest
    rep.add_box((5.75, 0.85, -1.05), (0.72, 1.08, 1.15), red)
    rep.add_box((5.36, 1.05, -1.05), (0.05, 0.12, 0.92), white)
    rep.add_box((5.36, 0.72, -1.05), (0.05, 0.12, 0.92), white)
    # Blue air compressor tank
    rep.add_cyl_x((5.65, 0.62, 0.25), 0.24, 0.92, 8, blue)
    rep.add_box((5.65, 0.92, 0.25), (0.34, 0.24, 0.30), slate)
    # Spare motorbike tires stack
    for k in range(3):
        rep.add_prism_y((5.68, 0.42 + k * 0.20, 1.38), 0.36, 0.36, 0.18, 10, rubber)

    # 3) ServiceRoom (PHÒNG TRỌ - nghỉ trưa)
    rm = PrimitiveBuilder("ServiceMat", roughness=0.82, metallic=0.0)
    rm.add_box((0.0, 0.03, 0.0), (4.8, 0.03, 4.8), green, skip_bottom=True)
    rm.add_box((0.0, 0.045, 0.0), (3.1, 0.02, 3.1), green_soft, skip_bottom=True)
    # Boarding house porch at x = 5.55 (services.gd rotates the porch for room at (-16,0) to sit on sidewalk!)
    rm.add_box((5.55, 0.24, 0.0), (1.75, 0.14, 4.8), concrete, skip_bottom=True)
    # Cream plaster back wall + warm glowing doorway
    rm.add_box((6.20, 1.55, 0.0), (0.42, 2.55, 4.2), cream)
    rm.add_box((5.96, 1.28, 0.0), (0.12, 2.02, 1.45), hex_rgba("#fde68a"))
    # Twin green iron gate pillars
    for sz in (-1.85, 1.85):
        rm.add_box((4.88, 1.45, sz), (0.28, 2.35, 0.28), green)
        rm.add_box((4.88, 2.66, sz), (0.36, 0.14, 0.36), cream)
    # Terracotta tiled gable porch roof + hanging green signboard
    rm.add_gable_roof(5.55, 2.74, 0.0, 2.05, 4.7, 0.68, terracotta, cream)
    rm.add_box((4.78, 2.95, 0.0), (0.14, 0.56, 3.6), green)
    rm.add_box((4.70, 2.95, 0.0), (0.04, 0.38, 3.2), cream)
    # Potted bougainvillea bushes flanking entrance
    for sz in (-1.25, 1.25):
        rm.add_prism_y((5.28, 0.52, sz), 0.22, 0.28, 0.42, 6, terracotta)
        rm.add_prism_y((5.28, 0.92, sz), 0.34, 0.22, 0.45, 6, leaf)
        rm.add_prism_y((5.28, 1.18, sz), 0.24, 0.10, 0.22, 6, pink_flower)

    return [
        MeshSpec("ServiceGas", [gas]),
        MeshSpec("ServiceRepair", [rep]),
        MeshSpec("ServiceRoom", [rm]),
    ]


def main() -> None:
    repo_root = Path(__file__).resolve().parents[1]
    props_dir = repo_root / "assets" / "props"
    packs = [
        ("player_bike.glb", "PlayerBikePack", build_player_bike()),
        ("traffic_vehicles.glb", "TrafficVehiclesPack", build_traffic_vehicles()),
        ("street_props.glb", "StreetPropsPack", build_street_props()),
        ("service_stations.glb", "ServiceStationsPack", build_service_stations()),
    ]
    total_tris = 0
    total_bytes = 0
    for fname, scene_name, specs in packs:
        out = props_dir / fname
        stats = export_glb(specs, out, scene_name)
        total_tris += stats["triangles"]
        total_bytes += stats["bytes"]
        print(
            f"Baked {out.relative_to(repo_root)}: {stats['meshes']} meshes, "
            f"{stats['triangles']} tris, {stats['vertices']} verts, {stats['bytes']} bytes"
        )
    print(f"Total props: {total_tris} tris, {total_bytes} bytes")


if __name__ == "__main__":
    main()
