extends Node3D
## 世界錨定光源：_ready 時把自己設成 globallyUnshaded 的 fake full-bright，
## 並用 emissive 覆蓋下層材质的 emissive（不污染共享材质執行期狀態）。
## 僅供測試/過渡場景使用。

@export var light_color := Color(1.0, 0.55, 0.18)
@export var energy := 2.0
@export var omni_range := 6.0


func _ready() -> void:
	var light := OmniLight3D.new()
	light.light_color = light_color
	light.omni_range = omni_range
	light.omni_attenuation = 1.3
	light.shadow_enabled = false
	add_child(light)


func _process(_d: float) -> void:
	visible = true
