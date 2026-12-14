extends Node
## 測試輔助：--shots-dir <dir> 啟動時，先截主選單，再進遊戲從多角度截圖後離開。
## 直接控制相機（不經 CameraRig），保證每張都是「俯視角色＋場景」的遊戲感畫面。
## 只在帶有自訂指令參數時啟用，正式版不受影響。
## 注意 1：截圖需要真實渲染，必須用「非 headless」模式跑（配合 macOS 虛擬顯示或離屏）。
## 注意 2：自訂參數必須放在 `--` 之後（Godot 4.8 實測：`godot --path . --shots-dir X`
##   的參數不會進 get_cmdline_user_args()，只有 `godot --path . -- --shots-dir X` 才會）。

var _dir := ""
var _frames := 0
var _shots := 0
var _in_game := false
var _menu_done := false
var _menu_shot_frame := 0
var _in_game_frame := 0
var _menu_ready := false
var _settings_shot := false
var _pause_shot := false
var _keep_monsters := false
var _boss_framing := false
var _boss_cam: Node3D = null
var _frozen: Array = []
var _frozen_home := {}
const MAX_SHOTS := 3
const ANGLES := [0.0, PI * 0.66, PI * 1.33]

func _enter_tree() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--shots-dir" and i + 1 < args.size():
			_dir = args[i + 1]
		elif args[i] == "--settings-shot":
			_settings_shot = true
		elif args[i] == "--pause-shot":
			_pause_shot = true
		elif args[i] == "--boss-shot":
			# BOSS 驗收用：保留怪物、把玩家傳送到 BOSS 前方構圖（避免追擊怪貼臉）
			_keep_monsters = true
			_boss_framing = true
	if _dir == "":
		set_process(false)
		return
	# 強制從主選單開始（正式入口 Main.tscn 不受影響）。
	# 注意：不能用 node_added＋change_scene 在 Main._ready 執行中途切走——
	# 那會讓 Main 的協程在已移出樹的節點上繼續跑（HUD/相機漏進選單畫面）。
	# 改成等首幀（Main 完整就緒）後再切。
	get_tree().node_added.connect(_on_root_ready, CONNECT_ONE_SHOT)


func _on_root_ready(_n: Node) -> void:
	# 等 Main 完整跑完 _ready（含 await 幀）再切，避免它的協程在移出樹後
	# 繼續執行（設 MOUSE_MODE_CAPTURED、綁相機等，會污染選單畫面）
	for i in 15:
		await get_tree().process_frame
	get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")
	# 等選單背景世界真的建好（Menu.backdrop_ready，背景相機已 current）再截，
	# 否則切場景最初十幾幀 SubViewport 全黑（實測 menu.png 全黑）。
	# 輪詢 root 下節點＋訊號：change_scene 同步完成後 current_scene 更新時機不可靠
	for attempt in 600:
		var menu := get_tree().root.get_node_or_null("MainMenu")
		if menu != null and menu.has_signal("backdrop_ready"):
			menu.connect("backdrop_ready", _on_menu_ready, CONNECT_ONE_SHOT)
			break
		await get_tree().process_frame


func _on_menu_ready() -> void:
	_menu_ready = true


