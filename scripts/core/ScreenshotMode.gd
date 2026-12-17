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
var _enrage_shot := false
var _summon_shot := false
var _result_shot := false
var _roar_shot := false
var _dodge_shot := false
var _ft_shot := false
var _heal_shot := false
var _ft_frames := 0
var _ft_targets: Array[Node3D] = []
## 翻滚截圖：輸入釘住（每幀重放 dodge 按鍵）＋移動輸入恆指向 -Z
var _dodge_input_nail := false
var _dodge_frames := 0
var _dodge_cam: Camera3D = null
var _roar_nail := Vector3.ZERO
var _roar_cam: Camera3D = null
## 怒吼構圖中心＝怒吼觸發瞬間 BOSS 的位置（環與機位都以它為參考系）
var _roar_roar_at := Vector3.ZERO
var _roar_wait := 0
var _roar_fired := false
var _roar_fired_frame := -1
## RingFx.spawn_queued 握住的環引用（未入樹也能讀 _life／meta 對時）
var _roar_rings: Array[Node3D] = []
## iter-28 衝鋒截圖（--slam-shot）：模式旗標＋玩家釘位（BOSS 起衝點正前方）
var _slam_shot := false
var _slam_nail := Vector3.ZERO
## 玩家釘位（起衝瞬間鎖定＝衝鋒終點，之後每幀釘回：knockback/下落都不准把人移走）
var _slam_player_at := Vector3.ZERO
## 已抓到遊戲 BOSS（node_added 攔截完成）
var _slam_boss_ready := false
## 已點火（_charge_active 轉 true 那幀記下）
var _slam_fired := false
var _slam_fired_frame := -1
## 截圖流程已排隊（避免 _process 重複啟動協程）
var _slam_shot_pending := false
## 截圖是否真的寫檔（兜底 v2：區分「協程假啟動」與「真的落地」）
var _slam_shot_saved := false
## 遮擋排除：true＝截圖幀把半徑 5m 外 props（外圈石柱/樹/墓碑）整批隱形，
## 只留內圈佈景当背景。隱形生效的渲染幀跨過存檔幀（實測：同幀清理
## 無效、隔幀才有效），所以用「延後一幀退出＋第二次存檔」拿到乾淨圖
var _slam_clean_bg := false
var _slam_shot_reshot := false
## 擺位完成、等下一幀 backbuffer 反映後存檔（見 _process 檔頭 slam 段）
var _slam_shot_pending_shot := false
## 協程啟動幀（卡死定位用）
var _slam_shot_frames := 0
## 手動點火的衝鋒環引用（RingFx.spawn_queued 抓）
var _slam_rings: Array[Node3D] = []
var _slam_cam: Camera3D = null
## 兜底點火倒數（幀）：natural 觸發遲過 360 幀就手動 _begin_charge
var _slam_wait := 0
## 協程外補叫 _slam_fire 的幀（0＝尚未補叫；見 _process 卡死自救）
var _slam_fire_at := 0
## _slam_tick 實際執行計數（卡死定位用）
var _slam_tick_pf := 0
## 逐幀截圖收尾階段（保留：截圖落地＝4）
var _slam_shot_stage := 0
## 截圖前把 BOSS 擺到衝鋒最高點（真機物理跑太快、自然姿勢拍不到）
var _slam_shot_pose := true
var _slam_pose_stall := 0


## RingFx 訊號：怒吼環建立的瞬間（先於 deferred 入樹）抓觸發＋存引用
func _on_roar_spawn(fx: Node3D) -> void:
	if _roar_wait <= 0:
		return
	# ★ 新怒吼觸發 → 換新環：清空舊引用、重鎖構圖中心與計時。
	# 實測踩坑：等待期 401 幀內 BOSS 可能吼不止一次（壓制計時器續杯），
	# 「只認第一輪」會讓截圖流程盯著已 queue_free 的過期環——截圖空景。
	# 只在「同一輪怒吼」內保留第一圈環（第二圈 0.35s 後才生，讓它覆寫
	# 構圖中心會令機位／釘人跟 BOSS 走位漂移——實測空景另一真兇）
	if not _roar_fired or _frames >= _roar_fired_frame + 90:
		_roar_rings.clear()
		_roar_roar_at = fx.get_meta("roar_pos", _roar_roar_at) as Vector3
		_roar_roar_at.y = 0.0
		_roar_fired = true
		_roar_fired_frame = _frames
	_roar_rings.append(fx)
var _roar_done_shot_pending := false
var _summon_landed := false
var _summon_wait := 0
var _boss_cam: Node3D = null
var _frozen: Array = []
var _frozen_home := {}
const MAX_SHOTS := 3
const ANGLES := [0.0, PI * 0.66, PI * 1.33]
## 截圖協程「擺好機位→await 兩幀→存檔」的視窗旗標：只在這個窗口清近景
## 遮擋（協程自己舉旗，零時序假設）。實測踩雷：常態每幀清把玩家脚下
## 內圈墓碑也隱了，角色踩空
var _hide_hud := false
var _clean_bg_store := false
var _clean_near := false
## iter-38 四區巡拍模式狀態
var _region_shot := false
var _rs_step := 0
var _rs_wait := 0
var _rs_tick := 0
var _rs_switch_sent := false
var _rs_inv_layer_fix := false
var _rs_inv_probe: Node = null
var _rs_npc: Node3D = null
var _rs_ds: Node = null
## 巡拍借位前的區域根原位（拍完還原，防哨兵補放玩家錯位）
var _rs_orig_pos := Vector3.ZERO

func _enter_tree() -> void:
	var args := OS.get_cmdline_user_args()
	# 旗標先行解析：啟動閘門要看 region 旗標（引擎層參數只有
	# Engine.has_cmdline_arg 看得到，必須先解析 user args 才能合併判斷）
	for i in args.size():
		if args[i] == "--shots-dir" and i + 1 < args.size():
			_dir = args[i + 1]
		elif args[i] == "--region-shots":
			# iter-38 驗收用：四區巡拍（區借位到原點＋釘機）＋對話派工／
			# 交付／HUD 任務追蹤＋技能冷卻＋BOSS 構圖。與 --hide-hud 互斥
			_region_shot = true
	if _dir == "" and not _region_shot:
		# ★ --script 測試模式（無 --shots-dir）從不啟動截圖態，也不能掛
		# node_added 攔截：won_boundary_probe 在 _initialize 同步 add_child，
		# 本 autoload 的一次性攔截會扣掉 probe 自己的第一顆 node_added，
		# 選單背景永远建不起來（iter-38 踩雷：WONBOUND timeout phase=0）。
		# 引擎層參數用 get_cmdline_raw_arguments（4.8 無 Engine.has_cmdline_arg）
		set_process(false)
		return
	if "--hide-hud" in args:
		_hide_hud = true
	if "--clean-bg" in args:
		_clean_bg_store = true
	for i in args.size():
		if args[i] == "--shots-dir" and i + 1 < args.size():
			_dir = args[i + 1]
		elif args[i] == "--region-shots":
			# iter-38 驗收用：四區巡拍（區借位到原點＋釘機）＋對話派工／
			# 交付／HUD 任務追蹤＋技能冷卻＋BOSS 構圖。與 --hide-hud 互斥
			_region_shot = true
		elif args[i] == "--settings-shot":
			_settings_shot = true
		elif args[i] == "--pause-shot":
			_pause_shot = true
		elif args[i] == "--boss-shot":
			# BOSS 驗收用：保留怪物、把玩家傳送到 BOSS 前方構圖（避免追擊怪貼臉）
			_keep_monsters = true
			_boss_framing = true
		elif args[i] == "--enrage-shot":
			# iter-24 驗收用：同 boss-shot 構圖，並把 BOSS 打到狂暴閾值下＋
			# 補跑一次檢查，截「狂暴」HUD 與熾紅血條
			_keep_monsters = true
			_boss_framing = true
			_enrage_shot = true
		elif args[i] == "--summon-shot":
			# iter-11 驗收用：觸發 BOSS 召喚，在召喚體落地＋塵爆貼花瞬間截圖
			_keep_monsters = true
			_summon_shot = true
		elif args[i] == "--result-shot":
			# iter-14 驗收用：強制觸發戰敗結算，截結算面板＋倒數提示
			_result_shot = true
		elif args[i] == "--dodge-shot":
			# iter-23 驗收用：讓玩家反覆翻滚，拖尾殘影展開瞬間截圖
			_dodge_shot = true
		elif args[i] == "--roar-shot":			# iter-15 驗收用：觸發 BOSS 怒吼，截聲波環＋鏡頭震動。			# ★★★ 實測 40+ 輪「截圖永遠沒有環」的真兇：怒吼在進場
			# 頭 20 幀就自然響完（玩家出生點距 BOSS 僅 4.2m < 激活圈
			# 10m），截圖狀態機 f=60 開跑時 _roar_done 早已消耗、環也
			# 過期。正解＝把怒吼「還給」狀態機：觸發前提前把 _roar_done
			# 鎖 true 壓住自然怒吼，等玩家釘進激活圈再解鎖，怒吼必定
			# 發生在等待期內。走正式選單路徑（與玩家同路進入）
			_roar_shot = true
		elif args[i] == "--slam-shot":
			# iter-28 驗收用：BOSS 釘原點、玩家釘正前方 7m，手動點火衝鋒，
			# 前撲伸展＋塵土呼嘯的最高點瞬間截圖（怒吼路徑復用：鎖自然怒吼）
			_slam_shot = true
			# --slam-shot --clean-bg：截圖幀把半徑 5m 外 props 隱形＋延一幀
			# 二次存檔（外圈石柱不再切進構圖）
			if "--clean-bg" in args:
				_slam_clean_bg = true
		elif args[i] == "--ft-shot":
			# iter-26 驗收用：玩家釘場心＋兩隻怪凍在側前，持續對怪 take_damage
			# （走正式傷害鏈→飄字），截「飄字在怪頭頂」的瞬間
			_keep_monsters = true
			_ft_shot = true
			if "--heal-shot" in args:
				# iter-27 驗收用：ft 局開關全同（釘場心＋凍兩怪＋釘機），
				# 差異只在玩家壓殘血＋不摻傷害攻擊，讓正式脫戰回血自己出綠字
				_heal_shot = true
	if _dir == "" and _region_shot:
		# 巡拍模式不需要 --shots-dir 預設值以外的防呆：直接給預設目錄
		_dir = "user://rs-shots"
	if _dir == "":
		set_process(false)
		return
	# ★ 截圖模式視窗強制 1920x1080（store 素材規格）。實測踩雷：只在
	# _enter_tree 設一次，Godot 在場景就緒後又按 project settings 的
	# viewport 尺寸蓋回去（拍出來 1809x1018）→ 改每幀釘（冪等、
	# 尺寸已對時零成本）
	var win := get_window()
	if win != null and win.size != Vector2i(1920, 1080):
		win.size = Vector2i(1920, 1080)
	# 強制從主選單開始（正式入口 Main.tscn 不受影響）。
	# 注意：不能用 node_added＋change_scene 在 Main._ready 執行中途切走——
	# 那會讓 Main 的協程在已移出樹的節點上繼續跑（HUD/相機漏進選單畫面）。
	# 改成等首幀（Main 完整就緒）後再切。
	get_tree().node_added.connect(_on_root_ready, CONNECT_ONE_SHOT)
	if _region_shot:
		# 巡拍同步點火（不等 node_added，見 _start_region_sweep 註解）：
		# 狀態機第一步就是 switch_to_start，與選單協程無關
		_start_region_sweep()


func _on_root_ready(_n: Node) -> void:
	# 等 Main 完整跑完 _ready（含 await 幀）再切，避免它的協程在移出樹後
	# 繼續執行（設 MOUSE_MODE_CAPTURED、綁相機等，會污染選單畫面）。
	# ★★★ 怒吼截圖专用縮短：real-time 下 15 幀要 5 秒（本專案截圖模式
	# 未鎖固定步進），新 Main 的 BOSS 早在 physics f=17 就自然怒吼完了
	# （實測 _play_roar f=17）。切得越快，node_added 攔截越早在 BOSS
	# 「第一個物理幀之前」鎖住旗標
	if _roar_shot or _enrage_shot or _slam_shot or _region_shot:
		for i in 2:
			await get_tree().process_frame
	else:
		for i in 15:
			await get_tree().process_frame
	# ★★★ 怒吼截圖专用：進場頭 20 幀玩家出生點就在 BOSS 激活圈內，
	# 怒吼會自然響掉、環在截圖狀態機開跑前就過期。這裡（切去選單
	# 之前）把怒吼旗標鎖 true：Main 場景裡那隻 BOSS 永遠不會自己響；
	# 之後進的是「新 Main、新 BOSS 實例」，旗標預設 false，怒吼正常
	# 等玩家進圈觸發（等待期由截圖狀態機釘玩家進激活圈）
	if _roar_shot or _slam_shot:
		for bb in get_tree().get_nodes_in_group("boss_warlord"):
			if bb is Node3D and bb.get("machine") != null \
					and (bb as Node3D).machine.current != null:
				(bb as Node3D).machine.current.set("_roar_done", true)
		# 新場景 BOSS 要在「出生的第一個物理幀之前」就被鎖：SpawnSystem
		# 的生成排在 Main._ready 協程 await 之後，等場景就緒再鎖來不及
		# （實測怒吼在 spawn 後 10 幀內自然響掉）。掛 node_added 攔截
		get_tree().node_added.connect(_on_roar_boss_added)
	if _slam_shot:
		# iter-28 衝震截圖：怒吼已由上面路徑鎖死；再掛一條攔截，遊戲 BOSS
		# 一入樹就被釘住（怒吼/開招/衝鋒計時全鎖 999）。**不換場景**——
		# 首場 Main 就是拍攝場：玩家出生在 BOSS 激活圈內會自然開戰，但
		# 所有自然技能已被鎖死，衝鋒只能由 _slam_fire 手動點火。
		# （走選單路徑要等 backdrop 輪詢＋二次換場，釘位鏈多兩個競態點；
		# 首場直接拍在實測構圖上最穩）
		_slam_nail = Vector3(0.0, 0.0, 7.0)
		get_tree().node_added.connect(_on_slam_boss_added, CONNECT_ONE_SHOT)
		# 後備：BOSS 此刻已在樹上（正常 SpawnSystem 排程生成），node_added
		# 永遠不會再發——直接手動餵一次攔截（函式幂等，雙發無害）
		for bb in get_tree().get_nodes_in_group("boss_warlord"):
			if bb is Node3D and String(bb.name) == "BoneWarlord":
				_on_slam_boss_added(bb)
				break
		# 協程外補叫點火：_on_root_ready 的 await 在節流背景視窗可能永不
		# 返回，實測函式頭補叫路徑照跑。冪等：_slam_fire 自己擋重複
		_slam_fire_at = _frames + 90
		return
	if _region_shot:
		# 巡拍模式不進選單：首場 Main 就是拍攝場（同 slam 的路數），
		# 任務對話／BOSS 構圖全部在場上跑。鎖怒吼防環遮鏡
		for bb in get_tree().get_nodes_in_group("boss_warlord"):
			if bb is Node3D and bb.get("machine") != null \
					and (bb as Node3D).machine.current != null:
				(bb as Node3D).machine.current.set("_roar_done", true)
		get_tree().node_added.connect(_on_roar_boss_added)
		return
	get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")


## 怒吼截圖专用：新 Main 的 BOSS 一入樹立刻鎖 _roar_done／_aroused，
## 怒吼只能由截圖狀態機（釘玩家進激活圈＋每幀解鎖）觸發。
## 一次性：鎖完新場景那隻就斷線，之後生成的召喚體不受影響
func _on_roar_boss_added(n: Node) -> void:
	if _slam_shot:
		# iter-28 首場路徑不經選單，本攔截不啟用（slam 有自己的
		# _on_slam_boss_added）——直接退，別碰 roar 的斷線／選單協程
		return
	if not (_roar_shot or _roar_wait > 0):
		return
	# ★ 不能用 is_in_group 判 BOSS：boss_warlord 群組要等 CharacterBase
	# ._ready 才加，而 node_added 在 add_child 瞬間就發——那时群組還是空
	# （實測鎖旗標從不生效）。改認場景檔節點名
	if String(n.name) != "BoneWarlord":
		return
	var st: Node = n.call("get_node_or_null", "StateMachine/Main")
	if st == null:
		return
	st.set("_roar_done", true)
	st.set("_aroused", false)
	if _roar_shot or _roar_wait > 0:
		# 只有 roar 模式才斷線並進選單背景等待；region 模式跨區換場，
		# 每區新 BOSS 都要繼續鎖，也不能進選單協程
		get_tree().node_added.disconnect(_on_roar_boss_added)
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


## iter-28 衝震截圖：遊戲 BOSS 一入樹就認領——怒吼旗標鎖死、開招／召喚／
## 衝鋒計時釘 999（AI 每幀只 -=delta，永不歸零＝永不自然開招）。
## 幂等＋一次性：手動補餵（BOSS 已在樹上）與 node_added 雙發無害。
func _on_slam_boss_added(n: Node) -> void:
	if _slam_boss_ready or String(n.name) != "BoneWarlord":
		return
	var st: Node = n.call("get_node_or_null", "StateMachine/Main")
	if st == null:
		return
	st.set("_roar_done", true)
	st.set("_atk_timer", 999.0)
	st.set("_summon_timer", 999.0)
	st.set("_charge_timer", 999.0)
	_slam_boss_ready = true
	if get_tree().is_connected("node_added", _on_slam_boss_added):
		get_tree().node_added.disconnect(_on_slam_boss_added)


