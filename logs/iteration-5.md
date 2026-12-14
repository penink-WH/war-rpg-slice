# iter-5：地平線黑帶修復（遠霧＋天空/地面色統一）（2026-12-15）

## 目標
清掉 iter-2 以來的舊待辦：「主選單遠景地平線黑帶（底板外）→ 遠霧或擴大底板」。

## 完成項目
- **World.tscn 環境**：啟用 `fog_enabled`（fog_light_color 0.78/0.66/0.52、density 0.02、
  `fog_sky_affect 0.55`），ProceduralSkyMaterial 的 `ground_bottom/ground_horizon` 調亮
  貼近霧色並加 `sky_energy_multiplier 1.25`——地平線「地面下方」不再有黑色帶。
- **Menu.gd 選單背景 SubViewport 環境同步**：程式化建環境處補上相同 ground 色
  ＋fog 參數，主選單低角度鏡頭的地平線過渡自然。
- 截圖看圖確認：menu.png / shot_1 / shot_3 地平線皆為連續的暖灰漸層，無黑帶、
  無全黑、無貼圖遺失、HUD 中文正常、無 emoji。

## 驗證鏈（全過）
1. 執行期載入（非 headless）無 parse/SCRIPT ERROR（`--quit-after 300` 跑 Main）
2. smoke PASS（564 tiles / 89 props / 6 monsters / 3 relics）
3. save_test PASS（4 怪 / 2 聖物 / HP 55 / total 6）
4. macOS export `build/macos/WarRPG.zip` 78MB、日誌無 error
5. 截圖 4 張親眼看圖通過

## 關鍵雷（必讀）
- **`godot --headless --check-only` 在此專案不會自己退出**（實測掛 9 分鐘、CPU 空轉、
  無任何輸出）。改用「真跑 N 幀」驗證：`godot --headless --path . --quit-after 300`，
  看日誌有無 SCRIPT ERROR＋EXIT=0，效果等價且會正常退出。
- **`Environment.sky_max_luminance` 是坑**：設 0.45 後整片天空被壓成均勻死灰、
  ProceduralSky 漸層全滅（iter4 對比截圖可證）。不要用它壓地平線。
- **ground_bottom/ground_horizon/sky_curvature 不在 Environment 上**，在
  `ProceduralSkyMaterial`；寫錯物件會 SCRIPT ERROR Invalid assignment。
  `sky_curvature` 在 Godot 4.8 的 ProceduralSkyMaterial 上也不存在（只有 sky_rgl 等），
  誤寫同樣報 Invalid assignment。
- **volumetric fog 是 Forward+ 限定**，本專案 Mobile 渲染器直接忽略＋每次載入噴警告，
  不要開。
- 單靠 `fog_sky_affect` 0.35~0.7 都壓不住地平線「下方」黑帶——根因是 ProceduralSky
  的 ground 色太暗，必須直接把 ground_bottom/horizon 調亮至接近霧色才有續。

## 下輪待辦
- BGM 循環點改依 sample 精算。（舊）
- shot_3 截圖相機仍會拍到怪物貼臉遮主體（可讓截圖角度避開怪物或先清場）。
- 天空頂部偏灰白（黃昏感不強）——可再加深 sky_top_color 或加 sun 光暈。
