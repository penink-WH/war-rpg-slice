extends Node
## 全局遊戲狀態中樞（訊號向上、呼叫向下）

signal player_hp_changed(hp: float, max_hp: float)
signal player_mana_changed(mana: float, max_mana: float)
signal player_died
signal monster_count_changed(alive: int, total: int)
signal item_collected(item_name: String, count: int)
signal quest_completed(quest_id: StringName)
signal game_won
signal game_lost

enum AppState { BOOT, MENU, PLAYING, PAUSED, WON, LOST }

var state: int = AppState.BOOT
var monsters_alive := 0
var monsters_total := 0
var relics_collected := 0
const RELICS_REQUIRED := 3


func start_game() -> void:
	state = AppState.PLAYING
	monsters_alive = 0
	monsters_total = 0
	relics_collected = 0


## 清除上一局殘留的怪物與遺物（重開場景前呼叫）。
## 只清怪物群組：絕不能用 call_group 或把 "queue_free" 當字串方法名傳給
## CharacterBody3D——Godot 4 的字串 method 呼叫會解析到 Object.free()（同步釋放），
## 直接刪掉整個角色子樹（實測會連 Player 一起消失）。
func clear_world_entities() -> void:
	for m in get_tree().get_nodes_in_group("hostile_monster"):
		if is_instance_valid(m):
			m.queue_free()
	for r in get_tree().get_nodes_in_group("relic"):
		if is_instance_valid(r):
			r.queue_free()


## 讀檔對帳：灌入累計擊殺/拾取數。relics_collected 不在此累加——
## HUD 進度由 item_collected 訊號與 relic 群組清點負責，避免讀檔重複計數。
func apply_loaded_progress(total: int, killed: int, _relics: int) -> void:
	monsters_total = maxi(0, total)
	monsters_alive = maxi(0, monsters_total - maxi(0, killed))
	monster_count_changed.emit(monsters_alive, monsters_total)


func register_monster(m: Node) -> void:
	monsters_total += 1
	monsters_alive += 1
	monster_count_changed.emit(monsters_alive, monsters_total)


func on_monster_died(_m: Node) -> void:
	monsters_alive -= 1
	monster_count_changed.emit(monsters_alive, monsters_total)
	_check_victory()


func on_relic_collected(_item_name: String) -> void:
	# 保留 item_collected 訊號給 HUD/任務；聖物勝利門檻以 relics 群組清點為準
	relics_collected += 1
	item_collected.emit(_item_name, relics_collected)
	_check_victory()


func _check_victory() -> void:
	if state != AppState.PLAYING:
		return
	var relics_left := get_tree().get_nodes_in_group("relic").size()
	if monsters_alive <= 0 and monsters_total > 0 and relics_left <= 0:
		state = AppState.WON
		game_won.emit()


func on_player_died() -> void:
	if state == AppState.PLAYING:
		state = AppState.LOST
		player_died.emit()
		game_lost.emit()


func set_paused(paused: bool) -> void:
	if state != AppState.PLAYING and state != AppState.PAUSED:
		return
	state = AppState.PAUSED if paused else AppState.PLAYING
	get_tree().paused = paused