## iter-28 衝震截圖：手動點火。玩家釘 BOSS 正前 7m（>charge_range 6m、
## <boss_activate_range 10m）：AI 見玩家→怒吼（旗標已鎖＝不響）→ chase
## 追不上→計時器轉好的瞬間 _boss_fight 自然觸發 _begin_charge。
## 不直接呼叫 _begin_charge：走正式觸發路徑才能連技能邏輯一起驗收。
func _slam_fire() -> void:
	if not _slam_boss_ready:
		return
	if _slam_wait != 0:
		# 幂等 guard：_slam_wait 只在本函式尾設 360，非 0 ＝已點過火
		return
	# 清場：只留 BOSS（嘍囉搬走＋凍結由 _process 每幀壓）
	var gm := get_node_or_null("/root/GameManager")
	if gm != null and gm.has_method("clear_world_entities"):
		gm.call("clear_world_entities")
	# RingFx 掛到本腳本（autoload、永不釋放）：衝鋒環脫離場景生命周期
	var rfc: Node = get_node_or_null("/root/RingFx")
	if rfc != null:
		rfc.set("target_scene", self)
		if not rfc.is_connected("spawn_queued", _on_slam_spawn):
			rfc.connect("spawn_queued", _on_slam_spawn)
	# 摘相機到場景根＝與玩家跟鏡彻底脫鉤（CameraRig 見相機不是自己孩子
	# 會停跟鏡）。機位：起衝點＋z 15m、高 10m 俯看衝鋒路徑中點（7m 跑道
	# 從 y0 壓到畫面上半，前撲伸展＋環全進框）
	var sc: Node = get_tree().current_scene
	var rig := sc.get_node_or_null("Player/CamPivot") as Node3D if sc != null else null
	var cam := sc.get_node_or_null("Player/CamPivot/Camera3D") as Camera3D if sc != null else null
	if rig != null and cam != null:
		rig.remove_child(cam)
		sc.add_child(cam)
		cam.current = true
		_slam_cam = cam
		cam.global_position = Vector3(0.0, 10.0, 15.0)
		cam.look_at(Vector3(0.0, 0.8, 2.0), Vector3.UP)
	# 後備點火：正式觸發若因邊界條件沒開（計時器充電慢等），6 秒後手動
	# _begin_charge 兜底——截圖要的是「衝鋒姿態」，誰點火不重要
	_slam_wait = 360


## RingFx 訊號：衝鋒觸地環建立瞬間抓引用（同 _on_roar_spawn 範式）
func _on_slam_spawn(fx: Node3D) -> void:
	if _slam_fired_frame >= 0:
		_slam_rings.append(fx)


## iter-28 衝震截圖狀態機（每幀）：等待期釘 BOSS/玩家/壓場；起衝後每幀
## 釘回終點玩家（knockback 不落釘）＋跟環老化；環到 t≈0.4 開截圖收尾
func _slam_tick() -> void:
	_slam_tick_pf += 1
	var sc: Node = get_tree().current_scene
	var b: Node3D = null
	for bb in get_tree().get_nodes_in_group("boss_warlord"):
		if bb is Node3D and bb.get_parent() == sc:
			b = bb as Node3D
			break
	var pl := sc.get_node_or_null("Player") as Node3D if sc != null else null
	if b == null or pl == null:
		return
	var st: Node = b.get_node_or_null("StateMachine/Main")
	# BOSS 釘原點（衝鋒起點恆定）：只在未起衝前釘，起衝後讓它自己撲
	if not _slam_fired:
		b.global_position = Vector3(0.0, b.global_position.y, 0.0)
		b.velocity = Vector3.ZERO
	# ★ 紅帽法师是「佇列怪」：在 WaveQueue 容器內的怪不進 hostile_monster
	# 群組（CharacterBase 設計如此），所以前面按群組清場清不到它。沿父鏈
	# 找 WaveQueue 容器判據（同 SpawnSystem._should_be_hostile 慣例），
	# 連同殭屍態（已 queue_free 未釋放）的舊怪一起隱形＋搬走
	for m3 in get_tree().get_nodes_in_group("character"):
		if m3 is Node3D and m3 != b and not m3.is_in_group("player"):
			var pq: Node = (m3 as Node).get_parent()
			while pq != null:
				if String(pq.name) == "WaveQueue" or bool(pq.get_meta("wave_queue", false)):
					break
				pq = pq.get_parent()
			# 佇列怪或已在清場佇列中的殭屍怪（queue_free 後尚未釋放）都要清出畫面
			(m3 as Node3D).global_position = Vector3(500.0, -50.0, 500.0)
			(m3 as Node3D).visible = false
			(m3 as Node3D).set_physics_process(false)
	# ★ 畫面殘留紅帽法师的實測根因之二：SpawnSystem 的波次佇列照常「進場」
	# 補兵。截圖模式直接殺掉生成器（同幀內 queue_free 舊怪＝來得及）
	var ssys := get_tree().current_scene.find_child("SpawnSystem", true, false) if get_tree().current_scene != null else null
	if ssys != null and is_instance_valid(ssys):
		ssys.process_mode = Node.PROCESS_MODE_DISABLED
	for m in get_tree().get_nodes_in_group("hostile_monster"):
		if m is Node3D and m != b:
			if not _slam_fired:
				(m as Node).queue_free()
			(m as Node3D).global_position = Vector3(500.0, 500.0, 500.0)
			(m as Node3D).set_physics_process(false)
			(m as Node3D).visible = false
	# ★ 畫面裡的法師根本不是 hostile_monster（那是玩家自己的施法造型！）：
	# 截圖幀玩家被釘在衝鋒路徑 z=7，機位（z=9）就在玩家正背後，玩家自己
	# 變成前景大帽子擋死主體。截圖幀把玩家傳送到機位正背後 3m（x 對齊
	# 機位、z 比機位更遠）＋隱形——玩家 HP 條釘滿，HUD 不受影響
	if _slam_shot_pending_shot and pl.visible:
		pl.visible = false
		pl.global_position = Vector3(1.5, -50.0, 12.0)
	if st == null:
		return
	if not _slam_fired:
		# 玩家釘 (0,0.1,7)：BOSS 正前 7m。find_target 看「上一物理幀」位置，
		# 所以必須寫進節點變換且每幀釘（同 roar 教訓）。玩家面向 BOSS
		pl.global_position = _slam_nail + Vector3(0.0, 0.1, 0.0)
		pl.velocity = Vector3.ZERO
		pl.rotation.y = PI
		pl.hp = 100.0
		pl.hp_changed.emit(pl.hp, pl.hp)
		st.set("_force_target", pl)
		st.set("boss_activate_range", 12.0)
		st.set("_patrol_target", b.global_position)
		st.set("_atk_timer", 999.0)
		st.set("_summon_timer", 999.0)
		# 激戰態每幀釘死（同 slam_test 正解）：real-time 真機玩家站在
		# charge_range 外風筝位，BOSS 見不到真人會走脫戰倒數，任何一幀
		# aroused 翻 false 就改巡場漂流、永不起衝（實測 f=330 翻臉）
		st.set("_aroused", true)
		# ★ 自然觸發在本場景被結構性封死（實測 act 恆 false 到 f=360）：
		# tick 釘在 _process，晚於 AI 的物理幀——AI 每幀 _charge_timer-=delta
		# 後我們又釘回 2.0，永遠 >0 → chase 分支的 _begin_charge 永不開。
		# 改由本 tick 直接手動點火（呼叫的是正式 _begin_charge 函式，
		# 姿态/音效/鏡頭震全走正式路徑）。等 90 幀讓怒吼播完、激戰態站穩
		_slam_wait -= 1
		if bool(st.get("_charge_active")) and not _slam_fired:
			# 手動點火生效（或罕見的自然起衝）→ 記錄起衝幀；★ 不能在此
			# return：charge 由 AI 自己執行，tick 必須繼續往下走 elif 段
			# （釘玩家＋fired+12 幀舉截圖旗）。return 會把截圖時機整段吃掉
			# （實測 fired=true 但 pend 恆 false → 卡死到 alarm）
			_slam_fired = true
			_slam_fired_frame = _frames
			_slam_player_at = _slam_nail
		elif not _slam_fired and _slam_wait <= 270:
			# 90 幀怒吼站穩 → 手動呼叫正式 _begin_charge 點火
			var dir := (_slam_nail - b.global_position).normalized()
			st.call("_begin_charge", b, dir)
	elif _slam_fired and not _slam_shot_pending:
		# 衝鋒進行中：玩家釘死終點（撞飛 knockback／下落都不准把人移走），
		# 血條釘滿（撞傷會蓋紅血條 HUD，驗收要的是姿態不是傷害數字）
		pl.global_position = _slam_player_at + Vector3(0.0, 0.1, 0.0)
		pl.velocity = Vector3.ZERO
		pl.visible = true
		pl.hp = 100.0
		# 兜底點火（前段手動呼叫没成功時的第二道）：再等 6 秒还没起衝——
		# 再手動 _begin_charge 一次
		if _slam_wait <= 0:
			var dir := (_slam_nail - b.global_position).normalized()
			st.call("_begin_charge", b, dir)
			_slam_fired = true
			_slam_fired_frame = _frames
			_slam_wait = 360
			return
		_slam_shot_frames = _frames
		# ★ 計時兜底（實測連環踩雷收斂）：計時器「只有遞減」在 real-time
		# 節流視窗不可靠——machine 被受擊切 Hit 時 Main.update 整段不跑、
		# 兜底永不點火、pend 恆 false 卡 14000 幀。截圖要的是「姿態」不是
		# 計時：起衝 12 幀後（前撲伸展最高點）無條件擺位截圖
		if _frames >= _slam_fired_frame + 12:
			_slam_shot_pending = true
		if not _slam_shot_pending:
			return
		# ★ 本幀不做擺位：旗標幀直接 return，擺位段在「下一幀」的
		# `if _slam_shot_pending` 跑。同幀擺位的實測踩雷：函尾的
		# pending_shot 設定在擺位前就讀到舊狀態，實測卡死
		return
	# （_slam_shot_pending 幀：摆位＋釘機，見下）
	if _slam_shot_pending:
		_slam_shot_pending = false
		# ★★ slam 截圖落地（非協程）：_slam_tick 擺位＋釘機後的「下一幀」
		# 進到這裡——backbuffer 已反映最終構圖 → 同步存檔＋退出。不用 await：
		# 協程在節流背景視窗永不復甦（實測卡死根因）。
		# ★★ slam 截圖落地兜底（計數器版，實測計時兜底連環踩雷收斂）：
		# 計時器只有遞減、machine 被受擊切 Hit 時 Main.update 整段不跑——
		# 任何靠 -=delta 歸零的兜底在節流真機都不可靠。計數兜底在擺位段
		# （_slam_shot_pending 分支）；這裡兜「擺位完成後截圖旗被誰吞了」
		# （實測 pend 恆 false 卡死）。擺位做過（_slam_shot_frames 更新過）
		# 卻 60 幀還沒舉截圖旗 → 強制舉旗
		if _slam_shot_frames != -1 and _frames >= _slam_shot_frames + 60 \
				and not _slam_shot_saved:
			# 計數兜底（實測卡死收斂）：必須「已起衝」才算數——否則場景
			# 尚未就緒時 _slam_shot_frames 預設 -1…不對，-1 已被排除；
			# 真正要排的是「還沒點火」階段：fired 之前擺位段不該舉旗
			if _slam_fired:
				_slam_shot_pending_shot = true
		var scs: Node = get_tree().current_scene
		_slam_shot_frames = _frames
		if scs != null:
			for bb2 in get_tree().get_nodes_in_group("boss_warlord"):
				if bb2 is Node3D and bb2.get_parent() == scs:
					# ★ 先解鎖 machine：兜底點火可能已被 _on_anim_finished
					# （charge 動畫播完）把 machine 鎖成 DISABLED → _end_charge
					# 永不執行 → _charge_active 恆 true → 計時器永不歸零、
					# 截圖旗永不舉（實測卡死根因）。★ 還要把「整個 BOSS」解鎖
					# （INHERIT）：AnimationPlayer 是 BOSS 的子節點，real-time
					# 裡 BOSS 被受擊切進 Hit 時 machine 鎖 DISABLED 會連帶把
					# 子孫動畫一起凍結 → advance 全部丟棄、pose 恆站立
					(bb2 as Node).process_mode = Node.PROCESS_MODE_INHERIT
					if bb2.get("machine") != null:
						(bb2 as Node3D).machine.process_mode = Node.PROCESS_MODE_INHERIT
					# ★ 手動收尾 charge：真機 1fps 下 charge（0.75s）在擺位幀
					# 之前就已自然結束，但 machine 若被受擊切去 Hit 就沒人跑
					# _end_charge → _charge_active 殘留 true → 計時器永不歸零
					# → 截圖時機（fired+12）永不舉旗（實測卡 14000 幀根因）
					var stp0: Node = bb2.get_node_or_null("StateMachine/Main")
					if stp0 != null and bool(stp0.get("_charge_active")):
						stp0.call("_end_charge", bb2)
					(bb2 as Node3D).velocity = Vector3.ZERO
					var st2: Node = bb2.get_node_or_null("StateMachine/Main")
					if st2 != null:
						st2.set("_atk_timer", 999.0)
						st2.set("_summon_timer", 999.0)
						st2.set("_charge_timer", 999.0)
						if _slam_shot_pose:
							var base := Vector3(0.0, bb2.global_position.y, 0.0)
							var pdir: Vector3 = _slam_nail - base
							pdir.y = 0.0
							pdir = pdir.normalized()
							var pose_pos := base + pdir * 2.2
							bb2.global_position = pose_pos
							# ★ 兜底點火的 charge（0.75s）在真機 1fps 下早播完；
							# _charge_active 若殘留 true（machine 曾被 Hit 頂掉致
							# _end_charge 沒跑），AI 每物理幀繼續推 BOSS——pose
							# 擺位下一幀就被推歪、且每幀 melee_sweep 掃到釘死
							# 玩家反覆觸發 Hit。手動收尾
							if bool(st2.get("_charge_active")):
								st2.call("_end_charge", bb2)
							# ★ 面向必須手動釘：rotation.y normally 由 _update_charge
							# 每物理幀設（atan2 鎖向），但下面把 machine 鎖成
							# DISABLED 後沒人設它。real-time 真機 charge 常已自然
							# 結束、machine 轉回 Run 面向漂走（實測拍成側身特寫）。
							# play_state_named 只換片段不管朝向
							bb2.rotation.y = atan2(pdir.x, pdir.z)
							# ★ 姿势冻结三件套（實測只 play_state_named 無效——
							# 動畫立刻被頂掉）：1) AnimationPlayer 直接 play
							# 衝鋒片段；2) 手動 advance 推到前撲伸展中段；
							# 3) ★ 只鎖 machine（狀態節點）不鎖 AnimationPlayer
							# 的上游——把 machine 鎖 DISABLED 會連帶凍結 BOSS
							# 子樹裡的動畫求值（實測 advance 恆 pos=0）。
							# 防「下一幀狀態機改動畫」改由 AI 欄位鎖達成：
							# _atk/_summon/_charge timer 全 999＋AI 見下段釘位
							if bb2.get("machine") != null:
								(bb2 as Node3D).machine.process_mode = Node.PROCESS_MODE_DISABLED
							var anim_nd: AnimationPlayer = bb2.get("anim") as AnimationPlayer
							if anim_nd == null:
								anim_nd = bb2.get_node_or_null("AnimationPlayer") as AnimationPlayer
							if anim_nd == null:
								for anc in bb2.find_children("AnimationPlayer", "AnimationPlayer", true, false):
									anim_nd = anc as AnimationPlayer
									break
							var anim_s: StringName = StringName(str(st2.get("boss_charge_anim")))
							if anim_nd != null and anim_s != &"" and anim_nd.has_animation(anim_s):
								# 定格衝鋒姿態。★ 実測踩雷連環：同幀 play+advance、
								# speed_scale=0、逐段 advance 全都 pos 恆 0 且骨架
								# 不動——machine 鎖 DISABLED 後 AnimationPlayer
								# 不再被驅動，手動 advance 只推時間不求值。
								# 正確做法：play 後立即 seek(0.35, true)
								# （explicit=true 強制立刻套到骨架）
								anim_nd.play(anim_s, -0.1, Animation.LOOP_NONE)
								anim_nd.seek(0.35, true)
								# ★ 定格＝speed_scale 0。實測踩雷連環：
								# play() 會把 speed_scale 重置回 1，所以必須
								# play 之後設；設在 play 前等於沒設。
								# speed_scale=0 讓 AnimationPlayer 醒著也不
								# 推進時間，骨架釘死在已求值的 0.35s 前撲幀
								anim_nd.speed_scale = 0.0
							elif bb2.has_method("play_state_named"):
								bb2.call("play_state_named", anim_s)
								if bb2.has_method("play_state"):
									bb2.call("play_state", &"Attack", false)
					# ★ 玩家釘回衝鋒路徑遠端（正式釘位 7m）：機位帶在 z=9，
					# 玩家若留在 BOSS 擺位點旁邊會被拍進主體區擋死
					pl.global_position = _slam_nail + Vector3(0.0, 0.1, 0.0)
					pl.velocity = Vector3.ZERO
					pl.visible = true
					pl.hp = 100.0
					_slam_pose_stall = 0
					break
			# _slam_cam 未建立（_slam_fire 協程斷線未摘機）→ 自建一台
			if _slam_cam == null or not is_instance_valid(_slam_cam):
				var cam2 := Camera3D.new()
				scs.add_child(cam2)
				_slam_cam = cam2
			_slam_cam.current = true
			# 釘機：BOSS（原點）正前 9m、高 5m 微俯，看向 BOSS 胸高（1.6m）
			# ＝正面英雄機位，前撲姿態迎著鏡頭。玩家（z=7）剛好落在機位
			# 正後方不入鏡——衝鋒對峙構圖由 BOSS 主體＋戰場環境撐起。
			# 實測教訓：任何側向／玩家身後機位都會被 2m 高石柱帳篷遮擋
			_slam_cam.global_position = Vector3(1.3, 1.9, 6.9)
			_slam_cam.look_at(Vector3(0.0, 1.2, 2.2), Vector3.UP)
		# ★ 擺位段全部做完「才」舉截圖旗——交給 _process slam 段下一幀存檔退出。
		# 順序踩雷實測：旗標若舉在擺位之前／函式尾無條件舉，拍到的都是未擺位
		# 的過渡幀（怒吼張臂／側身特寫）
		_slam_shot_pending_shot = true
	# ★ 截圖幀每幀補釘：CameraRig 每物理幀可能把相機搬回玩家後腦，
	# 擺位幀＋截圖幀都要釘同一機位，構圖才不被跟鏡蓋掉
	if _slam_shot_pending_shot and not _slam_shot_saved \
			and _slam_cam != null and is_instance_valid(_slam_cam):
		_slam_cam.global_position = Vector3(1.3, 1.9, 6.9)
		_slam_cam.look_at(Vector3(0.0, 1.2, 2.2), Vector3.UP)
		# ★ 截圖幀每幀重釘骨架：實測擺位幀 seek 到 0.35 後，下一物理幀
		# 仍有東西把 AnimationPlayer 頂回 Idle（拍出來又站立）。截圖幀
		# 存檔前逐幀重播＋seek，backbuffer 拍到的必然是前撲幀
		for bb3 in get_tree().get_nodes_in_group("boss_warlord"):
			if bb3 is Node3D:
				var an3: AnimationPlayer = bb3.get("anim") as AnimationPlayer
				if an3 != null:
					var anim_s3: StringName = &"Dodge_Forward"
					var st3: Node = bb3.get_node_or_null("StateMachine/Main")
					if st3 != null and st3.get("boss_charge_anim") != null:
						anim_s3 = StringName(str(st3.get("boss_charge_anim")))
					if an3.has_animation(anim_s3):
						an3.speed_scale = 1.0
						an3.play(anim_s3, -0.1, Animation.LOOP_NONE)
						an3.seek(0.35, true)
						an3.speed_scale = 0.0

