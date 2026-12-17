extends Node
## NPC 互動閘門（iter-36）：掛 Main 下的普通 Node。
## 玩家按 interact（E）→ 找最近 range 內 NPC → DialogueSystem.open_dialogue。
##
## 為什麼不是玩家腳本自管：玩家與世界解耦（分層鐵律），互動目標查找
## 屬於場景編排層。觸控端 TouchControls 的「交談」按鈕經TouchControls
## 自己的觸控注入按 interact action，本閘門不用改一行。
##
## 對話開啟時樹已 paused（DialogueSystem 自管）：本節點 stop processing
## 就不會重複開；對話結束自動恢復（PROCESS_MODE_PAUSABLE 預設）。

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("interact"):
		return
	var gm := get_node_or_null("/root/GameManager")
	if gm == null or gm.state != gm.AppState.PLAYING:
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var director := get_node_or_null("../WorldDirector")
	if director == null:
		return
	var ds := director.get_node_or_null("DialogueSystem")
	if ds == null or bool(ds.call("is_open")):
		return
	var best: Node = null
	var best_d := INF
	for n in get_tree().get_nodes_in_group("npc"):
		if not bool(n.get("in_range")):
			continue
		var d: float = player.global_position.distance_squared_to(
			(n as Node3D).global_position)
		if d < best_d:
			best_d = d
			best = n
	if best == null:
		return
	# Eat the input only when a conversation actually starts（否則 E 还要
	# 漏給玩家狀態機等其他監聽者）
	if bool(ds.call("open_dialogue", best.get("def"), best)):
		get_viewport().set_input_as_handled()
