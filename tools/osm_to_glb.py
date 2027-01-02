#!/usr/bin/env python3
"""Offline OSM XML + optional geographic ASCII DEM -> static low-poly GLB + metadata.

Python 3.10+, standard library only. All geometry is baked in local meters;
no network services, Godot runtime or GIS packages are required.
"""
from __future__ import annotations

import argparse
import json
import math
import re
import struct
import sys
import xml.etree.ElementTree as ET
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path

XY = tuple[float, float]  # east, south in unscaled meters
XYZ = tuple[float, float, float]
BBox = tuple[float, float, float, float]  # west, south, east, north
EPS = 1e-7
LAT_METERS = 110540.0
LON_METERS = 111320.0
DEMO_BBOX = (106.700, 10.770, 106.703, 10.773)
ZONE_IDS = ("city", "rural", "mountain")
ZONE_MANIFEST = Path(__file__).resolve().parents[1] / "data" / "zones_manifest.json"
ROAD_WIDTHS = {
    "motorway": 12., "trunk": 10., "primary": 9., "secondary": 8.,
    "tertiary": 7., "residential": 6., "unclassified": 6., "service": 4.,
    "living_street": 4., "track": 3., "road": 5.,
}
ROAD_WIDTHS.update({k + "_link": 5. for k in ("motorway", "trunk", "primary", "secondary", "tertiary")})
FOOD = {"restaurant", "cafe", "fast_food", "food_court", "ice_cream", "bakery", "bar", "pub"}
DROP_BUILDINGS = {"apartments", "house", "residential", "detached", "terrace",
                  "dormitory", "commercial", "office", "retail", "hotel", "yes"}
MATERIALS = (
    ("Terrain", (0.40, 0.53, 0.34, 1.0)),
    ("Roads", (0.21, 0.24, 0.26, 1.0)),
    ("BuildingWalls", (0.82, 0.70, 0.51, 1.0)),
    ("BuildingRoofs", (0.54, 0.32, 0.25, 1.0)),
)


@dataclass
class Node:
    lat: float
    lon: float
    tags: dict[str, str]


@dataclass
class Way:
    id: str
    refs: list[str]
    tags: dict[str, str]


@dataclass
class Edge:
    a: XY
    b: XY
    width: float
    way: str


def validate_bbox(bbox: BBox) -> BBox:
    w, s, e, n = bbox
    if not all(math.isfinite(v) for v in bbox) or not (-180 <= w < e <= 180 and -85 <= s < n <= 85):
        raise ValueError("bbox must be west south east north (WGS84 degrees, no antimeridian)")
    return bbox


def tags_of(elem):
    return {t.get("k"): t.get("v", "") for t in elem.findall("tag") if t.get("k") is not None}


def read_osm(path: Path):
    nodes: dict[str, Node] = {}
    ways: list[Way] = []
    bounds = None
    relations = 0
    # iterparse avoids holding the entire XML tree in memory. Store only nodes/ways.
    events = ET.iterparse(path, events=("start", "end"))
    _, root = next(events)
    if root.tag != "osm":
        raise ValueError("expected OSM XML <osm> root, not .pbf or Overpass JSON")
    synthetic = root.get("generator") == "shipper-synthetic-fixture"
    for event, elem in events:
        if event != "end":
            continue
        if elem.tag == "bounds":
            bounds = validate_bbox(tuple(float(elem.attrib[k]) for k in ("minlon", "minlat", "maxlon", "maxlat")))
        elif elem.tag == "node":
            lat, lon = float(elem.attrib["lat"]), float(elem.attrib["lon"])
            if not (math.isfinite(lat) and math.isfinite(lon) and -90 <= lat <= 90 and -180 <= lon <= 180):
                raise ValueError(f"invalid coordinates on OSM node {elem.get('id')}")
            nodes[elem.attrib["id"]] = Node(lat, lon, tags_of(elem))
        elif elem.tag == "way":
            ways.append(Way(elem.attrib["id"], [nd.attrib["ref"] for nd in elem.findall("nd")], tags_of(elem)))
        elif elem.tag == "relation":
            relations += 1
        else:
            continue
        elem.clear()
        root.remove(elem)
    if not nodes:
        raise ValueError("OSM contains no nodes")
    return nodes, ways, bounds, relations, synthetic


def demo_data(bbox: BBox):
    """Explicitly fictional small cross-road and blocks; never presented as real OSM."""
    w, s, e, n = bbox
    nodes: dict[str, Node] = {}
    ways: list[Way] = []

    def node(u, v, tags=None):
        ident = str(len(nodes) + 1)
        nodes[ident] = Node(s + (n - s) * v, w + (e - w) * u, tags or {})
        return ident

    def way(refs, tags):
        ways.append(Way(str(1000 + len(ways)), refs, tags))

    center = node(.5, .5)
    way([node(.02, .5), center, node(.98, .5)], {"highway": "residential", "width": "7"})
    way([node(.5, .02), center, node(.5, .98)], {"highway": "tertiary"})
    for u, v in ((.43, .26), (.57, .26), (.43, .74), (.57, .74)):
        for dy in (-.04, .04):
            x, y = u, v + dy
            ring = [node(x - .025, y - .025), node(x + .025, y - .025),
                    node(x + .025, y + .025), node(x - .025, y + .025)]
            pickup = dy < 0
            tag = {"building": "retail" if pickup else "apartments",
                   "building:levels": "2", "name": "Demo shop" if pickup else "Demo home"}
            if pickup:
                tag["amenity"] = "cafe"
            way(ring + ring[:1], tag)
    return nodes, ways