## 截圖模式主迴圈（每幀）。★ 所有 slam 時序一律非協程：實測節流背景視窗
## 裡協程 await 永不復甦（卡 17000 幀根因），擺位→截圖→退出全走幀旗標接力。
## iter-38 四區巡拍＋任務／技能／BOSS 特寫狀態機 ──
## ★ 啟動改同步（_enter_tree 直接點火）：實測踩雷——掛 get_tree().node_added
## 等首幀再切，在真實渲染下autoload 進樹時首顆 node_added 已被引擎 boot 消耗，
## 攔截永不觸發，巡拍整場不啟動。巡拍不需要等 Main 完整就緒（正牌
## autoload 進樹即點火）
func _start_region_sweep() -> void:
	# ★ 巡拍自走首場 Main，完全繞開選單→進遊戲時序。把通用截圖鏈的旗標
	# 全鎖掉：實測踩雷——_menu_done/_in_game 在 f=90/f=180 被資訊態點燃，
	# 環繞截圖路徑（shot_1..3）每 70 幀搶相機＋最後 get_tree().quit()，
	# 整條巡拍在第 3 張就被連根掐死
	_menu_done = true
	_menu_shot_frame = 1 << 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	if get_tree().is_connected("node_added", _on_root_ready):
		# ★ 斷掉通用截圖的 node_added 攔截：它把首顆 node_added 當 Main 並
		# change_scene 回選單，實測把巡拍換進的 catacomb/highlands 區打回
		# 選單場景（region-3/4 拍出選單拱門）
		get_tree().disconnect("node_added", _on_root_ready)
	_rs_step = 1
	_rs_step_stage = 0
	# 首場玩家出生就開戰，AI 會把玩家打死干擾釘機——結算態全壓住；
	# 巡拍從頭到尾不靠帳務，最後一步關旗標後程序照常
	GameManager.state = GameManager.AppState.MENU
	print("[rs] region sweep armed, shots_dir=", _dir)


func _ready() -> void:
	# ★ 匯出 build 實測：_enter_tree 的 set_process(false) 會在節點進 READY
	# 時被引擎依「腳本有 _process」重新打開 → 無截圖參數的一般啟動照樣跑整條
	# 截圖鏈（灰色虛空＋黑剪影人物，約 9 秒後自動關掉）。READY 再關一次。
	if _dir == "" and not _region_shot:
		set_process(false)


