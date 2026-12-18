extends State
## 施法（火球/新星/連鎖閃電）：動畫 hit_delay 時刻結算。
## ★ pending_ability 在 enter 快照進 _ab、不逐幀讀玩家欄位：realtime 局
## 攻擊→施法共用 Cast 狀態，AttackState.exit 會在 Cast.enter 之後才清
## player.pending_ability（Godot transition 順序：新 state enter 先於舊
## state exit），逐幀讀會永遠拿到 null、實測 spawned 恆 false。

var _timer := 0.0
var _spawned := false
var _duration := 1.0
var _ab: AbilityData = null
const AbilityFx := preload("res://scripts/fx/AbilityFx.gd")


func enter(_event: Variant = null) -> void:
	_timer = 0.0
	_spawned = false
	var p := char as PlayerController
	_ab = p.pending_ability
	if _ab != null and _ab.anim_name != &"" and p.anim != null and p.anim.has_animation(_ab.anim_name):
		p.anim.play(_ab.anim_name, -0.1, Animation.LOOP_NONE)
		_duration = p.anim.get_animation(_ab.anim_name).length
	else:
		char.play_state(&"Cast")
		_duration = 1.0
	# iter-41 防呆：hit_delay 超過動畫時長（或狀態無動畫）時 _timer 永遠到
	# 不了 _duration，狀態機卡在 Cast 出不來（實測踩坑）。時長下限＝
	# 出手點＋0.4s 收刀餘量。
	_duration = maxf(_duration, (_ab.hit_delay if _ab != null else 0.0) + 0.4)


func update(delta: float) -> void:
	_timer += delta
	var p := char as PlayerController
	if _ab != null and not _spawned and _timer >= _ab.hit_delay:
		_spawned = true
		_spawn(_ab, p)
	if _timer >= _duration:
		machine.transition(&"Move")


func _spawn(ab: AbilityData, p: PlayerController) -> void:
	if ab.attack_type == &"nova":
		_cast_nova(ab, p)
		return
	if ab.attack_type == &"chain":
		_cast_chain(ab, p)
		return
	if ab.projectile_scene == null:
		return
	var proj := ab.projectile_scene.instantiate() as Projectile
	if proj == null:
		return
	var sc := char.get_tree().current_scene
	if sc != null:
		sc.add_child(proj)
	# 角色模型正面＝本地 +Z（KayKit glb），面向前方時 basis.z＝朝向
	var fwd := Vector3(p.global_transform.basis.z.x, 0, p.global_transform.basis.z.z)
	var muzzle := p.global_position + Vector3(0, 1.1, 0) + fwd * 0.7
	proj.global_position = muzzle
	var dir := fwd.normalized()
	proj.launch(dir, ab.damage, p, ab.hit_vfx)
	# 出手火光＋火星
	AbilityFx.flash(char.get_tree(), muzzle, Color(1.0, 0.68, 0.28), 0.6, 5.0)
	AbilityFx.burst(char.get_tree(), muzzle, Color(1.0, 0.62, 0.22), 18, 4.5, 0.24)
	Sfx.play_at(&"fireball_cast", muzzle, -2.0, 1.1)
	# 施法風聲：延後到出手瞬間，與 cast 音疊層
	Sfx.play_at(&"spell_whoosh", muzzle, -6.0, 0.9, ab.hit_delay * 0.5)


## 冰霜新星（iter-41）：以自身為圓心的 AOE 冰爆＋減速。
## 伤害走 deal_skill_damage 總線（乘攻擊加成），減速經 hurtbox.apply_status
## → MonsterAI 的移速倍率。特效腳本自建（scripts/fx/FrostNovaFx.gd）。
func _cast_nova(ab: AbilityData, p: PlayerController) -> void:
	var radius: float = ab.aoe_radius if ab.aoe_radius > 0.0 else ab.range_m
	# 中心冰爆閃光
	AbilityFx.flash(char.get_tree(), p.global_position + Vector3(0, 0.9, 0),
		Color(0.55, 0.85, 1.0), 0.95, 7.0)
	var fx := Node3D.new()
	fx.set_script(load("res://scripts/fx/FrostNovaFx.gd"))
	fx.set("radius", radius)
	fx.position = p.position
	var sc := char.get_tree().current_scene
	if sc != null:
		sc.add_child(fx)
	var dmg := ab.damage
	var slow_pct := ab.slow_pct
	var slow_dur := ab.slow_duration
	# 先上減速再結算傷害（被冰到的怪掉血時已帶減速）；兩次同半徑查詢的
	# 命中集合一致，成本可忽略（場上怪 ≤30）。
	CombatSystem.aoe_blast(char.get_tree(), p, radius, CombatSystem.FACTION_MONSTER,
		0.0, func(box): box.call("apply_status", &"slow", slow_pct, slow_dur, p))
	for box in CombatSystem.aoe_blast(char.get_tree(), p, radius,
			CombatSystem.FACTION_MONSTER, 0.0):
		CombatSystem.deal_skill_damage(char.get_tree(), box, dmg, p)
	Sfx.play_at(&"fireball_cast", p.global_position, -3.0, 0.7)
	Sfx.play_at(&"spell_whoosh", p.global_position, -6.0, 0.7)


## 連鎖閃電（iter-41）：鎖 range 內最近敵人，之後在 chain_radius 內向
## 「未打過的最近敵人」跳 chain_jumps 下，每跳傷害 ×chain_decay。
## 折線特效 LineFx 串起所有命中點（玩家→目標1→目標2…）。
func _cast_chain(ab: AbilityData, p: PlayerController) -> void:
	var tree := char.get_tree()
	var pts := PackedVector3Array()
	pts.append(p.global_position + Vector3(0, 1.4, 0))
	var struck: Array = [p]
	var cur := p.global_position
	var dmg := ab.damage
	var first: Hurtbox = CombatSystem.nearest_hurtbox(
		tree, cur, ab.range_m, CombatSystem.FACTION_MONSTER, struck)
	var hits_total := 0
	while first != null and hits_total <= ab.chain_jumps:
		var box: Hurtbox = first
		struck.append(box.owner_char)
		pts.append(box.global_position + Vector3(0, 1.1, 0))
		CombatSystem.deal_skill_damage(tree, box, dmg, p)
		cur = box.global_position
		dmg *= ab.chain_decay
		hits_total += 1
		first = CombatSystem.nearest_hurtbox(
			tree, cur, ab.aoe_radius, CombatSystem.FACTION_MONSTER, struck)
	# 出手瞬間掌心電光（有無命中都給回饋）
	AbilityFx.flash(char.get_tree(), p.global_position + Vector3(0, 1.35, 0),
		Color(0.62, 0.86, 1.0), 0.55, 5.0)
	if hits_total > 0:
		var fx := Node3D.new()
		fx.set_script(load("res://scripts/fx/LineFx.gd"))
		fx.set("points", pts)
		var scene := tree.current_scene
		if scene != null:
			scene.add_child(fx)
		Sfx.play_at(&"fireball_cast", p.global_position, -4.0, 1.4)
		Sfx.play_at(&"spell_whoosh", p.global_position, -7.0, 1.3)


func exit() -> void:
	(char as PlayerController).pending_ability = null
