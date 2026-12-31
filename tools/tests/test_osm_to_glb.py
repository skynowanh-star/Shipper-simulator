"""Independent offline tests. Run: python -m unittest discover -s tools/tests -v"""
import contextlib
import io
import json
import math
import pathlib
import struct
import sys
import tempfile
import unittest

TOOLS = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
import osm_to_glb as bake


def unpack_glb(path):
    """Read the actual GLB and check its header and chunk/accessor layout."""
    raw = path.read_bytes()
    magic, version, size = struct.unpack_from("<4sII", raw)
    assert (magic, version, size) == (b"glTF", 2, len(raw))
    js_size, kind = struct.unpack_from("<I4s", raw, 12)
    assert kind == b"JSON" and js_size % 4 == 0
    doc = json.loads(raw[20:20 + js_size])
    bin_size, kind = struct.unpack_from("<I4s", raw, 20 + js_size)
    assert kind == b"BIN\0" and bin_size % 4 == 0 and 28 + js_size + bin_size == len(raw)
    data = raw[28 + js_size:]
    assert 0 <= len(data) - doc["buffers"][0]["byteLength"] <= 3

    def accessor(idx):
        a = doc["accessors"][idx]
        view = doc["bufferViews"][a["bufferView"]]
        fmt = {5123: "H", 5125: "I", 5126: "f"}[a["componentType"]]
        k = {"SCALAR": 1, "VEC3": 3}[a["type"]]
        start = view["byteOffset"]
        assert view["buffer"] == 0 and start % 4 == 0
        size = struct.calcsize("<" + fmt) * k * a["count"]
        assert size == view["byteLength"] and start + size <= len(data)
        values = list(struct.iter_unpack("<" + fmt * k, data[start:start + size]))
        if "min" in a:
            assert [min(v[i] for v in values) for i in range(k)] == a["min"]
            assert [max(v[i] for v in values) for i in range(k)] == a["max"]
        return values

    meshes = {}
    for node_index in doc["scenes"][doc["scene"]]["nodes"]:
        mesh = doc["meshes"][doc["nodes"][node_index]["mesh"]]
        prim, = mesh["primitives"]
        assert prim["mode"] == 4
        pos = accessor(prim["attributes"]["POSITION"])
        normal = accessor(prim["attributes"]["NORMAL"])
        indices = [x[0] for x in accessor(prim["indices"])]
        assert len(pos) == len(normal) and len(indices) % 3 == 0
        assert all(0 <= i < len(pos) for i in indices)
        assert all(math.isfinite(x) for p in pos for x in p)
        assert all(abs(math.sqrt(sum(x*x for x in n)) - 1) < 1e-5 for n in normal)
        for i in range(0, len(indices), 3):
            assert len(set(indices[i:i+3])) == 3
            a,b,c = (pos[j] for j in indices[i:i+3])
            ab,ac = tuple(y-x for x,y in zip(a,b)),tuple(y-x for x,y in zip(a,c))
            cross=(ab[1]*ac[2]-ab[2]*ac[1],ab[2]*ac[0]-ab[0]*ac[2],ab[0]*ac[1]-ab[1]*ac[0])
            assert sum(x*x for x in cross) > 0
            assert sum(x*y for x,y in zip(cross,normal[indices[i]])) > 0
        meshes[mesh["name"]] = (pos, normal, indices)
    return meshes


class OfflinePipelineTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.out = pathlib.Path(self.tmp.name)
        self.sample = TOOLS / "examples" / "sample.osm"
        self.dem = TOOLS / "examples" / "sample_dem.asc"

    def run_bake(self, *args):
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            status = bake.main([*map(str,args), "--out-dir", str(self.out)])
        return status

    def meta(self):
        return json.loads((self.out / "map_meta.json").read_text())

    def test_flat_glb_and_metadata(self):
        self.assertEqual(self.run_bake("--osm", self.sample), 0)
        m=self.meta()
        meshes=unpack_glb(self.out/"map.glb")
        self.assertEqual(set(meshes),{"Terrain","Roads","BuildingWalls","BuildingRoofs"})
        self.assertEqual(m["counts"]["intersections"],1)
        self.assertEqual(m["counts"]["buildings"],8)
        self.assertEqual(m["mesh_stats"]["triangles"],sum(len(v[2])//3 for v in meshes.values()))
        self.assertEqual(m["mesh_stats"]["estimated_draw_calls"],4)
        self.assertEqual(len(m["pickup_candidates"]),4)
        self.assertEqual(len(m["dropoff_candidates"]),4)
        self.assertEqual(m["source"]["type"],"synthetic_demo")
        for pos,normals,_ in (meshes["Terrain"],meshes["Roads"],meshes["BuildingRoofs"]):
            self.assertTrue(all(n[1]>.99 for n in normals))

    def test_dem_drapes_road_on_terrain_triangles(self):
        self.assertEqual(self.run_bake("--osm",self.sample,"--dem",self.dem),0)
        m=self.meta(); meshes=unpack_glb(self.out/"map.glb")
        proj=bake.Projection(bake.DEMO_BBOX,1.)
        terrain=bake.Terrain(proj,bake.Dem(self.dem),8.,35000)
        self.assertGreater(max(p[1] for p in meshes["Terrain"][0])-min(p[1] for p in meshes["Terrain"][0]),1)
        pos,_,idx=meshes["Roads"]
        for k in range(0,len(idx),3):
            a,b,c=(pos[j] for j in idx[k:k+3])
            centroid=tuple((a[i]+b[i]+c[i])/3 for i in range(3))
            self.assertAlmostEqual(centroid[1],terrain.height((centroid[0],centroid[2]))+m["road_lift_m"],places=4)
        self.assertLess(m["mesh_stats"]["triangles"],35000)
        self.assertLess(m["mesh_stats"]["glb_bytes"],1500000)

    def test_scaled_coordinates_and_candidate_bounds(self):
        self.assertEqual(self.run_bake("--osm",self.sample,"--scale",.5),0)
        m=self.meta(); proj=m["projection"]
        self.assertEqual(proj["scale_game_units_per_meter"],.5)
        self.assertEqual(proj["offset_world_xyz"],[0,0,0])
        x0,z0,x1,z1=m["bounds_world_xz"]
        for values in unpack_glb(self.out/"map.glb").values():
            for x,_,z in values[0]:
                self.assertTrue(x0-1e-4<=x<=x1+1e-4 and z0-1e-4<=z<=z1+1e-4)
        all_points=m["pickup_candidates"]+m["dropoff_candidates"]
        self.assertEqual(len({p["id"] for p in all_points}),len(all_points))
        for p in all_points:
            lat,lon=p["latlon"]
            x,y,z=p["world_position"]
            self.assertAlmostEqual(x,(lon-proj["origin_longitude"])*proj["meters_per_degree_lon"]*.5,delta=.004)
            self.assertAlmostEqual(z,-(lat-proj["origin_latitude"])*proj["meters_per_degree_lat"]*.5,delta=.004)
            self.assertAlmostEqual(y,m["road_lift_m"]*.5)

    def test_bbox_clips_crossing_roads(self):
        # Cropped central area contains intersection but not the roads' original endpoints.
        self.assertEqual(self.run_bake("--osm",self.sample,"--bbox",106.7013,10.7713,106.7017,10.7717),0)
        m=self.meta()
        self.assertEqual(m["counts"]["road_segments"],4)
        self.assertEqual(m["counts"]["intersections"],1)
        self.assertEqual(len(m["pickup_candidates"]),4)
        self.assertTrue(all(p["fallback"] for p in m["pickup_candidates"]+m["dropoff_candidates"]))
        x0,z0,x1,z1=m["bounds_world_xz"]
        for x,_,z in unpack_glb(self.out/"map.glb")["Roads"][0]:
            self.assertTrue(x0-1e-4<=x<=x1+1e-4 and z0-1e-4<=z<=z1+1e-4)

    def test_bbox_without_osm_is_labeled_fictional(self):
        self.assertEqual(self.run_bake("--bbox",106.700,10.770,106.703,10.773),0)
        self.assertEqual(self.meta()["source"]["type"],"synthetic_demo")

    def test_concave_roof_and_self_crossing_rejection(self):
        ring=bake.polygon([(0.,0.),(6.,0.),(6.,2.),(2.,2.),(2.,6.),(0.,6.)])
        self.assertEqual(len(bake.ear_clip(list(ring))),4)
        area=sum(bake.cross2(*(ring[i] for i in t))/2 for t in bake.ear_clip(ring))
        self.assertAlmostEqual(area,20.)
        self.assertEqual(bake.ear_clip([(0.,0.),(4.,4.),(0.,5.),(5.,0.)]),[])

    def test_invalid_bbox_budget_and_dem_fail_without_output(self):
        self.assertEqual(self.run_bake("--bbox",106.8,10.7,106.7,10.8),1)
        self.assertEqual(self.run_bake("--osm",self.sample,"--max-triangles",2),1)
        self.assertEqual(self.run_bake("--osm",self.sample,"--max-glb-bytes",100),1)
        bad=self.out/"bad.asc"
        bad.write_text("ncols 2\nnrows 2\nxllcorner 0\nyllcorner 0\ncellsize 0.01\n1 2\n3 4\n")
        self.assertEqual(self.run_bake("--osm",self.sample,"--dem",bad),1)
        self.assertFalse((self.out/"map.glb").exists())
        self.assertFalse((self.out/"map_meta.json").exists())

    def test_dem_nodata_rejected(self):
        bad=self.out/"nodata.asc"
        bad.write_text(self.dem.read_text().replace("12.00","-9999"))
        with self.assertRaisesRegex(ValueError,"NODATA"):
            bake.Dem(bad).sample(10.77305,106.70005)

    def test_deterministic_output(self):
        self.assertEqual(self.run_bake("--osm",self.sample,"--dem",self.dem),0)
        first=[(self.out/name).read_bytes() for name in ("map.glb","map_meta.json")]
        self.assertEqual(self.run_bake("--osm",self.sample,"--dem",self.dem),0)
        self.assertEqual(first,[(self.out/name).read_bytes() for name in ("map.glb","map_meta.json")])

    def test_real_xml_source_attribution_and_missing_refs(self):
        real=self.out/"input.osm"
        text=self.sample.read_text().replace("shipper-synthetic-fixture","local-extract").replace('<nd ref="2" />','<nd ref="9999" />',1)
        real.write_text(text)
        self.assertEqual(self.run_bake("--osm",real),0)
        meta=self.meta()
        self.assertEqual(meta["source"]["type"],"osm_xml")
        self.assertEqual(meta["source"]["license"],"ODbL")
        self.assertEqual(meta["counts"]["incomplete_road_ways"],1)

if __name__=="__main__":
    unittest.main()