func _process(_delta: float) -> void:
	# ★ 硬閘（同上）：一般啟動（無 --shots-dir／--region-shots）絕不進截圖鏈。
	if _dir == "" and not _region_shot:
		set_process(false)
		return
	# ★ headless --script 測試模式下本 autoload 預設不該干預：它會把遊戲換到
	# 主選單再截圖，與測試腳本自己的場景控制互搶（實測 save_test 被切去
	# 選單+協程鏈崩死）。只有帶 --shots-dir 的截圖模式才啟動；另外用
	# OS.has_feature("headless") 雙重防呆（截圖模式從不跑 headless——
	# headless 沒有可截的畫面）。
	# ★ 但巡拍模式（_region_shot）必須排在 headless 防呆之前：它自己的
	# 防呆是「沒 --shots-dir 就 set_process(false)」（_enter_tree），
	# 排後面會在 --script 誤帶旗標時照樣飛（iter-38 踩雷：巡拍協程在
	# dummy renderer 下 await 卡死，把同 run 的截圖鏈全滅）
	if _region_shot:
		# ★ 巡拍全程釘視窗尺寸。★ 容差 64px：macOS 視窗 contentMinSize
		# 內縮，size 釘不到精確 1080（實測停 1920×1018），精確比對會每幀
		# 重設→渲染器每幀重建→整條巡拍死迴圈 0 存檔（iter-38 連踩兩次）。
		# 最終 1920×1080 由存檔前 img.resize 兜底
		var wr := get_window()
		if wr != null and (absi(wr.size.x - 1920) > 64 or absi(wr.size.y - 1080) > 64):
			wr.size = Vector2i(1920, 1080)
		_frames += 1
		if _rs_nailed and _rs_step > 0:
			# ★ 巡拍全程每幀重釘（不只 snap 等待期）：換場協程、CameraRig、
			# 物理隨時把機位與借位搬回去，等待期才釘會來不及穩 25 幀
			_rs_renail()
		_region_tick()
		_rs_snap_pump()
		_rs_quit_guard()
		if _rs_step > 0 and _rs_step_stage == 1 and _rs_tick > 0 and _rs_tick % 45 == 0:
			var _d := _rs_director()
			print("[rs] step=", _rs_step, " tick=", _rs_tick,
				" cur=", (String(_d.get("current_id")) if _d != null else "no-dir"),
				" pend=", _rs_snap_pending)
		# 存檔前最後一刻再釘一次：本幀 backbuffer 就是這個機位。
		# ★ 不再碰視窗尺寸——無容差精確比對讓 macOS 的 1920×1018 每幀
		# 重設視窗、渲染器每幀重建，backbuffer 永遠不就緒：region-4 卡
		# pending 連踩 3 輪。尺寸靠開頭容差 64px 釘法＋存檔前 resize 兜底
		if _rs_snap_pending != "":
			_rs_renail()
		return
	if OS.has_feature("headless"):
		set_process(false)
		return
	# 視窗釘 1920x1080（見 _enter_tree：Godot 會把視窗蓋回 project settings
	# 尺寸，所以逐幀釘，尺寸已對時零成本）
	var winp := get_window()
	if winp != null and winp.size != Vector2i(1920, 1080):
		winp.size = Vector2i(1920, 1080)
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
	if _roar_nail != Vector3.ZERO:
		# iter-15 怒吼截圖釘機。相機已在觸發時從 Player/CamPivot 摘到
		# 場景根（CameraRig 見相機不是自己孩子會停跟鏡，見 CameraRig.gd
		# 的 _cam.get_parent() != self 守衛）。這裡每幀補釘防漏。
		# ★ 機位以「環的世界位置」為注視中心（_roar_ring_center）：
		#   環掛 RingFx 下，RingFx.global_position=−anchor 後環恒在
		#   anchor。實測構圖若以 BOSS 為準，BOSS 怒吼後走位/被召喚體
		#   遮擋，環細線在畫面裡只剩幾顆點——以環本身為中心才拍得到
		if _roar_cam != null and is_instance_valid(_roar_cam):
			var ctr := _roar_ring_center()
			_roar_cam.global_position = ctr + Vector3(0.0, 4.2, 6.5)
			_roar_cam.look_at(ctr + Vector3(0.0, 0.3, 0.0), Vector3.UP)
	# ★ 巡拍的機位重釘與截圖全部在 _process 的 _region_shot 分支完成。
	# 這裡過去曾殘留一段巡拍程式碼：無容差比對視窗尺寸（macOS 釘不到
	# 精確 1080，實測停 1920×1018）→ 每幀重設視窗、渲染器每幀重建，
	# backbuffer 永遠不就緒 → region-4 卡 pending 連踩 3 輪
	# ★ 巡拍等待期每幀重釘機位（借位＋相機都被 CameraRig/物理隨時搬）：
	# 不重釘的話 snap pump 存的是被跟鏡搬回去的機位（實測拍成贴臉／全黑）
	if _rs_nailed and _rs_step > 0 and not _region_shot:
		_rs_renail()
	if _roar_wait > 0 or _roar_fired:
		# 怒吼等待期／觸發後每幀幾件事（觸發後仍要跑：壓 AI、清嘍囉、
		# 搬 RingFx 到構圖中心，全部在截圖前持續執行）：
		#  1) 連 RingFx.spawn_queued 抓怒吼觸發。必須每幀都連（不能只在
		#     `not _roar_fired` 分支）：怒吼由物理幀觸發，spawn_queued
		#     比本腳本連線動作更早，晚連一幀就永遠漏接
		#  2) 把環的掛載父換成本腳本（autoload、永不釋放）：環由
		#     call_deferred 掛 current_scene，直接 reparent 會和排隊中的
		#     deferred 互搶（實測炸「node still queued as child」）；換父
		#     後環不掛 BOSS，清場／搬 BOSS 都與環無關。每幀重設防換場復位
		#  3) 玩家傳走＋隱形。實測「把玩家釘在 BOSS 附近」的整條死路：
		#     玩家站 8-6m → AI 近身 → 召喚體刷滿屏、旋擊把玩家打死、
		#     構圖全是嘍囉。怒吼只要「曾進入 10m 激活圈」觸發一次即可，
		#     觸發後 AI 怎樣都無所謂——等待期最後才需要人在圈內。
		#     做法：每幀把玩家釘在「BOSS 前方 9m」（激話圈內），但
		#     AI 的 sight 比 9m 小→視為脫戰、只巡場不開招不召喚；
		#     同時每幀把 BOSS 釘回 (0,0) 並壓冷卻
		var rfc: Node = get_node_or_null("/root/RingFx")
		if rfc != null:
			if not rfc.is_connected("spawn_queued", _on_roar_spawn):
				rfc.connect("spawn_queued", _on_roar_spawn)
			rfc.set("target_scene", self)
		var sc3: Node = get_tree().current_scene
		var b3: Node3D = get_tree().get_first_node_in_group("boss_warlord") as Node3D
		var pl3 := sc3.get_node_or_null("Player") as Node3D if sc3 != null else null
		if b3 != null and b3.machine == null:
			# 極端防呆（實測 machine 曾在轉儲裡有效、此處偶發 null 路徑）：
			# 直接向 tscn 結構要 StateMachine/Main 節點
			b3.machine = b3.get_node_or_null("StateMachine")
		if b3 != null:
			# ★★★ 實測 35 輪怒吼從不觸發、截圖「永遠沒有環」的真兇：
			# 場景裡同時有「選單展示 BOSS」和「遊戲 BOSS」兩隻（選單
			# SubViewport 世界與 Main 並存），get_first_node_in_group 抓
			# 到的常常是「選單那隻」——它被強制激活後，遊戲裡真正在怒吼
			# 範圍的 BOSS 從頭到尾沒被釘過，怒吼照樣觸發但環生在選單
			# 世界裡（截圖的相機在 Main 世界，永遠拍不到）。
			# 正解＝只認「節點路徑在 current_scene 底下」的 BOSS
			if not _roar_fired and sc3 != null:
				for bb in get_tree().get_nodes_in_group("boss_warlord"):
					if bb is Node3D and bb.get_parent() != sc3:
						(bb as Node3D).global_position = Vector3(900.0, 900.0, 900.0)
			b3.global_position = Vector3(0.0, b3.global_position.y, 0.0)
			b3.velocity = Vector3.ZERO
			# ★★★ 實測怒吼從不觸發的真兇：這些欄位全在「Main」state
			# 子節點（MonsterStates 腳本實例）上，不是 machine（
			# StateMachine 容器）——set 到 machine 靜默失敗。統一打
			# machine.current。另外 AI 的 update 跑在物理幀、排在玩家
			# move_and_slide 之前——find_target 看到的還是「上一物理幀」
			# 的玩家位置（還在上一個場景的出生點，距離 350m）→ 怒吼
			# 永不觸發（實測 35 輪）。正解＝等待期直接替 AI 認領目標
			# （state 腳本每物理幀開頭 find_target() 會重新取回）
			var st3: Node = b3.machine.current if b3.machine != null else null
			if st3 == null and b3.machine == null:
				st3 = b3.get_node_or_null("StateMachine/Main")
			if st3 != null and pl3 != null:
				# ★★★ 實測怒吼從不觸發的真兇：AI 的 update 跑在物理幀、
				# 排在玩家 move_and_slide 之前——find_target 看到「上一
				# 物理幀」的玩家位置（還在舊場景出生點）→ 永不進激活圈。
				# 正解＝把釘位直接寫進玩家「節點變換」（set_pending +
				# request_reorder：物理步開始時生效，AI 本幀就能看到），
				# 不再逐幀搬 move_and_slide 的輸出
				pl3.global_position = b3.global_position + Vector3(0.0, 0.1, 3.0)
				pl3.velocity = Vector3.ZERO
				pl3.rotation.y = PI
				st3.set("_force_target", pl3)
			if st3 != null:
				# 激活距離釘 12m > 玩家釘位 3m：怒吼必觸發
				st3.set("boss_activate_range", 12.0)
				# 巡場目標釘成 BOSS 自己位置：_patrol 到距離 <0.4 就
				# 原地站住——BOSS 恆在怒吼點 (0,0)
				st3.set("_patrol_target", b3.global_position)
				# 冷卻釘 999：AI 每幀只 -=delta，永遠歸不了零＝不開招
				# 不召喚（旋擊/召喚特效會整個蓋掉怒吼環）
				st3.set("_atk_timer", 999.0)
				st3.set("_summon_timer", 999.0)
				# ★★★ 等待期（怒吼還沒響）解鎖 _aroused／_roar_done 回
				# 初始「未激活、未怒吼」：BOSS 在 node_added 攔截時被鎖
				# 住自然怒吼，這裡解鎖讓未激活分支「等玩家釘進激活圈」
				# 正常觸發。實測只在未激活分支觸發怒吼——若被出生點抢先
				# 激活（aroused=true），已激活分支永不補怒吼。
				# 觸發後（_roar_fired）又鎖回 true 防二次怒吼
				if not _roar_fired:
					st3.set("_roar_done", false)
					st3.set("_aroused", false)
				# 怒吼觸發後踢回「未激活巡場」＋鎖 _roar_done：已激活
				# 分支每幀都在召喚／攻擊倒數，未激活分支完全靜默
				if _roar_fired:
					st3.set("_aroused", false)
					st3.set("_roar_done", true)
			b3.set("target", null)
			b3.velocity = Vector3.ZERO
		# 每幀清掉任何已生成／排隊的召喚體＋嘍囉（雙保險：即使計時器
		# 壓制失靈，構圖裡也不會出現 Skeleton 群）
		for m in get_tree().get_nodes_in_group("hostile_monster"):
			if m is Node3D and m != b3:
				(m as Node3D).global_position = Vector3(500.0, 500.0, 500.0)
		if b3 != null and pl3 != null and not _roar_fired:
			# 玩家釘在怒吼點「世界 +z」側 3m——正好是稍後相機的腳下
			# （相機＝環中心 +z 6.5m 高 4.2m）。怒吼觸發後不再釘玩家：
			# 改由本塊檔尾統一傳走＋隱形（每幀釘住不落，防 _check_fall
			# 把懸空下落的玩家判成掉出世界死亡→結算面板蓋屏）
			pl3.global_position = b3.global_position + Vector3(0.0, 0.1, 3.0)
			pl3.velocity = Vector3.ZERO
			pl3.rotation.y = PI
			pl3.hp = 100.0
			pl3.hp_changed.emit(pl3.hp, pl3.hp)
		if _roar_fired and pl3 != null:
			# 怒吼已觸發：玩家立刻傳走＋隱形並釘住不落（velocity 歸零），
			# AI 找不到目標就站住。★ 必須每幀釘 y：實測「全白截圖」真兇＝
			# 傳到 (1000,1,1000) 後 move_and_slide 每幀讓玩家下落，幾幀後
			# y<-25 觸發 Main._check_fall 死亡 → 結算面板蓋屏
			pl3.global_position = Vector3(1000.0, 1.0, 1000.0)
			pl3.velocity = Vector3.ZERO
			pl3.visible = false
		if not _roar_fired:
			# ★ 環由 call_deferred 入樹，排在整棵樹 process 之後——
			# 任何 _process 群組輪詢永遠看不到新環。正解＝連
			# RingFx.spawn_queued 訊號在環建立瞬間握引用（_on_roar_spawn）
			var rf: Node = get_node_or_null("/root/RingFx")
			if rf != null and not rf.is_connected("spawn_queued", _on_roar_spawn):
				rf.connect("spawn_queued", _on_roar_spawn)
			if _roar_cam == null and sc3 != null:
				var rig2 := sc3.get_node_or_null("Player/CamPivot") as Node3D
				var cam2 := sc3.get_node_or_null("Player/CamPivot/Camera3D") as Camera3D
				if rig2 != null and cam2 != null:
					rig2.remove_child(cam2)
					sc3.add_child(cam2)
					cam2.current = true
					_roar_cam = cam2
	if _dodge_cam != null and is_instance_valid(_dodge_cam) and _dodge_input_nail:
		# 側面機位：釘在玩家初始點側前方，CameraRig 每幀跟鏡會蓋掉一次性
		# look_at → 每幀釘死（同 _roar_cam 慣例）。摘離 CamPivot 停跟鏡
		var pld := get_tree().current_scene.get_node_or_null("Player") as Node3D \
			if get_tree().current_scene != null else null
		if pld != null:
			if _dodge_cam.get_parent() != get_tree().current_scene:
				var rigd := _dodge_cam.get_parent()
				if rigd != null:
					rigd.remove_child(_dodge_cam)
					get_tree().current_scene.add_child(_dodge_cam)
			var tgt := pld.global_position
			_dodge_cam.global_position = tgt + Vector3(2.0, 2.4, 6.8)
			_dodge_cam.look_at(tgt + Vector3(0.0, 0.7, 0.0), Vector3.UP)
	if _slam_cam != null and is_instance_valid(_slam_cam):
		# iter-28：slam 相機挂在場景根、不在 CamPivot 下——CameraRig 見相機
		# 不是自己孩子自然停跟鏡，但仍要每幀釘座標＋俯角：任何幀漏釘都會
		# 被渲染成未對準的版本
		var rig2 := get_viewport().get_camera_3d()
		if rig2 != null:
			var rg2 := rig2.get_parent()
			if rg2 != null and rg2.has_method("_physics_process"):
				rg2.set_physics_process(false)
		# 機位：正面英雄機位（BOSS 原點前撲迎鏡）。★ 截圖幀一律這個機位：
		# 上方通用釘位（跑道中點俯瞰全景）只給非截圖幀用
		var shot_ctr := _slam_shot_pending_shot and not _slam_shot_saved
		if shot_ctr:
			# 英雄機位：BOSS 擺位 z=2.2、高約 2m。機位 y=2.0、z=6.8 微俯
			# 看向胸口——BOSS 為畫面主體（實測 y=5 全全景、y=1.15 貼too近、
			# 樹/箱子遮擋的機位都拍歪）
			_slam_cam.global_position = Vector3(1.3, 1.9, 6.9)
			_slam_cam.look_at(Vector3(0.0, 1.2, 2.2), Vector3.UP)
			# ★ 截圖幀強制設 current：實測拍出來一直是全景機位＝本相機
			# 根本不是 viewport 當前相機（CameraRig 的相機掛在 Player 下、
			# 玩家隱形時它仍是 current）
			_slam_cam.current = true
		else:
			var ctr := _slam_player_at * 0.5
			_slam_cam.global_position = ctr + Vector3(0.0, 8.0, 11.0)
			_slam_cam.look_at(ctr + Vector3(0.0, 0.8, 0.0), Vector3.UP)
	if _boss_cam != null and is_instance_valid(_boss_cam) and _roar_nail == Vector3.ZERO:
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
	# ★ 截圖幀釘相機（同 _slam_tick 內的機位）。實測踩雷：本段上方的
	# 「_slam_cam 通用釘位」（衝鋒跑道中點俯瞰）每幀把相機從英雄機位
	# 搬走——拍出來變成全景。截圖幀一律用英雄機位釘死
	if _slam_shot_pending_shot and not _slam_shot_saved \
			and _slam_cam != null and is_instance_valid(_slam_cam):
		_slam_cam.global_position = Vector3(1.3, 1.9, 6.9)
		_slam_cam.look_at(Vector3(0.0, 1.2, 2.2), Vector3.UP)
	# ★★ slam 截圖落地（非協程）：_slam_tick 擺位＋釘機後的「下一幀」進到
	# 這裡——backbuffer 已反映最終構圖 → 同步存檔＋退出。不用 await：協程
	# 在節流背景視窗永不復甦（實測卡死根因）。
	if _slam_shot_pending_shot and not _slam_shot_saved:
		_slam_shot_saved = true
		if _slam_clean_bg:
			# ★★ 教訓：把「場景樹裡所有 Node3D」拿去逐個 visible=false 會連
			# 地形、BOSS 模型子樹一起隱掉（實測拍出來 BOSS 消失）。只准動
			# Props 容器（WorldBuilder 的 $Props＝純佈景：石柱/樹/墓碑）的
			# 直接子節點，且只隱「相機→BOSS 視線走廊 2.2m 內」的遮擋，
			# 两侧遠景氣氛保留。實測同幀隱形不進 backbuffer → 隔一幀
			# 二次存檔覆蓋
			var props_c: Node3D = null
			if get_tree().current_scene != null:
				props_c = get_tree().current_scene.find_child("Props", true, false) as Node3D
			var camc: Camera3D = get_viewport().get_camera_3d()
			if props_c != null and camc != null:
				var boss_p := Vector3(0.0, 0.0, 2.2)
				var cpos := camc.global_position
				var seg := boss_p - Vector3(cpos.x, 0.0, cpos.z)
				var seg_len2: float = seg.length_squared()
				for pc_n in props_c.get_children():
					if not (pc_n is Node3D):
						continue
					var pc := (pc_n as Node3D).global_position
					var t := 0.0
					if seg_len2 > 0.001:
						t = clampf(Vector2(pc.x - cpos.x, pc.z - cpos.z).dot(
								Vector2(seg.x, seg.z)) / seg_len2, 0.0, 1.0)
					var proj := Vector3(cpos.x, 0.0, cpos.z) + Vector3(seg.x, 0.0, seg.z) * t
					if Vector2(pc.x - proj.x, pc.z - proj.z).length() < 2.2:
						(pc_n as Node3D).visible = false
			_slam_shot_reshot = true
			var vps := get_viewport()
			if vps != null:
				var img := vps.get_texture().get_image()
				if img != null:
					img.save_png(_dir.path_join("boss_slam.png"))
			return
		var vps := get_viewport()
		if vps != null:
			var img := vps.get_texture().get_image()
			if img != null:
				img.save_png(_dir.path_join("boss_slam.png"))
		get_tree().quit()
		return
	# ★ clean-bg 第二次存檔：隔幀渲染已不含被隱形的遮擋 → 覆蓋成乾淨圖。
	# 截圖存檔強制 1920x1080：實測視窗 resize 釘不住（Godot 按螢幕縮放
	# 蓋回 1809x1018）→ 最終檔存盤前把 backbuffer 縮放到精準 1080p
	if _slam_shot_reshot:
		_slam_shot_reshot = false
		var vps2 := get_viewport()
		if vps2 != null:
			var img2 := vps2.get_texture().get_image()
			if img2 != null:
				if img2.get_width() != 1920 or img2.get_height() != 1080:
					img2.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
				img2.save_png(_dir.path_join("boss_slam.png"))
		get_tree().quit()
		return
	# 補叫點火（協程斷線自救）：_on_root_ready 設 _slam_fire_at，到了就手動
	# _slam_fire（冪等，正式觸發若已點火則無害）
	if _slam_fire_at > 0 and _frames >= _slam_fire_at:
		_slam_fire_at = 0
		_slam_fire()
	# iter-28 衝震截圖狀態機：每幀釘位／壓場等自然觸發／收環老化
	if _slam_shot or _slam_fired:
		_slam_tick()
		# ★★ 計數兜底（實測 pend 恆 false 卡死連環收斂）：任何靠 -=delta
		# 歸零的計時兜底，machine 被受擊切 Hit 時 Main.update 整段不跑、
		# 兜底永不點火。計數兜底排「擺位之前」：fired 後 240 幀还没起衝
		# （多半 _charge_active 被 Hit 頂掉）→ 直接擺位截圖
		if _slam_fired and not _slam_shot_pending and not _slam_shot_pending_shot \
				and _slam_shot_frames == -1 and _frames >= _slam_fired_frame + 240:
			_slam_shot_pending = true
		# ★ 截圖幀補釘（同幀順序踩雷）：_slam_tick 函尾把機位釘在
		# (1.5,5,9)，但本函數上方的「_slam_cam 通用釘位」（衝鋒跑道
		# 中點俯瞰）排在 _slam_tick 之後執行、每幀把人搬去全景機位。
		# 截圖幀存檔前最後一次釘回英雄機位＋重釘前撲骨架
		if _slam_shot_pending_shot and not _slam_shot_saved:
			if _slam_cam != null and is_instance_valid(_slam_cam):
				_slam_cam.global_position = Vector3(1.3, 1.9, 6.9)
				_slam_cam.look_at(Vector3(0.0, 1.2, 2.2), Vector3.UP)
			for bb4 in get_tree().get_nodes_in_group("boss_warlord"):
				if bb4 is Node3D:
					var an4: AnimationPlayer = bb4.get("anim") as AnimationPlayer
					if an4 != null and an4.has_animation(&"Dodge_Forward"):
						an4.play(&"Dodge_Forward", -0.1, Animation.LOOP_NONE)
						an4.seek(0.35, true)
						an4.speed_scale = 0.0
					# 截圖幀重釘：pose 的 rotation.y 釘在擺位段，但 BOSS
					# 物理仍可能把它轉走（實測 shotframe ry=0 面向漂回）。
					# 面向＝迎著英雄機位（從 BOSS 指向相機）
					(bb4 as Node3D).rotation.y = atan2(
							_slam_cam.global_position.x - (bb4 as Node3D).global_position.x,
							_slam_cam.global_position.z - (bb4 as Node3D).global_position.z)
	var _nn: Node = get_tree().current_scene
	if _hide_hud and _nn != null:
		var _hud: Node = _nn.get_node_or_null("HUD")
		if _hud is CanvasLayer:
			(_hud as CanvasLayer).visible = false
		if _clean_bg_store and not _slam_shot:
			var _props: Node3D = _nn.find_child("Props", true, false) as Node3D
			if _props != null:
				for _pc in _props.get_children():
					if _pc is Node3D and (_pc as Node3D).global_position.length() > 6.5:
						(_pc as Node3D).visible = false
			# 近景遮擋在舉旗窗口清。實測踩雷兩條：①遍歷全樹 <4m 會把漂浮
			# 聖物（盾/劍道具）一起隱掉，場景變荒漠；②協程醒來後才舉旗、
			# 存檔幀來不及隱形。正解：只清 Props 直接子節點＋協程釘機前先
			# 舉旗，這裡每幀補釘保持隱形
			var _camh: Camera3D = get_viewport().get_camera_3d()
			if _camh != null and _clean_near and _props != null:
				for _pc2 in _props.get_children():
					if _pc2 is Node3D and not (_pc2.is_in_group("boss_warlord")
							or _pc2.is_in_group("character")):
						if (_pc2 as Node3D).global_position.distance_to(
								_camh.global_position) < 4.0:
							(_pc2 as Node3D).visible = false
	_frames += 1
	# ★ 截圖時機：等「環自身壽命」到 ≈0.28s（t≈0.4）。實測踩坑：real-time
	# 截圖模式未鎖步進，「觸發後 3 幀」環才 0.05s——環太小拍不到。
	# 環由 spawn_queued 握引用，未入樹也可讀 _life。40 幀後不計壽命強制截
	if _roar_fired and _roar_wait > 0 and not _roar_done_shot_pending \
			and not _roar_rings.is_empty():
		var _ol: float = _roar_rings[0].get("_life")
		if _ol >= 0.28 or _frames >= _roar_fired_frame + 40:
			# 放檔尾：環的 queue_free 在幀尾，環到位就開截圖流程
			_roar_done_shot_pending = true
	if _roar_done_shot_pending:
		_roar_done_shot_pending = false
		await _roar_finish()
	# 選單背景（SubViewport 世界）建好前不截：切場景那幀 Viewport 還是全黑。
	# 後備：超過 600 幀仍未收到 backdrop_ready 也照截，避免整個流程卡死
	if _slam_shot:
		# iter-28 首場路徑不進選單、也不該被選單時序卡住：backdrop_ready
		# 從不发來，實測在這裡 return 卡 17000 幀。slam 的全部時序已由
		# _slam_tick 自帶兜底，這裡直接放行情報狀態機之前的段
		return
	if _slam_shot or _region_shot:
		# 首場路徑不經選單：backdrop_ready 從不发來，這裡放行
		return
	if not _menu_ready and _frames < 600:
		return
	if _frames >= 90 and not _menu_done:
		_menu_done = true
		_menu_shot_frame = _frames
		# 特寫模式（--roar-shot 等）跳過選單截圖：環繞截圖的釘機會和
		# 怒吼釘機互搶相機
		# 特寫模式（--roar-shot 等）跳過選單截圖：環繞截圖的釘機會和
		# 怒吼釘機互搶相機
		if _roar_shot or _result_shot or _summon_shot or _dodge_shot or _ft_shot \
				or _slam_shot or _region_shot:
			return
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
	# iter-23 驗收：翻滚殘影拖尾。清場→玩家釘場心→每幀重放 dodge 按鍵
	# （正牌輸入路徑，冷卻由正式 try_cast 管），拖尾穩定重複出現。
	if _dodge_shot and _in_game and _frames == _in_game_frame + 60:
		# 清怪＋清遮擋樹（同 summon 構圖），否則拖尾被亂入者擋
		for m in get_tree().get_nodes_in_group("hostile_monster"):
			if m is Node:
				m.queue_free()
		var sc5 := get_tree().current_scene
		var pl5 := sc5.get_node_or_null("Player") as Node3D if sc5 != null else null
		if pl5 == null:
			_dodge_shot = false
			return
		var wn5 := sc5.get_node_or_null("WorldDirector/RegionHost/World")
		if wn5 == null:
			wn5 = sc5.get_node_or_null("World")
		if wn5 != null:
			for p in wn5.get_children():
				if p is Node3D and String(p.name).to_lower().begins_with("tree"):
					p.visible = false
		GameManager.state = GameManager.AppState.PLAYING
		# 翻滾方向沿 +X（相機在 -Y 上方側看，拖尾橫向展開最清楚）
		pl5.global_position = Vector3(-2.0, 0.1, 0.0)
		pl5.rotation.y = -PI / 2.0
		_dodge_input_nail = true
		# 釘機：側面低角度，跟隨玩家 x（_dodge_cam 每幀釘，見 _process）
		_dodge_cam = get_viewport().get_camera_3d()
		return
	if _dodge_input_nail and _in_game:
		# 滚动重播翻滚：一次翻滚 0.6s，截圖幀必须落在翻滚「中段」才看得到
		# 拖尾。每 TUMBLE 幀重新 transition 一次 Dodge（正牌狀態機路徑，
		# 冷卻／魔力直接釘零），並用 _dodge_frames 對齊截圖时刻在段中段。
		Input.action_press("move_right")
		var pln := get_tree().current_scene.get_node_or_null("Player") as Node3D \
			if get_tree().current_scene != null else null
		if pln != null:
			pln.cooldowns.clear()
			pln.mana = 10000.0
			if _dodge_frames % 34 == 0:
				pln.machine.transition(&"Dodge")
	if _dodge_shot and _in_game and _frames > _in_game_frame + 60:
		if _dodge_frames >= 55:
			# 第 N 次翻滚中段：拖尾最滿的瞬間。先停輸入釘住再截
			_dodge_shot = false
			_dodge_input_nail = false
			Input.action_release("move_right")
			# 協程 await 醒來前舉旗：讓 _process 尾部的近景遮擋清理生效
			_clean_near = true
			_snap("dodge_trail.png")
			await get_tree().create_timer(0.4).timeout
			get_tree().quit()
			return
		_dodge_frames += 1
	# iter-26 驗收：傷害飄字。玩家釘場心、取兩隻怪凍在側前（相機釘機沿用
	# dodge 的 _dodge_cam 機制），每 12 幀對怪 take_damage（正式傷害鏈→
	# FloatingTexts.popup），字在怪頭頂釘著走。截圖落在第二次受擊後 6 幀：
	# 兩字都在生命期內、且已疊出高度差。
	if _ft_shot and _in_game and _frames == _in_game_frame + 60:
		var sc6 := get_tree().current_scene
		var pl6 := sc6.get_node_or_null("Player") as Node3D if sc6 != null else null
		if pl6 == null:
			_ft_shot = false
			return
		GameManager.state = GameManager.AppState.PLAYING
		pl6.global_position = Vector3(0.0, 0.1, 2.0)
		pl6.rotation.y = PI
		# 只留兩隻怪，凍在玩家正面 3.5m 兩側（擋視野的怪全部清掉）
		var kept: Array[Node3D] = []
		for m in get_tree().get_nodes_in_group("hostile_monster"):
			if m is Node3D and kept.size() < 2:
				kept.append(m as Node3D)
			elif m is Node:
				(m as Node).queue_free()
		if kept.size() < 2:
			_ft_shot = false
			return
		var side := Vector3(1.4, 0.1, -3.2)
		for i in kept.size():
			var mm := kept[i] as MonsterAI
			mm.global_position = pl6.global_position + side * Vector3(
				1.0 if i == 0 else -1.0, 1.0, 1.0)
			if mm != null:
				mm.collision_layer = 0
				_frozen.append(mm)
		_ft_targets = kept
		pl6.call("restore_vitals", 1e9, 1e9)
		if _heal_shot:
			# iter-27：壓殘血（restore_vitals 下限 1）＋把回血冷卻兩本帳
			# （受擊記帳／接敵錨點）釘到冷卻外、積累器推到臨界，
			# 正式脫戰回血路徑下一拍就開始滴血並湊滿出綠字
			pl6.set("hp", 12.0)
			pl6.last_damage_msec = Time.get_ticks_msec() - 5000
			pl6.set("_combat_since", Time.get_ticks_msec() - 6000)
			pl6.set("_heal_accum", 0.99)
		_ft_frames = 0
		_dodge_cam = get_viewport().get_camera_3d()
		return
	if _ft_shot and _in_game and _frames > _in_game_frame + 60:
		_ft_frames += 1
		if _ft_frames % 12 == 1 and not _heal_shot:
			# 全部傷害集中同一隻怪：兩字同錨點才能驗證「疊字」構圖
			# （分兩隻→同幀兩個 18 各釘各頭，看不出堆疊，iter-26 首截實測）
			# heal 局不摻傷害：只測正式脫戰回血的綠字，玩家不能被打
			var t: Node3D = _ft_targets[0] \
				if not _ft_targets.is_empty() else null
			if t != null and is_instance_valid(t) and float(t.get("hp")) > 0.0:
				var plr := get_tree().get_first_node_in_group("player") as Node3D
				t.call("take_damage", 17.0 + float(_ft_frames % 3), plr)
		elif _heal_shot:
			# heal 局：每幀把兩本冷卻帳釘回冷卻外（凍結怪 collision_layer 0
			# 不咬人，但 AI 仍可能走動進 5m 圈把接敵錨點順延回去）。
			# ★ 連「在場敵意」一起釘掉（清 group＋推出場景）：凍結怪
			# collision_layer 0 只防「打」，防不了被「偵測」。實測 heal 局
			# 零綠字——兩隻凍怪釘在玩家側前 3.2m < 5m 偵測圈，
			# _any_enemy_near 恆 true＝永遠在戰鬥，回血從頭到尾沒開始。
			# 偵測圈是真遊戲規則不能動，改構圖：把凍怪推出 5m 圈
			# （9m 外仍在相機俯視構圖內）
			var plh := get_tree().get_first_node_in_group("player") as Node3D
			if plh != null:
				plh.last_damage_msec = Time.get_ticks_msec() - 5000
				plh.set("_combat_since", Time.get_ticks_msec() - 6000)
			for m2 in get_tree().get_nodes_in_group("hostile_monster"):
				if m2 is Node3D and is_instance_valid(m2) \
						and plh != null and m2.global_position.distance_to(plh.global_position) < 8.0:
					(m2 as Node3D).global_position = plh.global_position + Vector3(0.0, 0.0, 9.5)
		# 釘機：玩家後上方俯看兩隻怪（同 dodge 側看構圖的簡化版）
		var cam6: Node3D = _dodge_cam
		if cam6 != null and is_instance_valid(cam6):
			cam6.global_position = Vector3(0.0, 4.2, 7.6)
			cam6.look_at(Vector3(0.0, 0.8, -1.6), Vector3.UP)
		if _ft_frames == (240 if _heal_shot else 19):
			# ft 局＝第二擊後 6 幀（兩字共存且有高度差）；heal 局＝4 真實秒
			# 冷卻＋湊滿若干個「＋1」綠字後
			if _heal_shot:
				# ★ 截圖前一刻把累積器釘到 0.99：治療支線「+= healed 後判
				# >=1.0 出字」，下一物理拍必湊滿出綠字；綠字生命 0.9s，
				# _snap 補渲染兩幀即截——截圖幀恆落在字存活期內
				var plk := get_tree().get_first_node_in_group("player") as Node3D
				if plk != null:
					plk.set("_heal_accum", 0.99)
			_ft_shot = false
			_snap("heal_text.png" if _heal_shot else "float_text.png")
			await get_tree().create_timer(0.4).timeout
			get_tree().quit()
			return
	# iter-11 驗收：進遊戲後把 BOSS 傳到場心、玩家拉到旁邊，強制觸發召喚，
	# 等落地（_begin_summon 排程 0.8s）後的第一時間截一張塵爆貼花。
	if _summon_shot and _in_game and _frames == _in_game_frame + 60:
		# （區域變數改名 scs6：避免與上方 _slam_tick 段新增的 sc 重名，
		# GDScript 函式層級作用域整段共用）
		var scs6 := get_tree().current_scene
		var bs := get_tree().get_first_node_in_group("boss_warlord") as Node3D
		var st: Node = bs.get_node_or_null("StateMachine/Main") if bs != null else null
		var pl := scs6.get_node_or_null("Player") as Node3D
		if bs == null or st == null or pl == null:
			_summon_shot = false
			return
		# 先把既有小怪清出場景：_begin_summon 只在存活數 < cap 時才召喚，
		# 場上 9 隻 > cap → 直接 return（iter-11 實測召喚根本不觸發）。
		# 注意 queue_free 的節點 get_children() 仍算存活到幀末 →
		# 必須立刻 _release_summons 強制過關，不能等下一幀
		for m in get_tree().get_nodes_in_group("hostile_monster"):
			if m is Node3D and m != bs:
				(m as Node).queue_free()
		# 遮擋物先處理：散景樹在 Props、環場遺跡樹在 World 直下（_build_outer_ruins
		# 掛的是 ruins 樹 glb，實測截圖被小白樹擋住→只清 Props 不夠）。
		# queue_free 會被同幀物理同步碰到，用 visible=false 安全
		var wn := scs6.get_node_or_null("WorldDirector/RegionHost/World")
		if wn == null:
			wn = scs6.get_node_or_null("World")
		if wn != null:
			for p in wn.get_children():
				if p is Node3D and String(p.name).to_lower().begins_with("tree"):
					p.visible = false
			var pn := wn.get_node_or_null("Props")
			if pn != null:
				for p in pn.get_children():
					if p is Node3D and String(p.name).to_lower().begins_with("tree"):
						p.visible = false
		# BOSS 搬到場心空旷處、面向 -Z
		var to_center := -bs.global_position
		to_center.y = 0.0
		bs.global_position += to_center.normalized() * minf(10.0, to_center.length())
		bs.rotation.y = 0.0
		# 凍結 BOSS（AI 每幀覆寫 position/velocity，不凍結召喚體會被拽走）；
		# home 在搬完位置後才記（先記後搬→釘回舊點，iter-11 踩過）
		var bsm := bs as MonsterAI
		if bsm != null:
			bsm.collision_layer = 0
			if not _frozen.has(bsm):
				_frozen_home[bsm] = bs.global_position
				_frozen.append(bsm)
		pl.global_position = bs.global_position + Vector3(0, 0.1, 3.2)
		pl.rotation.y = 0.0
		_shots = 0
		st.summon_scene = load("res://scenes/characters/monsters/SkeletonWarrior.tscn")
		st._begin_summon(bs)
		# 釘相機：BOSS 側後方俯看召喚圈（沿用 boss 構圖的釘機機制）
		_boss_cam = bs
		return
	if _summon_shot and _in_game and _frames > _in_game_frame + 62:
		# 落地偵測：_process 與 _physics_process 的 delta 與真實幀數不同步
		# （實測 due 0.8 減到落地只走 0.3s ≈ 18 幀），定點截圖必然踩空——
		# 改輪詢 pending 清空的那一幀，延後 14 幀（塵爆展開、破土動畫開演）
		var bs2 := get_tree().get_first_node_in_group("boss_warlord") as Node3D
		if bs2 != null:
			var st2: Node = bs2.get_node_or_null("StateMachine/Main")
			if st2 != null and st2._summon_pending.is_empty():
				_summon_landed = true
		if _summon_landed:
			_summon_wait += 1
			if _summon_wait >= 14:
				_summon_shot = false
				_snap("summon_burst.png")
				await get_tree().create_timer(0.4).timeout
				get_tree().quit()
				return
	# iter-14 驗證用：進遊戲後強制一擊致死，截結算面板（「你死了」＋倒數提示）
	if _result_shot and _in_game and _frames == _in_game_frame + 60:
		_result_shot = false
		var sc2 := get_tree().current_scene
		var pl2 := sc2.get_node_or_null("Player") if sc2 != null else null
		if pl2 == null:
			await get_tree().create_timer(0.4).timeout
			get_tree().quit()
			return
		pl2.take_damage(9999.0, null)
		# 結算面板同幀出現；等 2 秒讓倒數提示顯示實際秒數
		await get_tree().create_timer(2.0).timeout
		_snap("result_defeat.png")
		await get_tree().create_timer(0.4).timeout
		get_tree().quit()
		return
	# iter-15 驗證用：進遊戲後把玩家傳送到 BOSS 激活圈，怒吼聲波環擴張中截圖
	if _roar_shot and _in_game and _frames == _in_game_frame + 60:
		_roar_shot = false
		# 先凍結 BOSS（摘碰撞層）再釘玩家：實測玩家進激活圈的同一物理幀
		# BOSS 就開旋擊，判定把釘住的角色打飛 30m，玩家離開場景後 AI 失去
		# 目標、怒吼再也不觸發（超時截到選單大圖）
		var boss0 := get_tree().get_first_node_in_group("boss_warlord") as Node3D
		if boss0 != null:
			boss0.set_collision_mask_value(2, false)
			boss0.set_collision_mask_value(4, false)
			# ★ 把 BOSS 釘在城門前（0,0）再让玩家進激活圈：實測 BOSS
			# 巡場會走離王座 20-30m，怒吼點跟著跑，構圖裡全是遺跡遮擋、
			# 環被石柱吃掉。釘住後怒吼點恆定、環鋪在空地正中
			boss0.global_position = Vector3(0.0, boss0.global_position.y, 0.0)
			boss0.velocity = Vector3.ZERO
		# ★ 把 BOSS 狀態機的冷卻計時器拉到極長：實測玩家釘進 6m 的瞬間
		# BOSS 就開旋擊／召喚（畫面全是旋擊特效＋召喚體，怒吼環整個被
		# 蓋掉）。計時器在 MonsterStates（state 腳本）上，不是 BOSS 本體
		if boss0 != null and boss0.machine != null:
			boss0.machine.set("_atk_timer", 999.0)
			boss0.machine.set("_summon_timer", 999.0)
		# 環由 RingFx 用 call_deferred 掛到 current_scene；此刻（截圖腳本
		# 的 _process）環的 add_child 尚未執行，直接 reparent 會和排隊中的
		# deferred 呼叫互搶（實測「node still queued as child」炸出舊環）。
		# 正解＝把 RingFx 的生成父節點換成本腳本（autoload、永不釋放）：
		# deferred add_child 照排進本節點，環不再掛 BOSS，清場／搬 BOSS
		# 都與環無關，也不需要 reparent
		var rfz: Node = get_node_or_null("/root/RingFx")
		if rfz != null:
			rfz.set("target_scene", self)
		# 全部交給 _process 的 _roar_wait／_roar_fired 狀態機（見 _process
		# 內說明）：這裡只設旗標。等怒吼觸發（或超時）再由 _roar_finish 截圖
		_roar_rings.clear()
		_roar_fired = false
		# 摘相機到場景根＝與玩家跟鏡彻底脫鉤（CameraRig 見相機不是自己
		# 孩子會停跟鏡，見 CameraRig.gd）。機位：原點前 15m、高 13m
		# 俯看原點（俯角 41°；環最大半徑 9m 撑滿畫面下半部）
		var sc4: Node = get_tree().current_scene
		var rig4 := sc4.get_node_or_null("Player/CamPivot") as Node3D
		var cam4 := sc4.get_node_or_null("Player/CamPivot/Camera3D") as Camera3D
		if rig4 != null and cam4 != null:
			rig4.remove_child(cam4)
			sc4.add_child(cam4)
			cam4.current = true
			_roar_cam = cam4
			cam4.global_position = Vector3(0.0, 13.0, 15.0)
			cam4.look_at(Vector3(0.0, 0.0, 0.0), Vector3.UP)
		# ★ 訊號要在設 _roar_wait 之前連好：怒吼由物理幀觸發，
		# spawn_queued 比本腳本任何 _process 分支都早，晚連＝漏接
		var rf0: Node = get_node_or_null("/root/RingFx")
		if rf0 != null and not rf0.is_connected("spawn_queued", _on_roar_spawn):
			rf0.connect("spawn_queued", _on_roar_spawn)
		var boss3 := get_tree().get_first_node_in_group("boss_warlord")
		if boss3 == null:
			await get_tree().create_timer(0.4).timeout
			get_tree().quit()
			return
		_roar_fired = false
		_roar_wait = 401
	elif _roar_wait > 0:
		_roar_wait -= 1
		if _roar_wait == 0 and not _roar_fired and not _roar_done_shot_pending:
			# 等待超時仍未怒吼（不該發生）：交給 _roar_finish 截現狀收尾
			_roar_done_shot_pending = true
	if _roar_done_shot_pending:
		_roar_done_shot_pending = false
		await _roar_finish()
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
	if _in_game and _shots < MAX_SHOTS and _frames % 70 == 50 and _in_game_frame > 0 and _frames > _in_game_frame + 10 \
			and not _summon_shot and not _roar_shot and not _ft_shot \
			and not _slam_shot and not _slam_fired \
			and _roar_wait <= 0 and _roar_fired_frame < 0:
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
					# ★ 凍結記完出生點才搬離 BOSS（iter-11：截圖清場前把小怪
					# 先搬走，下一張校準把「新位置」寫進 _frozen_home，越拉越歪，
					# shot 裡怪物群懸在BOSS身邊貼臉）
					for e in _frozen:
						var mp := e as Node3D
						if mp != null and is_instance_valid(mp):
							var v := mp.global_position - bs.global_position
							v.y = 0.0
							if v.length() < 7.0:
								var far := v.normalized() if v.length_squared() > 1e-6 \
									else Vector3(0, 0, -1)
								mp.global_position = mp.global_position + far * 12.0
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
					if _enrage_shot:
						# iter-24：打到狂暴閾值下並補跑檢查（take_damage 切 Hit
						# 繞過 Main.update，同 enrage_test 的同步路徑）。玩家 3.4m
						# 內 BOSS 的 _boss_fight 後續每幀自跑，旗標不會被清
						var bst = bs.get_node_or_null("StateMachine/Main")
						var st_max: float = float(bs.get("stats").max_hp)
						bs.call("take_damage",
							float(bs.get("hp")) - st_max * 0.35, null)
						if bst != null:
							bs.get_node("StateMachine").call("transition", &"Main")
							bst.call("_check_enrage", bs)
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
				if img2 != null:
					if img2.get_width() != 1920 or img2.get_height() != 1080:
						img2.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
					img2.save_png(_dir.path_join("shot_%d.png" % _shots))
				if _shots >= MAX_SHOTS:
					get_tree().quit()
				return
		var pos := player.global_position + Vector3(sin(ang) * radius, height, cos(ang) * radius)
		# ★ 近景遮擋要在釘機「之前」清：實測踩雷——協程 await 醒來後才舉旗，
		# 但那时近景隱形要到下一幀 _process 才生效，存檔幀仍是遮擋版。
		# 改在這裡先舉旗＋手動清一次（與 _process 尾部同一邏輯），釘機、
		# 補渲染兩幀後近景已隱形
		if _clean_bg_store and not _boss_framing:
			_clean_near = true
		# ★ 環繞截圖也要釘機（iter-19 修）：CameraRig 的 _physics_process
		# 每物理幀把相機搬回玩家後方平視。await 的兩幀之間物理訊號可能先到
		# （實測 shot_2/3 全被 rig 搶回成追擊貼臉視角）。正解：截圖窗口內
		# 直接關掉 rig 的物理跟鏡（同 _boss_cam 分支的做法），釘好機位、
		# 補渲染兩幀、寫檔，然後把跟鏡交還。
		var rig3: Node = cam.get_parent()
		var rig_was_on := true
		if rig3 != null and rig3.has_method("_physics_process"):
			rig_was_on = rig3.is_physics_processing()
			rig3.set_physics_process(false)
		cam.global_position = pos
		cam.look_at(look_pt, Vector3.UP)
		_shots += 1
		# 舉旗：讓 _process 尾部清「離相機 <4m」的近景遮擋（隨機石柱常擋構圖）
		_clean_near = true
		await get_tree().process_frame
		await get_tree().process_frame
		cam.global_position = pos
		cam.look_at(look_pt, Vector3.UP)
		# headless（--check-only／--script）下 backbuffer 是 null——防呆：
		# null 直接放棄這張（既有 _snap() 同款教訓，實測 --check-only 噴錯）
		var vp14: Viewport = get_viewport()
		var img: Image = vp14.get_texture().get_image() if vp14 != null else null
		if img != null:
			if img.get_width() != 1920 or img.get_height() != 1080:
				img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
			img.save_png(_dir.path_join("shot_%d.png" % _shots))
		if rig3 != null and rig3.has_method("_physics_process"):
			rig3.set_physics_process(rig_was_on)
		if _shots >= MAX_SHOTS:
			get_tree().quit()


