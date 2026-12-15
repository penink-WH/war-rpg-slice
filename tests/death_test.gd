extends Node
## 玩家死亡路徑專項驗證（以 Main 子節點執行，正常場景處理鏈內跑）：
## 1. 死亡 → LOST、game_lost 發出、結算面板顯示且場景樹暫停（AI 停止追殺屍體）
## 2. 屍體 hurtbox 無敵（在途 melee_sweep / 投射物不再扣血）
## 3. 遊戲層倒數結束 → 自動回主選單、暫停解除、舊場景玩家節點不跨場景殘留
##    （主選單背景自帶展示用 Player，驗群組殘留時排除 /root/MainMenu 下的合法節點）
##
## 為什麼不寫成 `extends SceneTree` 的 --script：實測（Godot 4.8）在
## --script 模式下 `await get_tree().physics_frame` 永遠不恢復——即使
## SceneTree 自己被 paused=false 解放也一樣。測試節點改掛進場景樹，
## 用 process_mode=ALWAYS 在結算暫停中存活，訊號全部正常。
## 時間控制：結算倒數 4 秒靠 Engine.time_scale=60 快速走完（實測
## Window.process_delta 設了讀回來是 null，不可用）；放大時機在死亡
## 之後（開局的 await/create_timer 鏈必須正常步進）。

var _frames := 0
var _phase := 0
var _ok := true
var _log := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _gm() -> Node:
	return get_node_or_null("/root/GameManager")


func _hud() -> Node:
	# 用 player 群組反查 Main（--script 啟動器不設 current_scene）
	var pl := get_tree().get_first_node_in_group("player")
	if pl == null or not is_instance_valid(pl):
		return null
	var m: Node = pl.get_parent()
	return m.get_node_or_null("HUD") if m != null else null


func _physics_process(_d: float) -> void:
	# 暫停中物理訊號不驅動本節點，僅在 phase 1 用 process_frame 驗證凍結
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
			# --script 啟動器不經 change_scene，current_scene 不會自動設；
			# 用 player 群組找真正的 Main（父節點）
			var m0: Node = null
			var pl := get_tree().get_first_node_in_group("player")
			if pl != null:
				m0 = pl.get_parent()
			if m0 == null:
				_fail("Main/Player not ready")
				_done()
				return
			var mons := get_tree().get_nodes_in_group("hostile_monster")
			var has_boss := false
			for mm in mons:
				if bool(mm.get("is_boss")):
					has_boss = true
			if mons.size() < 7 or not has_boss:
				_fail("monsters=%d boss=%s before kill" % [mons.size(), has_boss])
				_done()
				return
			_phase = 1
			var player := m0.get_node_or_null("Player")
			if player == null:
				player = pl
			player.take_damage(9999.0, null)
			# ★ 致命一擊同幀觸發 HitStop（0.15×）。結算倒數在 iter-20
			# 改成真實秒計時（不受 time_scale 影響），所以不需要、也不該
			# 动引擎全局時間：清掉 HitStop 正在壓的窗口讓 time_scale 立刻
			# 回 1.0，後續引擎幀以正常速度推進，測試的幀計數才有意義
			# （headless 無 vsync 下約 125 幀/秒，4 秒倒數 ≈ 500 幀，
			#  phase 3 的 2000 幀上限很寬裕）。
			var hs := get_node_or_null("/root/HitStop")
			if hs != null:
				hs.set("_remain", 0.0)
				hs.set("_target_scale", 1.0)
			Engine.time_scale = 1.0
		1:
			if _frames < 44:
				return
			_phase = 2
			var pl1 := get_tree().get_first_node_in_group("player")
			var player2 := pl1
			if gm.state != 5:  # AppState.LOST
				_fail("state=%s expect LOST(5)" % gm.state)
			var hbs := get_tree().get_nodes_in_group("hurtbox_player")
			if hbs.is_empty():
				_fail("hurtbox_player gone before menu")
			elif player2 != null:
				var hb: Node = hbs[0]
				var hp_before: float = player2.hp
				# 模擬在途 melee_sweep / 投射物命中：take_hit 走 CombatSystem 同一入口
				hb.call("take_hit", 10.0, null)
				if player2.hp != hp_before or player2.hp > 0.0:
					_fail("corpse took damage post-death (hp=%s)" % player2.hp)
			if not get_tree().paused:
				_fail("tree not paused on defeat")
			var hud := _hud()
			if hud == null:
				_fail("HUD missing")
			else:
				var rp: Node = hud.get_node_or_null("Root/ResultPanel")
				if rp == null or not bool(rp.get("visible")):
					_fail("ResultPanel not visible on defeat")
			# 暫停中的 BOSS 不再前進（位置跨幀不變才是「不再追殺」的真語意）
			var boss: Node = null
			for m in get_tree().get_nodes_in_group("boss_warlord"):
				boss = m
			if boss == null:
				_fail("boss missing")
			else:
				var pos_before: Vector3 = boss.get("global_position")
				await get_tree().process_frame
				await get_tree().process_frame
				if is_instance_valid(boss):
					var pos_after: Vector3 = boss.get("global_position")
					if pos_before.distance_to(pos_after) > 0.001:
						_fail("boss moved while paused (%s -> %s)" % [pos_before, pos_after])
			_phase = 3
		3:
			# 等戰敗倒數觸發自動回選單。換場（change_scene）在解暂停之前，
			# 所以用「場景檔路徑變成 MainMenu」作為到達訊號，再驗暂停已解除
			var cur := get_tree().current_scene
			var at_menu := cur != null and is_instance_valid(cur) \
				and String(cur.get_scene_file_path()) == "res://scenes/ui/MainMenu.tscn"
			if not at_menu:
				# 結算倒數是真實秒 4 秒（iter-20 起不隨 time_scale 加速）；
				# headless 無 vsync 約 125 幀/秒 → 上限 2000 幀 ≈ 16 秒
				if _frames > 2000:
					_fail("timeout waiting auto-menu (scene=%s)"
						% (cur.name if cur != null and is_instance_valid(cur) else "null"))
					_done()
					return
				return
			if get_tree().paused:
				_fail("still paused after auto-menu")
			# 群組殘留只驗「不在 MainMenu 場景下」的節點：主選單背景自帶
			# 一個展示用 Player（Menu._build_backdrop），它合法進 hurtbox_player
			# 群組。舊玩家屍體若在場，路徑會掛在 /root/Main 或跨場景節點。
			var strays: Array[String] = []
			for grp in ["hurtbox_player", "character", "player"]:
				for c in get_tree().get_nodes_in_group(grp):
					if not String(c.get_path()).begins_with("/root/MainMenu"):
						strays.append(grp + ":" + String(c.get_path()))
			if not strays.is_empty():
				_fail("old-scene player nodes leaked: %s" % strays)
			_log = "auto-menu ok"
			_done()
			return


func _fail(msg: String) -> void:
	_ok = false
	print("DEATHTEST FAIL: " + msg)


func _done() -> void:
	Engine.time_scale = 1.0
	print("DEATHTEST ", "PASS" if _ok else "FAIL", " (%s)" % _log)
	get_tree().quit(0 if _ok else 1)

