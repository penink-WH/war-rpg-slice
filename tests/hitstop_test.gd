extends Node
## iter-19 受擊頓幀（HitStop）驗證節點（由 hitstop_probe 掛進正常場景
## 處理鏈——--script 模式手動 add_child 的節點 _process 不驅動）。
## 1. bump() → Engine.time_scale 壓低；引擎幀過窗口後自動恢復 1.0
## 2. 連續 bump：冷卻窗口內被 MIN_GAP 擋、窗口後成功且重擊取更嚴 scale
## 3. take_damage 接線：怪受擊觸發、玩家非致命不觸發、致命觸發
## 4. 暫停邊界：頓幀進行中被暫停 → HitStop（ALWAYS）自己還原 1.0；
##    暫停中 bump 必須被忽略
##
## ★ 計時一律用「引擎幀」當鐘，不用 Time.get_ticks_usec 量真實秒：
##   引擎對 time_scale 有下限 clamp（實測請求 0.2 生效 ≈0.32），
##   真實窗口 = 0.06/生效倍率，headless 幀率又不固定——幀計數最穩。

var _frames := 0
var _phase := 0
var _bump_frame := 0
var _cooldown_frames := 0
var _hs: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_hs = get_node_or_null("/root/HitStop")


func _process(_delta: float) -> void:
	_frames += 1
	if _hs == null:
		print("HITSTOPTST FAIL: /root/HitStop 不存在（autoload 沒掛？）")
		get_tree().quit(1)
		return
	match _phase:
		0:
			if _frames < 10:
				return
			_hs.call("bump", false)
			var s: float = Engine.time_scale
			if s < 0.9:
				_bump_frame = _frames
				_phase = 1
			else:
				_fail("bump 後 time_scale=" + str(s))
		1:
			# 等頓幀窗口走完＋恢復幀（bump 後 15 幀必定跨過 ≥0.05s 的窗口）
			if _frames >= _bump_frame + 15:
				_phase = 2
			# 冷卻計時也改用引擎幀：MIN_GAP=0.12 真實秒在生效 0.32 下
			# ≈4 幀；headless 無 vsync、一幀真實時間可小到 ms 級，
			# 連續 bump 測試前必須用幀數保證冷卻真的過去了
			_cooldown_frames = _frames
		2:
			var s2: float = Engine.time_scale
			if absf(s2 - 1.0) > 0.001:
				_fail("自動恢復失敗 time_scale=" + str(s2))
				return
			# 冷卻窗口用引擎幀量（見 phase 1 註解）：MIN_GAP 0.12 真實秒
			# ≈4 生效幀，等 10 幀必定過冷卻
			if _frames < _cooldown_frames + 10:
				return
			# 冷卻已過：普通 bump 成功
			_hs.call("bump", false)
			var a: float = Engine.time_scale
			# 同冷卻窗口內重擊 bump：MIN_GAP 擋掉 → ts 不變
			_hs.call("bump", true)
			var b: float = Engine.time_scale
			if not (a < 0.9 and absf(b - a) < 0.001):
				_fail("連續 bump：a=" + str(a) + " b=" + str(b) + "（重擊應被冷卻擋）")
				return
			# 強制清 cooldown 再 bump 重擊 → 取更嚴 0.15。
			# ★ 引擎 clamp 只壓「低倍率的下限」：0.15 生效值必 ≤ 0.2 生效值
			_hs.set("_since_last", 10.0)
			_hs.set("_remain", 0.0)
			_hs.call("bump", true)
			var c: float = Engine.time_scale
			if not (c <= a + 0.001 and c < 0.9):
				_fail("重擊未取更嚴 scale c=" + str(c) + " a=" + str(a))
				return
			_phase = 3
		3:
			_test_pause()
		4:
			# 等 HitStop（ALWAYS）在暫停中自己把慢動作還原
			if Engine.time_scale > 0.999:
				_test_wiring()
				Engine.time_scale = 1.0
				print("HITSTOPTST PASS")
				get_tree().quit()
				return
			if _frames >= _bump_frame + 30:
				_fail("暫停中未自動還原 time_scale=" + str(Engine.time_scale))
	return


## 暫停邊界：bump 後立刻暫停——HitStop 是 ALWAYS＋REALTIME，暫停中
## _process 照跑，必須自己發現「暫停中還壓著慢動作」並還原 1.0
func _test_pause() -> void:
	_hs.set("_since_last", 10.0)
	_hs.set("_remain", 0.0)
	Engine.time_scale = 1.0
	_hs.call("bump", false)
	if Engine.time_scale > 0.9:
		_fail("暫停測試：bump 未生效")
		return
	get_tree().paused = true
	_bump_frame = _frames
	_phase = 4


func _test_wiring() -> void:
	# 暫停中 bump 必須被忽略（此刻仍暫停中）
	_hs.set("_since_last", 10.0)
	_hs.set("_remain", 0.0)
	Engine.time_scale = 1.0
	_hs.call("bump", false)
	var s_paused: float = Engine.time_scale
	if s_paused != 1.0:
		_fail("暫停中 bump 未忽略 ts=" + str(s_paused))
		return
	get_tree().paused = false
	# take_damage 接線（最小 CharacterBase，不進遊戲生成鏈。
	# ★ 必須 add_child 入樹：take_damage 用 get_node_or_null 找
	# /root/HitStop，樹外節點恒返回 null → 接線永遠測不到）
	var cb_script := load("res://scripts/characters/CharacterBase.gd")
	_hs.set("_since_last", 10.0)
	var mob: Node = cb_script.new()
	mob.set("faction", &"monster")
	mob.set("hp", 50.0)
	add_child(mob)
	mob.call("take_damage", 10.0, null)
	var s_monster: float = Engine.time_scale
	Engine.time_scale = 1.0
	_hs.set("_remain", 0.0)
	_hs.set("_since_last", 10.0)
	var pl: Node = cb_script.new()
	pl.set("faction", &"player")
	pl.set("hp", 50.0)
	add_child(pl)
	pl.call("take_damage", 10.0, null)
	var s_player: float = Engine.time_scale
	pl.set("hp", 5.0)
	_hs.set("_since_last", 10.0)
	pl.call("take_damage", 10.0, null)
	var s_lethal: float = Engine.time_scale
	Engine.time_scale = 1.0
	_hs.set("_remain", 0.0)
	mob.queue_free()
	pl.queue_free()
	if s_monster < 0.9 and s_player == 1.0 and s_lethal < 0.9:
		return
	_fail("接線 monster=" + str(s_monster) + " player=" + str(s_player) \
			+ " lethal=" + str(s_lethal))


func _fail(msg: String) -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	print("HITSTOPTST FAIL: " + msg)
	get_tree().quit(1)