## 環的世界位置＝構圖中心。環掛 RingFx（global=−anchor）下、local=生成點
## → 世界座標恒為 anchor＝_roar_roar_at。直接讀第一個有效環的 global_position
## 最誠實（環沒入樹時退回 anchor）
func _roar_ring_center() -> Vector3:
	for rg in _roar_rings:
		if is_instance_valid(rg) and rg.is_inside_tree():
			return rg.global_position
	return _roar_roar_at


func _roar_finish() -> void:
	# iter-15 怒吼截圖收尾（由 _process 狀態機觸發：環壽命到 0.28s 時截）。
	# ★ 順序教訓（實測 24 輪收斂）：
	#  1. 環由 call_deferred 入樹，任何 _process 群組輪詢都看不到——
	#     改用 RingFx.spawn_queued 訊號握引用（見 _on_roar_spawn）
	#  2. 環壽命 0.7s：任何「await 對時／清場再搬環」都會把環熬死。
	#     全部同步做完再截圖，環引用直接讀 _life（未入樹也可讀）
	# ★ 第一件事就凍結環（set_process(false)）：下面「未吼」分支的
	# _snap 內有 await 對時幀；iter-17 實測踩坑「有盤無環」——凍結迴圈
	# 原本排在深處，第二圈外環在延後生成的 await 幀裡已擴張衝出畫面
	for rg in _roar_rings:
		if is_instance_valid(rg):
			rg.set_process(false)
	# ★ 凍結＝環的外观就停在定格那一刻（真實擴張曲線＋疊層 u_time 相位
	# 一致），這裡不能再「補渲染」：踩過的坑（實測 3 連發）——
	#  · await 兩幀補渲染 → 環的 _process 沒凍結前已把環衝大、環熬死
	#  · 手動撥 _life/scale → next_pass 疊層的 u_time 還是舊值（環的
	#    _process 是唯一驅動者），擾動相位和環大小對不上，截圖糊
	# 正解＝凍結後「什麼都不改」直接截：環此刻 t≈0.4（狀態機等過
	# _life≥0.28 才開流程），scale、emit、疊層擾動全是最真實的一幀
	var boss3: Node3D = get_tree().get_first_node_in_group("boss_warlord") as Node3D
	if not _roar_fired:
		_snap("boss_roar.png")
		await get_tree().create_timer(0.4).timeout
		get_tree().quit()
		return
	# 1) 構圖中心 anchor＝怒吼觸發瞬間鎖死的怒吼點（_on_roar_spawn 記）。
	#    清場只搬嘍囉（BOSS 不動——它就在怒吼點，正是構圖主角）、
	#    摘碰撞層（挥刀判定會打飛釘住的玩家）
	var anchor := _roar_roar_at
	if boss3 != null:
		boss3.set_collision_mask_value(2, false)
		boss3.set_collision_mask_value(4, false)
		for m in get_tree().get_nodes_in_group("hostile_monster"):
			if m is Node3D and m != boss3:
				(m as Node3D).global_position = Vector3(500.0, 500.0, 500.0)
	# ★ 環「凍結」已在函式頭做（見上）。「撥環」踩過的坑（實測两轮）：
	# T-pose 撥環只活一幀——環的
	#    _process 下一幀就把 _life/scale/emit 覆寫回擴張曲線，截圖那刻環
	#    早已衝到 9 倍、18m 平面蓋滿全屏。正解＝截圖前直接關掉環的程序
	#    （process_mode=INHERIT，設父節點 off 會傳到環），環停在當前狀態，
	#    之後手動釘外觀就不會再被覆寫
	#    a. 環由 call_deferred 入樹、_process 入樹後才推進——截圖那刻
	#       環外观完全沒長出來。正解＝手動把環「撥」到擴張中段
	#    b. 環 local position 在生成瞬間寫死＝BOSS 當時站位，而 AI 物理
	#       幀與本腳本執行順序不保證，BOSS 可能不在釘位 (0,0)。搬掛載
	#       父只是整體平移、環與 BOSS 的偏差還在。正解＝截圖前逐環
	#       釘 global_position 到 BOSS 腳邊。★ 尚未入樹的環不能設
	#       global_position（報錯），改設 position＋記 pending 偏移，
	#       入樹後 deferred add_child 不改 position，正好生效
	_roar_nail = Vector3.ONE
	var boss_stand := anchor
	if boss3 != null and boss3.is_inside_tree():
		boss_stand = Vector3(boss3.global_position.x, 0.0, boss3.global_position.z)
	var ring_item: Script = load("res://scripts/fx/RingFxItem.gd")
	for rg in _roar_rings:
		if is_instance_valid(rg) and rg.get_script() == ring_item:
			# ★ iter-17：狀態機已等環自然老化到 _life≈0.28（t≈0.4，
			# scale≈6.5），不再手動撥 _life/scale——撥動會和 next_pass
			# 疊層的 u_time 對時打架（疊層的擾動相位由 _life 驅動）。
			# 只釘位置＋發光能量
			# 環釘到 BOSS 腳邊。掛載父是本腳本（場景根、原點變換）
			# → local ≡ global。尚未入樹的環設 global_position 會報錯，
			# 用 is_inside_tree 分流
			if rg.is_inside_tree():
				rg.global_position = Vector3(boss_stand.x, rg.global_position.y, boss_stand.z)
			else:
				rg.position = Vector3(boss_stand.x, rg.position.y, boss_stand.z)
			var mi: Node = rg.get("_mesh")
			if mi != null:
				var mt := mi.material_override as StandardMaterial3D
				if mt != null:
					mt.emission_energy_multiplier = 1.1
	# 3) 截圖。★ 教訓（實測收斂）：
	#  · 環必須先 set_process(false) 凍結（函式頭），否則任何 await 期間
	#    _process 都把環衝到 9 倍、18m 平面＋no_depth_test 蓋滿全屏
	#  · 環是水平貼地環：環面法線 +Y，高機位俯視時斜視壓縮＋貼圖 alpha
	#    在黃沙地上對比弱。定格時機由狀態機等環自然老化到 t≈0.4
	#    （scale≈6.5、環帶半徑 2.2–2.9m，正好繞過 BOSS 模型兩側露在
	#    草地上）
	if _roar_cam != null and is_instance_valid(_roar_cam):
		var ctr0 := _roar_ring_center()
		_roar_cam.global_position = ctr0 + Vector3(0.0, 4.2, 6.5)
		_roar_cam.look_at(ctr0 + Vector3(0.0, 0.3, 0.0), Vector3.UP)
	# ★ 截前補渲染兩幀。踩過的坑（實測收斂）：
	#  · 不補：截圖狀態機在 _process 中段開截，backbuffer 還是「上一幀」
	#    ——環已凍結在正確外觀，但那幀可能早於環入樹渲染 → 有盤無環
	#  · 撥 _life 補：疊層 u_time 是 _process 唯一驅動者，撥 life 不撥
	#    u_time，擾動相位和環大小對不上 → 糊
	# 環已在函式頭 set_process(false) 凍結，await 不會讓環長跑；
	# 疊層 u_time 停在環凍結前的最後值，與環外觀同相位
	await get_tree().process_frame
	await get_tree().process_frame
	_snap("boss_roar.png")
	_roar_nail = Vector3.ZERO
	await get_tree().create_timer(0.4).timeout
	get_tree().quit()