@dataclass
class Projection:
    bbox: BBox
    scale: float
    origin_height: float = 0.

    def __post_init__(self):
        w, s, e, n = self.bbox
        self.lat0, self.lon0 = (s + n) / 2, (w + e) / 2
        self.lon_m = LON_METERS * math.cos(math.radians(self.lat0))
        self.xmin, self.zmax = self.xy(s, w)
        self.xmax, self.zmin = self.xy(n, e)

    def xy(self, lat, lon) -> XY:
        return (lon - self.lon0) * self.lon_m, -(lat - self.lat0) * LAT_METERS

    def latlon(self, p: XY):
        return self.lat0 - p[1] / LAT_METERS, self.lon0 + p[0] / self.lon_m

    def inside(self, p: XY):
        return self.xmin - EPS <= p[0] <= self.xmax + EPS and self.zmin - EPS <= p[1] <= self.zmax + EPS

    def clamp(self, p: XY) -> XY:
        return min(self.xmax, max(self.xmin, p[0])), min(self.zmax, max(self.zmin, p[1]))

    def world(self, p: XY, y: float) -> XYZ:
        return p[0] * self.scale, y * self.scale, p[1] * self.scale


class Dem:
    """ESRI AAIGrid .asc in EPSG:4326; samples are meters, rows north -> south."""
    def __init__(self, path: Path):
        keys = {"ncols", "nrows", "xllcorner", "yllcorner", "xllcenter", "yllcenter", "cellsize", "nodata_value"}
        header: dict[str, float] = {}
        values: list[float] = []
        with path.open(encoding="utf-8-sig") as f:
            for line in f:
                parts = line.strip().split()
                if not parts:
                    continue
                key = parts[0].lower()
                if not values and key in keys:
                    if len(parts) != 2 or key in header:
                        raise ValueError(f"invalid/duplicate DEM header: {key}")
                    header[key] = float(parts[1])
                else:
                    values.extend(map(float, parts))
        try:
            cols, rows = header["ncols"], header["nrows"]
            self.cols, self.rows = int(cols), int(rows)
            self.cell = header["cellsize"]
            if cols != self.cols or rows != self.rows or min(self.cols, self.rows) < 2 or not 0 < self.cell <= 1:
                raise ValueError("DEM needs >=2x2 cells, positive geographic cellsize <= 1 degree")
            if ("xllcorner" in header) == ("xllcenter" in header) or ("yllcorner" in header) == ("yllcenter" in header):
                raise ValueError("DEM needs exactly one corner/center origin for each axis")
            self.west = header["xllcorner"] if "xllcorner" in header else header["xllcenter"] - self.cell / 2
            self.south = header["yllcorner"] if "yllcorner" in header else header["yllcenter"] - self.cell / 2
        except KeyError as exc:
            raise ValueError(f"missing DEM header field {exc.args[0]}") from exc
        self.east, self.north = self.west + self.cell * self.cols, self.south + self.cell * self.rows
        validate_bbox((self.west, self.south, self.east, self.north))
        if len(values) != self.rows * self.cols:
            raise ValueError("DEM cell count differs from ncols * nrows")
        self.values, self.nodata = values, header.get("nodata_value", -9999.)

    def sample(self, lat, lon):
        if not (self.west - EPS <= lon <= self.east + EPS and self.south - EPS <= lat <= self.north + EPS):
            raise ValueError("DEM does not cover the selected bbox")
        # Grid values represent cell centers. Clamp within the outer half-cell.
        x = min(self.cols - 1, max(0., (lon - self.west) / self.cell - .5))
        y = min(self.rows - 1, max(0., (self.north - lat) / self.cell - .5))
        i, j = min(int(x), self.cols - 2), min(int(y), self.rows - 2)
        u, v = x - i, y - j
        samples = ((j, i, (1-u)*(1-v)), (j, i+1, u*(1-v)),
                   (j+1, i, (1-u)*v), (j+1, i+1, u*v))
        result = 0.
        for row, col, weight in samples:
            if weight <= EPS:
                continue
            value = self.values[row*self.cols + col]
            if not math.isfinite(value) or value == self.nodata:
                raise ValueError("DEM has NODATA in sampled region; fill gaps before baking")
            result += weight * value
        return result


def cross2(a: XY, b: XY, c: XY):
    return (b[0]-a[0])*(c[1]-a[1]) - (b[1]-a[1])*(c[0]-a[0])


def d2(a, b):
    return math.dist(a, b)


class Mesh:
    def __init__(self, name, material):
        self.name, self.material = name, material
        self.position: list[XYZ] = []
        self.normal: list[XYZ] = []
        self.indices: list[int] = []
        self._lookup = {}

    @property
    def triangles(self):
        return len(self.indices) // 3

    def tri(self, a: XYZ, b: XYZ, c: XYZ, upward=False):
        # Standalone procedural district geometry may opt into a quantized
        # serialization for identical Linux/macOS binary regeneration. The old
        # OSM bake remains byte-identical (no opt-in).
        deterministic=getattr(self,"deterministic",False)
        if deterministic:
            # Convert signed zero as well; libm can otherwise yield -0.0.
            def rounded(v):return round(v,5) or 0.0
            a,b,c=(tuple(rounded(v) for v in p) for p in (a,b,c))
        ab, ac = tuple(q-p for p,q in zip(a,b)), tuple(q-p for p,q in zip(a,c))
        normal = (ab[1]*ac[2]-ab[2]*ac[1], ab[2]*ac[0]-ab[0]*ac[2], ab[0]*ac[1]-ab[1]*ac[0])
        length = math.sqrt(sum(t*t for t in normal))
        if length < EPS:
            return
        if upward and normal[1] < 0:
            b, c = c, b
            normal = tuple(-q for q in normal)
        normal = tuple(t/length for t in normal)
        if deterministic:normal=tuple(round(v,6) or 0.0 for v in normal)
        for p in (a,b,c):
            key = tuple(round(v, 6) for v in (*p,*normal))
            idx = self._lookup.get(key)
            if idx is None:
                idx = len(self.position)
                self._lookup[key] = idx
                self.position.append(struct.unpack("<3f",struct.pack("<3f",*p)))
                self.normal.append(struct.unpack("<3f",struct.pack("<3f",*normal)))
            self.indices.append(idx)


