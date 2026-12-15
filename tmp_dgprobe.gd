extends Node

func _mk(ps: PackedScene, with_mat: bool) -> Array:
	var inst := ps.instantiate()
	var shell: Node3D = inst.get_child(0) as Node3D
	inst.remove_child(shell)
	inst.free()
	var sk: Skeleton3D = null
	var s: Array[Node] = [shell]
	while not s.is_empty():
		var n: Node = s.pop_back()
		for c in n.get_children():
			s.append(c)
		if n is Skeleton3D and sk == null:
			sk = n
		var mi := n as MeshInstance3D
		if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
			if with_mat:
				var mo := StandardMaterial3D.new()
				mo.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mo.albedo_color = Color(1.0, 0.78, 0.35)
				mo.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
				mo.emission_enabled = true
				mo.emission = Color(1.0, 0.7, 0.3)
				mo.emission_energy_multiplier = 0.6
				mo.cull_mode = BaseMaterial3D.CULL_DISABLED
				mi.material_override = mo
	return [shell, sk]

func _copy(dst: Skeleton3D, src: Skeleton3D) -> void:
	for k in src.get_bone_count():
		dst.set_bone_pose_position(k, src.get_bone_pose_position(k))
		dst.set_bone_pose_rotation(k, src.get_bone_pose_rotation(k))
		dst.set_bone_pose_scale(k, src.get_bone_pose_scale(k))

func _ready() -> void:
	var tree := get_tree()
	await tree.process_frame
	var ps: PackedScene = load("res://assets/models/characters/Knight.glb")
	var sc: Node = load("res://scenes/main/Main.tscn").instantiate()
	tree.root.add_child(sc)
	for i in 60:
		await tree.process_frame
	var pl := tree.get_first_node_in_group("player") as Node3D
	var src: Skeleton3D = null
	var st: Array[Node] = [pl.get_node("ModelRoot")]
	while not st.is_empty():
		var n: Node = st.pop_back()
		for c in n.get_children():
			st.append(c)
		if n is Skeleton3D and src == null:
			src = n
	var tf := tree.root.get_viewport().get_camera_3d().global_transform
	var basis := tf.basis.scaled(Vector3(0.55, 0.55, 0.55))
	var base := tf.origin + tf.basis.z * -2.2
	# A：正式殼材質（MIX+emission+cull off）
	var pa := _mk(ps, true)
	_copy(pa[1], src)
	pa[1].set_physics_process(false)
	pa[1].set_process(false)
	pa[0].global_transform = Transform3D(basis, base + tf.basis.x * -0.8)
	tree.root.add_child(pa[0])
	# B：探針材質（預設 MIX 但無 emission、cull 預設）
	var pb := _mk(ps, false)
	_copy(pb[1], src)
	pb[1].set_physics_process(false)
	pb[1].set_process(false)
	pb[0].global_transform = Transform3D(basis, base + tf.basis.x * 0.8)
	tree.root.add_child(pb[0])
	print("AZ0 A=正式材質 B=探針材質")
	for i in 4:
		await tree.process_frame
	var img := tree.root.get_viewport().get_texture().get_image()
	img.save_png("/tmp/az_mat.png")
	print("AZ1 saved")
	tree.quit()
