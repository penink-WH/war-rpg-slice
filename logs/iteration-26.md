# iteration-26：傷害飄字（FloatingTexts）（2026-12-15）

## 目標
戰鬥回饋缺口：命中只有頓幀＋音效，玩家看不出「打掉多少血」。本輪加
頭頂傷害飄字——受擊瞬間釘在受擊者頭頂的數字，上飘＋淡出，三檔配色
（打怪暖白／玩家挨打刺紅／致命一擊橙）。

## 變更
1. **新 autoload `scripts/fx/FloatingTexts.gd`**（project.godot 註冊）：
   - 自建 CanvasLayer(layer=10, HUD 之上)，Label 池，MAX_ACTIVE=40 丟最老。
   - 每幀 `Camera3D.unproject_position` 重投影＝飄字釘在世界錨點跟著走
     （受擊者移動、鏡頭跟隨都不脫錨）；上飘 t²（越衝越快）＋尾段 45% 淡出。
   - 同目標連續受擊往上疊字（STACK_PX=22），stacks 以 instance_id 記，
     場上無字時整批 clear（防 id 復用錯位）。
   - process_mode=ALWAYS：結算暫停照飛；頓幀時 delta 變慢＝子彈時間
     看清傷害數字，是特性不是 bug。
   - 受擊者被移除（屍體清理）→ 字跟著消失，不飄幽靈數字。
2. **掛鉤點＝`CharacterBase.take_damage`（單點）**：所有傷害（近战 sweep、
   投射物、怒吼、測試直打）天然全覆蓋，零散落改動。用
   `get_node_or_null("/root/FloatingTexts")` 字串取 autoload
   （--script 模式雷，iter-25）。
3. **新測 `tests/ft_probe.gd`（第 19 測）**六相位：打怪文字正確＋layer
   壓 HUD 上／玩家受擊紅字／致死橙字／同目標連擊 y 軸疊字分離／
   挪動 3m 字的螢幕位置必變（釘世界非釘螢幕）／LIFETIME 後全自毀。
4. **ScreenshotMode `--ft-shot`**：玩家釘場心、留兩怪凍側前、每 12 幀
   take_damage 同一隻，第 19 幀截「兩字共存且疊高」瞬間。

## 驗證鏈
- `--import` 0 錯 → `--quit-after 240` 0 SCRIPT ERROR → **19 測全 PASS**
  （18 既有＋ft_probe）→ macOS export 0 error（dmg checksum VALID）→
  實跑 `--shots-dir` exit 0、0 SCRIPT/SHADER ERROR。
- 截圖親眼確認：`--ft-shot` 首截發現兩字同幀各釘各頭（分打兩怪看不出
  疊字）→ 改成集中打一隻，二截清楚看到「18/18」在怪頭頂疊出高度差；
  常規 shot_1..3＋menu 全正常，繁中無亂碼無 emoji。

## 關鍵雷（必讀）
- **顏色分類用 HSV 不用 RGB 互比**：「橙＝綠值介於紅與白之間」這種判據
  會把合法橙字（H≈0.075, S=0.88）誤殺——玩家受擊紅的綠值本来就低。
  用 `color.h`/`color.s` 直接分色相區間才是正解。
- **`queue_free` 的節點在幀尾才離樹**：測試用「children 尾項＝最新字」會
  抓到幽靈節點；新字要用手上獨有的座標辨認（同文字可能撞車，不行）。
- **`restore_vitals` 的 hp 有 clampf 下限 1.0**：想壓到殘血直接 `set("hp", 1.0)`，
  不要指望傳 0。
- **飄字这类「釘 3D 錨點的 UI」放自建 CanvasLayer(layer=10) 而不是塞 HUD**：
  HUD 是 PROCESS_MODE_ALWAYS＋結算面板會蓋字；獨立層不受場景暫停/結算
  生命週期影響，也不被 HUD 的 find_children 字體巡邏誤傷。
