class_name AbilityData
extends Resource
## 招式資料（唯一數值來源，放 resources/abilities/*.tres）

@export var id: StringName
@export var display_name: String = ""
## melee = 揮擊即時判定；projectile = 發射投射物
@export var attack_type: StringName = &"melee"
@export var damage: float = 10.0
@export var mana_cost: float = 0.0
@export var cooldown: float = 1.0
@export var range_m: float = 2.0
## 動畫播放多久後開啟命中判定（秒）
@export var hit_delay: float = 0.35
## 判定窗寬（秒）
@export var hit_window: float = 0.2
## 施放動畫片段名（skinned glb 內建）
@export var anim_name: StringName = &"1H_Melee_Attack_Slice_Diagonal"
## 投射物場景（attack_type == projectile 時必填）
@export var projectile_scene: PackedScene
## VFX 場景（命中特效）
@export var hit_vfx: PackedScene
