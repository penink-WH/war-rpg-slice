extends Node3D
## 冰霜新星特效（2026-12-18 重做）：貼地冰藍光環（roar_ring 貼圖，加色混合）＋
## 中心冰爆閃光（roar_core）＋外圈升起冰刺＋放射冰晶粒＋冷光。播完自毀。
## 純程式特效節點（VFX 不佔位場景物件；同 RingFxItem 慣例）。

const RING_TEX := "res://assets/textures/fx/roar_ring.png"
const CORE_TEX := "res://assets/textures/fx/roar_core.png"
const SPARK_TEX := "res://assets/textures/fx/spark.png"
const ICE_COLOR := Color(0.55, 0.85, 1.0)

var radius := 6.0
var _life := 0.0
var _duration := 0.8
var _ring: MeshInstance3D = null
var _ring_mat: StandardMaterial3D = null
var _core: MeshInstance3D = null
var _core_mat: StandardMaterial3D = null
var _light: OmniLight3D = null
var _spike_mat: StandardMaterial3D = null
## Array[{node, height, angle}]
var _spikes: Array = []


func _ready() -> void:
	add_to_group("frost_nova_fx")
	# ── 貼地光環（roar_ring 半透明貼圖，加色）──
	_ring = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	_ring.mesh = plane
	_ring_mat = StandardMaterial3D.new()
	if ResourceLoader.exists(RING_TEX):
		var rt := load(RING_TEX) as Texture2D
		_ring_mat.albedo_texture = rt
		_ring_mat.emission_texture = rt
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring_mat.albedo_color = Color(ICE_COLOR.r, ICE_COLOR.g, ICE_COLOR.b, 0.0)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = Color(0.45, 0.78, 1.0)
	_ring_mat.emission_energy_multiplier = 2.4
	_ring_mat.disable_receive_shadows = true
	_ring.material_override = _ring_mat
	_ring.position = Vector3(0.0, 0.07, 0.0)
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.sorting_offset = 4.0
	_ring.scale = Vector3.ONE * 0.1
	add_child(_ring)
	# ── 中心冰爆核心閃光 ──
	_core = MeshInstance3D.new()
	var cplane := PlaneMesh.new()
	cplane.size = Vector2(2.0, 2.0)
	_core.mesh = cplane
	_core_mat = StandardMaterial3D.new()
	if ResourceLoader.exists(CORE_TEX):
		var ct := load(CORE_TEX) as Texture2D
		_core_mat.albedo_texture = ct
		_core_mat.emission_texture = ct
	_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_core_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_core_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_core_mat.albedo_color = Color(0.75, 0.94, 1.0, 0.0)
	_core_mat.emission_enabled = true
	_core_mat.emission = Color(0.62, 0.88, 1.0)
	_core_mat.emission_energy_multiplier = 2.6
	_core_mat.disable_receive_shadows = true
	_core.material_override = _core_mat
	_core.position = Vector3(0.0, 0.1, 0.0)
	_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_core.sorting_offset = 5.0
	_core.scale = Vector3.ONE * 0.1
	add_child(_core)
	# ── 外圈冰刺：一圈小冰錐由地面彈出後淡出 ──
	_spike_mat = StandardMaterial3D.new()
	_spike_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spike_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spike_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	_spike_mat.albedo_color = Color(0.62, 0.88, 1.0, 0.0)
	_spike_mat.emission_enabled = true
	_spike_mat.emission = Color(0.35, 0.68, 0.95)
	_spike_mat.emission_energy_multiplier = 1.3
	_spike_mat.disable_receive_shadows = true
	var n_spikes := 14
	for i in n_spikes:
		var ang := TAU * float(i) / float(n_spikes) + 0.13
		var d := radius * (0.5 + 0.26 * float((i * 7) % 5) / 4.0)
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.0
		cyl.bottom_radius = 0.17
		cyl.height = 1.0
		cyl.radial_segments = 5
		cyl.rings = 1
		var mi := MeshInstance3D.new()
		mi.mesh = cyl
		mi.material_override = _spike_mat
		mi.position = Vector3(cos(ang) * d, 0.0, sin(ang) * d)
		mi.rotation = Vector3(randf_range(-0.22, 0.22), ang, randf_range(-0.22, 0.22))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.scale = Vector3(1.0, 0.01, 1.0)
		add_child(mi)
		_spikes.append({"node": mi, "h": randf_range(0.9, 1.9), "i": i})
	# ── 放射冰晶粒（spark 貼圖、加色）──
	var p := GPUParticles3D.new()
	p.amount = 80
	p.lifetime = 0.65
	p.one_shot = true
	p.explosiveness = 0.92
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 140.0
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 8.5
	pm.gravity = Vector3(0, -7, 0)
	pm.scale_min = 0.12
	pm.scale_max = 0.34
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.9, 0.98, 1.0, 1.0))
	ramp.set_color(1, Color(0.4, 0.75, 1.0, 0.0))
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
	if ResourceLoader.exists(SPARK_TEX):
		qm.albedo_texture = load(SPARK_TEX) as Texture2D
	qm.albedo_color = Color(0.72, 0.92, 1.0, 0.95)
	qm.emission_enabled = true
	qm.emission = Color(0.45, 0.78, 1.0)
	qm.emission_energy_multiplier = 2.4
	q.material = qm
	p.draw_pass_1 = q
	p.position = Vector3(0.0, 0.35, 0.0)
	p.emitting = true
	add_child(p)
	# ── 冷光 ──
	_light = OmniLight3D.new()
	_light.light_color = Color(0.5, 0.8, 1.0)
	_light.omni_range = maxf(radius * 1.8, 6.0)
	_light.light_energy = 3.2
	_light.position = Vector3(0.0, 1.4, 0.0)
	_light.shadow_enabled = false
	add_child(_light)


