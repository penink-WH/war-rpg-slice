extends Node
## NPC 對話測試的暫停替身（iter-36）：--script 測試模式下的 root 是
## Window、沒有 SceneTree.paused，DialogueSystem 的 get_tree().paused
## 會靜默失敗。測試把 set_paused_test 綁成 pause_hook 注入 DialogueSystem
## （meta "pause_hook"），驗收暫停契約直接讀 paused_seen/paused_now。

var paused_seen := false
var paused_now := false


func set_paused_test(v: bool) -> void:
	paused_now = v
	if v:
		paused_seen = true
