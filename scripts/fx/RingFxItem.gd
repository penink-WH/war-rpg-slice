extends Node3D
## 怒吼聲波環：貼地自發光圓環由內向外擴張＋淡出，播完自毀。
## 由 RingFx autoload 生成（scripts/fx/RingFx.gd）。

var _life := 0.0
var _duration := 0.7
var _start_scale := 0.6
var _end_scale := 9.0
var _mesh: MeshInstance3D = null


func _ready() -> void:
	# 群組計數供測試與除錯用（遍歷子節點在物理階段會漏掉同幀 deferred 加入的）
	add_to_group("roar_ring")
	_mesh = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	# 預設即水平朝上（+Y），4.x 無 ORIENT_XZ
	_mesh.mesh = plane
	var mat := StandardMaterial3D.new()
	# ★ 貼圖必須同時是 albedo_texture＋TRANSPARENCY_ALPHA。踩過的坑：
	# emission 通道不乘 albedo 貼圖的 alpha——環形只靠貼圖成形的話，
	# 整個 2×2 大平面等量發光，怒吼截圖整個戰場被洗紅（實測）。
	# 形狀由 albedo 的 alpha 決定、emission 負責發亮
	mat.albedo_texture = load("res://assets/textures/fx/roar_ring.png") as Texture2D
	mat.albedo_color = Color(1.0, 0.42, 0.12, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.85, 0.35, 0.15)
	mat.emission_texture = load("res://assets/textures/fx/roar_ring.png") as Texture2D
	# ★ HDR 世界環境開了 glow（bloom）。實測 5.0 的發光能量讓 bloom 把
	# 整個戰場染黃蓋過地形。環的亮度靠 albedo 高飽和橙紅＋低發光能量，
	# 不再靠溢光
	mat.emission_energy_multiplier = 1.1
	# ★ AlphaScissor 剪裁透明（OIT）——這是環看得見的關鍵。踩過的坑
	# （實測收斂）：
	#  · TRANSPARENCY_ALPHA（預設排序透明）：環面橫跨大片地形，對任何
	#    排序都不稳的透明大平面是災難——實測 glow 的 bloom 把全圖染黃、
	#    環本身被深度遮蔽到看不見
	#  · ADD 混合：大平面加法發光直接洗白半張圖
	#  · no_depth_test：環直接蓋過地形（實測整片黃幕蓋屏）
	# Scissor 混合按像素深度正確合成，大環貼地不再依賴排序
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	# ★ 環帶必須渲染在 BOSS 模型「前面」。實測：環帶半徑 1.9m 正好穿過
	# BOSS 模型內部——深度測試下環帶被 BOSS 遮掉、環的其餘部分又淡，
	# 截圖整個環看不見。4.8 的 StandardMaterial3D 沒有 DEPTH_TEST_*
	# 常數（只有 depth_test 布爾預設 true＋Inverted），用 no_depth_test
	mat.no_depth_test = false
	# 渲染順序：環最後畫（VisualInstance3D sorting_offset，4.8 MeshInstance3D
	# 沒有 render_priority/sort_priority）。實測環比地形先畫時 glow 的
	# bloom 取自環的 HDR 亮度、把畫面染黃蓋過地形
	_mesh.sorting_offset = 10.0
	_mesh.material_override = mat
	add_child(_mesh)
	scale = Vector3(_start_scale, 1.0, _start_scale)


## 截圖驗收用：拉大擴張終徑讓環帶在遠鏡頭下有可辨厚度
func set_end_scale(v: float) -> void:
	_end_scale = v


func _process(delta: float) -> void:
	_life += delta
	var t := clampf(_life / _duration, 0.0, 1.0)
	# 前段快速擴張、後段減速（ease-out），能量二次衰減收尾更柔
	var ease_t := 1.0 - (1.0 - t) * (1.0 - t)
	var s := lerpf(_start_scale, _end_scale, ease_t)
	scale = Vector3(s, 1.0, s)
	if _mesh != null:
		var mat := _mesh.material_override as StandardMaterial3D
		if mat != null:
			mat.emission_energy_multiplier = 5.0 * (1.0 - t) * (1.0 - t)
	if t >= 1.0:
		queue_free()
