extends Node

var frames := 0
var pl: Node3D
var t: Node
var shot := false
var shot2 := false

func _process(_d: float) -> void:
	frames += 1
	if frames == 100:
		Input.action_press("move_right")
	if frames == 102:
		pl.machine.transition(&"Dodge")
		print("EA dodge en=", t.get("_enabled"))
	if frames == 108 and not shot:
		shot = true
		print("EB pos=", pl.global_position)
		var img := get_tree().root.get_viewport().get_texture().get_image()
		img.save_png("/tmp/e_dodge1.png")
		print("EC saved")
	if frames == 112 and not shot2:
		shot2 = true
		t.call("stop")
		var arr: Array = t.get("_shells") as Array
		var i := 0
		for rec in arr:
			var sh := rec.node as Node3D
			sh.global_position = pl.global_position + Vector3(-1.5 + i * 1.5, 0.0, 2.5)
			sh.set_scale(Vector3(0.55, 0.55, 0.55))
			i += 1
		print("ED nailed ", arr.size(), " shells at ", pl.global_position + Vector3(0,0,2.5))
	if shot2 and frames == 116:
		var img2 := get_tree().root.get_viewport().get_texture().get_image()
		img2.save_png("/tmp/e_nailed2.png")
		print("EE saved2")
		Input.action_release("move_right")
		get_tree().quit()

func _ready() -> void:
	var tree := get_tree()
	await tree.process_frame
	t = tree.root.get_node("AfterImageTrails")
	var sc: Node = load("res://scenes/main/Main.tscn").instantiate()
	tree.root.add_child(sc)
	for i in 90:
		await tree.process_frame
	pl = tree.get_first_node_in_group("player") as Node3D
