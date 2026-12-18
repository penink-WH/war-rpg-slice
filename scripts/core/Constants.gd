class_name Constants
## 全域常數（魔法數字唯一出處）

const GRAVITY := 18.0
const PLAYER_TURN_SPEED := 12.0
const CAMERA_SPRING_DISTANCE := 5.0
const CAMERA_SPRING_HEIGHT := 1.3
## 俯仰角（pivot.rotation.x）：負值＝相機抬高俯視，正值＝壓低仰視。
## 2026-12-18 修：舊CameraRig把相機位置又sin/cos一次、疊在已旋轉的
## pivot底下的二次旋轉，pitch一有值相機就掉到地面（玩家背影塞滿畫面）。
const CAMERA_PITCH_MIN := -1.15
const CAMERA_PITCH_MAX := 0.22
const CAMERA_PITCH_DEFAULT := -0.32
const MOUSE_SENSITIVITY_DEFAULT := 0.0025
const HIT_KNOCKBACK := 2.0
const RESPAWN_DELAY := 2.5
## 死亡結算面板顯示多久後自動回到主選單（玩家不必用滑鼠點按鈕）
const DEFEAT_MENU_DELAY := 4.0
const SAVE_PATH := "user://save1.json"
const SETTINGS_PATH := "user://settings.cfg"
const ENGINE_VERSION := "0.1.0"
