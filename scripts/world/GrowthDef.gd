class_name GrowthDef
extends Resource
## ProgressSystem 的成長曲線（checklist #13）。分層鐵律：等級/經驗/每級
## 成長量/技能點增量全部在這份資源裡，ProgressSystem 代碼零平衡數值。
##
## 數值來源：xp_curve 按「Lv1→2 起每級所需」排；單怪 xp_reward 見
## resources/monsters/*.tres（warrior 20／mage 30／boss 150），
## 任務 xp_reward 見 resources/quests/*.tres（40–80）。
## 曲線以「競技場一圈（≈30 怪 ≈ 700xp）到 Lv3、清完四區＋任務到
## Lv7~8、世界王與支線補滿 Lv10」為設計目標（iter-41 實測見 progress_test）。

## 等級上限（#13 契約：1–10）
@export var max_level: int = 10
## 升到下一級所需經驗（索引 0 = Lv1→2）
@export var xp_curve: Array[int] = [100, 150, 220, 300, 400, 520, 660, 820, 1000]
## 每級自動成長
@export var hp_per_level: float = 12.0
@export var mana_per_level: float = 8.0
## 每級攻擊乘算成長（+8%）
@export var attack_mult_per_level: float = 0.08
## 每級技能點
@export var points_per_level: int = 1
## 技能點單項增量（spend_point）
@export var attack_mult_per_point: float = 0.05
@export var hp_per_point: float = 10.0
@export var mana_per_point: float = 6.0
