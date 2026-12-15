class_name CharacterStats
extends Resource
## 角色／魔物數值（放 resources/{characters,monsters}/*.tres）

@export var max_hp: float = 100.0
@export var max_mana: float = 50.0
@export var move_speed: float = 4.0
@export var run_speed: float = 6.5
@export var attack_damage_mult: float = 1.0
@export var xp_reward: int = 0
## 每秒魔力再生（資料驅動，唯一數值來源）。實測雷：狀態機 PlayerMoveState
## 另有 per-state 回魔，總回魔 = 本值 + 狀態值（移動中 4+2=6/s）；
## 平衡試算（tests/econ_probe）要以「狀態總和 + 本值」為準
@export var mana_regen: float = 4.0