## ── iter-38 四區巡拍＋任務／技能／BOSS 特寫狀態機 ──────────────────
## 步驟表（rs_step）：
##  1..5  區巡拍：換區→借位到原點→釘機→截圖（含 HUD 區域名）→還原
##  6     派工對話截圖（outskirts 衛兵队长，Q1 AVAILABLE）
##  7     交付對話截圖（Q3 COMPLETE，選項含獎勵文案）
##  8     HUD 任務追蹤截圖（2 條 ACTIVE）
##  9     技能冷卻截圖（fireball 冷卻條）
##  10    BOSS 構圖截圖（高地的 BOSS 借位到平原）
## 全部操作走正牌 API（switch_to_start／QuestSystem／DialogueSystem／
## try_cast），不碰帳務核心；對話開啟會暫停樹——截圖靠同步釘格後抓幀，
## 樹暫停不影響截圖
func _region_tick() -> void:
	# ★ 背包步暫存（run45-47 三輪踩雷的最後保險，見 _rs_inventory）：
	# 旗標期間每幀在 boost 之前把 PauseMenu 釘 ALWAYS。實測踩雷：步內只設
	# 一次 ALWAYS，pump 每幀的 _rs_boost_light/_rs_boost_region_we 之後
	# 面板就不見——這裡排在 _region_tick 頭，是每幀最先執行的地方
	if _rs_inv_layer_fix:
		var _pmx := get_tree().current_scene.find_child("PauseMenu", true, false) \
			if get_tree().current_scene != null else null
		if _pmx != null:
			_pmx.process_mode = Node.PROCESS_MODE_ALWAYS
	match _rs_step:
		1:
			# BOSS 恆在 arena（WorldDirector.boss_region 契約）：步 1 就在 arena 拍
			_rs_boss_arena()
		2:
			_rs_start_region(&"arena", "region-1-arena.png")
		3:
			_rs_start_region(&"outskirts", "region-2-outskirts.png")
		4:
			_rs_start_region(&"catacomb", "region-3-catacomb.png")
		5:
			_rs_start_region(&"highlands", "region-4-highlands.png")
		6:
			_rs_dialog_accept()
		7:
			_rs_dialog_turnin()
		8:
			_rs_quest_hud()
		9:
			_rs_skill_cooldown()
		10:
			_rs_inventory()
		11:
			# 收尾：等兩條佇列都清乾淨再關旗，否則退出時最後一張丟檔
			if _rs_region_pending == "" and _rs_snap_pending == "":
				_region_shot = false
		_:
			pass


## 區巡拍單步：先換區（非同步），等拼場後借位＋釘機，再下一幀截圖
## ★ 步內計時用渲染幀計數 _rs_tick（不用全域 _frames：它是跨步累積值，
## 第一步之後每一幀都「已過期」，實測踩雷整條巡拍飛完 0 截圖）
## 補光：場景 ambient 0.65 加上 mostly 點光，釘外圍大景機位拍到的多是
## 沒燈照的角落（實測 BOSS 步全黑）。巡拍期間把 ambient 拉高＋補一盞
## 方向光，讓所有區步都拍到明亮全景
func _rs_boost_light() -> void:
	var sc := get_tree().current_scene
	if sc == null:
		return
	# ★ 自建 WE 被區步收起來過（process DISABLED＋environment=null）→
	# 對話/HUD/背包步重進本函式時恢複它（environment 建新物件補回）
	if _rs_env_host != null and is_instance_valid(_rs_env_host):
		_rs_env_host.process_mode = Node.PROCESS_MODE_INHERIT
		if _rs_env_host.environment == null:
			var renv := Environment.new()
			renv.background_mode = 2  # BG_SKY
			var rsky := Sky.new()
			var rpsm := ProceduralSkyMaterial.new()
			rpsm.sky_top_color = Color(0.45, 0.5, 0.62)
			rpsm.sky_horizon_color = Color(0.72, 0.6, 0.48)
			rpsm.ground_bottom_color = Color(0.2, 0.16, 0.12)
			rpsm.ground_horizon_color = Color(0.72, 0.6, 0.48)
			rsky.sky_material = rpsm
			renv.sky = rsky
			renv.ambient_light_source = 2
			renv.ambient_light_color = Color(1.0, 0.95, 0.85)
			renv.ambient_light_energy = 3.0
			renv.tonemap_mode = 1
			_rs_env_host.environment = renv
	# ★ 首場 Main 根本沒有 WorldEnvironment（實測踩雷：find_children 掃
	# 整個 current_scene 都找不到，補光全部靜默失效）。另外換區重建時
	# Region 自帶的 WE 可能關在子樹裡，扫不到也改不到 → 不管有沒有掃到，
	# 一律自建一盞掛在 Main 直下（多個 WE 時 Godot 取渲染最近的，自建
	# 這份保證巡拍全程有光）
	var boosted := false
	for we in sc.find_children("WorldEnvironment", "", true, false):
		var we3 := we as WorldEnvironment
		if we3 != null and we3.environment != null:
			we3.environment.ambient_light_source = 2
			we3.environment.ambient_light_color = Color(0.85, 0.8, 0.7)
			we3.environment.ambient_light_energy = 1.6
			boosted = true
	if _rs_env_host == null or not is_instance_valid(_rs_env_host):
		_rs_env_host = WorldEnvironment.new()
		var env := Environment.new()
		# ★ 自建 WE 用 SKY（ProceduralSky 暖地平線）。實測踩兩輪：BG_COLOR
		# 深棕 0.12 在 REINHARD 下不發光，全圖均值被暗天空拉爆，boss-arena
		# 的自適應 backbuffer 提亮 ×4.6 把整張洗成灰白（iter-41 實測）
		env.background_mode = 2  # BG_SKY
		var sky := Sky.new()
		var psm := ProceduralSkyMaterial.new()
		psm.sky_top_color = Color(0.45, 0.5, 0.62)
		psm.sky_horizon_color = Color(0.72, 0.6, 0.48)
		psm.ground_bottom_color = Color(0.2, 0.16, 0.12)
		psm.ground_horizon_color = Color(0.72, 0.6, 0.48)
		sky.sky_material = psm
		env.sky = sky
		env.ambient_light_source = 2  # COLOR
		env.ambient_light_color = Color(1.0, 0.95, 0.85)
		env.ambient_light_energy = 3.0
		env.tonemap_mode = 1  # REINHARD（高 energy 下比 FILMIC 亮得多）
		# 注意：Godot 4.8 的 Environment 沒有 diffuse/specular_light_energy
		# （那是 WorldEnvironment 全局設定層級的屬性），寫進去每幀 SCRIPT
		# ERROR，把 pump 後面的存檔路徑全部打死（實測 run30 只存 1/9 張）
		_rs_env_host.environment = env
		# ★ 掛在相机父節點層級：WorldEnvironment 只影響其所在 World 的
		# 節點子樹，掛根下可能覆蓋不到 RegionHost 子樹（實測自建 WE
		# 仍不亮）。掛到場景裡第一個 Camera3D 的父節點旁最穩
		var cam := get_viewport().get_camera_3d()
		var host: Node = cam.get_parent() if cam != null else sc
		host.add_child(_rs_env_host)
	# 場景自己的 Sun（World.tscn 節點名 "Sun"）一并拉亮
	for sun in sc.find_children("", "DirectionalLight3D", true, false):
		var s := sun as DirectionalLight3D
		if s != null:
			s.light_energy = 1.8
			s.visible = true
	if _rs_sun == null or not is_instance_valid(_rs_sun):
		_rs_sun = DirectionalLight3D.new()
		sc.add_child(_rs_sun)
	_rs_sun.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	_rs_sun.light_energy = 1.6
	_rs_sun.visible = true
	# 巡拍補光點光（BOSS 特寫與區大景共用）
	if _rs_fill == null or not is_instance_valid(_rs_fill):
		_rs_fill = OmniLight3D.new()
		_rs_fill.omni_range = 30.0
		_rs_fill.omni_attenuation = 0.6
		_rs_fill.light_energy = 3.0
		sc.add_child(_rs_fill)
	_rs_fill.global_position = Vector3(4.0, 9.0, 8.0)
	# ★ 巡拍關霧（iter-41 實測踩雷：大景機位退 22m，Region.tscn 自帶
	# fog_density 0.015 把 90m 見方的區洗成灰白，四張區圖全糊）。
	# 場景自己的 WE 環境是 .tres 共用資源，就地關霧；自建那份本就沒開霧
	_rs_fog_off()

func _rs_fog_off() -> void:
	var sc := get_tree().current_scene
	if sc == null:
		return
	for we in sc.find_children("WorldEnvironment", "", true, false):
		var we3 := we as WorldEnvironment
		if we3 != null and we3.environment != null and we3.environment.fog_enabled:
			we3.environment.fog_enabled = false


## 把目前區場景（含借位進來的 Region WE）全部直接拉亮＋關霧：同一 World
## 多個 WorldEnvironment 只取離相機最近者，自建 boost WE 未必贏（iter-41
## 實測區圖洗白）。直接改區自帶 WE 的環境是最後一道保險
func _rs_boost_region_we() -> void:
	var sc := get_tree().current_scene
	if sc == null:
		return
	for we in sc.find_children("WorldEnvironment", "", true, false):
		var we3 := we as WorldEnvironment
		if we3 == null or we3.environment == null:
			continue
		we3.environment.fog_enabled = false
		we3.environment.ambient_light_source = 2
		we3.environment.ambient_light_color = Color(1.0, 0.95, 0.85)
		we3.environment.ambient_light_energy = 2.2
		we3.environment.tonemap_mode = 1


## 區大景步專用：保留場景原色調（FILMIC＋ProceduralSky），只做溫和提亮
## （ambient 0.65→1.1、太陽→1.7、關霧），並把自建 boost WE 收起來——
## iter-41 實測自建 WE（REINHARD＋ambient 3.0）贏了離相機最近者，四張
## 區圖全被沖成灰白
func _rs_region_we_natural() -> void:
	if _rs_env_host != null and is_instance_valid(_rs_env_host):
		# ★ WorldEnvironment 沒有 visible 屬性（實測每幀 SCRIPT ERROR）→
		# process_mode=DISABLED 讓它整顆停擺；environment=null 再把環境
		# 效果交還區自帶 WE（多個 WE 取離相機最近者，null 的那顆不影響）
		_rs_env_host.process_mode = Node.PROCESS_MODE_DISABLED
		_rs_env_host.environment = null
	var sc := get_tree().current_scene
	if sc == null:
		return
	for we in sc.find_children("WorldEnvironment", "", true, false):
		var we3 := we as WorldEnvironment
		if we3 == null or we3.environment == null:
			continue
		we3.environment.fog_enabled = false
		we3.environment.ambient_light_energy = 1.1
	for sun in sc.find_children("", "DirectionalLight3D", true, false):
		var s := sun as DirectionalLight3D
		if s != null:
			s.light_energy = 1.7
			s.visible = true

func _rs_start_region(rid: StringName, file: String) -> void:
	if _rs_step_stage == 0:
		var dir := _rs_director()
		if dir == null:
			# 場景未就緒：等（不推進！飛步會把整條巡拍 0 截圖飛完）
			return
		_rs_region_we_natural()
		if String(dir.get("current_id")) != String(rid):
			# 尚未換場：發換場指令，下一幀重進本步。★ 冪等守衛：
			# switch_to_start 是 await 協程且非同步旗標，重複呼叫會互搶
			if not _rs_switch_sent:
				_rs_switch_sent = true
				dir.call("switch_to_start", rid)
			return
		_rs_switch_sent = false
		if _rs_snap_pending != "" or _rs_region_pending != "":
			# ★ 上一張還卡在 pump（例如步 1 的 BOSS 圖被對話 paused 拖住），
			# 原地等，不覆寫 _rs_file。實測踩雷：region-4 的檔名被步 6 的
			# open_dialogue（paused）搶先寫進 pending，本區永遠拍不到
			return
		_rs_file = file
		_rs_wait = 90
		_rs_tick = 0
		_rs_step_stage = 1
		return
		# 拼場完成：借位到原點（RegionBuilder 以原點為中心，原點外是虚空）
	_rs_tick += 1
	if _rs_step_stage == 1:
		# ★ 等待期只做低階補光（太陽光＋關霧），不碰 WE、不建自建 WE：
		# boost 的自建 WE 一旦進樹就贏「離相機最近」，把區圖全部洗灰
		# （iter-41 實測）。自建 WE 只給對話/HUD/背包步用
		_rs_region_we_natural()
		if _rs_tick < 90:
			return
		var dir := _rs_director()
		if dir == null:
			return
		_rs_shift = Vector3.ZERO - dir.call("entry_point_for", StringName(_rs_file_region()))
		dir.call("debug_shift_region", _rs_shift)
		# ★ 區步直改場景燈（釘機前做一次，pump 等待期不再碰 WE）：自建
		# boost WE 在多個 WE 同 World 下會贏「離相機最近」，iter-41 實測把
		# 四張區圖沖成灰白。區步一律把區自帶 WE 拉到正常曝光＋收掉自建 WE
		_rs_region_we_natural()
		# 大景機位（借位後區中心≈原點）。區約 90m 見方：y=34、後退 62m、
		# 俯角約 29°拍全區俯瞰（iter-41 實測 y=10/退 22m 只拍到半張區）
		# ★ 玩家落點由 pump 的 region 佇列分支每幀釘回注視中心附近
		_rs_nail_cam(Vector3(0.0, 34.0, 62.0), Vector3(0.0, 0.0, -2.0))
		_rs_tick = 0
		_rs_step_stage = 2
		return
	# 借位＋釘機已穩定：渲染幀截圖
	if _rs_tick >= 25:
		# ★ 排隊改用专属暫存 _rs_region_pending，不再直接寫 _rs_snap_pending。
		# 實測連踩 4 輪的競態：本步 queue 完 region-4 就推進到步 6，對話步
		# stage0 在同一个 _region_tick 內跑 open_dialogue（paused）後又用
		# dialog-accept.png 覆寫 pending——region-4 名子被蓋掉，高地上面
		# 的機位也再沒人釘（步 6 之後 pump 釘的是 dialog 機位）
		if _rs_snap_pending != "" or _rs_region_pending != "":
			_rs_renail()
			return
		# ★ 區圖用「場景燈直改」而非自建 boost WE：iter-41 實測自建 WE
		# （REINHARD＋SKY＋ambient 3.0）在同 World 多個 WE 下贏了離相機
		# 最近者，把四張區圖＋BOSS 圖全部沖成灰白。改直接把區自帶 WE 拉到
		# 正常曝光（FILMIC 原色調、ambient 0.65→1.1、太陽 1.15→1.6、關霧），
		# 自建 boost WE 對區步不再掛出（留給對話/HUD/背包步的低角度近拍）
		_rs_region_we_natural()
		_rs_region_pending = _rs_file
		_rs_step += 1
		_rs_step_stage = 0
		print("[rs] snap queued: ", _rs_file)


