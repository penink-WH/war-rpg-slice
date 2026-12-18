extends Node3D
## 聖光術特效（2026-12-18）：金色光柱＋貼地光環外擴＋上升金色光粒＋柔光。
## 由 PlayerBuffState 經 AbilityFx.heal 生成，播完自毀。

var radius := 1.0
var duration := 0.95
var color := Color(1.0, 0.72, 0.22)

var _life := 0.0
var _pillar_mat: StandardMaterial3D = null
var _ring: MeshInstance3D = null
var _ring_mat: StandardMaterial3D = null
var _light: OmniLight3D = null
const PILLAR_ALPHA := 0.34


func _ready() -> void:
	# 貼地光環
	_ring = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	_ring.mesh = plane
	_ring_mat = StandardMaterial3D.new()
	var ring_tex: Texture2D = null
	if ResourceLoader.exists("res://assets/textures/fx/roar_ring.png"):
		ring_tex = load("res://assets/textures/fx/roar_ring.png") as Texture2D
	if ring_tex != null:
		_ring_mat.albedo_texture = ring_tex
		_ring_mat.emission_texture = ring_tex
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring_mat.albedo_color = Color(color.r, color.g, color.b, 0.95)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = color
	_ring_mat.emission_energy_multiplier = 2.0
	_ring_mat.disable_receive_shadows = true
	_ring.material_override = _ring_mat
	_ring.position = Vector3(0.0, 0.08, 0.0)
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.sorting_offset = 4.0
	_ring.scale = Vector3.ONE * radius * 0.4
	add_child(_ring)
	# 金色光柱（圓柱面，加色）
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.55 * radius
	cyl.bottom_radius = 0.95 * radius
	cyl.height = 5.5
	cyl.radial_segments = 24
	cyl.rings = 4
	cyl.cap_top = false
	cyl.cap_bottom = false
	_pillar_mat = StandardMaterial3D.new()
	_pillar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pillar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pillar_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_pillar_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pillar_mat.albedo_color = Color(color.r, color.g, color.b, 0.0)
	_pillar_mat.emission_enabled = true
	_pillar_mat.emission = color
	_pillar_mat.emission_energy_multiplier = 1.8
	_pillar_mat.disable_receive_shadows = true
	var pillar := MeshInstance3D.new()
	pillar.mesh = cyl
	pillar.material_override = _pillar_mat
	pillar.position = Vector3(0.0, 2.75, 0.0)
	pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pillar)
	# 上升金色光粒
	var p := GPUParticles3D.new()
	p.amount = 48
	p.lifetime = 1.0
	p.one_shot = true
	p.explosiveness = 0.75
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.75 * radius
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 22.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 3.0
	pm.gravity = Vector3(0, 1.5, 0)
	pm.scale_min = 0.1
	pm.scale_max = 0.3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture1D.new()
	gt.gradient = ramp
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.22)
	var qm := StandardMaterial3D.new()
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	if ResourceLoader.exists("res://assets/textures/fx/spark.png"):
		qm.albedo_texture = load("res://assets/textures/fx/spark.png") as Texture2D
	qm.albedo_color = color
	qm.emission_enabled = true
	qm.emission = color
	qm.emission_energy_multiplier = 2.2
	q.material = qm
	p.draw_pass_1 = q
	p.position = Vector3(0.0, 0.15, 0.0)
	p.emitting = true
	add_child(p)
	_light = OmniLight3D.new()
	_light.light_color = color
	_light.omni_range = 6.0
	_light.light_energy = 2.6
	_light.position = Vector3(0.0, 1.4, 0.0)
	_light.shadow_enabled = false
	add_child(_light)


func _process(delta: float) -> void:
	_life += delta
	var t := clampf(_life / maxf(duration, 0.01), 0.0, 1.0)
	# 光柱：快亮、慢淡
	var pillar_a := clampf(t / 0.12, 0.0, 1.0) * pow(1.0 - t, 1.4) * PILLAR_ALPHA
	_pillar_mat.albedo_color = Color(color.r, color.g, color.b, pillar_a)
	# 光環：外擴＋淡出
	if _ring != null:
		var r := radius * lerpf(0.4, 2.4, 1.0 - pow(1.0 - t, 2.0))
		_ring.scale = Vector3(r, 1.0, r)
		_ring_mat.albedo_color = Color(color.r, color.g, color.b,
			clampf(t / 0.08, 0.0, 1.0) * pow(1.0 - t, 1.5) * 0.95)
		_ring_mat.emission_energy_multiplier = 2.0 * (1.0 - 0.5 * t)
	if _light != null:
		_light.light_energy = 2.6 * pow(1.0 - t, 1.6)
	if _life >= duration:
		queue_free()
