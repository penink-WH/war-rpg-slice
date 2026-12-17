extends Node3D
## 冰霜新星特效（iter-41）：貼地膨脹的冰藍環＋冰晶粒，播完自毀。
## 純程式特效節點（同 RingFxItem 慣例：VFX 不佔位場景物件）。

var radius := 6.0
var _life := 0.0
var _duration := 0.7
var _ring: MeshInstance3D = null


func _ready() -> void:
	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.rings = 24
	torus.ring_radius = 1.0
	torus.inner_radius = 0.82
	_ring.mesh = torus
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.55, 0.8, 1.0, 0.85)
	m.emission_enabled = true
	m.emission = Color(0.45, 0.75, 1.0)
	m.emission_energy_multiplier = 2.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring.material_override = m
	_ring.position = Vector3(0, 0.25, 0)
	add_child(_ring)
	# 冰晶飛散粒
	var p := GPUParticles3D.new()
	p.amount = 40
	p.lifetime = 0.6
	p.one_shot = true
	p.explosiveness = 0.9
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 110.0
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 6.5
	pm.gravity = Vector3(0, -12, 0)
	pm.scale_min = 0.05
	pm.scale_max = 0.12
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.1, 0.1)
	var qm := StandardMaterial3D.new()
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.PARTICLE_BILLBOARD_MODE_CAMERA
	qm.albedo_color = Color(0.7, 0.9, 1.0, 0.9)
	qm.emission_enabled = true
	qm.emission = Color(0.6, 0.85, 1.0)
	qm.emission_energy_multiplier = 2.0
	q.material = qm
	p.draw_pass_1 = q
	p.emitting = true
	add_child(p)
	get_tree().create_timer(2.0).timeout.connect(queue_free)


func _process(delta: float) -> void:
	_life += delta
	var t := clampf(_life / _duration, 0.0, 1.0)
	# 環由中心膨脹到 aoe_radius（ease-out）＋尾段淡出
	var r := radius * (1.0 - powf(1.0 - t, 2.0))
	_ring.scale = Vector3(maxf(r, 0.05), maxf(r, 0.05), 1.0)
	var m := _ring.material_override as StandardMaterial3D
	m.albedo_color.a = lerpf(0.85, 0.0, t * t)
	if _life >= _duration:
		queue_free()