func _rs_step_stage_next() -> void:
	_rs_step += 1
	_rs_step_stage = 0


func _rs_quit_guard() -> void:
	# 保命閘：巡拍是逐幀同步狀態機、零 await，任何一步卡住就是無限 run。
	# 正常 9 步在 ~5k 幀內跑完；12k 幀（實測約 7 分鐘）仍未到收尾步 10
	# → 強制收尾退出，已存的圖照留
	if _frames > 12000:
		push_warning("[rs] quit-guard fired at frame %d, step %d" % [_frames, _rs_step])
		_region_shot = false
		get_tree().quit()


func _rs_director() -> Node:
	var sc := get_tree().current_scene
	if sc == null:
		return null
	return sc.get_node_or_null("WorldDirector")


func _rs_file_region() -> String:
	# 由檔名反推區 id（region-3-catacomb.png → catacomb）
	var parts := _rs_file.trim_suffix(".png").split("-")
	if parts.size() >= 3:
		return parts[2]
	return "arena"


var _rs_nailed := false
var _rs_nail_pos := Vector3.ZERO
var _rs_nail_look := Vector3.ZERO
var _rs_shift := Vector3.ZERO


func _rs_renail() -> void:
	var dir := _rs_director()
	if dir != null:
		dir.call("debug_shift_region", _rs_shift)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var rig: Node = cam.get_parent()
	if rig != null and String(rig.name) == "CameraRig":
		rig.remove_child(cam)
		get_tree().current_scene.add_child(cam)
	cam.global_position = _rs_nail_pos
	cam.look_at(_rs_nail_look, Vector3.UP)
	# 跟隨機位補光：機位釘到哪、光就跟到哪。環境光線路實測進不了
	# Menu 背景階段的 Main 場景，這條是唯一可靠的路
	if _rs_fill != null and is_instance_valid(_rs_fill):
		_rs_fill.global_position = _rs_nail_pos + Vector3(0.0, -1.0, 0.0)


func _rs_nail_cam(pos: Vector3, look: Vector3) -> void:
	_rs_nailed = true
	_rs_nail_pos = pos
	_rs_nail_look = look
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	# 關跟鏡：CameraRig 見相機不是自己孩子會停（同 _roar 的路數）
	var rig: Node = cam.get_parent()
	if rig != null and String(rig.name) == "CameraRig":
		rig.remove_child(cam)
		get_tree().current_scene.add_child(cam)
	cam.near = 0.05
	cam.global_position = pos
	cam.look_at(look, Vector3.UP)
	_rs_cam = cam


var _rs_step_stage := 0
var _rs_file := ""
var _rs_cam: Camera3D = null
## 暫存安全的延遲截圖：對話開啟時 get_tree().paused=true，_snap 協程 await
## process_frame 永不觸發（實測卡死巡拍）。改由 _process 每幀手動渲染＋存檔
var _rs_snap_pending := ""
var _rs_snap_after := 0
## 區大景步（2-5）的專屬排隊暫存：與對話/HUD 步共用的 _rs_snap_pending 隔開，
## 消除「步 5 queue 完、同幀步 6 open_dialogue 覆寫檔名」的競態（實測連踩
## 4 輪 region-4 獨缺）。pump 優先清這一支
var _rs_region_pending := ""
var _rs_sun: DirectionalLight3D = null
var _rs_boss_light: OmniLight3D = null
var _rs_fill: OmniLight3D = null
var _rs_env_host: WorldEnvironment = null
var _rs_snap_warned := false
var _rs_snap_beat := 0
var _rs_win_fix := 0


## 巡拍專用同步截圖泵（在 _region_tick 之後每幀呼叫）
func _rs_snap_pump() -> void:
	# ★ 區大景專屬佇列優先（步 2-5 用 _rs_region_pending）。它的機位是
	# 該區大景——佇列清掉之前，任何步都不准改機位/借位，所以先擋掉後面的
	# 每幀重釘，避免 dialog/hud 步的釘機把 region-4 的機位蓋掉
	if _rs_region_pending != "":
		# ★ 區大景專屬佇列（步 2-5）一律「場景燈直改」：自建 boost WE 一進
		# 樹就贏「離相機最近」，把區圖全洗灰（iter-41 實測）。
		# BOSS 特寫走通用 snap 佇列，不在這裡
		_rs_region_we_natural()
		# ★ 每幀把玩家釘回注視中心：CameraRig/物理隨時可能搬人，大景拍
		# 出去就是貼臉殘影（iter-41 實測 region-3/4 大頭擋圖）
		var ply := get_tree().get_first_node_in_group("player") as Node3D
		if ply != null:
			ply.global_position = Vector3(0.0, 0.1, 4.0)
			if ply is CharacterBody3D:
				(ply as CharacterBody3D).velocity = Vector3.ZERO
		if _rs_nailed:
			_rs_renail()
		if _save_backbuffer(_rs_region_pending):
			_rs_region_pending = ""
		return
	if _rs_snap_pending == "":
		# ★ 空轉時把失敗旗回復，下張能再警告一次
		_rs_snap_warned = false
		return
	_rs_snap_after -= 1
	# 等待期每幀重釘：CameraRig/物理隨時可能把機位與借位搬回去
	if _rs_nailed:
		_rs_renail()
	# ★ iter-40 收尾三踩雷（inventory 灰矇、region/dialog 隨 run 亮度漂移
	# 66↔122、boss raw=0 全黑）：boost 散在「場景就緒」分支，換區重建/Menu
	# 階段時序錯開就整步沒光。pump 是所有存檔的必經之路——存檔前幾幀一律
	# boost＋關霧＋region WE 直改，每張光照確定化。
	# ★ boss-arena 步排除：本步是 Menu 背景階段的 Main，boost 自建的
	# REINHARD＋ambient 3.0 WE 一掛進樹就把背景階段洗成純黑（run44 實測
	# raw=0.0000005——提亮 ×7 也救不了零值）。boss 步走「跟隨機位點光」
	# ＋存檔前 backbuffer 提亮的老路，場景環境一個不碰
	if _rs_snap_pending != "boss-arena.png":
		_rs_boost_light()
		_rs_boost_region_we()
	# ★ boss 步的跟隨機點光在 boost 分支被排除，而 _rs_fill 是 boost 建的
	# （巡拍第一步就是 boss 步，此時还没有 fill）→ 存檔佇列一排就補建一盏
	# 跟隨機（renail 每幀把光拖到機位後 1m，Menu 背景階段的唯一可靠光源）
	if _rs_snap_pending == "boss-arena.png" and (
			_rs_fill == null or not is_instance_valid(_rs_fill)):
		_rs_fill = OmniLight3D.new()
		_rs_fill.omni_range = 30.0
		_rs_fill.omni_attenuation = 0.6
		_rs_fill.light_energy = 3.0
		var sc := get_tree().current_scene
		if sc != null:
			sc.add_child(_rs_fill)
	_rs_fog_off()
	# ★ run54 diag 定位：步 4 的 _fix_rs_inv_panel 只跑 15 幀，存檔在 pump
	# 再 3 幀後——那幾幀排版若被洗（_refresh 重建子樹觸發），圖就又歪。
	# 存檔佇列期間每幀都釘，存檔幀一定是釘好的
	if _rs_snap_pending == "inventory.png" and _rs_inv_probe != null \
			and is_instance_valid(_rs_inv_probe):
		_fix_rs_inv_panel(_rs_inv_probe.get("_panel"),
			get_viewport().get_visible_rect().size)
	if _rs_snap_after > 0:
		return
	# 每 30 幀健康報（含被視窗尺寸卡住的現場狀態）——實測踩雷：pump
	# 每幀靜默死迴圈，只能靠猜。報到就看得見死因
	_rs_snap_beat += 1
	if _rs_snap_beat % 30 == 1:
		push_warning("[rs] snap beat: %s win=%s" % [
			_rs_snap_pending, str(get_window().size)])
	if _save_backbuffer(_rs_snap_pending):
		_rs_snap_pending = ""
	else:
		_rs_snap_after = 1
		if _rs_nailed:
			_rs_renail()


## 派工對話截圖：Q1 AVAILABLE → open_dialogue → 快進全文 → 截
func _rs_dialog_accept() -> void:
	var sc := get_tree().current_scene
	var ds := sc.get_node_or_null("WorldDirector/DialogueSystem") if sc != null else null
	var qs := get_node_or_null("/root/QuestSystem")
	if ds == null or qs == null:
		_rs_step += 1
		_rs_step_stage = 0
		return
	if _rs_step_stage == 0:
		var dir := _rs_director()
		if dir == null:
			return
		if String(dir.get("current_id")) != "outskirts":
			if not _rs_switch_sent:
				_rs_switch_sent = true
				dir.call("switch_to_start", &"outskirts")
			return
		_rs_switch_sent = false
		var def: Resource = load("res://resources/npcs/GuardAldic.tres")
		if not bool(qs.call("can_accept", "guard_watch")):
			_rs_step += 1
			_rs_step_stage = 0
			return
		# ★ 必須等區大景佇列清空再開對話：open_dialogue 會 get_tree().paused
		# ＋釘對話機位，若 region-4 還排在 _rs_region_pending，機位被搶、
		# 拍出來是 dialog 場景（實測 region-4 連踩 4 輪）
		if _rs_region_pending != "":
			return
		if not bool(ds.call("open_dialogue", def)):
			_rs_step += 1
			_rs_step_stage = 0
			return
		# ★ 對話開啟 get_tree().paused=true。巡拍函式不能用協程 await
		# process_frame（暫停下永不觸發→整條巡拍卡死，實測踩雷），改成
		# 「釘旗標＋逐幀狀態機」：本 autoload PROCESS_MODE_ALWAYS 照跑
		_rs_snap_pending = "dialog-accept.png"
		_rs_snap_after = 2
		_rs_tick = 0
		_rs_step_stage = 2
		return
	if _rs_step_stage == 1:
		_rs_tick += 1
		if _rs_tick < 6:
			return
		ds.set("_typed", 9999.0)
		ds.set("_typing", false)
		ds.call("_render_choices", true)
		_rs_nail_dialog_cam()
		_rs_snap_pending = "dialog-accept.png"
		_rs_snap_after = 2
		_rs_step_stage = 2
		return
	# stage 2：等截圖協程落地（_snap_pending 清空）再收尾
	if _rs_snap_pending == "":
		ds.call("close_dialogue")
		_rs_step += 1
		_rs_step_stage = 0


## 交付對話截圖：Q3（殺 6 隻）打 COMPLETE → 鐵匠對話含交付選項
func _rs_dialog_turnin() -> void:
	var sc := get_tree().current_scene
	var ds := sc.get_node_or_null("WorldDirector/DialogueSystem") if sc != null else null
	var qs := get_node_or_null("/root/QuestSystem")
	if ds == null or qs == null:
		_rs_step += 1
		_rs_step_stage = 0
		return
	if _rs_step_stage == 0:
		# 同 dialog_accept：等區大景佇列清空再碰對話（paused＋釘機互搶）
		if _rs_region_pending != "":
			return
		var st: Dictionary = qs.get("state")
		st["blacksmith_culling"] = {"stage": &"COMPLETE", "progress": 6, "turn_ins": 0}
		var def: Resource = load("res://resources/npcs/BlacksmithBren.tres")
		if not bool(ds.call("open_dialogue", def)):
			_rs_step += 1
			_rs_step_stage = 0
			return
		_rs_snap_pending = "dialog-turnin.png"
		_rs_snap_after = 2
		_rs_tick = 0
		_rs_step_stage = 2
		return
	if _rs_step_stage == 1:
		_rs_tick += 1
		if _rs_tick < 6:
			return
		ds.set("_typed", 9999.0)
		ds.set("_typing", false)
		ds.call("_render_choices", true)
		_rs_nail_dialog_cam()
		_rs_snap_pending = "dialog-turnin.png"
		_rs_snap_after = 2
		_rs_step_stage = 2
		return
	if _rs_snap_pending == "":
		ds.call("close_dialogue")
		_rs_step += 1
		_rs_step_stage = 0


## 背包截圖（iter-41 官網 v0.3.0）：鎖 arena → 開背包（set_paused 對話同款）→
## 塞展示裝備（含已裝備件，比對差值有漲有跌）→ 選中未穿件 → 釘機截圖
func _rs_inventory() -> void:
	if _rs_step_stage == 0:
		var dir := _rs_director()
		if dir == null:
			return
		if String(dir.get("current_id")) != "arena":
			if not _rs_switch_sent:
				_rs_switch_sent = true
				dir.call("switch_to_start", &"arena")
			return
		_rs_switch_sent = false
		# 等區大景佇列清空（同對話步教訓：paused＋釘機互搶）
		if _rs_region_pending != "" or _rs_snap_pending != "":
			return
		_rs_tick = 0
		_rs_step_stage = 3
		return
	if _rs_step_stage == 3:
		# 拼場等待（同 quest-hud 步教訓：60 幀）
		_rs_tick += 1
		_rs_boost_light()
		if _rs_tick < 60:
			return
		_rs_step_stage = 1
		return
	if _rs_step_stage == 1:
		var inv := get_node_or_null("/root/InventorySystem")
		var pm := get_tree().current_scene.find_child("PauseMenu", true, false) \
			if get_tree().current_scene != null else null
		if inv == null or pm == null:
			_rs_step += 1
			_rs_step_stage = 0
			return
		var panel: Node = pm.get("inv_panel")
		if panel == null:
			_rs_step += 1
			_rs_step_stage = 0
			return
		# 展示裝備（資料層正牌路徑，非偷寫）。
		# ★ run45/46/47 三輪目視踩雷（存出來都沒面板）根因：inv_panel 是
		# PauseMenu（CanvasLayer process_mode=WHEN_PAUSED）的子 Control——
		# Godot 的 WHEN_PAUSED 是「只在 tree.paused 時才處理」，巡拍全程
		# MENU 態、樹不暫停 → 整個 PauseMenu 層連 1 像素都不渲染。HUD 步
		# 入鏡是因為 HUD.gd 自設 PROCESS_MODE_ALWAYS。本步不能借
		# set_paused(true)（pump 釘機佇列在暫停下卡死——iter-41 踩雷）。
		# 正解：截圖期把整個 PauseMenu 層臨時 ALWAYS（面板 MENU 態零副作用：
		# open_panel 的 set_paused 被 GameManager 閘擋成 no-op；巡拍不送
		# 輸入事件，_unhandled_input 收不到），收尾步改回 WHEN_PAUSED
		var dlg0 := get_tree().root.find_child("DialogueSystem", true, false)
		if dlg0 != null and bool(dlg0.call("is_open")):
			dlg0.call("close_dialogue")
		pm.process_mode = Node.PROCESS_MODE_ALWAYS
		for id in ["sword_bronze", "blade_warlord", "sword_knight", "plate_crypt", "amulet_saint"]:
			inv.call("add_item", id)
		inv.call("equip", "sword_bronze")
		inv.call("add_gold", 128)
		panel.call("open_panel")
		if not bool(panel.call("is_open")):
			_rs_step += 1
			_rs_step_stage = 0
			return
		# ★ run45-54 七輪踩雷最終根因（diag 實測 pos=(230,133) 已是**正牌
		# PauseMenu 面板**的正確置中）：真正入鏡的是 PauseMenu 那份正牌面板，
		# HUD 掛的 RsInvPanel 從頭到尾被它蓋住——之前全部力气釘錯物件！
		# 正解：關掉 PauseMenu 那份（visible=false），只留 HUD 版入鏡
		panel.visible = false
		# 選中未穿件 → 詳情＋比對（漲綠跌紅）顯示
		panel.set("_selected", "blade_warlord")
		panel.call("_refresh")
		# ★ run45-48 四輪踩雷定論：pause 系面板（PauseMenu 的 inv_panel）
		# 在巡拍 MENU 態下想盡辦法都不入鏡（WHEN_PAUSED 不渲染；改 ALWAYS
		# ＋等 15 幀照樣沒有）。HUD 是唯一證明每幀入鏡的 UI（任務追蹤/
		# 冷卻字都在）→ 正解：巡拍专用把同一份 InventoryPanel.gd 直接掛進
		# HUD（always 層），跟遊戲面板同源同樣式。截圖只拍這張；PauseMenu
		# 那份從不打開、收尾照關，遊戲態零影響
		var hud_n := get_tree().current_scene.find_child("HUD", true, false) \
			if get_tree().current_scene != null else null
		if hud_n is CanvasLayer:
			var dup = load("res://scripts/ui/InventoryPanel.gd").new()
			dup.name = "RsInvPanel"
			# ★ run49/50 收工定案：HUD 版面板入鏡但偏左上 1/4，根因在
			# InventoryPanel._build_ui 外層 root Control 掛進 CanvasLayer
			# 時沒錨定全屏，內層 CENTER 錨落在小畫布中心。不改遊戲檔，
			# ready 時把它的 root（自動命名的 Control 子節點）直接釘全 rect
			dup.ready.connect(_on_rs_inv_ready.bind(dup), CONNECT_ONE_SHOT)
			hud_n.add_child(dup)
			_rs_inv_probe = dup
		_rs_inv_layer_fix = true
		_rs_tick = 0
		_rs_step_stage = 4
		return
	if _rs_step_stage == 4:
		# 面板已開：等渲染器收編 15 幀＋每幀 boost，然後排佇列
		_rs_tick += 1
		_rs_boost_light()
		_rs_boost_region_we()
		if _rs_tick == 1 and _rs_inv_probe != null and is_instance_valid(_rs_inv_probe):
			# HUD 版面板：同樣的展示資料開一次（_ready 已自接 InventorySystem
			# 訊號，資料是全場 autoload，直接 open＋選中）
			_rs_inv_probe.call("open_panel")
			_rs_inv_probe.set("_selected", "blade_warlord")
			_rs_inv_probe.call("_refresh")
		if _rs_inv_probe != null and is_instance_valid(_rs_inv_probe):
			# ★ run49-53 五輪踩雷定案：不掃樹猜尺寸了——_panel 就是腳本成員，
			# 直接拿。ready 當幀 size 未生效、open 之後排版又重算——每幀釘、
			# 排佇列前再釘，存檔幀一定對（見 _place_rs_inv_panel 的錨點根因）
			_fix_rs_inv_panel(_rs_inv_probe.get("_panel"), get_viewport().get_visible_rect().size)
		if _rs_tick < 15:
			return
		# 面板是全屏 Control，背景機位低角度英雄構圖即可（同對話步）
		_rs_nail_cam(Vector3(2.5, 2.6, 8.0), Vector3(0.0, 1.3, 0.0))
		_rs_snap_pending = "inventory.png"
		_rs_snap_after = 3
		_rs_step_stage = 2
		return
	if _rs_snap_pending == "":
		_rs_inv_layer_fix = false
		# 拆掉巡拍专用的 HUD 版面板
		if _rs_inv_probe != null and is_instance_valid(_rs_inv_probe):
			_rs_inv_probe.free()
		_rs_inv_probe = null
		var inv2 := get_node_or_null("/root/InventorySystem")
		if inv2 != null:
			inv2.call("unequip", &"weapon")
			for id in ["sword_bronze", "blade_warlord", "sword_knight", "plate_crypt", "amulet_saint"]:
				inv2.call("discard", id)
		# 關面板：正牌 close_panel 只在真正暫停過才解暫停；本步從不暫停，
		# 直接 hide 面板＋清丟棄確認態即可（借 PLAYING 態呼叫 close 會
		# 讓 GameManager 誤進 PLAYING，放 AI 咬人——iter-41 踩雷路徑）
		var pm2 := get_tree().current_scene.find_child("PauseMenu", true, false) \
			if get_tree().current_scene != null else null
		var panel2 := pm2.get("inv_panel") as Control if pm2 != null else null
		if panel2 != null:
			panel2.visible = false
		if pm2 != null:
			# 截圖期的 ALWAYS 臨時態改回正常（見 open 段的 run45/46 根因）
			pm2.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
		_rs_step += 1
		_rs_step_stage = 0


