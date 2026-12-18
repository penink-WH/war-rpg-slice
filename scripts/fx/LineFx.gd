extends Node3D
## 一次性光束/連鎖閃電特效（2026-12-18 強化）：沿 points 畫核心白藍折線＋
## 外層青色輝光，端點迸火花與冷光，閃爍衰減後自毀。
## 純程式特效節點（VFX 用 MeshInstance3D 是本專案 RingFxItem 同款慣例）。

const AbilityFx := preload("res://scripts/fx/AbilityFx.gd")

var points: PackedVector3Array = PackedVector3Array()
var _life := 0.0
var _duration := 0.42
var _mesh: MeshInstance3D = null
var _glow: MeshInstance3D = null
var _mat: StandardMaterial3D = null
var _glow_mat: StandardMaterial3D = null
var _light: OmniLight3D = null
## 折線抖動幅度（公尺）：每幀重算讓閃電「跳」
var jitter := 0.25
const WIDTH := 0.095
const GLOW_WIDTH := 0.36


func _ready() -> void:
	add_to_group("line_fx")
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.albedo_color = Color(0.62, 0.9, 1.0, 0.98)
	_mat.emission_enabled = true
	_mat.emission = Color(0.5, 0.84, 1.0)
	_mat.emission_energy_multiplier = 3.2
	_mat.disable_receive_shadows = true
	_mesh = MeshInstance3D.new()
	_mesh.material_override = _mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	_glow_mat = StandardMaterial3D.new()
	_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# ★ 外暈用「一般混合」的飽和深藍：additive 在明亮沙地上會被加成洗成白色，
	#   反而不像閃電（2026-12-18 探針截圖實測）；mix 才能保住藍色輪廓。
	_glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_glow_mat.albedo_color = Color(0.07, 0.3, 1.0, 0.9)
	_glow_mat.emission_enabled = false
	_glow_mat.disable_receive_shadows = true
	_glow = MeshInstance3D.new()
	_glow.material_override = _glow_mat
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_glow)
	if points.size() > 1:
		var mid := (points[0] + points[1]) * 0.5
		_light = OmniLight3D.new()
		_light.light_color = Color(0.55, 0.8, 1.0)
		_light.omni_range = 6.5
		_light.light_energy = 3.0
		_light.position = to_local(mid)
		_light.shadow_enabled = false
		add_child(_light)
		# 每個被電到的目標位置迸火花
		for i in range(1, points.size()):
			AbilityFx.burst(get_tree(), to_global(points[i]), Color(0.65, 0.88, 1.0),
				16, 4.5, 0.22, AbilityFx.SPARK_TEX, 0.4, -6.0, true, 2.4)
	_rebuild(1.0)


## 重建折線網格：每段在中點加入垂直抖動頂點，每幀重算（閃電跳動）。
func _build_mesh(width: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(points.size() - 1):
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		if (b - a).length_squared() < 0.0001:
			continue
		# 把長段切成多段小鋸齒，讓整條線都有閃電感
		var pieces := 5
		var prev := a
		for k in range(1, pieces + 1):
			var cur: Vector3
			if k == pieces:
				cur = b
			else:
				var f := float(k) / float(pieces)
				cur = a.lerp(b, f) + Vector3(
					randf_range(-jitter, jitter),
					randf_range(-jitter * 0.7, jitter * 0.7),
					randf_range(-jitter, jitter))
			_quad(st, prev, cur, width)
			prev = cur
	return st.commit()


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, w: float) -> void:
	var seg := b - a
	if seg.length_squared() < 0.000001:
		return
	# 相機朝向上的側向量：螢幕空間看起來最穩（沿線段與 to-camera 外積）
	var to_cam := Vector3.UP
	var vp := get_viewport()
	if vp != null:
		var cam := vp.get_camera_3d()
		if cam != null:
			to_cam = (cam.global_position - (global_position + (a + b) * 0.5)).normalized()
	var side := seg.normalized().cross(to_cam)
	if side.length_squared() < 0.001:
		side = seg.normalized().cross(Vector3.UP)
	if side.length_squared() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized() * w
	st.add_vertex(a - side)
	st.add_vertex(a + side)
	st.add_vertex(b + side)
	st.add_vertex(a - side)
	st.add_vertex(b + side)
	st.add_vertex(b - side)


func _rebuild(scale: float) -> void:
	if _mesh != null:
		_mesh.mesh = _build_mesh(WIDTH * scale)
	if _glow != null:
		_glow.mesh = _build_mesh(GLOW_WIDTH * scale)


func _process(delta: float) -> void:
	_life += delta
	var t := clampf(_life / maxf(_duration, 0.01), 0.0, 1.0)
	# 閃爍衰減：寬度＋發光能量隨生命衰減，每幀重建鋸齒
	_mat.emission_energy_multiplier = lerpf(3.2, 0.3, t)
	_mat.albedo_color = Color(0.62, 0.9, 1.0, 0.98 * (1.0 - 0.45 * t))
	_glow_mat.albedo_color = Color(0.07, 0.3, 1.0, 0.9 * pow(1.0 - t, 1.2))
	if _light != null:
		_light.light_energy = 3.0 * (1.0 - t)
	_rebuild(lerpf(1.0, 0.35, t))
	if _life >= _duration:
		queue_free()
