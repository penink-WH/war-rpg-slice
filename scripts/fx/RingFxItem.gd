extends Node3D
## 怒吼聲波環：貼地自發光圓環由內向外擴張＋淡出，播完自毀。
## 由 RingFx autoload 生成（scripts/fx/RingFx.gd）。
## iter-17 打磨：環帶加 noise 半徑擾動（頂點著色器徑向微顫，讓環帶不再
## 是完美的圓），環心加一層「內焰」光盤（生成即亮、快速縮小熄滅，
## 像怒吼從胸口噴出的核心火光）。

## noise 擾動幅度（環帶半徑的徑向偏移，單位＝平面局部坐標，
## 2×2 平面半徑 1 → 0.11：疊層與原環帶部分重疊，重疊區混合增亮，
## 抖出「火舌」缺口與凸起；再大環帶會斷成碎片）
const RING_WOBBLE := 0.11
## 內焰峰值亮度（低發光能量：世界環境 glow 已開，>1.5 會把戰場染黃）
const CORE_PEAK_ENERGY := 1.05
## 內焰生命（秒）——比環（0.7s）短得多：火光是瞬間的
const CORE_LIFE := 0.28

var _life := 0.0
var _duration := 0.7
var _start_scale := 0.6
var _end_scale := 9.0
var _mesh: MeshInstance3D = null
var _core: MeshInstance3D = null
## 環帶的 noise 顫動疊層（next_pass ShaderMaterial，逐幀推 u_time）
var _mesh_wobble: ShaderMaterial = null


func _ready() -> void:
	# 群組計數供測試與除錯用（遍歷子節點在物理階段會漏掉同幀 deferred 加入的）
	add_to_group("roar_ring")
	_mesh = MeshInstance3D.new()
	# 環帶細分：noise 徑向擾動要有足夠頂點才平滑（128×128 仍比場景便宜，
	# 單一透明 quad 群、壽命 0.7 秒）
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	plane.subdivide_width = 128
	plane.subdivide_depth = 128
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
	# noise 徑向擾動：4.8 StandardMaterial3D 無頂點代碼注入 API（實測無
	# add_geometry_instance_function／無 set_ngl_*），改用 next_pass 疊加
	# 一層「徑向顫動環帶」（GDShaderLib.noise_wobble 的 ShaderMaterial，
	# source_albedo 自動綁定 material 的 albedo 貼圖）。原環帶正常畫、
	# 疊層只顫動外圈輪廓——環不再是一個完美的圓
	_mesh_wobble = GDShaderLib.noise_wobble()
	mat.next_pass = _mesh_wobble
	# 內焰：怒吼瞬間的核心火光（實心光盤、快速熄滅）。獨立細分圓盤
	# ——noise 徑向顫動要頂點才抖得出來，未細分只有 4 角抖不起波
	_core = MeshInstance3D.new()
	var cplane := PlaneMesh.new()
	cplane.size = Vector2(2.0, 2.0)
	cplane.subdivide_width = 48
	cplane.subdivide_depth = 48
	_core.mesh = cplane
	var cmat := StandardMaterial3D.new()
	cmat.albedo_texture = load("res://assets/textures/fx/roar_core.png") as Texture2D
	cmat.albedo_color = Color(1.0, 0.62, 0.25, 1.0)
	cmat.emission_enabled = true
	cmat.emission = Color(1.0, 0.55, 0.2)
	cmat.emission_texture = load("res://assets/textures/fx/roar_core.png") as Texture2D
	cmat.emission_energy_multiplier = CORE_PEAK_ENERGY
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	cmat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_core.sorting_offset = 11.0
	_core.material_override = cmat
	# 內焰不疊 noise 層：火苗要的是圓潤核心，抖了反而髒（且 next_pass
	# 大平面疊層有過曝風險，glow 場景下多一層就多一份 bloom 能量）
	# 內焰比環高一點點：貼地兩層共面會閃爍（scissor 同深度不穩定）
	_core.position = Vector3(0, 0.02, 0)
	add_child(_mesh)
	add_child(_core)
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
	# 擾動時間進 next_pass 疊層（u_time）＋幅度隨擴張衰減。
	# 角度頻率 5/11/19：低頻（3/7/13）的波谷全藏在機位背面的下半弧，
	# 截圖實測看不見——高頻讓可見上半弧也有明顯凹凸
	if _mesh_wobble != null:
		_mesh_wobble.set_shader_parameter("u_time", _life)
		_mesh_wobble.set_shader_parameter("u_wobble_amount", RING_WOBBLE)
		_mesh_wobble.set_shader_parameter("u_wobble_fade", 1.0 - 0.55 * ease_t)
	if _mesh != null:
		var mat := _mesh.material_override as StandardMaterial3D
		if mat != null:
			mat.emission_energy_multiplier = 5.0 * (1.0 - t) * (1.0 - t)
	# 內焰：生成即亮、二次衰減熄滅（火苗向內收）
	if _core != null:
		var ct := clampf(_life / CORE_LIFE, 0.0, 1.0)
		var cmat := _core.material_override as StandardMaterial3D
		if cmat != null:
			cmat.emission_energy_multiplier = CORE_PEAK_ENERGY * (1.0 - ct) * (1.0 - ct)
	if t >= 1.0:
		queue_free()
