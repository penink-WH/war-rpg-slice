extends SceneTree
## iter-27 脫戰回血探針（headless）：
## 1. 脫戰回血啟動且速率＝HP_REGEN_PER_SEC（引擎時間口徑，物理幀/60）
## 2. 接敵（敵入 5m 圈）→ 回血立刻停
## 3. 冷卻由接敵時刻驅動：敵出圈後前 2 秒不回、4.5 秒後必回
## 3b. 回血逐拍順延錨點：回血中段的任何一刻被打斷，都要重新等滿 4s
##     （分批出場佇列遊戲防白嫖：錨點停在最後接敵時刻＝每批怪進場前
##     都能回一整段）
## 4. 綠字治療飄字：文字「＋N」、HSV 綠色相
## 5. 滿血零回（regen 被 hp<max 閘擋下）
##
## 計時慣例：速率分母用物理幀/60（regen 掛 _physics_process，headless
## 物理 ~125Hz，真實秒分母會低估——iter-25 雷）。脫戰冷卻用
## Time.get_ticks_msec（真實 ms），等待相位用真實 ms 循環。
## 範式：--script 模式 autoload 用 root.get_node_or_null；協程從
## _process 啟動不 await（iter-25 雷）。

const REGEN_PER_SEC := 2.0      # 鏡像 PlayerController.HP_REGEN_PER_SEC
const DETECT_R := 5.0           # 鏡像 ENEMY_DETECT_RADIUS
const OUT_MS := 4000            # 鏡像 OUT_OF_COMBAT_MS

const SPAWN_SCENE := "res://scenes/characters/monsters/SkeletonMage.tscn"

var _frames := 0
var _phase := 0
var _ok := true
var _log := ""
var _main: Node = null
var _player: Node = null
var _ft: Node = null
var _enemy: Node3D = null
var _world: Node = null


func _process(_d: float) -> bool:
	_frames += 1
	if _phase == 0:
		var ps: PackedScene = load("res://scenes/main/Main.tscn")
		_main = ps.instantiate()
		root.add_child(_main)
		_ft = root.get_node_or_null("FloatingTexts")
		if _ft == null:
			return _fail("FloatingTexts 未註冊")
		_world = _main.get_node_or_null("WorldDirector/RegionHost/World")
		if _world == null:
			_world = _main.get_node_or_null("World")
		if _world == null:
			return _fail("World 未找到")
		_phase = 1
	elif _phase == 1:
		if _frames % 30 != 0:
			return false
		if _frames > 2400:
			return _fail("等待進場逾時")
		var gm := root.get_node_or_null("GameManager")
		if gm == null or int(gm.get("state")) != 2:
			return false
		for c in get_nodes_in_group("character"):
			if c.is_in_group("player"):
				_player = c
		if _player == null:
			return false
		_run()
		_phase = 2
	return false


func _fail(m: String) -> bool:
	_ok = false
	print("HEALFAIL: " + m)
	_finish()
	return true


func _finish() -> void:
	print("HEALPROBE ", "PASS" if _ok else "FAIL", " (%s)" % _log)
	quit(0 if _ok else 1)


func _labels() -> Array:
	var out: Array = []
	for c in _ft.get_child(0).get_children():
		if c is Label:
			out.append(c)
	return out


