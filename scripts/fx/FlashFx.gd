extends Node3D
## 瞬閃光球＋點光（2026-12-18）：施法出手／護盾／治療的瞬間光回饋。
## 加色混合球體迅速外擴淡出，同時 OmniLight 照亮周圍地形。

var color := Color(1.0, 0.82, 0.45)
var size := 0.55
var duration := 0.26
var light_range := 4.5
var light_energy := 2.4

var _life := 0.0
var _mesh: MeshInstance3D = null
var _mat: StandardMaterial3D = null
var _light: OmniLight3D = null


func _ready() -> void:
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 16
	sm.rings = 8
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.albedo_color = Color(color.r, color.g, color.b, 0.85)
	_mat.emission_enabled = true
	_mat.emission = color
	_mat.emission_energy_multiplier = 2.6
	_mat.disable_receive_shadows = true
	_mesh = MeshInstance3D.new()
	_mesh.mesh = sm
	_mesh.material_override = _mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	if light_range > 0.0:
		_light = OmniLight3D.new()
		_light.light_color = color
		_light.omni_range = light_range
		_light.light_energy = light_energy
		_light.shadow_enabled = false
		add_child(_light)
	_apply(0.0)


func _apply(t: float) -> void:
	var s := size * (0.45 + 0.75 * t)
	_mesh.scale = Vector3(s, s, s)
	_mat.albedo_color = Color(color.r, color.g, color.b, 0.85 * pow(1.0 - t, 2.0))
	_mat.emission_energy_multiplier = 2.6 * (1.0 - 0.5 * t)
	if _light != null:
		_light.light_energy = light_energy * (1.0 - t)


func _process(delta: float) -> void:
	_life += delta
	var t := clampf(_life / maxf(duration, 0.01), 0.0, 1.0)
	_apply(t)
	if _life >= duration:
		queue_free()
