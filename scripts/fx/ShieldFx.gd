extends Node3D
## 盾牆護盾罩（2026-12-18）：跟著玩家移動的金色半透明能量球罩＋上升光粒。
## 由 PlayerBuffState 經 AbilityFx.shield_wall 生成；同一個玩家只留一個，
## 重複施放呼叫 refresh() 延長時長。

var follow: Node3D = null
var duration := 6.0
var radius := 1.15
var height := 2.3
var color := Color(1.0, 0.62, 0.16)

var _left := 6.0
var _t := 0.0
var _mat: ShaderMaterial = null
var _light: OmniLight3D = null

const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform vec4 tint : source_color = vec4(1.0, 0.82, 0.4, 1.0);
uniform float fade = 1.0;

void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 2.0);
	float bands = 0.5 + 0.5 * sin(UV.y * 34.0 - TIME * 5.0);
	float lattice = 0.5 + 0.5 * sin(UV.x * 24.0) * sin(UV.y * 24.0);
	float a = rim * 0.85 + bands * rim * 0.35 + lattice * 0.06;
	ALBEDO = tint.rgb * (0.34 + rim * 1.5);
	ALPHA = clamp(a * fade, 0.0, 1.0);
}
"""


func _ready() -> void:
	add_to_group("shield_fx")
	_left = duration
	_t = 0.0
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = height
	sm.radial_segments = 24
	sm.rings = 12
	var sh := Shader.new()
	sh.code = SHADER_CODE
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_mat.set_shader_parameter("tint", color)
	_mat.set_shader_parameter("fade", 0.0)
	var mi := MeshInstance3D.new()
	mi.mesh = sm
	mi.material_override = _mat
	mi.position = Vector3(0.0, height * 0.5 - 0.05, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_light = OmniLight3D.new()
	_light.light_color = color
	_light.omni_range = 3.2
	_light.light_energy = 0.75
	_light.position = Vector3(0.0, 1.1, 0.0)
	_light.shadow_enabled = false
	add_child(_light)
	# 金色上升光粒
	var p := GPUParticles3D.new()
	p.amount = 18
	p.lifetime = 0.9
	p.preprocess = 0.5
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = radius * 0.85
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 25.0
	pm.initial_velocity_min = 0.35
	pm.initial_velocity_max = 0.95
	pm.gravity = Vector3(0, 0.4, 0)
	pm.scale_min = 0.08
	pm.scale_max = 0.2
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.18, 0.18)
	var qm := StandardMaterial3D.new()
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	if ResourceLoader.exists("res://assets/textures/fx/spark.png"):
		qm.albedo_texture = load("res://assets/textures/fx/spark.png") as Texture2D
	qm.albedo_color = Color(color.r, color.g, color.b, 0.9)
	qm.emission_enabled = true
	qm.emission = color
	qm.emission_energy_multiplier = 2.0
	q.material = qm
	p.draw_pass_1 = q
	p.position = Vector3(0.0, 0.1, 0.0)
	p.emitting = true
	add_child(p)


func refresh(dur: float) -> void:
	_left = maxf(_left, dur)
	duration = maxf(duration, _left)


func _process(delta: float) -> void:
	_t += delta
	_left -= delta
	if follow != null and is_instance_valid(follow):
		global_position = follow.global_position
	var fade_in := clampf(_t / 0.12, 0.0, 1.0)
	var fade_out := clampf(_left / 0.45, 0.0, 1.0)
	if _mat != null:
		_mat.set_shader_parameter("fade", fade_in * fade_out)
	if _light != null:
		_light.light_energy = 0.75 * fade_in * fade_out
	if _left <= 0.0:
		queue_free()
