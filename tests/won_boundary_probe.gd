extends SceneTree
## won_boundary_probe.gd — won_boundary_test.gd 的 --script 啟動器。
## 同 win_probe／death_probe 範式：--script 模式下 Godot 仍會載入主場景
## （Main）並 change_to 成 current_scene，probe 只負責把測試節點掛上 root，
## 由測試自己的相位機跑「Main→邊界存檔→選單→按繼續遊戲→驗收」。
## ★ probe 自己絕對不做任何 change_scene：實測踩過大坑——probe 在
## _initialize 裡 change_scene_to_packed(Main) 會與引擎內建的初始換場
## 疊成 pending 佇列，測試 phase 1 再換場時兩筆換場互相踩，場景在
## Main↔MainMenu 間亂跳、局永遠建不起來。初始換場交給引擎，
## 後續換場全部由測試節點在 _process 裡逐幀驅動。
## ★ 進場前把上一跑殘留的 load_pending meta 清掉（髒 meta 讓 Menu._ready
## 誤啟 ContinueBtn，實測踩過）。存檔不預刪：phase 0 一定會寫出新的
## 邊界存檔覆蓋，且刪檔在某些 run 裡疑似觸發 SceneTree 換場異常


func _initialize() -> void:
	var gm := root.get_node_or_null("GameManager")
	if gm != null and gm.has_meta("load_pending"):
		gm.remove_meta("load_pending")
	var ts: Script = load("res://tests/won_boundary_test.gd")
	var probe := Node.new()
	probe.set_script(ts)
	probe.name = "WonBoundProbe"
	root.add_child(probe)
	# iter-41：引擎初始換場不再自動發生（實測：工作樹新增 autoload
	# ProgressSystem 後，--script 局的 current_scene 恆為 null、Main 從不
	# 進場，phase 0 干等 4000 幀）。改由 probe 在 _initialize 顯式建 Main
	# 並 set_current_scene——這仍是「probe 不做 change_scene」契約：
	# 不經換場佇列、不與任何 pending 換場疊（save_test L31 同範式）。
	# 實測 PASS（引擎自動換場回來的 run 也照 PASS，雙態相容）
	var main: Node = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	set_current_scene(main)
