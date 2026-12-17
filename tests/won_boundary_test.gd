extends Node
## iter-16 讀檔 WON 邊界驗證（以場景子節點執行，由 won_boundary_probe.gd
## 啟動——同 death_test 範式）：
## 邊界情境＝存檔瞬間怪物已全滅＋聖物已全收（打完沒等結算就存檔退出）。
## 讀檔重建後場上 0 怪 0 聖物，正常生成路徑不會再觸發任何勝利檢查——
## 玩家會卡在「任務 3/3 但不結算」的殭屍局。Main 的邊界讀檔路徑要：
## 1. 回填計數後補跑 check_victory_now → 同步判 WON（勝利不吞）
## 2. cancel_countdown 掐掉 4 秒倒數（剛讀好的局不會被踢回選單）
## 3. connect 之後補發 game_won → ResultPanel 正常顯示（UI 與正常勝利一致）

var _frames := 0
var _phase := 0
var _ok := true
var _log := ""
var _menu_seen := false
var _continue_sent := false
var _menu_switch_pending := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _gm() -> Node:
	return get_node_or_null("/root/GameManager")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_ok = false
		_log += " [FAIL] " + msg


func _process(_delta: float) -> void:
	_frames += 1
	var gm := _gm()
	if gm == null:
		return
	# 寬容上限防卡死（phase 3 的倒數靠 delta 幀走，wall timeout 兜底 90 秒；
	# 其他 phase 卡 4000 幀才算超時）
	if _phase < 3 and _frames > 4000:
		print("WONBOUND FAIL: timeout phase=", _phase, _log)
		get_tree().quit(1)
		return
	var main: Node = get_tree().current_scene

	# phase 0：等 Main 建好（怪 7、聖物 3）後「同幀原子操作」：殺光怪＋
	# 收光聖物＋存檔。
	# ★ 必須原子且立刻存檔：on_monster_died / on_relic_collected 每下都
	# 跑 _check_victory，最後一下同步判 WON 設 4 秒倒數；倒數結束
	# HUD._on_defeat_timeout 換場並 free 玩家節點，屆時再存檔會把 player
	# 寫成 Nil，存檔直接失敗（實測踩過）。真實玩家的邊界就是「最後一下
	# 之後、倒數結束之前存檔」，同幀做完整件事語意相同且不受幀率抖動影響
	# ★ 用狀態輪詢不用固定幀：headless DeltaTime 抖動讓 spawn 完成幀
	# 不可預測（實測：同一支固定 f=90 有時場邊齊有時永遠等不到）
	if _phase == 0:
		var sc0 := get_tree().current_scene
		if sc0 == null or String(sc0.name) != "Main":
			return
		var mons := get_tree().get_nodes_in_group("hostile_monster")
		var relics := get_tree().get_nodes_in_group("relic")
		var ss := sc0.get_node_or_null("SpawnSystem")
		var queued := 0
		if ss != null:
			for holder in ss.get("_backlog"):
				if holder != null and is_instance_valid(holder) and holder.get_child_count() > 0:
					queued += 1
		# ★ 只認「本局新生成」的怪（global 座標在戰場範圍）。實測踩坑：
		# 選單背景自帶一個完整 World 實例（ViewportContainer/Viewport/
		# WorldSpawn/World），它的 SpawnSystem 在選單 _ready 就把 7 怪
		# 3 聖物生成進全域群組；上一局換場倒數期間 current_scene 掛著
		# MainMenu 時，測試就誤抓選單背景的場邊提前開殺＋存檔，
		# 真正 Main 的場邊根本輪不到
		mons = mons.filter(func(m): return m.is_inside_tree() \
			and m.get_global_transform().origin.length() < 200.0)
		relics = relics.filter(func(r): return r.is_inside_tree() \
			and r.get_global_transform().origin.length() < 200.0)
		# ★ 必須等「場上 7 隻全部生成」再殺。實測踩兩坑：(a) 幀 90 時
		# SpawnSystem 只生成一部分，殺掉已生成的後剩下的繼續生成再死，
		# killed 衝超過 total，存檔不是乾淨邊界態；(b) 改用 alive>=7 又
		# 永遠等不到——怪一出生就被玩家/環境殺死，alive 從不到 7。
		# 正解：等 spawn 齊（mons==7）後用「重置計數→照真實死亡路徑殺光
		# 在场全部」把計數收斂成 total==killed，與玩家實際清場存檔同態
		if mons.size() + queued < 7 or gm.monsters_total < 7 or relics.size() < 3:
			if _frames >= 3000:
				print("WONBOUND FAIL: 場邊永遠湊不齊 mons=", mons.size(),
					" queued=", queued, " relics=", relics.size(),
					" total=", gm.monsters_total, " alive=", gm.monsters_alive)
				get_tree().quit(1)
			return
		# 同幀原子操作（見上）：照真實路徑收光聖物＋殺光全部怪，
		# 最後一下同步判 WON 也無妨——存檔就在同一幀緊接著完成，
		# 倒數 4 秒後才換場，來得及。killed 由 SaveSystem 用
		# total−alive 推，alive 歸零自然是 total
		for r in relics:
			(r as Node).remove_from_group("relic")
			gm.on_relic_collected("Relic")
		# ★ iter-35 多區化：區外帳（程序化區佈防 13 怪／9 聖物）是靜態額，
		# 場上無實體——殲滅額逐筆 take_offregion_kill；聖物未進場額要在
		# 收光場上聖物「之後」才認帳清零（順序倒了的話，上面 on_relic_collected
		# 觸發的 _check_victory 會看到 relics_left 仍 >0 而漏判 WON，
		# 存檔就不是邊界態——實測踩坑 relics 3 < 12）
		if ss != null:
			for _k in range(maxi(0, int(ss.call("offregion_expect")))):
				gm.call("take_offregion_kill")
		var off_relics_static: int = int(gm.get("relics_offregion"))
		gm.set("_offregion_relics_spawned", off_relics_static)
		# ★ 區外聖物「未進場額」被收走時，relics_collected 要同步計帳：
		# 遊戲內路徑是 RegionBuilder 佈防怪進場 note → 玩家實收 +1；
		# 測試直接吞帳則要手補計數，否则存檔 relics 只有場上 3 < 12，
		# 邊界態不成立（iter-35 實測踩坑）
		gm.set("relics_collected", int(gm.get("relics_collected")) + off_relics_static)
		# ★ 補跑勝利檢查：上面的區外認帳只改帳不走 _check_victory（那是
		# 遊戲內死亡/拾取路徑的職責）。測試在「收光場上聖物之後」才補帳，
		# 最後一下不再觸發判定——讀檔路徑同款入口 check_victory_now
		gm.call("check_victory_now")
		for m in mons:
			gm.on_monster_died(m)
		if ss != null:
			for holder in ss.get("_backlog"):
				if holder != null and is_instance_valid(holder) and holder.get_child_count() > 0:
					gm.on_monster_died(holder.get_child(0))
		# ★ 帳務收尾要在存檔「之前」：上面的 on_monster_died 讓玩家在打的
		# 殭屍路徑繼續污染 died、auto-battle 還在殺新生成的佇列怪——
		# _slain_total 漂離 total，存檔不是邊界態（實測 killed 15≠20）。
		# 錨定：died 清殭屍帳、slain 補齊到 total（＝存檔瞬間玩家確實打完）
		gm.set("monsters_alive_died", 0)
		var slain_now: int = int(gm.call("_slain_total"))
		var total_now: int = int(gm.get("monsters_total"))
		for _k in range(maxi(0, total_now - slain_now)):
			gm.call("take_offregion_kill")
		var player := main.get_node_or_null("Player")
		var SaveSystem: Script = load("res://scripts/core/SaveSystem.gd")
		if not SaveSystem.save_game(player, gm):
			print("WONBOUND FAIL: save_game false")
			get_tree().quit(1)
			return
		# ★ 驗存檔真的寫成邊界態：實測踩坑——phase 0 固定幀 90 時怪物
		# 可能還沒全部 spawn（monsters_total < 7），存出來的 total/killed
		# 不對稱，Main 的 boundary 判據不成立，讀檔走普通路徑，測試
		# 驗證的根本不是邊界情境。存完立刻反讀檔案確認
		var pf := FileAccess.open("user://save1.json", FileAccess.READ)
		var parsed: Variant = JSON.parse_string(pf.get_as_text()) if pf != null else null
		# ★ 反讀只用 JSON 自身欄位互相比對，不要拿 gm 的即時值當基準：
		# 存檔是「最後一下」的同步快照，之後 gm 仍會被死亡路徑異動，
		# 拿 gm 比對會比到快照之外的漂移（實測踩坑）。邊界態的定義：
		# killed==total 且 relics>=REQUIRED 且 total>0
		if parsed == null \
				or int(float(parsed.get("monsters_total", 0))) <= 0 \
				or int(float(parsed.get("monsters_killed", 0))) \
					!= int(float(parsed.get("monsters_total", 0))) \
				or int(float(parsed.get("relics_collected", 0))) < gm.RELICS_REQUIRED:
			print("WONBOUND FAIL: 存檔非邊界態 ", parsed)
			get_tree().quit(1)
			return
		_phase = 1
		_frames = 0
	# phase 1：結算倒數已把局踢回選單（HUD._on_defeat_timeout 用
	# change_scene_to_file，headless --script 下切場景不執行——death_test
	# 同款邊界）。用 change_scene_to_packed 補切換到選單。
	# ★ 不等倒數、存完檔就換場。實測踩坑：等「倒數觸發（timer=-1）」會
	# 死在倒數途中——HUD 的 4 秒倒數靠 delta 幀累減，headless 每幀
	# DeltaTime 只有 ~7ms，要跑 500+ 幀；期間玩家的自動戰鬥把怪殺光、
	# 死掉的怪經 MonsterDieState 再報 on_monster_died，alive 衝成負數，
	# state 被踢回 MENU，測試永遠等不到。真實玩家的邊界本来就是
	# 「結算倒數還活著時退出到選單＋存檔」，本 phase 造的就是這個快照
	# ★ 換場前先把倒數掐掉＋state 切 MENU：換場後 GameManager._process
	# 的倒數計時器就不會再發作（defeat_timeout→HUD._on_menu 把剛進的
	# 選單再換一次場景，Menu._ready 二次執行把 meta 清掉、ContinueBtn
	# 重新 disable，測試按不到——實測踩坑）
	if _phase == 1 and _frames >= 5 and not _menu_switch_pending:
		var gm1 := _gm()
		# ★ 換場前必須先掐死倒數計時器（_defeat_timer=-1 哨兵），再切
		# state、再換場——順序是實測踩出來的：
		# (a) 先切 state：切走的「那一幀」GameManager._process 若尚未跑過，
		#     它看到 state 仍是 WON 且 timer<=0 → 立刻補發 defeat_timeout，
		#     HUD._on_menu 抢先換場並清掉 meta，測試按不到 ContinueBtn；
		# (b) 反向先切 state：WON 的倒數計時（4 秒、headless 每幀 ~7ms
		#     要 500+ 幀）期間玩家自動戰鬥把怪殺光、MonsterDieState 重複
		#     上報 on_monster_died 把 alive 衝負、state 被踢回 MENU——
		#     殭屍態經 defeat_timeout 二次換場，meta 又被 Menu._ready
		#     清掉（實測 WBP meta=false 的根因）。
		# -1 是 GameManager._process 的「已觸發」哨兵：state 還沒切走的
		# 過渡幀它直接 return，之後切離 WON 時就算被清 0，0 也不會再
		# 觸發（timer<=0 的路徑要求 state 是 WON/LOST）。
		# 真實玩家按「回到選單」= 倒數尚未走完就退出，本 phase 造同態快照
		gm1.set("_defeat_timer", -1.0)
		gm1.set("state", gm1.AppState.MENU)
		gm1.set_meta("load_pending", true)
		gm1.set_paused(false)
		var mps: PackedScene = load("res://scenes/ui/MainMenu.tscn")
		get_tree().change_scene_to_packed(mps)
		_menu_switch_pending = true
		_frames = 0
	# ★ 換場必須等「真的落到 MainMenu」才進 phase 2。實測踩坑：
	# change_scene_to_packed 是 call_deferred，headless 下落地要 1~15 幀
	# 且 DeltaTime 抖動（選單背景 SubViewport 建場成本），下一幀就按
	# ContinueBtn 會踩在尚未釋放的舊 MainMenu 上，emit 觸發的
	# _on_continue→change_scene 與未消化的 pending 疊成雙換場，
	# 場景在 Main↔MainMenu 亂跳、局永遠建不起來
	if _menu_switch_pending and _frames >= 3:
		var sc_p := get_tree().current_scene
		if sc_p != null and String(sc_p.name) == "MainMenu" \
				and get_tree().root.get_node_or_null("MainMenu") == sc_p:
			_menu_switch_pending = false
			_phase = 2
			# ★ 落地後重新點火 meta 才按按鈕。實測（TN 定點日誌）：換場
			# 落地那幀 Menu._ready 已執行完——它把「選單只消費一次」的
			# load_pending meta 吃掉（dis=0 那一幀 meta=false），測試之後
			# 再按只是照正常流程重設 meta。本測試模擬的真實情境是「選單
			# 開著時存檔已完成」：meta 必須在按下按鈕那一刻就在。落地
			# 幀不碰按鈕（pending 佇列未消化完，同幀 emit 會疊雙換場），
			# 空 1 幀後補 meta 再按
			_frames = -1
	# phase 2：等選單→按「繼續遊戲」走正式讀檔路徑→等 Main 重建檢查
	if _phase == 2:
		var gm2 := _gm()
		var sc := get_tree().current_scene
		# ★ 按按鈕的時機與方式見下方 block 注釋（單次鎖、落地空 1 幀、
		# 直呼叫 _on_continue 不 emit 訊號）
		if sc != null and String(sc.name) == "MainMenu":
			_menu_seen = true
			var menu := get_tree().root.get_node_or_null("MainMenu")
			var btn: Button = menu.get_node("%ContinueBtn") as Button if menu != null else null
			# ★ 單次鎖＋落地後空 1 幀（見 _frames=-1）。
			# ★★★ 不 emit pressed 訊號、改直呼叫 _on_continue：實測踩大坑
			# （GameManager 內部定點日誌抓到）——本測試同幀原子殺光 7 隻怪，
			# MonsterDieState 的死後動畫在之後的幀裡重複上報 on_monster_died，
			# monsters_alive 被減成負數；換場後舊 HUD 的 game_won 收聽者一度
			# 仍掛在 autoload 上，emit 的同步鏈裡結算倒數被重新點火（4.0），
			# 下一幀 _process 歸零發 defeat_timeout，把剛判贏的邊界局踢回
			# 選單（實測 WON_EMIT×2＋DT_EMIT 同幀）。_on_continue 的實際動作
			# （state=BOOT＋meta＋換場）與按按鈕完全等價，只是不走訊號鏈
			if not _continue_sent and _frames > 0 \
					and btn != null and not btn.disabled \
					and not btn.pressed.get_connections().is_empty():
				# ★ 按之前確認 meta 真的在（Menu._ready 落地幀會把它吃掉，
				# 見 _frames=-1 注釋）：缺就補，讓按下那一刻的狀態與
				# 「選單開著時已有存檔＋待讀旗標」的真實情境一致
				if not gm2.has_meta("load_pending"):
					gm2.set_meta("load_pending", true)
				_continue_sent = true
				menu.call("_on_continue")
		if gm2.state == gm2.AppState.WON and _menu_seen:
			# ★ 邊界情境：存檔瞬間怪全滅＋聖物全收→重建場上 0 顆聖物、
			# 邊界路徑回填計數後補跑 check_victory_now 同步判 WON。
			# ★ 只認「Main 場景已重建」時的 WON（見 _menu_seen 更新注釋）。
			# phase 1 換場前那局的 WON、倒數途中殭屍局的 WON 都發生在
			# MainMenu 之下，不能算數
			if sc != null and String(sc.name) == "Main":
				# ★ 等到 ResultPanel 真的可見才收線：WON 是補發 game_won
				# 驅動 HUD 的，判據輪詢到可見那幀才算「UI 與正常勝利一致」
				# 被驗證過（WON 轉態那幀 panel 可能還沒刷到）
				var hud := sc.get_node_or_null("HUD")
				var rp := hud.get_node_or_null("%ResultPanel") if hud != null else null
				if rp == null or not rp.visible:
					if _frames < 600:
						return
					_check(false, "WON 後 ResultPanel 一直未顯示（勝利被吞）")
				else:
					_check(float(gm2.get("_defeat_timer")) <= 0.0,
						"WON 倒數未掐掉（timer=%s）——剛讀檔會被結算蓋臉" % gm2.get("_defeat_timer"))
			else:
				_check(false, "倒數未掐掉：讀檔 4 秒後被踢回選單")
			print("WONBOUND ", "PASS" if _ok else "FAIL", _log)
			get_tree().quit(0 if _ok else 1)
			return
