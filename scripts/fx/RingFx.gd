extends Node
## RingFx autoload：怒吼聲波環生成點。特效本體自建節點（不依賴場景樹節點），
## 換場時挂在 current_scene 下自然跟著清理。

## 在 pos 貼地生成一圈聲波環（雙環用 height 上下錯開）。
## 延後一幀掛入：呼叫點可能在物理/信號回呼中，避免「節點執行中加子節點」。
## spawn_queued：環「已建立但未入樹」的瞬間廣播（deferred add_child 比
## 任何 _process 都晚，實測群組輪詢永遠看不到新環——第 24 輪轉儲實錘）。
## 验收腳本用 preload 直接讀 fx._life 對時，與入樹與否無關。
signal spawn_queued(fx: Node3D)

## 環的掛載父節點。截圖驗收腳本會把它換成自己（autoload、永不釋放），
## 讓環脫離 BOSS／場景生命周期，截圖清場時不被一起搬走或釋放。
var target_scene: Node = null


func spawn_roar_ring(pos: Vector3, height := 0.0) -> void:
	var scene := target_scene if target_scene != null else get_tree().current_scene
	if scene == null:
		return
	var fx: Node3D = preload("res://scripts/fx/RingFxItem.gd").new()
	fx.set_meta("roar_pos", Vector3(pos.x, 0.06 + height, pos.z))
	# 未入樹不能設 global_position（!is_inside_tree 錯誤）→ 用 position：
	# 掛在場景根（原點變換）下 local == global
	fx.position = Vector3(pos.x, 0.06 + height, pos.z)
	scene.call_deferred("add_child", fx)
	spawn_queued.emit(fx)