func _process(delta: float) -> void:
	_life += delta
	var t := clampf(_life / maxf(_duration, 0.01), 0.0, 1.0)
	# 光環：由中心膨脹到 radius（ease-out），尾段淡出
	var grow := 1.0 - pow(1.0 - t, 2.2)
	var r := maxf(radius * grow, 0.12)
	if _ring != null:
		_ring.scale = Vector3(r, 1.0, r)
		var ring_a := clampf(t / 0.06, 0.0, 1.0) * (1.0 - smoothstep(0.55, 1.0, t))
		_ring_mat.albedo_color = Color(ICE_COLOR.r, ICE_COLOR.g, ICE_COLOR.b, ring_a)
		_ring_mat.emission_energy_multiplier = 2.4 * (1.0 - 0.45 * t)
	# 核心閃光：前半段迅速擴散淡出
	if _core != null:
		var ct := clampf(t / 0.5, 0.0, 1.0)
		var cr := maxf(radius * 0.55 * (1.0 - pow(1.0 - ct, 2.0)), 0.1)
		_core.scale = Vector3(cr, 1.0, cr)
		_core_mat.albedo_color = Color(0.75, 0.94, 1.0, pow(1.0 - ct, 1.5))
		_core_mat.emission_energy_multiplier = 2.6 * (1.0 - 0.6 * ct)
	# 冰刺：0.16s 內彈出，0.55 後淡出
	var st := clampf(t / 0.16, 0.0, 1.0)
	var se := 1.0 - pow(1.0 - st, 3.0)
	var fade := clampf((1.0 - t) / 0.42, 0.0, 1.0)
	for rec in _spikes:
		var node := rec.node as MeshInstance3D
		if node == null:
			continue
		var h: float = float(rec.h) * se
		node.scale = Vector3(1.0, maxf(h, 0.01), 1.0)
		node.position.y = h * 0.5
	if _spike_mat != null:
		_spike_mat.albedo_color = Color(0.62, 0.88, 1.0, 0.88 * fade)
		_spike_mat.emission_energy_multiplier = 1.6 * fade
	# 冷光衰減
	if _light != null:
		_light.light_energy = 3.2 * pow(1.0 - t, 2.0)
	if _life >= _duration:
		queue_free()