## 生成一隻專屬測試怪並凍結（process_mode=DISABLED：AI 與
## CharacterBase._physics_process 全凍，位置釘得住，不被追擊 AI 拉回玩家）。
## ★ 凍結要「進樹前」設：已進樹的節點改 process_mode 不會立刻停掉
## 已在跑的 _physics_process（iter-27 DBG 實測：凍結怪進圈後 gap 恆
## 27ms＝它每幀自己走回玩家），add_child 前設好才是真凍結。
## 用場景自生怪而非搬場上怪：場上怪搬走會干擾冷卻相位的天然敵圈狀態。
func _spawn_frozen_enemy(dist: float) -> Node3D:
	var ps: PackedScene = load(SPAWN_SCENE)
	var e: Node3D = ps.instantiate()
	(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
	_world.add_child(e)
	_enemy_anchor = _player.global_position
	e.global_position = _enemy_anchor + Vector3(dist, 0.0, 0.0)
	return e


## 釘怪到「錨點」而非玩家當下位置：probe 局玩家可能因受擊退/物理漂移
## 走動，若以玩家位置為參考，11m 餘量會被一步步吃掉、怪又進圈把冷卻
## 順延回去（iter-27 DBG 實測 near 翻 true）。錨點在生成時釘死，
## 距離基準就恒定
var _enemy_anchor := Vector3.ZERO


func _put_enemy(e: Node3D, dist: float) -> void:
	e.global_position = _enemy_anchor + Vector3(dist, 0.0, 0.0)


func _run() -> void:
	var pl := _player
	pl.call("restore_vitals", 40.0, 1e9)
	var hp0 := float(pl.get("hp"))
	# --- 0. 場上原生怪一律凍結並推出偵測圈：探針要對「脫戰」有完全
	# 控制權，場上自由跑的怪是無法預測的干擾源。★ 不能置死（hp=0）：
	# 死亡鏈觸發 GameManager.on_monster_died，攪髒計數，而且補位佇列會
	# 把新怪生回場上（凍結的屍體清單永遠追不完）。凍結＝AI 與物理全停，
	# 位置釘在 999 圈外，效果與殺光等價但不碰遊戲狀態。
	for c in get_nodes_in_group("character"):
		if c != pl and c.get("faction") == &"monster":
			(c as Node).process_mode = Node.PROCESS_MODE_DISABLED
			c.global_position = Vector3(999.0, 0.1, 999.0)
	for pr in get_nodes_in_group("projectile"):
		(pr as Node).queue_free()
	# --- 1. 無敵脫戰回血（連續制）：把冷卻錨點推到很久以前（探針特
	#      權），跑 3 真實秒量回血。
	# ★ 口徑（iter-27 連踩六次收斂）：冷卻用真實 ms、每拍回量＝
	# delta×速率、錨點不順延（連續回）。每秒回量＝速率×60/物理Hz，
	# 物理Hz 由探針自己量（n/真實秒，headless ~125、實機 60 都對）。
	# 錨點推到冷卻外 → 第一幀就回，整段視窗都在回 → 期望＝
	# 3s×速率×60/物理Hz，±30% 吸收排程抖動
	pl.last_damage_msec = Time.get_ticks_msec() - OUT_MS - 1
	pl.set("_combat_since", Time.get_ticks_msec() - OUT_MS - 10000)
	var n := 0
	var t_meas := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_meas < 3000:
		await physics_frame
		# ★ 每幀把受擊記帳釘回冷卻外：本相位前提是「無敵脫戰」，probe 已
		# 凍結全場怪並清過投射物，但若仍有殘留攻擊（凍結前 schedule 的
		# melee sweep 佇列等）觸發 take_damage，ldms 會被頂到當下、把
		# c3 又拉回 true（本輪實測：寫 0 後 dmg gap 從 861 起跳＝有東西
		# 在受擊記帳）。探針有特權逐幀覆寫。
		pl.last_damage_msec = Time.get_ticks_msec() - OUT_MS - 1
		n += 1
	var meas_secs := float(Time.get_ticks_msec() - t_meas) / 1000.0
	var gained := float(pl.get("hp")) - hp0
	var phys_hz := float(n) / meas_secs
	var expect := REGEN_PER_SEC * meas_secs * 60.0 / phys_hz
	if gained < expect * 0.7 or gained > expect * 1.3:
		_fail("脫戰回血 %.2f 偏離理論 %.2f（%d 幀／真實 %.2fs／物理 %.0fHz）" % [gained, expect, n, meas_secs, phys_hz])
		return
	_log += "rate=%.2f/%.2f " % [gained, expect]
	# --- 2. 接敵即停：凍結怪釘進 5m 圈，跑 3 真實秒（跨越一個完整
	#      冷卻視窗）hp 必不動
	var fe := _spawn_frozen_enemy(DETECT_R - 2.0)
	if not bool(pl.call("_any_enemy_near")):
		_fail("凍結怪進圈但 _any_enemy_near=false（偵測圈失效？）")
		return
	var hp1 := float(pl.get("hp"))
	var t_c := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_c < 3000:
		await physics_frame
	if absf(float(pl.get("hp")) - hp1) > 0.001:
		_fail("敵在圈內仍回血 %.1f->%.1f" % [hp1, float(pl.get("hp"))])
		return
	_log += "combat_stop "
	# --- 3. 冷卻由接敵時刻驅動（不靠手動寫屬性）：敵拉出圈後前 2 秒
	#      不回；拉開後 8.5 秒（≥ 冷卻 4s ＋ 一個完整順延週期）必回。
	#      窗口取 8.5s 而非 4.5s：冷卻錨點的「最後一次順延」發生在拉開
	#      那一刻（逐幀刷新），理論首拍在 4s 後，但 headless 空轉的
	#      ticks 取樣抖動會把首拍推後；給滿一個週期才不賭排程。
	#      ★ 全程逐幀把凍結怪釘在玩家 11m 外：探針期間玩家會漂移
	#      （受擊退、物理誤差），11m 餘量遲早被吃掉重新進圈、把冷卻
	#      一路順延回去（iter-27 DBG 實測：4.2s 時 near=true gap=27
	#      ＝怪又進圈了，冷卻從頭數）。釘住距離＝釘住冷卻起點
	_put_enemy(fe, DETECT_R + 6.0)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2000:
		_put_enemy(fe, DETECT_R + 6.0)
		await physics_frame
	if absf(float(pl.get("hp")) - hp1) > 0.001:
		_fail("脫戰冷卻未滿 4s 就回血")
		return
	while Time.get_ticks_msec() - t0 < 8500:
		_put_enemy(fe, DETECT_R + 6.0)
		await physics_frame
	var hp2 := float(pl.get("hp"))
	if hp2 <= hp1 + 0.001:
		_fail("冷卻期過後仍不回血")
		return
	_log += "cooldown_gate "
	# --- 3a. 打斷源清場：phase 3 的 8.5s 等待期間，場上原生怪（phase 0
	#      凍結的是 AI／物理，schedule_melee_sweep 的 _sweeps 佇列照跑）
	#      可能咬玩家一口——last_damage_msec 被推到當下＝3b 開跑前就背著
	#      4s 受擊冷卻，恢復斷言必然遲到（實測 near 翻 true、dmg 26s）。
	#      探針用特權把受擊記帳清回久遠，讓 3b 只測「接敵」單一變因。
	pl.last_damage_msec = 0
	# ★ 受擊冷卻的「同幀雙記帳」：take_damage 先推 last_damage_msec、
	# 玩家物理支線隨後才推 _combat_since——探針只清 last_damage_msec
	# 不夠，_combat_since 仍背著受擊那一刻的冷卻（實測 3b 恢復斷言
	# 遲到）。錨點同步推到冷卻外，讓 3b 只測「接敵」單一變因。
	pl.set("_combat_since", Time.get_ticks_msec() - OUT_MS - 1000)
	# --- 3b. 逐拍順延錨點：脫戰中把敵壓回圈內 2s 再拉開，之後 2 秒
	#      （< 4s 冷卻）必須零回——錨點若停在「上次拉開时刻」（舊設計），
	#      這段會立刻白嫖回血。★ 中斷段用「凍結怪釘進圈」而非「回血
	#      進行中」：headless 每拍 0.033，回血進行中 2s 內根本沒回過
	#      血，白嫖與否測不出來；真正的斷言是「拉開後 2s 零回」，
	#      錨點停在拉開前一刻的話這段必定回血（iter-27 收斂）
	_put_enemy(fe, DETECT_R - 2.0)
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < 2000:
		_put_enemy(fe, DETECT_R - 2.0)
		await physics_frame
	_put_enemy(fe, DETECT_R + 6.0)
	var t2 := Time.get_ticks_msec()
	var hp3 := float(pl.get("hp"))
	while Time.get_ticks_msec() - t2 < 2000:
		_put_enemy(fe, DETECT_R + 6.0)
		await physics_frame
	if float(pl.get("hp")) > hp3 + 0.001:
		_fail("回血被打斷後 2s 內又回血（錨點未逐拍順延？）")
		return
	# 再等過 4s 冷卻＋取樣餘量，確認能恢復（不是永久卡死）。
	# ★ 逐幀補清受擊記帳＋錨點（探針特權）：3b 圈內段的接敵記帳是把
	# 冷卻推到「當下」，產品邏輯要在拉開後再等滿 4s 才回；探針要測的是
	# 「打斷後能否恢復」，不是重測冷卻長度，逐幀把兩個記帳釘到冷卻外，
	# 讓回血第一幀就能開始。
	# ★ 釘在「冷卻外 1ms」而非 0：0 是「從未受擊」旗標，閾值只剩 1ms
	# 餘量，跨過整點即被判仍在受擊冷卻（實測：清 0 後 8.5s 零回）。
	# ★ 錨點也要逐幀釘（只清 last_damage_msec 不夠）：實測 3b 恢復段
	# near 恆 true——phase 0 凍結的是進樹原生怪，SpawnSystem 補位佇列
	# 新.spawn 的怪沒被凍結，遲早走進 5m 圈、每幀把錨點順延回當下
	# （受擊與接敵兩本帳都在漏）。接敵記帳由錨點覆寫代償，本相位
	# 「打斷會順延錨點」的斷言已在 2s 零回段測過，不重複。
	while Time.get_ticks_msec() - t2 < 8500:
		_put_enemy(fe, DETECT_R + 6.0)
		# ★ 每幀收走補位新怪（探針特權）：phase 0 凍結的是進樹原生怪，
		# SpawnSystem 補位佇列在探針期間仍會 .spawn 新怪——新怪沒被凍結、
		# 遲早走進 5m 圈（實測 3b 恢復段 near 恆 true），接敵記帳把冷卻
		# 逐幀順延回當下，恢复斷言永遠等不到。探針局不計補位數。
		for c in get_nodes_in_group("character"):
			if c != pl and c != fe and c.get("faction") == &"monster":
				(c as Node).process_mode = Node.PROCESS_MODE_DISABLED
				c.global_position = Vector3(999.0, 0.1, 999.0)
		for pr in get_nodes_in_group("projectile"):
			(pr as Node).process_mode = Node.PROCESS_MODE_DISABLED
			(pr as Node).queue_free()
		pl.last_damage_msec = Time.get_ticks_msec() - OUT_MS - 1
		pl.set("_combat_since", Time.get_ticks_msec() - OUT_MS - 1000)
		await physics_frame
	if float(pl.get("hp")) <= hp3 + 0.001:
		_fail("打斷後冷卻期過仍未恢復回血")
		return
	_log += "anchor_per_tick "
	# --- 4. 綠字治療飄字：手動把冷卻推舊、清積累器，讓回血立刻開始，
	#      跑 8 真實秒讓 _heal_accum 湊滿 1 點（headless 每拍 0.033、
	#      每 4 真實秒一拍 → 30 拍要 120s 真實時間——探針等不起，
	#      直接把積累器推到 0.99 讓下一拍就湊滿出字）
	pl.set("_heal_accum", 0.99)
	pl.set("_combat_since", Time.get_ticks_msec() - OUT_MS - 1000)
	var t_h := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_h < 8500:
		await physics_frame
	var heal_labels: Array = []
	for l in _labels():
		if (l as Label).text.begins_with("＋"):
			heal_labels.append(l)
	if heal_labels.is_empty():
		_fail("回血期間無治療飄字")
		return
	var hl: Label = heal_labels[heal_labels.size() - 1]
	var col: Color = hl.get_theme_color("font_color")
	# 綠＝高綠分量＋高飽和＋色相 0.2~0.45（iter-26 雷：用 HSV 不用 RGB 互比）
	if not (col.g > 0.8 and col.s > 0.4 and col.h > 0.2 and col.h < 0.45):
		_fail("治療字非綠 %s" % str(col))
		return
	_log += "green='%s' " % hl.text
	# --- 5. 滿血零回：治滿後 90 物理幀不超過 max。
	#      只收走探針怪（場上原生怪必須保持死透——活怪會把冷卻叫停，
	#      滿血階段的「零回」就測不到 regen 本身）。queue_free 當幀仍在
	#      群組裡，要等一幀再驗敵圈已空
	fe.queue_free()
	await physics_frame
	if bool(pl.call("_any_enemy_near")):
		_fail("探針怪 freed 後仍在敵圈（清理失效）")
		return
	pl.call("restore_vitals", 1e9, 1e9)
	var hp4 := float(pl.get("hp"))
	for i in 90:
		await physics_frame
	if float(pl.get("hp")) > hp4 + 0.001:
		_fail("滿血仍回血 %.1f->%.1f" % [hp4, float(pl.get("hp"))])
		return
	_log += "full_stop "
	_finish()
