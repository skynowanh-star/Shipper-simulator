extends RefCounted
## Bộ nạp mesh tĩnh low-poly Phase 3B từ các gói `.glb` (dùng chung material vertex-color
## theo từng hệ thống để giảm draw call trên mobile/iOS và giải phóng sạch khi thoát scene).

## Trả về Dictionary {node_name: Mesh} từ một file `.glb`, giải phóng scene tạm ngay lập tức.
static func load_meshes(glb_path: String) -> Dictionary:
	var out: Dictionary = {}
	var packed := load(glb_path) as PackedScene
	if packed != null:
		var inst := packed.instantiate()
		if inst != null:
			var stack: Array[Node] = [inst]
			while not stack.is_empty():
				var cur: Node = stack.pop_back()
				for child in cur.get_children():
					stack.append(child)
				if cur is MeshInstance3D:
					var mi := cur as MeshInstance3D
					if mi.mesh != null:
						out[mi.name] = mi.mesh
			inst.free()
	return out

## Tạo StandardMaterial3D vertex-color dùng chung trong phạm vi caller.
static func vertex_color_material(roughness: float = 0.78, metallic: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = false
	mat.roughness = roughness
	mat.metallic = metallic
	return mat
