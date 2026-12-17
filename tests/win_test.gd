extends Node
## 勝利路徑專項驗證（process_mode=ALWAYS，掛 root，正常場景處理鏈內跑）：
## 1. 清場（殺光怪物＋收光聖物）→ WON、ResultPanel「勝利」可見
## 2. WON 不暫停場景樹（與 LOST 凍結戰局不同路徑，对称性檢查）
## 3. WON 不設戰敗倒數（_defeat_timer 保持關閉），不会誤自動回選單
## 4. R 鍵重開 → 場景重載、玩家重建、state 回 PLAYING、WON 訊號不殘留
##
## 架構同 death_test：--script 模式 await physics_frame 永不恢復（4.8 實測），
## 測試邏輯必須在場景處理鏈內用 _process 相位機驅動。

var _frames := 0
var _phase := 0
var _ok := true
var _log := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _gm() -> Node:
	return get_node_or_null("/root/GameManager")


func _hud() -> Node:
	var pl := get_tree().get_first_node_in_group("player")
	if pl == null or not is_instance_valid(pl):
		return null
	var m: Node = pl.get_parent()
	return m.get_node_or_null("HUD") if m != null else null


func _physics_process(_d: float) -> void:
	pass


func _process(_delta: float) -> void:
	_frames += 1
	var gm: Node = _gm()
	if gm == null:
		return
	match _phase:
		0:
			if _frames < 40:
				return
			var pl := get_tree().get_first_node_in_group("player")
			if pl == null:
				_fail("player not ready")
				_done()
				return
			if int(gm.state) != 2:  # PLAYING
				_fail("state=%s expect PLAYING(2)" % gm.state)
			# 清場：殺光全部怪物（走 take_damage 正式死亡路徑）＋收光聖物。
			# iter-21 後 hostile_monster 只代表場上敵人，佇列怪要另從
			# SpawnSystem._backlog 取得；两者都要殺才算清完本局 total。
			# ★ iter-35 多區化：區外帳（程序化區佈防）是靜態額，場上無實體：
			# 殲滅額用 take_offregion_kill 逐筆認帳；區外聖物帳要「實收」——
			# 玩家落點區（arena）RegionBuilder 佈防的 3 顆是場上實體，收光後
			# 區外帳面額要同步 note 進場（_offregion_relics_left 扣抵），
			# 剩餘未進場額直接認帳清零，否則勝利不觸發（iter-35 實測踩坑）
			var ss := get_tree().current_scene.get_node_or_null("SpawnSystem") if get_tree().current_scene != null else null
			var off_mons: int = 0
			if ss != null:
				off_mons = int(ss.call("offregion_expect"))
			for _k in range(maxi(0, off_mons)):
				gm.call("take_offregion_kill")
			var off_relics_total: int = int(gm.get("relics_offregion"))
			gm.set("_offregion_relics_spawned", off_relics_total)
			for m in get_tree().get_nodes_in_group("hostile_monster"):
				m.call("take_damage", 99999.0, null)
			var backlog: Array = ss.get("_backlog") if ss != null else []
			for holder in backlog:
				if holder != null and is_instance_valid(holder) and holder.get_child_count() > 0:
					holder.get_child(0).call("take_damage", 99999.0, null)
			for r in get_tree().get_nodes_in_group("relic"):
				r.call("_collect")
			_phase = 1
		1:
			if _frames < 50:
				return
			if int(gm.state) != 4:  # AppState.WON
				_fail("state=%s expect WON(4)" % gm.state)
			if gm.monsters_alive > 0:
				_fail("monsters_alive=%s after sweep" % gm.monsters_alive)
			if get_tree().paused:
				_fail("WON should not pause the tree")
			var hud := _hud()
			if hud == null:
				_fail("HUD missing")
			else:
				var rp: Node = hud.get_node_or_null("Root/ResultPanel")
				if rp == null or not bool(rp.get("visible")):
					_fail("ResultPanel not visible on win")
				else:
					var lbl: Node = hud.get_node_or_null("Root/ResultPanel/ResultLabel")
					if lbl != null and String(lbl.get("text")) != "勝利":
						_fail("result text=%s expect 勝利" % lbl.get("text"))
			# WON 不該啟動戰敗倒數：再等 100 幀（≈1.6 秒）仍要在遊戲內
			_phase = 2
		2:
			if _frames < 120:
				return
			var cur := get_tree().current_scene
			if cur == null or String(cur.get_scene_file_path()) != "res://scenes/main/Main.tscn":
				_fail("scene changed during WON (no defeat timer expected)")
			if get_tree().paused:
				_fail("paused during WON")
			# 結算倒數提示（HUD._process）要在自動換場前有實際數字
			var hud2 := _hud()
			var cd: Node = hud2.get_node_or_null("Root/ResultPanel/CountdownLabel") if hud2 != null else null
			if cd == null or not String(cd.get("text")).contains("秒後返回主選單"):
				_fail("countdown hint missing (text=%s)" % (cd.get("text") if cd else "null"))
			# R 鍵重開：走 Main._unhandled_input 正式路徑
			var ev := InputEventKey.new()
			ev.pressed = true
			ev.physical_keycode = KEY_R
			get_tree().root.push_input(ev)
			_phase = 3
		3:
			if _frames < 145:
				return
			if get_tree().paused:
				_fail("still paused after retry")
			var pl2 := get_tree().get_first_node_in_group("player")
			if pl2 == null or not is_instance_valid(pl2):
				_fail("player missing after retry")
			if int(gm.state) != 2:  # PLAYING
				_fail("state=%s expect PLAYING(2) after retry" % gm.state)
			var rp2 := _hud()
			if rp2 != null:
				var p := rp2.get_node_or_null("Root/ResultPanel")
				if p != null and bool(p.get("visible")):
					_fail("ResultPanel still visible after retry")
			_log = "win + retry ok"
			_done()
			return


func _fail(msg: String) -> void:
	_ok = false
	print("WINTEST FAIL: " + msg)


func _done() -> void:
	print("WINTEST ", "PASS" if _ok else "FAIL", " (%s)" % _log)
	get_tree().quit(0 if _ok else 1)