func _process(_delta: float) -> void:
	# --boss-shot：被凍結的小怪每幀歸零速度（AI 每幀覆寫 velocity，必須在這裡壓）
	for f in _frozen:
		if is_instance_valid(f):
			f.velocity.x = 0.0
			f.velocity.z = 0.0
	# 截圖期間每幀壓住相機：CameraRig._physics_process 每幀把相機搬回
	# 「玩家正後方平視」，look_at 必須在渲染前重設。位置也要一起釘：
	# 只釘 look_at 的話 CameraRig 每幀把機位移回玩家後腦 3.4m，
	# 俯角參考系整個錯掉（iter-10 踩過：越調 look_at 越像懸浮灰幕）。
	# 截圖期間每幀釘住相機。CameraRig 是「每幀把相機算進玩家區域座標系」，
	# 且 PlayerController._unhandled_input 會隨滑鼠改 CamPivot 旋轉——
	# 只對 get_camera_3d() look_at 會被下一幀覆蓋，還被玩家自身旋轉污染。
	# 正解：直接關掉 CameraRig 的程序（截圖專用場景，之後不再需要跟鏡），
	# 再於每幀釘死絕對座標＋俯角
	if _boss_cam != null and is_instance_valid(_boss_cam):
		var cm := get_viewport().get_camera_3d()
		var pl := get_tree().current_scene.get_node_or_null("Player") as Node3D
		if cm != null and pl != null:
			var rig := cm.get_parent()
			if rig != null and rig.has_method("_physics_process"):
				rig.set_physics_process(false)
			var ppt := pl.global_position + Vector3(0, 0.8, 0)
			var tb := (_boss_cam.global_position - pl.global_position).normalized()
			var sd := tb.cross(Vector3.UP) * (0.25 + 0.12 * _shots)
			cm.global_position = ppt + (-tb + sd).normalized() * 5.2 + Vector3(0, 2.6, 0)
			# 視線瞄「玩家頭頂與 BOSS 胸口的中點」：只瞄 BOSS 胸口時，
			# 高俯角讓近處玩家頭盔頂進畫面中央、擋住 BOSS 半張臉
			# （iter-10 shot_1 實測）。瞄高一點玩家就沉到畫面下緣。
			var aim := ppt.lerp(_boss_cam.global_position + Vector3(0, 1.5, 0), 0.62)
			cm.look_at(aim, Vector3.UP)
	_frames += 1
	# 選單背景（SubViewport 世界）建好前不截：切場景那幀 Viewport 還是全黑。
	# 後備：超過 600 幀仍未收到 backdrop_ready 也照截，避免整個流程卡死
	if not _menu_ready and _frames < 600:
		return
	if _frames >= 90 and not _menu_done:
		_menu_done = true
		_menu_shot_frame = _frames
		_snap("menu.png")
		return
	# 選單截圖後再等 90 幀讓選單世界（背景環繞相機）穩定，再進遊戲
	if _menu_done and not _in_game and _frames >= _menu_shot_frame + 90:
		_in_game = true
		_in_game_frame = _frames
		if _settings_shot:
			# iter-3 驗證用：開設定選單截一張後結束（不進遊戲）
			var menu := get_tree().root.get_node_or_null("MainMenu")
			var btn: Button = null
			if menu != null:
				btn = menu.get_node_or_null("Panel/Buttons/SettingsBtn") as Button
			if btn != null:
				btn.emit_signal("pressed")  # 與玩家點擊同路徑
				await get_tree().process_frame
				await get_tree().process_frame
				await get_tree().process_frame
				_snap("menu_settings.png")
				await get_tree().create_timer(0.4).timeout
				get_tree().quit()
				return
		get_tree().change_scene_to_file("res://scenes/main/Main.tscn")
		return
	# iter-4 驗證用：進遊戲後用玩家同路徑（輸入事件）開暫停選單截一張後結束
	if _pause_shot and _in_game and _frames >= _in_game_frame + 60:
		_pause_shot = false
		var scene := get_tree().current_scene
		var pm: Node = scene.get_node_or_null("HUD/PauseMenu") if scene != null else null
		if pm == null:
			await get_tree().create_timer(0.4).timeout
			get_tree().quit()
			return
		# 注意：`Input.parse_input_event()` 只把事件排進下一幀佇列、且實測不會
		# 送達 CanvasLayer 的 _unhandled_input（截圖選單沒開）。改走同邏輯的
		# 正牌入口：PauseMenu 的開關函式（等同 Esc 按到的路徑）
		pm.call("_open")
		await get_tree().process_frame
		await get_tree().process_frame
		_snap("pause_menu.png")
		await get_tree().create_timer(0.4).timeout
		get_tree().quit()
		return
	if _in_game and _shots < MAX_SHOTS and _frames % 70 == 50 and _in_game_frame > 0 and _frames > _in_game_frame + 10:
		var scene := get_tree().current_scene
		if scene == null or scene.name != &"Main":
			return
		var player := scene.get_node_or_null("Player") as Node3D
		var cam := get_viewport().get_camera_3d()
		if player == null or cam == null:
			return
		# 截圖目的是驗收場景與角色——先把怪清場（同 GameManager.clear_world_entities
		# 的正式路徑），否則 AI 追著玩家跑，相機繞位必然被怪物貼臉遮擋（iter-6 實測）
		if _shots == 0:
			if _boss_framing:
				# BOSS 驗收構圖：把「玩家＋BOSS」搬到南門前空旷區，BOSS 面向玩家。
				# 其餘怪凍結：collision_layer 0（CharacterBody3D 沒有 freeze，
				# 停用＝移除碰撞層）＋每幀歸零 velocity（見 _process），
				# 未激活 BOSS（iter-10 觸發式戰鬥）不會把玩家一路拖到北門。
				var bs := get_tree().get_first_node_in_group("boss_warlord") as Node3D
				if bs != null:
					# 凍結必須在搬移「之前」記出生點：iter-10 先搬再減 shift，
					# shift 只套在 BOSS 身上、小怪根本沒被搬，減掉它等於把每張
					# 校正的目標寫错，小怪被越拉越歪（實測跑出懸空俯瞰的 shot_2）
					for m in get_tree().get_nodes_in_group("hostile_monster"):
						if m is Node3D and m != bs:
							var mm := m as MonsterAI
							if mm != null:
								mm.collision_layer = 0
								_frozen_home[mm] = (m as Node3D).global_position
								_frozen.append(mm)
					# 搬進場心：BOSS 原點在 arena 北側，只往南搬會貼著牆、
					# 鏡頭框到牆外沙漠（iter-10 實測）
					var to_center := -bs.global_position
					to_center.y = 0.0
					var shift := to_center.normalized() * minf(6.0, to_center.length())
					bs.global_position += shift
					# 面向玩家＝面向 -Z（Godot rotation.y=PI 面向 +Z，面向玩家要 0）。
					# 先前設 PI 讓 BOSS 背對玩家，截圖全拍到後背（iter-10 實測）。
					bs.rotation.y = 0.0
					# 玩家放 BOSS 正面 -Z 側 3.4m：玩家在南、BOSS 在北對峙。
					# 注意不要用 `bs + shift + (0,0,-3.4)`——那是把玩家放到 BOSS
					# 胸腔裡（iter-10 實測貼臉），必須先加 shift 再沿正面方向推開。
					player.global_position = bs.global_position + Vector3(0, 0.1, -3.4)
					player.rotation.y = PI
			# 只清怪物（hostile_monster 群組），保留聖物與道具讓截圖呈現完整場景。
			# 不用 GameManager.clear_world_entities()——它連玩家一起清（是換場用的）
			if not _keep_monsters:
				for m in get_tree().get_nodes_in_group("hostile_monster"):
					if m is Node:
						m.queue_free()
			# 怪清掉後 _check_victory 可能判定過關結算（ResultPanel 蓋住畫面），
			# 截圖前把狀態搬回 PLAYING 並關面板（正式遊戲不會在截圖時清場）
			GameManager.state = GameManager.AppState.PLAYING
			var hud := scene.get_node_or_null("HUD")
			var rp := hud.get_node_or_null("%ResultPanel") if hud != null else null
			if rp != null:
				rp.visible = false
			# 清場是 queue_free，等兩幀讓節點真的離樹
			await get_tree().process_frame
			await get_tree().process_frame
		# 把相機直接擺到玩家的斜後上方（繞圈）。
		# 繞位一律以「玩家」為圓心——BOSS 構圖若以質心為圓心，軌道會穿進
		# BOSS 模型內部，整張被胸腔貼臉（iter-10 實測）。BOSS 構圖改用正面
		# 固定機位（側前方＋抬高），框下「玩家在前、BOSS 聳立」的體型對比，
		# 每張把被追擊拖走玩家拉回 BOSS 正面、把亂入小怪拉回出生點。
		var ang: float = ANGLES[_shots]
		var look_pt := player.global_position + Vector3(0, 0.8, 0)
		var radius := 4.6
		var height := 2.6
		if _boss_framing:
			var bb := get_tree().get_first_node_in_group("boss_warlord") as Node3D
			if bb != null:
				# 先校準位置再算相機（CameraRig 每幀用玩家座標重算相機，截圖
				# 前必須讓它看到新位置，否則方向與機位不一致、畫面翻成場景
				# 懸浮半空——iter-10 shot_2 實測）。校準後先等兩幀。
				if _shots > 0:
					player.global_position = bb.global_position + Vector3(0, 0.1, -3.4)
					player.rotation.y = PI
					for m in get_tree().get_nodes_in_group("hostile_monster"):
						if m is Node3D and m != bb and _frozen.has(m):
							(m as Node3D).global_position = _frozen_home.get(m, (m as Node3D).global_position)
					await get_tree().process_frame
					await get_tree().process_frame
				# 機位在「玩家背後偏上」朝 BOSS 俯看（第三人稱對峙）。
				# 側偏用橫向軸（連線 × UP）；連線.cross(UP) 若拿反會變成拉遠
				# 距離而非左右移（iter-10 踩過：畫面變高空俯瞰）。
				# ★ 地平線必須在畫面內：瞄太低→角色懸在灰幕上、瞄太高→
				# 地平線出畫城牆懸頂（iter-10 共踩四次）。最終構圖：
				# 距離 5.2＋高 2.6＋視線瞄「玩家頭與 BOSS 胸口」中點偏 BOSS
				var to_boss := (bb.global_position - player.global_position).normalized()
				var strafe := to_boss.cross(Vector3.UP) * (0.25 + 0.12 * _shots)
				# ★ 必須每幀釘住相機（見 _process 的 _boss_cam）：CameraRig 的
				# _physics_process 每幀把相機搬回「玩家後方平視」，await 的兩幀
				# 之間它會覆蓋任何一次性 look_at / global_position
				_boss_cam = bb
				var ppt := player.global_position + Vector3(0, 0.8, 0)
				cam.global_position = ppt + (-to_boss + strafe).normalized() * 5.2 + Vector3(0, 2.6, 0)
				cam.look_at(ppt.lerp(bb.global_position + Vector3(0, 1.5, 0), 0.62), Vector3.UP)
				_shots += 1
				await get_tree().process_frame
				await get_tree().process_frame
				var img2 := get_viewport().get_texture().get_image()
				img2.save_png(_dir.path_join("shot_%d.png" % _shots))
				if _shots >= MAX_SHOTS:
					get_tree().quit()
				return
		var pos := player.global_position + Vector3(sin(ang) * radius, height, cos(ang) * radius)
		cam.global_position = pos
		cam.look_at(look_pt, Vector3.UP)
		_shots += 1
		await get_tree().process_frame
		await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png(_dir.path_join("shot_%d.png" % _shots))
		if _shots >= MAX_SHOTS:
			get_tree().quit()


func _snap(name_s: String) -> void:
	await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join(name_s))
