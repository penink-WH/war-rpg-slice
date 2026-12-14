extends Node
## 把 skinned glb 內建動畫彙進 AnimationTree 的 AnimationNodeAnimation 節點。
## 用法：場景裡建 AnimationTree + AnimationNodeStateMachine，把本節點挂為 AnimationLibrary 來源太複雜，
## 改為在 _ready 由角色腳本呼叫 setup()。

const AnimLibScript := AnimationLibrary


static func build_lib(anim: Animation, names: PackedStringArray) -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	for n in names:
		if anim.has_animation(n):
			lib.add_animation(n, anim.get_animation(n))
	return lib