class Terrain:
    """The sampled triangular surface is also the height source for roads/POIs."""
    def __init__(self, proj: Projection, dem: Dem | None, step, max_triangles):
        self.proj = proj
        self.has_dem = dem is not None
        self.nx = math.ceil((proj.xmax-proj.xmin)/step) if dem else 1
        self.nz = math.ceil((proj.zmax-proj.zmin)/step) if dem else 1
        if 2*self.nx*self.nz > max_triangles:
            raise ValueError("terrain alone exceeds triangle budget; increase --terrain-step or crop bbox")
        self.dx = (proj.xmax-proj.xmin)/self.nx
        self.dz = (proj.zmax-proj.zmin)/self.nz
        self.h = []
        if dem:
            for lon,lat in ((proj.bbox[0],proj.bbox[1]), (proj.bbox[2],proj.bbox[3])):
                dem.sample(lat,lon)  # fail early for incomplete DEM
            proj.origin_height = dem.sample(proj.lat0, proj.lon0)
        for j in range(self.nz+1):
            row = []
            for i in range(self.nx+1):
                p = (proj.xmin+i*self.dx,proj.zmin+j*self.dz)
                row.append(dem.sample(*proj.latlon(p))-proj.origin_height if dem else 0.)
            self.h.append(row)

    def height(self, p: XY):
        p = self.proj.clamp(p)
        x = min(self.nx,max(0.,(p[0]-self.proj.xmin)/self.dx))
        z = min(self.nz,max(0.,(p[1]-self.proj.zmin)/self.dz))
        i,j = min(int(x), self.nx-1), min(int(z), self.nz-1)
        u,v = x-i,z-j
        a,b,c,d = self.h[j][i],self.h[j][i+1],self.h[j+1][i],self.h[j+1][i+1]
        return (1-u)*a+(u-v)*b+v*d if u >= v else (1-v)*a+u*d+(v-u)*c

    def vertex(self, p, lift=0.):
        p = self.proj.clamp(p)
        return self.proj.world(p,self.height(p)+lift)

    def surface_polygon(self, poly, out: Mesh, lift: float):
        """Drape convex road polygons on the exact terrain triangles, not a second DEM grid."""
        def emit(ring):
            for i in range(1,len(ring)-1):
                out.tri(*(self.vertex(p,lift) for p in (ring[0],ring[i],ring[i+1])),upward=True)
        if len(poly)<3:
            return
        if not self.has_dem:
            emit(poly)
            return
        x0=max(0,min(self.nx-1,math.floor((min(p[0] for p in poly)-self.proj.xmin)/self.dx)))
        x1=max(0,min(self.nx-1,math.floor((max(p[0] for p in poly)-self.proj.xmin)/self.dx)))
        z0=max(0,min(self.nz-1,math.floor((min(p[1] for p in poly)-self.proj.zmin)/self.dz)))
        z1=max(0,min(self.nz-1,math.floor((max(p[1] for p in poly)-self.proj.zmin)/self.dz)))
        for j in range(z0,z1+1):
            for i in range(x0,x1+1):
                x,z=self.proj.xmin+i*self.dx,self.proj.zmin+j*self.dz
                a,b,c,d=(x,z),(x+self.dx,z),(x,z+self.dz),(x+self.dx,z+self.dz)
                for face in ((a,b,d),(a,d,c)):
                    clipped=clip_polygon(poly,face)
                    if len(clipped)>=3:
                        emit(clipped)

    def mesh(self, out: Mesh):
        for j in range(self.nz):
            for i in range(self.nx):
                def point(x,z):
                    return self.proj.world((self.proj.xmin+x*self.dx,self.proj.zmin+z*self.dz),self.h[z][x])
                a,b,c,d = point(i,j),point(i+1,j),point(i,j+1),point(i+1,j+1)
                out.tri(a,b,d,upward=True)
                out.tri(a,d,c,upward=True)


def length_tag(raw, default):
    if raw:
        m = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*(?:m)?\s*",raw)
        if m:
            return float(m[1])
    return default


def clip_segment(a, b, proj):
    # Liang-Barsky: keep roads crossing a crop, even when neither endpoint is inside.
    dx,dz = b[0]-a[0],b[1]-a[1]
    t0,t1 = 0.,1.
    for p,q in ((-dx,a[0]-proj.xmin),(dx,proj.xmax-a[0]),(-dz,a[1]-proj.zmin),(dz,proj.zmax-a[1])):
        if abs(p)<EPS:
            if q < 0:
                return None
        else:
            t=q/p
            if p<0:
                t0=max(t0,t)
            else:
                t1=min(t1,t)
            if t0>t1:
                return None
    start,end = (a[0]+t0*dx,a[1]+t0*dz),(a[0]+t1*dx,a[1]+t1*dz)
    if d2(start,end) < .02:
        return None
    return tuple(round(v,6) for v in proj.clamp(start)),tuple(round(v,6) for v in proj.clamp(end))


def closest(point, a, b):
    dx,dz=b[0]-a[0],b[1]-a[1]
    t=max(0.,min(1.,((point[0]-a[0])*dx+(point[1]-a[1])*dz)/(dx*dx+dz*dz))) if a!=b else 0.
    return (a[0]+dx*t,a[1]+dz*t),t


def simplify(points, tolerance):
    """RDP, iterative (no recursion limits)."""
    if tolerance<=0 or len(points)<=2:
        return points
    keep={0,len(points)-1}
    pending=[(0,len(points)-1)]
    while pending:
        i,j=pending.pop()
        candidates=[(d2(points[k],closest(points[k],points[i],points[j])[0]),k) for k in range(i+1,j)]
        if candidates:
            dist,k=max(candidates)
            if dist>tolerance:
                keep.add(k)
                pending.extend(((i,k),(k,j)))
    return [points[i] for i in sorted(keep)]


def ground_road(way):
    t=way.tags
    return (t.get("highway") in ROAD_WIDTHS and t.get("area")!="yes"
            and t.get("bridge","no")=="no" and t.get("tunnel","no")=="no"
            and t.get("layer","0")=="0" and t.get("access") not in {"no","private"})


