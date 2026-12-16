#!/bin/bash
# run_until_1730.sh — 每輪跑一個可驗證增量，直到 2026-12-17 17:00 本地時間硬停。
# 每輪：opencode run（prompt 內含單輪任務規則與時間上限）→ 記 runner.log。
# 任何一輪即使超時也被 timeout轮 40 分钟上限杀掉（背景轮询 + kill），绝不卡死整晚。
cd "$(dirname "$0")" || exit 1
LOG=logs/runner.log
END_H=17   # 17:00 本地（截止 17:30，留 30 分钟人工收尾缓冲）
ROUND=1

prompt() {
cat <<EOF
你是 War RPG Slice（聖戰遺蹟）專案的迭代 agent。專案根目錄就是當前工作目錄。
本輪任務（只做這一件事，做完就結束回覆，不要開啟第二件事）：

1. 先讀 logs/progress.md 最後一節與 logs/next_tasks.md（若存在），選出「可看度/穩定性」
   優先序裡最小、可驗證的一個增量（一次一個機制，不做大改）。
2. 遵守 MISSION.md 鐵律：無 emoji、無純幾何佔位、素材授權記錄、架構分層、
   resources 是唯一數值來源、StateMachine 規則。
3. 實作後跑驗證鏈（全部有時間上限，嚴禁無限等待）：
   a) /usr/bin/perl -e 'alarm 120; exec @ARGV' godot --headless --path . --quit-after 120 2>&1 | grep -c "SCRIPT ERROR"  （要 0）
   b) bash tools/run_tests.sh   （全 PASS 才算過，腳本內每項已有 180s alarm）
   c) 涉及畫面/截圖的變更才跑實跑截圖模式（非 headless，perl alarm 240 上限）。
4. 全過 → git add -A && git commit -m "iter-N: <一句話>"（N 接續 progress.md 編號）
   並追加 logs/progress.md 一節（完成/關鍵雷/下一步），commit 進去。
5. 驗證不過 → 修復重試最多 3 次；仍失敗 → git checkout 還原本輪改动，
   在 logs/progress.md 記 blocker，結束本輪。

硬性紀律：
- 現在時間若已過 16:00 本地：不許新增功能，只允許修 bug/文檔，並在本輪結尾寫
  「FREEZE_DONE」讓外層迴圈停止。
- 任何 godot headless 命令一律包 /usr/bin/perl -e 'alarm N; exec @ARGV'（N≤240）。
- 不要 export（匯出由 11:30 凍結階段統一做）。
- 不要碰 AC922 遠端機器、不要重啟任何 daemon。
- 本輪結束（成功或 blocker）都直接輸出簡短結論後退出，不要繼續下一件事。
EOF
}

while :; do
  NOW_H=$(date +%H)
  NOW_MIN=$(date +%M)
  NOW_S=$((10#$NOW_H * 60 + 10#$NOW_MIN))
  if [ $NOW_S -ge $((END_H * 60)) ]; then
    echo "$(date '+%F %T') round=$ROUND reached cutoff 17:00 — stop" >> $LOG
    break
  fi
  echo "$(date '+%F %T') round=$ROUND START" >> $LOG
  ROUND_LOG="logs/runner-round-$ROUND.log"
  # 40 分钟硬上限：背景轮询等 pid，超过 kill
  opencode run --auto --model "ac922-auto/qwen3.8-flash-next#ultra" "$(prompt)" > "$ROUND_LOG" 2>&1 &
  PID=$!
  WAITED=0
  while kill -0 $PID 2>/dev/null; do
    sleep 15
    WAITED=$((WAITED + 15))
    if [ $WAITED -ge 2400 ]; then
      kill -9 $PID 2>/dev/null
      echo "$(date '+%F %T') round=$ROUND KILLED after 2400s" >> $LOG
      break
    fi
  done
  wait $PID 2>/dev/null
  RC=$?
  echo "$(date '+%F %T') round=$ROUND END rc=$RC log=$ROUND_LOG" >> $LOG
  # 輪間清殘留 godot 進程（截圖模式孤兒）
  pkill -f "godot --path ." 2>/dev/null
  if grep -q "FREEZE_DONE" "$ROUND_LOG" 2>/dev/null; then
    echo "$(date '+%F %T') FREEZE_DONE seen — stop" >> $LOG
    break
  fi
  ROUND=$((ROUND + 1))
  sleep 5
done
