extends SceneTree
## ft_probe.gd — 傷害飄字（FloatingTexts autoload）驗證（iter-26）：
## 1. 打怪（from_player）→ 暖白字、文字＝傷害整數、掛 FloatingTexts 自己的
##    CanvasLayer（不掛角色——屍體移除不能帶走反饋字）
## 2. 玩家受擊 → 刺紅字
## 3. 致命一擊 → 橙字（暴擊配色分支）
## 4. 同目標連續兩擊 → 第二字往上疊（stack 分離）
## 5. 錨點跟隨：把受擊者挪 3 公尺，字的螢幕位置必變（釘世界座標非螢幕死點）
## 6. 生命週期：LIFETIME 後節點清空（上飘淡出自我移除）
##
## 範式：extends SceneTree＋掛 Main 進 root（--script 模式 autoload 不是
## 全域標識符，一律 root.get_node_or_null；regen 類雷 iter-25 同款）。
## 協程從 _process 啟動＝直接呼叫不 await（iter-25 雷）。


var _root_node: Node = null
var _phase := 0
var _ok := true
var _log := ""
var _frames := 0
var _main: Node = null
var _ft: Node = null
var _labels_of = func(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		if c is Label:
			out.append(c)
	return out


func _process(_d: float) -> bool:
	_frames += 1
	if _phase == 0:
		var ps: PackedScene = load("res://scenes/main/Main.tscn")
		_main = ps.instantiate()
		get_root().add_child(_main)
		_ft = get_root().get_node_or_null("FloatingTexts")
		if _ft == null:
			return _fail("FloatingTexts autoload 未註冊")
		_phase = 1
	elif _phase == 1:
		# 等玩家進場（同 regen 測：PLAYING 後角色群組才就緒）
		if _frames % 30 != 0:
			return false
		# 超時閘：Main 組裝完成前 character 群組可能始终凑不齐，卡死要能失敗回報
		if _frames > 2400:
			return _fail("等待玩家/魔物進場逾時")
		var gm := get_root().get_node_or_null("GameManager")
		if gm == null or int(gm.get("state")) != 2:
			return false
		var chars := get_nodes_in_group("character")
		var player: Node3D = null
		var victim: Node3D = null
		for c in chars:
			if c.is_in_group("player"):
				player = c
			elif victim == null and c.has_method("take_damage"):
				victim = c
		if player == null or victim == null:
			return false
		_run(player, victim)
		_phase = 2
	return false


func _fail(m: String) -> bool:
	_ok = false
	print("FTFAIL: " + m)
	_finish()
	return true


func _finish() -> void:
	print("FTPROBE ", "PASS" if _ok else "FAIL", " (%s)" % _log)
	quit(0 if _ok else 1)


func _count() -> int:
	return _ft.get_child(0).get_child_count()


func _last_label() -> Label:
	var kids := _ft.get_child(0).get_children()
	for i in range(kids.size() - 1, -1, -1):
		if kids[i] is Label:
			return kids[i]
	return null


func _label_with_text(t: String) -> Label:
	for c in _ft.get_child(0).get_children():
		if c is Label and (c as Label).text == t:
			return c
	return null


func _run(player: Node3D, victim: Node3D) -> void:
	# --- 1. 打怪（不致死：先把血量拉高避免直接打死）
	victim.call("restore_vitals", 1e9, 1e9)
	victim.call("take_damage", 23.0, player)
	await process_frame
	var l1 := _last_label()
	if l1 == null:
		_fail("打怪無飄字")
		_finish()
		return
	if l1.text != "23":
		_fail("飄字文字=%s 非 23" % l1.text)
		_finish()
		return
	if int(_ft.get_child(0).layer) < 5:
		_fail("飄字 layer=%d 未壓在 HUD 之上" % int(_ft.get_child(0).layer))
		_finish()
		return
	_log += "hit='%s' " % l1.text
	# --- 2. 玩家受擊＝紅字（同上用 HSV：紅＝高飽和且色相在紅端 ~0/1 附近）
	player.call("take_damage", 7.0, victim)
	await process_frame
	var l2 := _last_label()
	if l2 == null or l2 == l1:
		_fail("玩家受擊無飄字")
		_finish()
		return
	var pcol: Color = l2.get_theme_color("font_color")
	if not (pcol.r > 0.9 and pcol.s > 0.55 and (pcol.h < 0.045 or pcol.h > 0.96)):
		_fail("玩家受擊字非紅 %s" % str(pcol))
		_finish()
		return
	_log += "p_hit_red "
	# --- 3. 致命一擊＝橙（把 victim 血量壓到 1 再一擊斃命）
	# ★ 不能 restore_vitals(1.0)：它 clampf 下限 1.0 會把 1.0 抬回... 實測
	#   clamp(1,1,max)=1 沒問題，但 hp=1 時 take_damage 走 Die 鏈，某些怪
	#   的 Die 狀態先 free hurtbox 影響後續取樣——直接寫 hp 屬性最乾淨
	victim.set("hp", 1.0)
	victim.call("take_damage", 50.0, player)
	await process_frame
	var l3 := _last_label()
	if l3 == null:
		_fail("致死一擊無飄字")
		_finish()
		return
	var ccol: Color = l3.get_theme_color("font_color")
	# 橙＝高飽和暖色（sat>0.7 且色相在紅～黃之間，H≈0.06~0.10）。
	# 不能用「g < pcol.g」比紅字：玩家受擊紅本身綠值就低，比較基準選錯
	# 會把合法橙字判成非橙（iter-26 實測）。HSV 才是顏色分類的正解。
	var hsv := ccol.h
	if not (ccol.r > 0.9 and ccol.s > 0.7 and hsv > 0.03 and hsv < 0.13):
		_fail("致死字非橙 %s" % str(ccol))
		_finish()
		return
	_log += "lethal_orange "
	# --- 4. 同目標堆疊：對新怪連打兩下，y 必分離
	const MONSTER := Color(1.0, 0.9, 0.55, 1)
	var chars2 := get_nodes_in_group("character")
	var v2: Node3D = null
	for c in chars2:
		if not c.is_in_group("player") and c.has_method("take_damage") \
				and float(c.get("hp")) > 0.0 and c != victim:
			v2 = c
	if v2 != null:
		v2.call("restore_vitals", 1e9, 1e9)
		v2.call("take_damage", 10.0, player)
		await process_frame
		v2.call("take_damage", 11.0, player)
		await process_frame
		var found := false
		var labels: Array = []
		var ys: Array[float] = []
		for c in _ft.get_child(0).get_children():
			if c is Label:
				labels.append(c)
				ys.append(c.position.y)
		# 新字的判別用配色（新字＝暖白 MONSTER）＋x 相同 y 分離：
		# _last_label 不可靠——queue_free 要等幀尾，children 尾項可能是幽靈
		for i in labels.size():
			for j in range(i + 1, labels.size()):
				var a: Label = labels[i]
				var b: Label = labels[j]
				if absf(a.position.x - b.position.x) < 30.0 \
						and absf(a.position.y - b.position.y) > 15.0 \
						and a.get_theme_color("font_color") == MONSTER \
						and b.get_theme_color("font_color") == MONSTER:
					found = true
		if not found:
			_fail("同目標連擊未疊字（y 不分離：%s）" % str(ys))
			_finish()
			return
		_log += "stacked "
	# --- 5. 錨點跟隨：挪動受擊者，新字位置必變（新字用 text 認領）
	if v2 != null and float(v2.get("hp")) > 0.0:
		var pos0 := v2.global_position
		v2.call("take_damage", 12.0, player)
		await process_frame
		var la := _label_with_text("12")
		var xa := la.position.x
		var ya := la.position.y
		v2.global_position = pos0 + Vector3(3.0, 0.0, 0.0)
		v2.call("take_damage", 13.0, player)
		await process_frame
		var lb := _label_with_text("13")
		if absf(lb.position.x - xa) < 2.0 and absf(lb.position.y - ya) < 2.0:
			_fail("挪動 3m 後飄字螢幕位置不動＝未釘世界座標")
			_finish()
			return
		_log += "follows "
	# --- 6. 生命週期：等 LIFETIME(0.9s)+餘裕，飄字全清
	var guard := 0
	while _count() > 0 and guard < 150:
		await process_frame
		guard += 1
	if _count() > 0:
		_fail("生命週期到期仍有 %d 個飄字未自毀" % _count())
		_finish()
		return
	_log += "lifetime_clear "
	_finish()
