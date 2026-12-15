extends Node
## 受擊頓幀（hit stop）：命中瞬間把 Engine.time_scale 壓低一小段，
## 刀刀有「砍到東西」的頓感。格鬥／動作遊戲標準手感。
## autoload 單位名即 HitStop（4.8 實測：class_name 與 autoload 同名會
## parse error "Class hides an autoload singleton"，不要加 class_name）。
##
## 設計取捨（皆為 Godot 4.8 實測收斂）：
##  · 全域時間開關只用 Engine.time_scale：逐節點 tween 要改每個 State，
##    且 headless 測試唯一可靠的加速/減速開關就是它（death_test 已驗）。
##  · 防重入：頓幀期間再命中只「延長＋加嚴」不疊加，不會把時間壓到 0。
##  · process_mode=ALWAYS：time_scale 壓低時本節點的 _process 也被拖慢，
##    ALWAYS 讓它在暫停與慢速中都每幀活著，是最後一道「別把慢動作
##    拖進暫停/換場」的閘。
##  · 計時每幀至少推 1/60 真實秒：headless 無 vsync 時一幀真實時間可
##    小到 ms 級，純 delta 累加會讓 0.06s 頓幀拖上百幀；60fps 實機
##    delta 本來就 ≥1/60，零影響。
##  · ★ 引擎對 time_scale 有下限 clamp（實測請求 0.2 生效 ≈0.32）：
##    實機手感以「生效倍率 ≥ 引擎下限」為準，調參時先低後高試。
##  · bump 在暫停中直接忽略（不進坑）；進行中才被暫停 → _process 立刻
##    還原 1.0，絕不把慢動作留給暫停期／選單／換場後。

## 普通命中：0.06s 的 0.2 倍速（脆）
const NORMAL_SCALE := 0.2
const NORMAL_SEC := 0.06
## 重擊（怒吼／致命一擊）：0.1s 的 0.15 倍速（沉）
const HEAVY_SCALE := 0.15
const HEAVY_SEC := 0.1
## 同幀多目標連中只頓一次；兩拍之間至少間隔這麼多真實秒
const MIN_GAP_SEC := 0.12

## 剩餘頓幀（真實秒）；<=0 表示無進行中
var _remain := 0.0
var _target_scale := 1.0
var _since_last := 10.0


func _ready() -> void:
	# ALWAYS：慢速／暫停中計時器都不能凍結（見頂部註解）
	process_mode = Node.PROCESS_MODE_ALWAYS


## 每幀至少推 1/60 真實秒：headless 無 vsync 一幀可小到 ms 級。
## ★ 暫停檢查必須每幀無條件執行（在冷卻提前返回之前）：致命一擊的
## 頓幀同幀觸發 Die → 結算暫停，若冷卻期直接 return，「暫停中還壓著
## 慢動作」的閘永遠不會關，結算倒數會被慢動作拖死（death_test 實測）。
func _process(delta: float) -> void:
	var elapsed: float = clampf(minf(delta, 2.0), 1.0 / 60.0, 2.0)
	_since_last = minf(10.0, _since_last + elapsed)
	# 暫停中還壓著慢動作（觸發後才被暫停、或換場）→ 立刻還原
	if get_tree().paused:
		if _remain > 0.0:
			Engine.time_scale = 1.0
			_target_scale = 1.0
			_remain = 0.0
		return
	if _remain <= 0.0:
		return
	_remain -= elapsed
	if _remain <= 0.0:
		Engine.time_scale = 1.0
		_target_scale = 1.0


## 觸發一次頓幀。強度取較嚴的 scale；進行中再觸發 = 延長＋加嚴。
## ★ heavy 只准「即時反饋」事件呼叫（怒吼、致命一擊）。普通命中走
##   normal，讓 0.15 的 HEAVY_SCALE 保持全局最嚴值——這樣任何外部
##   程式碼（如測試用 Engine.time_scale=60 加速倒數）在頓幀窗口之後
##   設的值一定比 _target_scale 寬，_process 恢復時寫 1.0 不會把
##   外部的時間放大蓋掉。違反此約的外部值會在頓幀窗口內被還原，
##   目前 codebase 內只有 death_test 直接寫 time_scale。
func bump(heavy := false) -> void:
	if _since_last < MIN_GAP_SEC:
		return
	if get_tree().paused:
		return
	var s := HEAVY_SCALE if heavy else NORMAL_SCALE
	var dur := HEAVY_SEC if heavy else NORMAL_SEC
	_target_scale = minf(_target_scale, s)
	Engine.time_scale = _target_scale
	_remain = maxf(_remain, dur)
	_since_last = 0.0
