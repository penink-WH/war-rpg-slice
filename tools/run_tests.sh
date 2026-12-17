#!/bin/bash
# tools/run_tests.sh — 全套測試一次跑完（每项 perl alarm 上限 180s，绝不无限挂）
# 用法: bash tools/run_tests.sh   （在项目根目录或任意处执行均可）
cd "$(dirname "$0")/.." || exit 1
GODOT=/opt/homebrew/bin/godot
LIMIT=180
# ★ 清單只列「啟動器」：extends SceneTree 的 *_test.gd 直接 --script 跑；
#   extends Node 的 *_test.gd（roar/hitstop/win/death/won_boundary/enrage/
#   slam/econ/ft/heal/trail/wave）必須跑對應 *_probe.gd 啟動器，
#   直接 --script 必噴 "doesn't inherit from SceneTree" FAIL（實測踩坑）
TESTS="smoke_test save_test region_load_test npc_dialog_test quest_test gear_test inv_ui_test audio_test bgm_loop_test ability_test skill_test progress_test whoosh_test boss_test summon_fx_test roar_probe hitstop_probe win_probe death_probe won_boundary_probe wave_probe trail_probe enrage_probe econ_probe ft_probe heal_probe slam_probe nav_reach_probe wall_align_probe"
pass=0
fail=0
failed=""
for t in $TESTS; do
  out=$(/usr/bin/perl -e 'alarm shift; exec @ARGV' $LIMIT \
      "$GODOT" --headless --path . --script "tests/$t.gd" 2>&1 | tail -40)
  if echo "$out" | grep -q "PASS"; then
    pass=$((pass+1))
    echo "PASS  $t"
  else
    fail=$((fail+1))
    failed="$failed $t"
    echo "FAIL  $t"
    echo "$out" | tail -4 | sed 's/^/      /'
  fi
done
echo "----------------------------------------"
echo "TOTAL: $pass PASS / $fail FAIL$failed"
[ $fail -eq 0 ]
