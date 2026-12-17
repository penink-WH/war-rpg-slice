class_name QuestDef
extends Resource
## 任務定義（iter-37）。全部數值與目標在 .tres，QuestSystem 零遊戲數值。
##
## 生命週期（QuestSystem 管理）：
##   AVAILABLE（NPC 可派）→ ACTIVE（玩家接取）→ COMPLETE（達標）→ DONE（交付）。
## 前置任務未 DONE 的任務在 QuestSystem 內顯示為 LOCKED，NPC 不派工。

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""

## 派工/交付 NPC（對應 resources/npcs/*.tres 的 id）
@export var npc_id: StringName = &""

## 前置任務 id（全部 DONE 才可接取）
@export var requires: Array[StringName] = []

## 目標型別："kill"（殲滅）| "collect"（聖物）。"boss"＝goal_target 填 BOSS 場景名
@export var goal_type: String = "kill"
## kill 的目标怪場景名（SkeletonWarrior / SkeletonMage / BoneWarlord），
## 空字串＝任意怪
@export var goal_target: String = ""
@export var goal_count: int = 1

## 獎勵：經驗／金幣。iter-37 階段由 DialogueSystem 轉接 quest_completed
## 給旁觀者（HUD/存檔）；成長與經濟系統（iter-38）接入後入帳。
@export var xp_reward: int = 50
@export var gold_reward: int = 0

## 交付後解鎖的 NPC id（NpcRegistry，空字串＝無）
@export var unlock_npc_id: StringName = &""

## 交付後對玩家說的謝詞（對話樹 "turnin" 節點缺省時用）
@export_multiline var turn_in_text: String = ""
