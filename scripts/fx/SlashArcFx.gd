extends Node3D
## 彎月斬擊弧特效（2026-12-18）：一片發光新月形刀光，生於玩家身前，
## 迅速外擴淡出。玩家模型正面＝本地 +Z，故弧心朝 +Z 展開（呼叫端設 rotation.y）。

var radius := 2.0
## 弧的總角度（弧度）；130° 左右讀起來像一記完整斜斬
var arc := deg_to_rad(130.0)
## 繞本地 Z 傾斜（斜斬）；正值＝另一方向斜
var tilt := -0.55
## 稍微往下壓的俯仰
var pitch := -0.12
var color := Color(1.0, 0.86, 0.52)
var duration := 0.24
## 新月最厚處占 radius 的比例
var thickness := 0.42

var _life := 0.0
var _mesh: MeshInstance3D = null
var _mat: StandardMaterial3D = null
const START_SCALE := 0.82
const END_SCALE := 1.14


func _ready() -> void:
	_mesh = MeshInstance3D.new()
	_mesh.mesh = _build_arc()
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.albedo_color = color
	_mat.emission_enabled = true
	_mat.emission = color
	_mat.emission_energy_multiplier = 2.4
	_mat.disable_receive_shadows = true
	_mesh.material_override = _mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	rotation.z = tilt
	rotation.x = pitch
	scale = Vector3.ONE * START_SCALE


## 新月形：兩端收尖、中段最厚（內緣半徑依 sin  bulge 內縮）
func _build_arc() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 36
	var pts_in: Array[Vector3] = []
	var pts_out: Array[Vector3] = []
	for i in segs + 1:
		var t := float(i) / float(segs)
		var a := -arc * 0.5 + arc * t
		var bulge := pow(sin(PI * t), 0.75)
		var r_out := radius
		var r_in := radius * (1.0 - thickness * bulge)
		pts_in.append(Vector3(sin(a) * r_in, 0.0, cos(a) * r_in))
		pts_out.append(Vector3(sin(a) * r_out, 0.0, cos(a) * r_out))
	for i in segs:
		var a0 := pts_in[i]
		var a1 := pts_in[i + 1]
		var b0 := pts_out[i]
		var b1 := pts_out[i + 1]
		st.add_vertex(a0)
		st.add_vertex(b0)
		st.add_vertex(b1)
		st.add_vertex(a0)
		st.add_vertex(b1)
		st.add_vertex(a1)
	return st.commit()


func _process(delta: float) -> void:
	_life += delta
	var t := clampf(_life / maxf(duration, 0.01), 0.0, 1.0)
	var s := lerpf(START_SCALE, END_SCALE, 1.0 - pow(1.0 - t, 2.0))
	scale = Vector3(s, s, s)
	_mat.albedo_color = Color(color.r, color.g, color.b, pow(1.0 - t, 1.6))
	_mat.emission_energy_multiplier = 2.4 * (1.0 - 0.6 * t)
	if _life >= duration:
		queue_free()