def road_edges(ways, nodes, proj, simplify_m, counts):
    # Preserve junctions shared by OSM ways; simplify only between them.
    roadways=[w for w in ways if ground_road(w)]
    hits=defaultdict(int)
    for w in roadways:
        for ref in w.refs:
            hits[ref]+=1
    unique={}
    for w in roadways:
        if any(ref not in nodes for ref in w.refs):
            counts["incomplete_road_ways"]+=1
            continue
        if len(w.refs)<2:
            continue
        width=min(16.,max(2.5,length_tag(w.tags.get("width"),ROAD_WIDTHS[w.tags["highway"]])))
        cuts=[0]+[i for i in range(1,len(w.refs)-1) if hits[w.refs[i]]>1]+[len(w.refs)-1]
        points=[proj.xy(nodes[ref].lat,nodes[ref].lon) for ref in w.refs]
        for i,j in zip(cuts,cuts[1:]):
            p=simplify(points[i:j+1],simplify_m)
            for a,b in zip(p,p[1:]):
                clipped=clip_segment(a,b,proj)
                if not clipped:
                    continue
                a2,b2=clipped
                key=tuple(sorted((a2,b2)))
                if key not in unique or width>unique[key].width:
                    unique[key]=Edge(a2,b2,width,w.id)
    return list(unique.values())


def clip_polygon(poly, clip):
    """Sutherland-Hodgman against a convex CCW xz ring (terrain face)."""
    ring=list(poly)
    for a,b in zip(clip,clip[1:]+clip[:1]):
        if not ring:
            break
        result=[]
        prev=ring[-1]
        dp=cross2(a,b,prev)
        for current in ring:
            dc=cross2(a,b,current)
            if (dp>=0) != (dc>=0):
                t=dp/(dp-dc)
                result.append((prev[0]+(current[0]-prev[0])*t,prev[1]+(current[1]-prev[1])*t))
            if dc>=0:
                result.append(current)
            prev,dp=current,dc
        ring=result
    return ring


def convex_hull(points):
    points=sorted(set(points))
    if len(points)<3:
        return points
    def half(seq):
        out=[]
        for p in seq:
            while len(out)>=2 and cross2(out[-2],out[-1],p)<=EPS:
                out.pop()
            out.append(p)
        return out
    return half(points)[:-1]+half(reversed(points))[:-1]


def build_roads(edges, terrain, out, lift, counts):
    # Graph with common endpoint cross-sections: strip arms terminate at the junction hull.
    graph=defaultdict(list)
    for i,edge in enumerate(edges):
        graph[edge.a].append((i,edge.b))
        graph[edge.b].append((i,edge.a))
    sections={}
    for node,incident in graph.items():
        trim=min(max(edges[i].width for i,_ in incident)*.8,
                 min(d2(node,q) for _,q in incident)*.42) if len(incident)>1 else 0.
        ends=[]
        for i,q in incident:
            length=d2(node,q)
            ux,uz=(q[0]-node[0])/length,(q[1]-node[1])/length
            middle=(node[0]+ux*trim,node[1]+uz*trim)
            r=edges[i].width/2
            left=terrain.proj.clamp((middle[0]-uz*r,middle[1]+ux*r))
            right=terrain.proj.clamp((middle[0]+uz*r,middle[1]-ux*r))
            sections[(i,node)]=(left,right)
            ends.extend((left,right))
        if len(incident)>1:
            hull=convex_hull(ends)
            # Convex junction patches (no coplanar overlapping center-line strips).
            terrain.surface_polygon(hull,out,lift)
        if len(incident)>=3:
            counts["intersections"]+=1
    for i,edge in enumerate(edges):
        left0,right0=sections[(i,edge.a)]
        right1,left1=sections[(i,edge.b)]
        # Terrain.surface_polygon splits exactly at cell edges; additional arbitrary
        # longitudinal cuts would only add triangles without improving conformity.
        terrain.surface_polygon((left0,right0,right1,left1),out,lift)


def polygon(points):
    pts=[]
    for p in points:
        if not pts or d2(p,pts[-1])>.01:
            pts.append(p)
    if len(pts)>1 and d2(pts[0],pts[-1])<=.01:
        pts.pop()
    # Remove only truly collinear points; preserve concave footprints.
    changed=True
    while changed and len(pts)>=3:
        changed=False
        for i,p in enumerate(pts):
            if abs(cross2(pts[i-1],p,pts[(i+1)%len(pts)])) < 1e-5 and d2(p,closest(p,pts[i-1],pts[(i+1)%len(pts)])[0])<.01:
                pts.pop(i)
                changed=True
                break
    area=sum(p[0]*q[1]-q[0]*p[1] for p,q in zip(pts,pts[1:]+pts[:1]))
    if len(pts)<3 or abs(area)<.1 or len(set(pts))!=len(pts):
        return []
    if area<0:
        pts.reverse()
    return pts


def simple_ring(pts):
    # Nonadjacent edges must not cross or touch.
    def on_segment(a,b,p):
        return abs(cross2(a,b,p))<=EPS and min(a[0],b[0])-EPS<=p[0]<=max(a[0],b[0])+EPS and min(a[1],b[1])-EPS<=p[1]<=max(a[1],b[1])+EPS
    n=len(pts)
    for i,a in enumerate(pts):
        b=pts[(i+1)%n]
        for j in range(i+2,n):
            if i==0 and j==n-1:
                continue
            c,d=pts[j],pts[(j+1)%n]
            ab_c,ab_d=cross2(a,b,c),cross2(a,b,d)
            cd_a,cd_b=cross2(c,d,a),cross2(c,d,b)
            if (ab_c*ab_d<0 and cd_a*cd_b<0) or any((on_segment(a,b,c),on_segment(a,b,d),on_segment(c,d,a),on_segment(c,d,b))):
                return False
    return True


def ear_clip(pts):
    if not simple_ring(pts):
        return []
    # Reject degenerate footprints instead of generating corrupt roof indices.
    remain=list(range(len(pts)))
    tris=[]
    while len(remain)>3:
        found=False
        for k,b in enumerate(remain):
            a,c=remain[k-1],remain[(k+1)%len(remain)]
            if cross2(pts[a],pts[b],pts[c])<=EPS:
                continue
            if any(all(v>=-EPS for v in (cross2(pts[a],pts[b],pts[i]),cross2(pts[b],pts[c],pts[i]),cross2(pts[c],pts[a],pts[i]))) for i in remain if i not in (a,b,c)):
                continue
            tris.append((a,b,c))
            remain.pop(k)
            found=True
            break
        if not found:
            return []
    if len(remain)!=3 or cross2(*(pts[i] for i in remain))<=EPS:
        return []
    tris.append(tuple(remain))
    return tris


