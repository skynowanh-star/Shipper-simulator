extends RefCounted
## Photograph-derived CC0 plaster/concrete PBR, scaled for mobile.
const PAINTED_ALBEDO=preload("res://assets/vendor/polyhaven/painted_plaster_wall/albedo.jpg")
const PAINTED_NORMAL=preload("res://assets/vendor/polyhaven/painted_plaster_wall/normal.png")
const PAINTED_ROUGH=preload("res://assets/vendor/polyhaven/painted_plaster_wall/roughness.png")
const CONCRETE_ALBEDO=preload("res://assets/vendor/polyhaven/concrete_wall_008/albedo.jpg")
const CONCRETE_NORMAL=preload("res://assets/vendor/polyhaven/concrete_wall_008/normal.png")
const CONCRETE_ROUGH=preload("res://assets/vendor/polyhaven/concrete_wall_008/roughness.png")

static func apply(mat:StandardMaterial3D,industrial:bool=false)->void:
	mat.albedo_texture=CONCRETE_ALBEDO if industrial else PAINTED_ALBEDO
	mat.normal_enabled=true
	mat.normal_texture=CONCRETE_NORMAL if industrial else PAINTED_NORMAL
	mat.normal_scale=.72 if industrial else .56
	mat.roughness_texture=CONCRETE_ROUGH if industrial else PAINTED_ROUGH
	mat.roughness_texture_channel=BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.roughness=.98
	mat.metallic=0.0
	mat.uv1_triplanar=true
	mat.uv1_world_triplanar=true
	mat.uv1_scale=Vector3.ONE*(.37 if industrial else .48)
