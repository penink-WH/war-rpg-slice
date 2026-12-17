extends SceneTree
## 八招式閉環驗證（iter-41）：玩家 abilities 應為 8 個（slash/fireball/dodge/
## dash_slash/frost_nova/chain_lightning/shield_wall/field_heal），dodge 為
## 資料驅動（resources/abilities/Dodge.tres）：try_cast 成功後扣魔、
## 進冷卻、狀態機切到 Dodge；冷却中 can_use=false。

var _frames := 0
var _main: Node = null
var _done := false


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("ABILTEST FAIL: cannot load Main.tscn")
		quit(1)
		return
	_main = ps.instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 55 and not _done:
		_done = true
		await _run()
		return true
	return false


func _run() -> void:
	var ok := true
	var player := _main.get_node_or_null("Player")
	if player == null or not player.has_method("try_cast"):
		print("ABILTEST FAIL: no player")
		quit(1)
		return
	var abs: Array = player.abilities
	if abs.size() != 8:
		print("ABILTEST FAIL: abilities=", abs.size(), " expect 8")
		ok = false
	# --script 模式无 class_name 全域：招式資料用 id 欄位辨認，不 cast AbilityData
	var dodge: Variant = null
	for ab in abs:
		if ab.id == &"dodge":
			dodge = ab
	if dodge == null:
		print("ABILTEST FAIL: dodge ability missing")
		quit(1)
		return
	if dodge.cooldown <= 0.0 or dodge.mana_cost <= 0.0:
		print("ABILTEST FAIL: dodge not data-driven (cd=",
			dodge.cooldown, " mana=", dodge.mana_cost, ")")
		ok = false
	# 施放前：無冷卻、魔力足夠
	var mana_before: float = float(player.mana)
	if not player.can_use(dodge):
		print("ABILTEST FAIL: dodge unusable at start")
		ok = false
	if not player.try_cast(dodge):
		print("ABILTEST FAIL: try_cast(dodge) returned false")
		ok = false
	if player.mana >= mana_before:
		print("ABILTEST FAIL: dodge did not spend mana")
		ok = false
	if player.cooldowns.get(&"dodge", 0.0) <= 0.0:
		print("ABILTEST FAIL: dodge cooldown not set")
		ok = false
	if player.can_use(dodge):
		print("ABILTEST FAIL: dodge usable during cooldown")
		ok = false
	# 狀態機應該進 Dodge（try_cast 同步 transition，setup 後 current 即 Dodge）
	if player.machine == null or player.machine.current == null \
			or player.machine.current.name != &"Dodge":
		var cur := "null"
		if player.machine != null and player.machine.current != null:
			cur = String(player.machine.current.name)
		print("ABILTEST FAIL: state after cast=", cur, " expect Dodge")
		ok = false
	print("ABILTEST ", "PASS" if ok else "FAIL",
		" (abilities=8, mana ", mana_before, "->", player.mana,
		", cd=", player.cooldowns.get(&"dodge", 0.0), ")")
	if is_instance_valid(_main) and _main.has_method("_shutdown_bgm"):
		_main.call("_shutdown_bgm")
	await process_frame
	quit(0 if ok else 1)