def candidate_kind(tags, building=False):
    if tags.get("amenity") in FOOD or (tags.get("shop") and tags["shop"] not in {"no","vacant"}):
        return "pickup"
    if tags.get("office") or tags.get("amenity") in {"school","hospital","clinic","university","community_centre"} or (building and tags.get("building") in DROP_BUILDINGS):
        return "dropoff"
    return None


def build_buildings(ways,nodes,terrain,walls,roofs,counts):
    pois=[]
    for w in ways:
        tags=w.tags
        if tags.get("building") in (None,"no","demolished","ruins"):
            # Also allow tagged POI areas with no building footprint.
            kind=candidate_kind(tags)
            if kind and w.refs and all(r in nodes for r in w.refs):
                refs=w.refs[:-1] if w.refs[0]==w.refs[-1] and len(w.refs)>1 else w.refs
                p=tuple(sum(v)/len(refs) for v in zip(*(terrain.proj.xy(nodes[r].lat,nodes[r].lon) for r in refs)))
                if terrain.proj.inside(p):
                    pois.append((kind,"way",w.id,tags,p))
            continue
        if len(w.refs)<4 or w.refs[0]!=w.refs[-1] or any(ref not in nodes for ref in w.refs):
            counts["invalid_buildings"]+=1
            continue
        pts=polygon([terrain.proj.xy(nodes[r].lat,nodes[r].lon) for r in w.refs[:-1]])
        if not pts or len(pts)>256:
            counts["invalid_buildings"]+=1
            continue
        if not all(terrain.proj.inside(p) for p in pts):
            counts["outside_buildings"]+=1
            continue
        triangles=ear_clip(pts)
        if not triangles:
            counts["invalid_buildings"]+=1
            continue
        levels=length_tag(tags.get("building:levels"),2.)
        height=min(60.,max(3.,length_tag(tags.get("height"),levels*3.)))
        bases=[terrain.height(p) for p in pts]
        top=max(bases)+height
        roof=[terrain.proj.world(p,top) for p in pts]
        base=[terrain.proj.world(p,y-.10) for p,y in zip(pts,bases)]
        for i in range(len(pts)):
            j=(i+1)%len(pts)
            walls.tri(base[i],roof[j],base[j])
            walls.tri(base[i],roof[i],roof[j])
        for a,b,c in triangles:
            roofs.tri(roof[a],roof[b],roof[c],upward=True)
        counts["buildings"]+=1
        kind=candidate_kind(tags,True)
        if kind:
            p=(sum(x for x,_ in pts)/len(pts),sum(z for _,z in pts)/len(pts))
            pois.append((kind,"way",w.id,tags,p))
    return pois


def snap_candidates(pois,edges,terrain,lift,max_snap,max_per_kind):
    grouped={"pickup":[],"dropoff":[]}
    used=set()
    def add(kind,typ,ident,tags,source,edge,center):
        if len(grouped[kind])>=max_per_kind:
            return
        # Offset inside the road towards the POI (delivery near curb, not inside building).
        dx,dz=edge.b[0]-edge.a[0],edge.b[1]-edge.a[1]
        length=d2(edge.a,edge.b)
        nx,nz=-dz/length,dx/length
        side=1 if (source[0]-center[0])*nx+(source[1]-center[1])*nz>=0 else -1
        offset=min(edge.width*.34,edge.width/2-.25)*side
        point=terrain.proj.clamp((center[0]+nx*offset,center[1]+nz*offset))
        key=(round(point[0],1),round(point[1],1))
        if key in used:
            return
        used.add(key)
        lat,lon=terrain.proj.latlon(point)
        src_lat,src_lon=terrain.proj.latlon(source)
        edge_left=terrain.proj.clamp((point[0]+nx,point[1]+nz))
        edge_right=terrain.proj.clamp((point[0]-nx,point[1]-nz))
        width=d2(edge_left,edge_right)
        slope=math.degrees(math.atan2(abs(terrain.height(edge_left)-terrain.height(edge_right)),width)) if width>EPS else 0.
        grouped[kind].append({
            "id":f"{kind}:{typ}:{ident}", "kind":kind, "source_type":typ, "source_id":ident,
            "name":tags.get("name",""), "road_way_id":edge.way,
            "source_latlon":[round(src_lat,7),round(src_lon,7)],
            "latlon":[round(lat,7),round(lon,7)],
            "world_position":[round(x,6) for x in terrain.vertex(point,lift)],
            "snap_distance_m":round(d2(source,point),2),
            "approach_direction_xz":[round(dx/length,6),round(dz/length,6)],
            "fallback":typ=="road_sample",
            "cross_slope_deg_estimate":round(slope,2),
            "needs_slope_review":slope>=8.,
        })
    for kind,typ,ident,tags,p in sorted(pois,key=lambda x:(x[0],x[1],x[2])):
        if not edges:
            break
        edge,center=min(((e,closest(p,e.a,e.b)[0]) for e in edges),key=lambda item:d2(p,item[1]))
        if d2(p,center)<=max_snap:
            add(kind,typ,ident,tags,p,edge,center)
    # Fill up to four of each kind if OSM lacks eligible POIs; synthetic candidates explicitly marked.
    for kind in grouped:
        target=min(4,max_per_kind)
        for i,e in sorted(enumerate(edges),key=lambda v:-d2(v[1].a,v[1].b)):
            for fraction in ((.28,.72) if kind=="pickup" else (.42,.85)):
                if len(grouped[kind])>=target:
                    break
                p=(e.a[0]+(e.b[0]-e.a[0])*fraction,e.a[1]+(e.b[1]-e.a[1])*fraction)
                add(kind,"road_sample",f"{i}:{fraction}",{},p,e,p)
            if len(grouped[kind])>=target:
                break
    return grouped