## run49 目視踩雷（面板偏左上、只有 1/4 張）根因：InventoryPanel 的
## 全屏錨定靠 PRESET_FULL_RECT，但 HUD 是 CanvasLayer，掛進去的 Control
## 預設不錨定全屏，_panel 的 CENTER 錨就落在畫布左上 1/4。ready 時
## （掛入瞬間）把面板本身釘到視窗正中——inner Panel 用 CENTER 錨＋
## 手動 position，外層 Control 必須先有正確尺寸
func _on_rs_inv_ready(_dup: Node) -> void:
	# ★ run54 diag 定根因：InventoryPanel 本身就是 Control，掛 CanvasLayer
	# 時自身 size 停在 minimum；_build_ui 的 root（PRESET_FULL_RECT）是它的
	# 子節點，跟隨父尺寸一起縮在左上。之前把 rect 釘錯對象（掃 dup 子節點
	# = 釘 root，但 root 的父 dup 自己沒全 rect）。正解：ready 時把 dup
	# （= self 的實參 dup，本函式在 ScreenshotMode 上跑，用參數）釘全 rect，
	# root 的 FULL_RECT 錨自動吃滿
	var vp_sz := get_viewport().get_visible_rect().size
	var dup_c := _dup as Control
	if dup_c == null:
		return
	dup_c.set_anchors_preset(Control.PRESET_FULL_RECT)
	dup_c.position = Vector2.ZERO
	dup_c.size = vp_sz
	dup_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# root（FULL_RECT 錨）隨之全 rect
	for kid in dup_c.get_children():
		if kid is Control:
			var r := kid as Control
			r.set_anchors_preset(Control.PRESET_FULL_RECT)
			r.offset_left = 0.0
			r.offset_top = 0.0
			r.offset_right = 0.0
			r.offset_bottom = 0.0
			break
	# 內層 _panel 改每幀 _fix_rs_inv_panel（見步 4）


## ★ run49-53 五輪踩雷定案：InventoryPanel 外層 root（掛 CanvasLayer 時
## 尺寸停在 minimum）＋內層 _panel（PRESET_CENTER 錨點根本不是 0.5、
## 手工 position 被排版洗回）→ 巡拍期把 root 釘全 rect、_panel 一次寫齊
## 錨點 (0.5,0.5)＋offset ±sz/2，面板穩在視窗正中
func _fix_rs_inv_panel(panel: Control, vp_sz: Vector2) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	var sz := panel.custom_minimum_size
	if sz.x < 100.0:
		sz = panel.size
	panel.set_anchors_preset(Control.PRESET_CENTER, false)
	panel.set_anchor(SIDE_LEFT, 0.5)
	panel.set_anchor(SIDE_TOP, 0.5)
	panel.set_anchor(SIDE_RIGHT, 0.5)
	panel.set_anchor(SIDE_BOTTOM, 0.5)
	panel.offset_left = -sz.x * 0.5
	panel.offset_top = -sz.y * 0.5
	panel.offset_right = sz.x * 0.5
	panel.offset_bottom = sz.y * 0.5


func _rs_nail_dialog_cam() -> void:
	# 對話面板是全屏 CanvasLayer，背景給一個低角度英雄構圖即可
	_rs_nail_cam(Vector3(2.5, 2.2, 7.0), Vector3(0.0, 1.3, 0.0))


## HUD 任務追蹤截圖：2 條 ACTIVE（Q1 接了不交＋Q4 直接點火）
func _rs_quest_hud() -> void:
	if _rs_step_stage == 0:
		# ★ 先鎖 arena 區（同 skill-cooldown 步的踩雷）：本步排在對話/交付
		# 之後，場景已不在 arena——run35 實測機位釘在虚空拍出一張糊圖。
		# 換區要等非同步拼場完成才釘機
		var dir := _rs_director()
		if dir == null:
			return
		if String(dir.get("current_id")) != "arena":
			if not _rs_switch_sent:
				_rs_switch_sent = true
				dir.call("switch_to_start", &"arena")
			return
		_rs_switch_sent = false
		_rs_tick = 0
		_rs_step_stage = 3
		return
	if _rs_step_stage == 3:
		# 拼場等待：等 60 幀（同 skill-cooldown 步教訓）
		_rs_tick += 1
		_rs_boost_light()
		if _rs_tick < 60:
			return
		_rs_step_stage = 1
		return
	if _rs_step_stage == 1:
		var qs := get_node_or_null("/root/QuestSystem")
		if qs != null:
			var st: Dictionary = qs.get("state")
			st["guard_watch"] = {"stage": &"ACTIVE", "progress": 1, "turn_ins": 0}
			st["orphan_heirloom"] = {"stage": &"ACTIVE", "progress": 1, "turn_ins": 0}
		# ★ run40 目視：本步是 arena（換區後），(0,4.5,15) 拍出去大半是天空。
		# run41 教訓：renail 每幀把玩家押到 (0,-80,0)，機位若釘在玩家正東
		# +z 軸上，玩家後背整條擋畫面正中——機位偏東 6m 錯開中軸，
		# 俯角壓向王座（同 boss 步 y6.5/z-10.5 的構圖比例）
		_rs_boost_light()
		_rs_nail_cam(Vector3(6.0, 5.0, 10.0), Vector3(0.0, 1.6, 0.0))
		_rs_snap_pending = "hud-quests.png"
		_rs_snap_after = 3
		_rs_step_stage = 2
		return
	if _rs_snap_pending == "":
		_rs_step += 1
		_rs_step_stage = 0


## 技能冷卻截圖：放 fireball 後截 CD 條（try_cast 正牌路徑）
func _rs_skill_cooldown() -> void:
	if _rs_step_stage == 0:
		# ★ 先鎖 arena 區：實測踩雷——本步排在最後，前面走完對話/交付步
		# 後場景已不在 arena，機位釘在原點對面拍出去是虚空（全黑）
		var dir := _rs_director()
		if dir == null:
			return
		if String(dir.get("current_id")) != "arena":
			if not _rs_switch_sent:
				_rs_switch_sent = true
				dir.call("switch_to_start", &"arena")
			return
		_rs_switch_sent = false
		_rs_boost_light()
		# 換區拼場要等：等 60 幀再釘機截圖（實測踩雷：同幀釘機拍進拼場中）
		_rs_tick = 0
		_rs_step_stage = 1
		return
	if _rs_step_stage == 1:
		_rs_tick += 1
		_rs_boost_light()
		if _rs_tick < 60:
			return
		var pl := get_tree().current_scene.get_node_or_null("Player") as Node3D \
			if get_tree().current_scene != null else null
		if pl != null:
			var ab: Resource = null
			# ★ abilities 是 Array[AbilityData] 型別數組，get() 取不到物件時回
			# Nil，賦給 typed Array 每幀 SCRIPT ERROR（實測踩雷：死循環在步 9，
			# run31 卡 4 分鐘 0 張 skill-cooldown）。改成 get_value + 型別防呆
			var abils: Variant = pl.get("abilities")
			if typeof(abils) == TYPE_ARRAY and (abils as Array).size() > 0:
				ab = (abils as Array)[0] as Resource
			if ab != null:
				pl.set("mana", 10000.0)
				pl.set("cooldowns", {})
				pl.call("try_cast", ab)
		_rs_nail_cam(Vector3(0.0, 2.4, 6.0), Vector3(0.0, 1.3, 0.0))
		_rs_snap_pending = "skill-cooldown.png"
		_rs_snap_after = 3
		_rs_step_stage = 2
		return
	if _rs_snap_pending == "":
		_rs_step += 1
		_rs_step_stage = 0


## BOSS 構圖：arena 決戰區本局的 BoneWarlord 釘場拍特寫（BOSS 恆在 arena，
## 見 WorldDirector.boss_region 契約）。同 slam 截圖的路數：凍結物理＋
## 只搬渲染根 ModelHost，玩家釘在對面構圖位
func _rs_boss_arena() -> void:
	if _rs_step_stage == 0:
		_rs_file = "boss-arena.png"
		_rs_tick = 0
		_rs_step_stage = 1
		return
	_rs_tick += 1
	# ★ 玩家血每幀釘高：巡拍是 MENU 態但 AI 照打，玩家三秒暴死→結算面板
	# 蓋住整張 BOSS 特寫（實測全黑）
	var pl := get_tree().current_scene.get_node_or_null("Player") as Node3D \
		if get_tree().current_scene != null else null
	if pl != null:
		pl.set("hp", 1.0e9)
		pl.global_position = Vector3(1.2, 0.1, 7.0)
	var boss: Node = get_tree().get_first_node_in_group("boss_warlord")
	if boss != null and boss is Node3D:
		var b := boss as Node3D
		if _rs_tick == 10:
			# 一次性：關 BOSS AI（set_physics_process 關 MonsterAI）
			b.set_physics_process(false)
		# 每幀釘回場心＋渲染根擺位（物理/動畫隨時搬）
		b.global_position = Vector3(0.0, 0.0, 0.0)
		var mh: Node3D = b.get_node_or_null("ModelHost") as Node3D
		if mh != null:
			mh.global_position = Vector3(0.0, 0.0, 3.0)
			mh.rotation = Vector3.ZERO
	# 實測拍出來是後腦勺：ModelHost 原本 rotation.y=PI 才是面朝相機，
	# 归零等於把背轉向鏡頭——保持原旋轉（下方機位已在 -z 側雙重保險）
	# 實測踩五輪：本步是 Menu 背景階段的 Main——Region 的 Sun 與
	# WorldEnvironment 根本還沒進樹，環境光與補光全部靜默失效，
	# 拍出來就是背景階段的暗景（跟環境光 energy 調到 3.0 都沒關係）。
	# → 放棄補齊環境，直接把存檔前的 backbuffer 提亮（見 _save_backbuffer
	# 的 _rs_brighten 旗）。構圖保持看臉機位
	# ★ 機位繞到 BOSS 正面。實測踩四輪：後 17m 拍成後腦勺
	# （ModelHost rotation.y=PI → BOSS 面朝 +z 是背；相機改到 -z 側看臉）
	# ★ run34 教訓：(-2,3,-9) 離鏡頭最近的松樹擋住半張臉。改高機位
	# 俯角 34°：樹尖在畫面下緣、BOSS 與拱門完整入鏡
	_rs_nail_cam(Vector3(0.0, 6.5, -10.5), Vector3(0.0, 1.6, 1.5))
	if _rs_tick >= 35:
		# ★ 改走 region 專屬佇列。實測連踩兩輪全黑：本函式每幀釘機靠
		# stage>0 條件，queue 完 stage 歸零 → 等待期沒人釘機，
		# CameraRig/物理把相機搬走 → backbuffer 拍成 94% 黑
		# ★ 改用通用 snap 佇列：它每幀跑 _rs_renail()（釘機）＋存檔重試。
		# region 佇列與自建 WE 補光實測都進不了本局場景（boss 步是 Menu
		# 背景階段的 Main，WorldDirector 尚未建區，環境光節點根本不在
		# 掃得到的範圍）——放棄環境光路線，改用「跟隨機位點光」：光隨
		# 相機走，無論場景有沒有燈，BOSS 與前景一定被照亮
		_rs_snap_pending = _rs_file
		_rs_snap_after = 4
		_rs_step += 1
		_rs_step_stage = 0


func _snap(name_s: String) -> void:
	# ★ headless 的 --script 測試模式下 get_viewport() 可能回 null（dummy
	# 渲染），舊實測表現為 save_png on null 的 SCRIPT ERROR 但不致命。現在
	# 測試腳本依賴自己的 _process 跑到結尾（--quit-after 在 headless 實測
	# 不可靠），這裡若讓協程在 null 上崩掉，整個測試協程鏈會靜默死掉——
	# 實測 save_test 卡死到 5 分鐘工具逾時。防呆：null 直接放棄截圖返回
	await get_tree().physics_frame
	await get_tree().process_frame
	_save_backbuffer(name_s)


## 同步存 backbuffer（不 await——對話暫停下 process_frame 永不觸發，
## 巡拍狀態機逐幀路徑用這支）
func _save_backbuffer(name_s: String) -> bool:
	# ★ 回傳「是否真的寫檔」。巡拍 pump 靠這個決定清不清 pending：
	# 實測踩雷——region-4 那幀恰逢 _snap() 協程甦醒共用本函式、或視窗
	# 重設延後，pump 無條件清 pending 就把那張丟了（實測 8/9 張，獨缺
	# region-4）
	var w := get_window()
	if w != null and (absi(w.size.x - 1920) > 64 or absi(w.size.y - 1080) > 64):
		# 寬高各容 64px。實測踩雷：macOS 視窗釘不到精確 1080（停 1920×1018），
		# 無容差比對＋return → pump 死迴圈 0 存檔。真正的 1920×1080
		# 由存檔前的 img.resize 兜底
		w.size = Vector2i(1920, 1080)
		return false
	var vp := get_viewport()
	var img: Image = vp.get_texture().get_image() if vp != null else null
	if img == null:
		# 對話 paused 時渲染暫停，backbuffer 偶發 null：警告一次，讓 pump
		# 釘 1 重試（實測 region-4 獨缺＝null 幀無條件放棄）
		if not _rs_snap_warned:
			_rs_snap_warned = true
			push_warning("[rs] snap null backbuffer for " + name_s)
		return false
	# store 規格：實測視窗 resize 釘不住（Godot 依螢幕縮放蓋回 1809x1018）
	# → 存盤前把 backbuffer 縮放到精準 1920x1080（同 slam 存檔路徑教訓）
	if img.get_width() != 1920 or img.get_height() != 1080:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	# ★ BOSS 特寫提亮：本步在 Menu 背景階段的 Main（巡拍一開始就鎖死在
	# 這個場景，後面的區步只換 RegionHost 內容、不換場景），場景燈
	# 實測踩六輪全部救不亮 → 存檔前直接提亮 backbuffer
	if name_s == "boss-arena.png":
		# 自適應提亮 backbuffer。踩過十二輪：run43 只救 raw<25 的幀、
		# 上限 ×2.2 → raw 10.5 存出 mean 22 暗圖。定稿：一律線性抬到
		# raw≈70（線性保 std、對比留得住）、上限 ×7（raw 10→70）、
		# 下限 1.0（raw 已 ≥70 的原樣存，不會再洗白）
		var rect := img.get_used_rect()
		var raw_sum := 0.0
		var total := 0
		for y in rect.size.y:
			for x in rect.size.x:
				var c0 := img.get_pixel(rect.position.x + x, rect.position.y + y)
				raw_sum += 0.2126 * c0.r + 0.7152 * c0.g + 0.0722 * c0.b
				total += 1
		var raw := raw_sum / maxf(float(total), 1.0)
		print("[rs] boss-arena raw mean=", raw * 255.0)
		var scale := clampf((70.0 / 255.0) / maxf(raw, 0.008), 1.0, 7.0)
		print("[rs] boss-arena lift scale=", scale)
		for y in rect.size.y:
			for x in rect.size.x:
				var c := img.get_pixel(rect.position.x + x, rect.position.y + y)
				img.set_pixel(rect.position.x + x, rect.position.y + y,
					Color(minf(c.r * scale, 1.0), minf(c.g * scale, 1.0),
						minf(c.b * scale, 1.0), 1.0))
	var err := img.save_png(_dir.path_join(name_s))
	print("[rs] saved ", name_s, " err=", err)
	return err == OK
