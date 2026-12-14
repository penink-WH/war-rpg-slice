extends Control
## HUD：HP/魔力條、招式冷卻、任務進度。純 Control 繪製 + Noto 字體，無 emoji。

@onready var hp_bar: ProgressBar = %HpBar
@onready var mp_bar: ProgressBar = %MpBar
@onready var quest_label: Label = %QuestLabel
@onready var slash_cd: Label = %SlashCd
@onready var fire_cd: Label = %FireCd
@onready var result_panel: Panel = %ResultPanel
@onready var result_label: Label = %ResultLabel

var _player: PlayerController = null
var _fonts: Font = null


func _ready() -> void:
	_fonts = load("res://assets/fonts/NotoSansTC.ttf")
	apply_font()
	GameManager.player_hp_changed.connect(_on_hp)
	GameManager.player_mana_changed.connect(_on_mana)
	GameManager.game_won.connect(func(): _show_result(true))
	GameManager.game_lost.connect(func(): _show_result(false))
	result_panel.visible = false
	_update_quest()


func apply_font() -> void:
	if _fonts == null:
		return
	for n in find_children("*", "Label", true, false):
		(n as Label).add_theme_font_override("font", _fonts)
	for n in find_children("*", "Button", true, false):
		(n as Button).add_theme_font_override("font", _fonts)


func _process(_delta: float) -> void:
	if _player == null:
		for c in get_tree().get_nodes_in_group("player"):
			if c is PlayerController:
				_player = c
				break
	if _player != null:
		slash_cd.text = _cd_text(_player, &"slash", "左鍵 斩击")
		fire_cd.text = _cd_text(_player, &"fireball", "E 火球")


func _cd_text(p: PlayerController, id: StringName, label_s: String) -> String:
	var cd: float = p.cooldowns.get(id, 0.0)
	if cd > 0.05:
		return "%s  %.1fs" % [label_s, cd]
	return label_s


func _on_hp(hp: float, max_hp: float) -> void:
	hp_bar.max_value = max_hp
	hp_bar.value = hp


func _on_mana(mp: float, max_mp: float) -> void:
	mp_bar.max_value = max_mp
	mp_bar.value = mp


func _update_quest() -> void:
	quest_label.text = "任务：击败骷髅（剩 %d）｜拾取圣物 %d/%d" % [
		GameManager.monsters_alive, GameManager.relics_collected, GameManager.RELICS_REQUIRED]


func _show_result(won: bool) -> void:
	result_panel.visible = true
	result_label.text = "胜利" if won else "你死了"
	result_label.add_theme_color_override("font_color", Color(0.9, 0.75, 0.3) if won else Color(0.8, 0.25, 0.2))
	if _fonts != null:
		result_label.add_theme_font_override("font", _fonts)
