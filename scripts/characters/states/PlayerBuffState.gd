extends State
## 增益/治療施法（iter-41 buff/heal 型）：動畫 hit_delay 時刻結算。
## buff（盾牆）→ cast_shield；heal（圣光术）→ 回血＋綠字。
## 自身結算無命中判定，時長＝動畫片長（同 Cast 的节奏）。

var _timer := 0.0
var _done := false
var _duration := 1.0
var _ab: AbilityData = null
const AbilityFx := preload("res://scripts/fx/AbilityFx.gd")


func enter(_event: Variant = null) -> void:
	_timer = 0.0
	_done = false
	var p := char as PlayerController
	# 快照（同 PlayerCastState 教訓）：不逐幀讀 player.pending_ability，
	# 時序敏感（舊狀態 exit 清欄位），enter 抓一次最穩。
	_ab = p.pending_ability
	if _ab != null and _ab.anim_name != &"" and p.anim != null and p.anim.has_animation(_ab.anim_name):
		p.anim.play(_ab.anim_name, -0.1, Animation.LOOP_NONE)
		_duration = p.anim.get_animation(_ab.anim_name).length
	else:
		char.play_state(&"Cast")
		_duration = 1.0
	_duration = maxf(_duration, (_ab.hit_delay if _ab != null else 0.0) + 0.4)


func update(delta: float) -> void:
	_timer += delta
	var p := char as PlayerController
	if _ab != null and not _done and _timer >= _ab.hit_delay:
		_done = true
		_resolve(_ab, p)
	if _timer >= _duration:
		machine.transition(&"Move")


func _resolve(ab: AbilityData, p: PlayerController) -> void:
	if ab.attack_type == &"buff":
		p.cast_shield(ab.shield_amount, ab.shield_duration)
		# 金色護盾罩跟著玩家＋胸口閃光＋火星
		AbilityFx.shield_wall(char.get_tree(), p, ab.shield_duration)
		AbilityFx.flash(char.get_tree(), p.global_position + Vector3(0, 1.05, 0),
			Color(1.0, 0.82, 0.38), 0.85, 6.0)
		AbilityFx.burst(char.get_tree(), p.global_position + Vector3(0, 1.0, 0),
			Color(1.0, 0.84, 0.42), 26, 4.0, 0.22)
		Sfx.play_at(&"pickup", p.global_position, -4.0, 0.8)
		popup_label(p, "盾墙")
	elif ab.attack_type == &"heal":
		var healed := minf(ab.heal_amount, p._max_hp() - p.hp)
		if healed > 0.0:
			p.hp += healed
			p.hp_changed.emit(p.hp, p._max_hp())
		var ft := char.get_node_or_null("/root/FloatingTexts")
		if ft != null and healed > 0.0:
			ft.call("popup_heal", p, healed)
		# 聖光柱＋金色光環＋上升光粒
		AbilityFx.heal(char.get_tree(), p.global_position)
		AbilityFx.flash(char.get_tree(), p.global_position + Vector3(0, 1.0, 0),
			Color(1.0, 0.86, 0.45), 0.8, 6.0)
		Sfx.play_at(&"pickup", p.global_position, -3.0, 1.15)


## popup_label 是 FloatingTexts 的公開入口（--script 模式走字串呼叫，
## 這裡同規：duck 取得到就-call）。
func popup_label(target: Node3D, text: String) -> void:
	var ft := char.get_node_or_null("/root/FloatingTexts")
	if ft != null:
		ft.call("popup_label", target, text)


func exit() -> void:
	(char as PlayerController).pending_ability = null
