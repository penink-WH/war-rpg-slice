class_name ItemDef
extends Resource
## 裝備／消耗品資料（唯一數值來源，放 resources/items/*.tres）。
## iter-39：掉落與裝備系統（checklist #9）的資料層——零邏輯、純數值。

## 稀有度（分級用，UI 配色與掉率加權的依據）
enum Rarity { COMMON, UNCOMMON, RARE }

const RARITY_NAMES := {
	Rarity.COMMON: "普通",
	Rarity.UNCOMMON: "精良",
	Rarity.RARE: "稀有",
}

## 欄位預留契約（iter-40 商人／藥水輪接手，本輪不落地以免出現零消費欄位）：
##   @export var price: int = 0          # 商人賣價（金幣）
##   @export var heal_amount: float = 0  # 消耗品（藥水）回血量
##   @export var stackable: bool = false # 可堆疊（材料／藥水）
##
## 戰鬥數值接入點（iter-39，PlayerController.apply_gear_bonuses 單點）：
##   attack_mult_add → stats.attack_damage_mult（PlayerAttackState 出傷）
##   defense_add     → CharacterBase.take_damage 減傷
##   max_hp_add      → CharacterBase._max_hp()（血條/飄字/hurt 閾值全跟隨）
##   max_mana_add    → max_mana（施法/回魔上限）
##   mana_regen_add  → PlayerController.mana_regen（Move 態回魔基數）

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
## weapon = 武器、armor = 護甲、trinket = 飾品（3 部位，InventorySystem.SLOTS）
@export var slot: StringName = &""
@export var rarity: Rarity = Rarity.COMMON

# ── 戰鬥屬性（全部相對／絕對加值，套用在 PlayerController 單點）──
## 攻擊乘率增量（+0.25 ＝ 攻擊力 +25%，疊加進 stats.attack_damage_mult）
@export var attack_mult_add: float = 0.0
## 防禦（減傷百分比 0~0.7，疊加後在 CharacterBase.take_damage 單點扣減）
@export var defense_add: float = 0.0
## 生命上限增量（绝对值）
@export var max_hp_add: float = 0.0
## 魔力上限增量（绝对值）
@export var max_mana_add: float = 0.0
## 每秒魔力再生增量
@export var mana_regen_add: float = 0.0

# ── 掉落（依「怪物死亡事件」的 kind 加權抽取，见 InventorySystem.roll_drop）──
## 各怪物種別（warrior/mage/boss）的掉落機率 0~1。
## 用 Dictionary 而非 Array[String]：kind 在 .tres 書寫可讀、抽籤 O(1) 查表
@export var drop_chances: Dictionary = {}
## 同一怪物多個候選裝備間的相對權重（默認 1＝等權）。
## 高稀有度給低權重，期望掉率＝chance × weight/Σweights
@export var drop_weight: float = 1.0

## 稀有度字面名（UI 用；遊戲內禁 emoji，純文字）
func rarity_name() -> String:
	return String(RARITY_NAMES.get(rarity, "普通"))


## 該裝備對怪物 kind 的掉落機率（無鍵＝不掉）
func drop_chance_for(kind: String) -> float:
	return clampf(float(drop_chances.get(kind, 0.0)), 0.0, 1.0)
