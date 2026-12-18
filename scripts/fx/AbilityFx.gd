extends RefCounted
## 技能特效統一生成入口（2026-12-18）。
## 使用方式：`const AbilityFx := preload("res://scripts/fx/AbilityFx.gd")`
## （不靠 class_name，--script 測試模式也能解析）。
## 所有特效掛在 current_scene 下，跟著場景切換自然清理。

const SLASH_ARC := preload("res://scripts/fx/SlashArcFx.gd")
const FLASH := preload("res://scripts/fx/FlashFx.gd")
const SHIELD := preload("res://scripts/fx/ShieldFx.gd")
const HEAL := preload("res://scripts/fx/HealFx.gd")
const ONE_SHOT := preload("res://scripts/fx/OneShotFx.gd")
const SPARK_TEX := "res://assets/textures/fx/spark.png"
const DUST_TEX := "res://assets/textures/fx/dust_smoke.png"


static func _scene(tree: SceneTree) -> Node:
	if tree == null:
		return null
	var sc := tree.current_scene
	if sc == null:
		sc = tree.root
	return sc


static func spawn_node(tree: SceneTree, n: Node, pos: Vector3) -> void:
	var sc := _scene(tree)
	if sc == null or n == null:
		return
	sc.add_child(n)
	if n is Node3D:
		(n as Node3D).global_position = pos


## 彎月斬擊刀光：pos 是施放者腳底，yaw＝面朝方向（模型 +Z）。
static func slash_arc(tree: SceneTree, pos: Vector3, yaw: float, radius := 2.0,
		color := Color(1.0, 0.93, 0.78), tilt := -0.55, duration := 0.24) -> void:
	var fx := SLASH_ARC.new() as Node3D
	fx.set("radius", radius)
	fx.set("color", color)
	fx.set("tilt", tilt)
	fx.set("duration", duration)
	spawn_node(tree, fx, pos + Vector3(0.0, 1.05, 0.0))
	fx.rotation.y = yaw


## 瞬閃光球＋點光。
static func flash(tree: SceneTree, pos: Vector3, color := Color(1.0, 0.82, 0.45),
		size := 0.55, light_range := 4.5) -> void:
	var fx := FLASH.new() as Node3D
	fx.set("color", color)
	fx.set("size", size)
	fx.set("light_range", light_range)
	spawn_node(tree, fx, pos)


## 一次性粒子爆散（火花／星塵／塵土）。
static func burst(tree: SceneTree, pos: Vector3, color := Color(1.0, 0.85, 0.5),
		count := 22, speed := 5.0, size := 0.22, tex_path := SPARK_TEX,
		lifetime := 0.45, gravity := -8.0, additive := true, energy := 2.2) -> void:
	var sc := _scene(tree)
	if sc == null:
		return
	var root := ONE_SHOT.new() as Node3D
	var p := GPUParticles3D.new()
	p.amount = count
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 0.95
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = speed * 0.45
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0, gravity, 0)
	pm.scale_min = size * 0.5
	pm.scale_max = size
	pm.color = Color(color.r, color.g, color.b, 1.0)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture1D.new()
	gt.gradient = ramp
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.22)
	var qm := StandardMaterial3D.new()
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	if ResourceLoader.exists(tex_path):
		qm.albedo_texture = load(tex_path) as Texture2D
	qm.albedo_color = color
	if energy > 0.0:
		qm.emission_enabled = true
		qm.emission = Color(color.r, color.g, color.b)
		qm.emission_energy_multiplier = energy
	q.material = qm
	p.draw_pass_1 = q
	root.add_child(p)
	sc.add_child(root)
	if root is Node3D:
		(root as Node3D).global_position = pos


## 腳邊塵土（閃避／位移起步）。
static func dust(tree: SceneTree, pos: Vector3) -> void:
	burst(tree, pos + Vector3(0.0, 0.15, 0.0), Color(0.72, 0.64, 0.52, 0.55),
		14, 2.0, 0.55, DUST_TEX, 0.55, -1.0, false, 0.0)


## 盾牆護盾罩：同一個玩家只留一個，重複施放延長時長。
static func shield_wall(tree: SceneTree, target: Node3D, duration: float,
		color := Color(1.0, 0.82, 0.4)) -> void:
	if tree == null or target == null:
		return
	for n in tree.get_nodes_in_group("shield_fx"):
		if is_instance_valid(n) and n.has_method("refresh"):
			n.call("refresh", duration)
			return
	var fx := SHIELD.new() as Node3D
	fx.set("follow", target)
	fx.set("duration", duration)
	fx.set("color", color)
	var sc := _scene(tree)
	if sc == null:
		return
	sc.add_child(fx)
	fx.global_position = target.global_position


## 聖光術：金色光柱＋光環＋上升光粒。
static func heal(tree: SceneTree, pos: Vector3, radius := 1.0) -> void:
	var fx := HEAL.new() as Node3D
	fx.set("radius", radius)
	spawn_node(tree, fx, pos)
