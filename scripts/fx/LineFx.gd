extends Node3D
## 一次性光束/連鎖閃電特效（iter-41）：沿 points 畫一條自發光折線，
## 閃爍衰減後自毀。純程式幾何但屬「特效」（MISSION 鐵律禁的是純幾何
## 佔位場景物件，VFX 用 MeshInstance3D 是本專案 RingFxItem 同款慣例）。

var points: PackedVector3Array = PackedVector3Array()
var _life := 0.0
var _duration := 0.35
var _mesh: MeshInstance3D = null
var _mat: StandardMaterial3D = null
const WIDTH := 0.09


func _ready() -> void:
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.emission_enabled = true
	_mat.emission = Color(0.65, 0.85, 1.0)
	_mat.emission_energy_multiplier = 3.0
	_mat.albedo_color = Color(0.8, 0.92, 1.0, 0.9)
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh = MeshInstance3D.new()
	_mesh.material_override = _mat
	add_child(_mesh)
	_rebuild(1.0)


## 每幀把折線重建成一串交叉四邊形（camera-facing 不需要：
## 折線細、任意朝向都看得見，用垂直於線段與 UP 的展開面即可）。
func _rebuild(scale: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := WIDTH * scale
	for i in range(points.size() - 1):
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		var seg := b - a
		if seg.length_squared() < 0.0001:
			continue
		var side := seg.normalized().cross(Vector3.UP).normalized()
		if side.length_squared() < 0.01:
			side = Vector3.RIGHT
		# 中段加一個小抖動頂點，閃電看起來在跳（用段索引定相，逐幀變換）
		var mid := (a + b) * 0.5 + Vector3(
			randf_range(-0.18, 0.18), randf_range(-0.12, 0.18), randf_range(-0.18, 0.18))
		_quad(st, a, mid, w)
		_quad(st, mid, b, w * 0.8)
	_mesh.mesh = st.commit()


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, w: float) -> void:
	var side := (b - a).normalized().cross(Vector3.UP).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	side *= w
	st.add_vertex(a - side)
	st.add_vertex(a + side)
	st.add_vertex(b + side)
	st.add_vertex(a - side)
	st.add_vertex(b + side)
	st.add_vertex(b - side)


func _process(delta: float) -> void:
	_life += delta
	var t := clampf(_life / _duration, 0.0, 1.0)
	# 閃爍衰減：寬度＋發光能量隨生命衰減，每幀重建抖動頂點
	_mat.emission_energy_multiplier = lerpf(3.0, 0.2, t)
	_rebuild(lerpf(1.0, 0.25, t))
	if _life >= _duration:
		queue_free()