def tile_meshes(meshes, tile_m):
    """Partition road/building triangles by centroid without clipping or changing geometry.
    Each tile origin is local, enabling engine frustum/distance culling and bounded collision shapes.
    Terrain remains one plane. Road UV sample coordinates remain globally consistent.
    """
    out=[]
    for mesh in meshes:
        if mesh.name=="Terrain":
            out.append(mesh);continue
        tiles={}
        for i in range(0,len(mesh.indices),3):
            tri=[mesh.position[idx] for idx in mesh.indices[i:i+3]]
            x=math.floor(sum(v[0] for v in tri)/3/tile_m)
            z=math.floor(sum(v[2] for v in tri)/3/tile_m)
            key=(x,z)
            if key not in tiles:
                part=Mesh(f"{mesh.name}_Tile_{x+100}_{z+100}",mesh.material)
                part.origin=((x+.5)*tile_m,0.,(z+.5)*tile_m)
                tiles[key]=part
            part=tiles[key]; ox,_,oz=part.origin
            part.tri(*[(p[0]-ox,p[1],p[2]-oz) for p in tri])
        out.extend(tiles[k] for k in sorted(tiles))
    return out


def glb_bytes(meshes, road_uv=False):
    """Indexed glTF 2.0, little-endian aligned accessors; 1 material/mesh = <=4 draws."""
    data=bytearray()
    doc={"asset":{"version":"2.0","generator":"Shipper offline OSM DEM bake"},
         "scene":0,"scenes":[{"nodes":[]}],"nodes":[],"meshes":[],"materials":[],"buffers":[],
         "bufferViews":[],"accessors":[]}
    def view(blob,target):
        while len(data)%4:
            data.append(0)
        index=len(doc["bufferViews"])
        doc["bufferViews"].append({"buffer":0,"byteOffset":len(data),"byteLength":len(blob),"target":target})
        data.extend(blob)
        return index
    def accessor(blob,target,component,kind,count,minimum=None,maximum=None,normalized=False):
        idx=len(doc["accessors"])
        a={"bufferView":view(blob,target),"componentType":component,"count":count,"type":kind}
        if minimum is not None:
            a.update(min=minimum,max=maximum)
        if normalized:a["normalized"]=True
        doc["accessors"].append(a)
        return idx
    for name,col in MATERIALS:
        doc["materials"].append({"name":name,"pbrMetallicRoughness":{"baseColorFactor":col,"metallicFactor":0.,"roughnessFactor":.93}})
    for mesh in meshes:
        if not mesh.indices:
            continue
        n=len(mesh.position)
        pos=accessor(b"".join(struct.pack("<3f",*p) for p in mesh.position),34962,5126,"VEC3",n,
                     [min(p[i] for p in mesh.position) for i in range(3)],[max(p[i] for p in mesh.position) for i in range(3)])
        normal=accessor(b"".join(struct.pack("<3f",*p) for p in mesh.normal),34962,5126,"VEC3",n)
        typ,fmt=(5123,"H") if n<=65536 else (5125,"I")
        indices=accessor(struct.pack(f"<{len(mesh.indices)}{fmt}",*mesh.indices),34963,typ,"SCALAR",len(mesh.indices))
        m=len(doc["meshes"])
        attributes={"POSITION":pos,"NORMAL":normal}
        if hasattr(mesh,"colors"):
            attributes["COLOR_0"]=accessor(bytes(v for c in mesh.colors for v in c),34962,5121,"VEC4",n,normalized=True)
        if road_uv and mesh.name.startswith("Roads"):
            ox,_,oz=getattr(mesh,"origin",(0.,0.,0.))
            attributes["TEXCOORD_0"]=accessor(b"".join(struct.pack("<2f",(x+ox)/4.0,(z+oz)/4.0) for x,_y,z in mesh.position),34962,5126,"VEC2",n)
        doc["meshes"].append({"name":mesh.name,"primitives":[{"attributes":attributes,"indices":indices,"material":mesh.material,"mode":4}]})
        node=len(doc["nodes"])
        doc["nodes"].append({"name":mesh.name,"mesh":m,**({"translation":list(mesh.origin)} if hasattr(mesh,"origin") else {})})
        doc["scenes"][0]["nodes"].append(node)
    doc["buffers"]=[{"byteLength":len(data)}]
    js=json.dumps(doc,separators=(",",":"),ensure_ascii=False).encode()
    js+=b" "*(-len(js)%4)
    data+=b"\0"*(-len(data)%4)
    total=12+8+len(js)+8+len(data)
    return struct.pack("<4sII",b"glTF",2,total)+struct.pack("<I4s",len(js),b"JSON")+js+struct.pack("<I4s",len(data),b"BIN\0")+data


