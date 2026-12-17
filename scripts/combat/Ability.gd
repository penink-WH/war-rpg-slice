class_name AbilityData
extends Resource
## 招式資料（唯一數值來源，放 resources/abilities/*.tres）
##
## iter-41 擴充：attack_type 新增 nova / dash / buff / chain / heal 五型，
## 各型專屬欄位在下方標註；melee/projectile/dodge 的既有語義零變動。

@export var id: StringName
@export var display_name: String = ""
## melee = 揮擊即時判定；projectile = 發射投射物；dodge = 無敵翻滾；
## nova = 以自身為圓心的範圍冰爆（slow_pct/slow_duration 減速）；
## dash = 向前衝刺＋路徑傷（damage_mult 倍率）；
## buff = 自我護盾（shield_amount/shield_duration 吸收傷害）；
## chain = 連鎖閃電，從最近的敵人跳 chain_jumps 下（每跳衰減 chain_decay）；
## heal = 瞬時治療（heal_amount）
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

# --- iter-41 新招式型別參照欄位（各型只讀自己那組，其餘忽略）---
## nova / chain：生效半徑（公尺）。nova 預設回退 range_m
@export var aoe_radius: float = 5.0
## nova：命中者移速倍率（0.55＝減速 45%）
@export var slow_pct: float = 1.0
## nova：減速持續（秒）
@export var slow_duration: float = 0.0
## dash：傷害＝damage×damage_mult（對衝刺路徑上的敵人）
@export var damage_mult: float = 1.0
## dash：衝刺距離（公尺）
@export var dash_distance: float = 5.0
## buff：護盾吸收量
@export var shield_amount: float = 0.0
## buff：護盾持續（秒）
@export var shield_duration: float = 0.0
## chain：從第一個目標起额外跳幾個目標
@export var chain_jumps: int = 0
## chain：每跳傷害衰減倍率
@export var chain_decay: float = 0.7
## heal：瞬時回復量
@export var heal_amount: float = 0.0