def bake(args):
    warnings=[]
    counts=defaultdict(int)
    if args.osm:
        nodes,ways,source_bounds,relations,synthetic=read_osm(args.osm)
        bbox=args.bbox or source_bounds or (min(n.lon for n in nodes.values()),min(n.lat for n in nodes.values()),max(n.lon for n in nodes.values()),max(n.lat for n in nodes.values()))
        source={"type":"osm_xml","file":args.osm.name,"attribution":"© OpenStreetMap contributors","copyright_url":"https://www.openstreetmap.org/copyright","license":"ODbL"}
        if synthetic:
            source={"type":"synthetic_demo","file":args.osm.name,"attribution":"Fictional geometry; not real OpenStreetMap data."}
            warnings.append("Synthetic OSM XML fixture only; not real geodata.")
        if relations:
            warnings.append(f"{relations} OSM relations ignored (including multipolygons).")
        if args.bbox and source_bounds and not (source_bounds[0]<=args.bbox[0] and source_bounds[1]<=args.bbox[1] and source_bounds[2]>=args.bbox[2] and source_bounds[3]>=args.bbox[3]):
            warnings.append("Requested bbox extends outside OSM declared bounds; data may be incomplete.")
    else:
        bbox=args.bbox or DEMO_BBOX
        nodes,ways=demo_data(validate_bbox(bbox))
        source={"type":"synthetic_demo","attribution":"Fictional geometry; not real OpenStreetMap data."}
        warnings.append("Synthetic demo only; provide --osm for real geodata.")
    bbox=validate_bbox(bbox)
    if not .01<=args.scale<=100:
        raise ValueError("--scale must be between 0.01 and 100 game units/metre")
    proj=Projection(bbox,args.scale)
    width,depth=proj.xmax-proj.xmin,proj.zmax-proj.zmin
    if min(width,depth)<12 or max(width,depth)>args.max_span:
        raise ValueError(f"bbox spans {width:.1f} x {depth:.1f} m; expected each dimension >=12 m and <= --max-span ({args.max_span:g} m)")
    dem=Dem(args.dem) if args.dem else None
    terrain=Terrain(proj,dem,args.terrain_step,args.max_triangles)
    meshes=[Mesh(name,i) for i,(name,_) in enumerate(MATERIALS)]
    terrain.mesh(meshes[0])
    edges=road_edges(ways,nodes,proj,args.simplify,counts)
    if not edges:
        warnings.append("No supported ground-level road in selected bbox; no road delivery candidates.")
    build_roads(edges,terrain,meshes[1],args.road_lift,counts)
    pois=build_buildings(ways,nodes,terrain,meshes[2],meshes[3],counts)
    for ident,n in nodes.items():
        kind=candidate_kind(n.tags)
        p=proj.xy(n.lat,n.lon)
        if kind and proj.inside(p):
            pois.append((kind,"node",ident,n.tags,p))
    points=snap_candidates(pois,edges,terrain,args.road_lift,args.max_snap,args.max_points_per_kind)
    if min(map(len,points.values()))<4:
        warnings.append("Fewer than four pickup/dropoff candidates; review before Zone integration.")
    counts["road_segments"]=len(edges)
    counts["skipped_non_ground_roads"]=sum(1 for w in ways if w.tags.get("highway") in ROAD_WIDTHS and not ground_road(w))
    if getattr(args,"tile_m",None):
        meshes=tile_meshes(meshes,args.tile_m)
    triangles=sum(m.triangles for m in meshes)
    if triangles>args.max_triangles:
        raise ValueError(f"{triangles:,} triangles exceed budget {args.max_triangles:,}; crop bbox, raise --terrain-step or --simplify")
    binary=glb_bytes(meshes, getattr(args,"road_uv",False))
    if len(binary)>args.max_glb_bytes:
        raise ValueError(f"GLB {len(binary):,} bytes exceeds budget {args.max_glb_bytes:,}; reduce bbox/mesh density")
    metadata={
        "schema_version":1,"glb":"map.glb","source":source,
        "dem":{"format":"ESRI ASCII Grid EPSG:4326, elevation metres","file":args.dem.name,"terrain_step_m":args.terrain_step} if dem else None,
        "bbox_wgs84":{"west":bbox[0],"south":bbox[1],"east":bbox[2],"north":bbox[3]},
        "projection":{"method":"local_equirectangular","origin_latitude":proj.lat0,"origin_longitude":proj.lon0,
                      "origin_elevation_m":proj.origin_height,"meters_per_degree_lat":LAT_METERS,"meters_per_degree_lon":proj.lon_m,
                      "scale_game_units_per_meter":args.scale,"offset_world_xyz":[0,0,0],
                      "formula":"x=(lon-lon0)*meters_per_degree_lon*scale; y=(elevation_m-h0)*scale; z=-(lat-lat0)*meters_per_degree_lat*scale",
                      "axes":{"x":"+east","y":"+up","z":"+south"}, "source_crs":"EPSG:4326"},
        "size_m":[round(width,6),round(depth,6)],"bounds_world_xz":[proj.xmin*args.scale,proj.zmin*args.scale,proj.xmax*args.scale,proj.zmax*args.scale],
        "road_lift_m":args.road_lift,"counts":dict(counts),
        "mesh_stats":{"triangles":triangles,"vertices":sum(len(m.position) for m in meshes),"estimated_draw_calls":sum(bool(m.indices) for m in meshes),
                      "by_mesh":{m.name:{"triangles":m.triangles,"vertices":len(m.position)} for m in meshes},"glb_bytes":len(binary),
                      "limits":{"max_triangles":args.max_triangles,"max_glb_bytes":args.max_glb_bytes}},
        "pickup_candidates":points["pickup"],"dropoff_candidates":points["dropoff"],"warnings":warnings,
    }
    # Optional additive metadata; legacy bakes retain the exact v1 shape and bytes.
    if getattr(args, "zone", None):
        metadata["zone"] = {
            "id": args.zone,
            "manifest_schema_version": 1,
            "applied_profile": {
                key: getattr(args, key) for key in
                ("scale", "terrain_step", "simplify", "max_span", "max_points_per_kind",
                 "max_triangles", "max_glb_bytes", "road_lift", "max_snap")
            },
        }
    args.out_dir.mkdir(parents=True,exist_ok=True)
    # Validate/serialize completely before writing either output; no partial bake on geometry/budget failure.
    meta_text=json.dumps(metadata,ensure_ascii=False,indent=2,allow_nan=False)+"\n"
    for name,content in (("map.glb",binary),("map_meta.json",meta_text.encode("utf-8"))):
        path=args.out_dir/name
        tmp=path.with_suffix(path.suffix+".tmp")
        tmp.write_bytes(content)
        tmp.replace(path)
    print(f"GLB: {args.out_dir/'map.glb'} ({len(binary):,} bytes; {triangles:,} triangles; {metadata['mesh_stats']['estimated_draw_calls']} mesh batches)")
    print(f"Meta: {args.out_dir/'map_meta.json'} ({len(points['pickup'])} pickup, {len(points['dropoff'])} dropoff candidates)")
    for warning in warnings:
        print(f"WARNING: {warning}",file=sys.stderr)
    return metadata


def positive(value):
    f=float(value)
    if not math.isfinite(f) or f<=0:
        raise argparse.ArgumentTypeError("must be a finite positive number")
    return f


def positive_int(value):
    n=int(value)
    if n<=0:
        raise argparse.ArgumentTypeError("must be positive")
    return n


def _unique_json(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate manifest key: {key}")
        result[key] = value
    return result


def _reject_json_constant(token):
    raise ValueError(f"invalid manifest JSON constant: {token}")


def _finite_json_float(token):
    value = float(token)
    if not math.isfinite(value):
        raise ValueError(f"non-finite manifest JSON number: {token}")
    return value


def _validate_bake_profile(item, zone):
    if not isinstance(item, dict) or not isinstance(item.get("bake_profile"), dict):
        raise ValueError(f"{zone}: invalid bake_profile")
    profile = item["bake_profile"]

    def checked(value, name, lo, hi, integer=False):
        # Check range before conversion; reject bool, huge ints and nonfinite values.
        if type(value) not in ((int,) if integer else (int, float)) or not lo <= value <= hi:
            raise ValueError(f"{zone}: invalid {name}; expected {'integer ' if integer else ''}{lo}..{hi}")
        return value

    return {
        "scale": checked(profile.get("scale"), "scale", .01, 100),
        "terrain_step": checked(profile.get("terrain_step"), "terrain_step", .1, 2000),
        "simplify": checked(profile.get("simplify"), "simplify", .001, 2000),
        "max_span": checked(profile.get("max_span"), "max_span", 12, 2000),
        "max_points_per_kind": checked(profile.get("max_points_per_kind"), "max_points_per_kind", 4, 128, True),
        "max_triangles": checked(item.get("static_triangle_budget"), "static_triangle_budget", 1, 35000, True),
        "max_glb_bytes": checked(item.get("max_glb_bytes"), "max_glb_bytes", 1, 1500000, True),
        "out_dir": Path("tools/out") / zone,
    }


def load_zone_profile(path: Path, zone: str) -> dict:
    """Validate every offline bake profile; do not enable or modify a runtime zone."""
    if zone not in ZONE_IDS:
        raise ValueError(f"unknown zone {zone!r}")
    doc = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_unique_json,
                     parse_constant=_reject_json_constant, parse_float=_finite_json_float)
    if not isinstance(doc, dict) or type(doc.get("schema_version")) is not int or doc["schema_version"] != 1:
        raise ValueError("zones manifest requires schema_version 1")
    zones = doc.get("zones")
    if not isinstance(zones, dict) or set(zones) != set(ZONE_IDS):
        raise ValueError("zones manifest must define city, rural, mountain")
    profiles = {name: _validate_bake_profile(zones[name], name) for name in ZONE_IDS}
    return profiles[zone]


def _protect_manifest_from_output(path: Path, out_dir: Path):
    """Never overwrite the caller's manifest through an output or temp-file alias."""
    source = path.resolve()
    for filename in ("map.glb", "map_meta.json", "map.glb.tmp", "map_meta.json.tmp"):
        output = out_dir / filename
        if output.resolve() == source or (output.exists() and output.samefile(source)):
            raise ValueError(f"output would overwrite zones manifest: {path}")


def parser(defaults=None):
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    src=p.add_mutually_exclusive_group()
    src.add_argument("--osm",type=Path,help="Local OSM XML (.osm); no PBF/network")
    src.add_argument("--demo",action="store_true",help="Fictional sample geometry (default if no --osm)")
    p.add_argument("--bbox",nargs=4,type=float,metavar=("WEST","SOUTH","EAST","NORTH"),help="WGS84 bbox; crops OSM or locates synthetic demo")
    p.add_argument("--dem",type=Path,help="Optional EPSG:4326 ESRI ASCII elevation grid (.asc), heights in m")
    p.add_argument("--zone", choices=ZONE_IDS, help="Use an offline zone bake profile (does not enable gameplay)")
    p.add_argument("--manifest", type=Path, help="Custom zones manifest; requires --zone (default data/zones_manifest.json)")
    p.add_argument("--out-dir",type=Path,default=Path("tools/out"),help="Output directory (map.glb + map_meta.json; tools/out/<zone> with --zone)")
    p.add_argument("--scale",type=positive,default=1.,help="Game units per meter (default 1)")
    p.add_argument("--terrain-step",type=positive,default=8.,help="DEM terrain grid spacing in m")
    p.add_argument("--simplify",type=positive,default=.75,help="Road centerline RDP tolerance m")
    p.add_argument("--road-uv",action="store_true",help="Optional planar 4m road UVs for textured mobile maps")
    p.add_argument("--tile-m",type=positive,help="Optional mesh tile size in meters for engine frustum/distance culling")
    p.add_argument("--road-lift",type=positive,default=.05,help="Road height above terrain in m")
    p.add_argument("--max-snap",type=positive,default=30.,help="Maximum POI distance to road center in m")
    p.add_argument("--max-points-per-kind",type=positive_int,default=32)
    p.add_argument("--max-span",type=positive,default=2000.,help="Maximum selected bbox dimension m")
    p.add_argument("--max-triangles",type=positive_int,default=35000)
    p.add_argument("--max-glb-bytes",type=positive_int,default=1500000)
    if defaults:
        p.set_defaults(**defaults)
    return p


def main(argv=None):
    args=parser().parse_args(argv)
    try:
        if args.manifest is not None and args.zone is None:
            raise ValueError("--manifest requires --zone")
        if args.zone is not None:
            manifest_path = args.manifest or ZONE_MANIFEST
            profile = load_zone_profile(manifest_path, args.zone)
            # Parse again with zone defaults so explicit flags still take precedence.
            args = parser(profile).parse_args(argv)
            _protect_manifest_from_output(manifest_path, args.out_dir)
            # Profiles are hard upper limits for geometry, bytes, span and candidates.
            for key in ("max_triangles", "max_glb_bytes", "max_span", "max_points_per_kind"):
                if getattr(args, key) > profile[key]:
                    raise ValueError(f"--{key.replace('_', '-')} exceeds {args.zone} zone cap ({profile[key]})")
        bake(args)
        return 0
    except (ValueError, OSError, ET.ParseError, KeyError, OverflowError) as exc:
        print(f"ERROR: {exc}",file=sys.stderr)
        return 1


if __name__=="__main__":
    sys.exit(main())
