extends Node
## iter-15 BOSS 怒吼特效驗證（以場景子節點執行，正常場景處理鏈內跑，
## 由 tests/roar_probe.gd 啟動——同 death_test 範式）：
## 1. Main 場景玩家踏入 boss_activate_range → AI 怒吼：RingFx autoload 生成雙聲波環
## 2. CameraShake → CameraRig trauma 疊加（鏡頭微震生效）
## 3. trauma 按速率衰減歸零；環生命期結束後自毀不洩漏
##
## 相位機不靠固定幀數：probe 掛進樹的時機隨換場延遲漂移，headless 物理幀
## 又慢（實測 ~5.7 幀/秒），固定閘門會錯位。全部改成「條件達成才進下一相」，
## 只用 _frames 設寬容上限防卡死。

var _frames := 0
var _phase := 0
var _trauma_peak := 0.0
## 本測試自己操控的玩家。BOSS 會追擊，phase 1 每幀把它壓回激活圈——
## 不能用 get_first_node_in_group 反覆抓：場上有主選單展示玩家，「第一個」不可靠。
var _my_player: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _main() -> Node:
	if _my_player != null and is_instance_valid(_my_player):
		return _my_player.get_parent()
	var pl := get_tree().get_first_node_in_group("player")
	return pl.get_parent() if pl != null and is_instance_valid(pl) else null


func _rig() -> Node:
	var m := _main()
	return m.get_node_or_null("Player/CamPivot") if m != null else null


func _fail(msg: String) -> void:
	print("ROARTEST FAIL: ", msg)
	get_tree().quit(1)


func _physics_process(_delta: float) -> void:
	_frames += 1
	match _phase:
		0:
			# 等 Main 場景玩家＋BOSS＋相機就緒（只認父節點是 Main 的玩家：
			# /root/MainMenu 下的展示玩家不在激活圈邏輯內，抓錯永不怒吼）
			if _my_player != null and is_instance_valid(_my_player):
				return
			var player: Node = null
			for p in get_tree().get_nodes_in_group("player"):
				if p != null and is_instance_valid(p) and p.get_parent().name == "Main":
					player = p
					break
			var boss := get_tree().get_first_node_in_group("boss_warlord")
			if boss == null or player == null or _rig() == null:
				if _frames > 900:
					_fail("boss/player/rig missing (boss=%s player=%s rig=%s)" % [boss, player, _rig()])
				return
			_my_player = player
			_phase = 1
		1:
			# 每幀把玩家壓在激活圈（10m）內直到怒吼：環≥2＋trauma>0 才過相
			if _my_player == null or not is_instance_valid(_my_player):
				_fail("player vanished")
				return
			var b1 := get_tree().get_first_node_in_group("boss_warlord")
			if b1 != null:
				_my_player.global_position = b1.global_position + Vector3(6.0, 0.0, 0.0)
			_trauma_peak = maxf(_trauma_peak, float(_rig().get("_trauma")))
			if get_tree().get_nodes_in_group("roar_ring").size() >= 2 and _trauma_peak > 0.0:
				_phase = 2
				_frames = 0
			elif _frames > 900:
				_fail("roar never fired (rings=%d trauma=%f)" % [
					get_tree().get_nodes_in_group("roar_ring").size(), _trauma_peak,
				])
		2:
			# 怒吼後再跑 90 物理幀：trauma（0.5s）衰完、環（0.7s 生命）自毀
			if _frames < 90:
				_trauma_peak = maxf(_trauma_peak, float(_rig().get("_trauma")))
				return
			if float(_rig().get("_trauma")) > 0.001:
				_fail("trauma not decayed: %f" % float(_rig().get("_trauma")))
				return
			if get_tree().get_nodes_in_group("roar_ring").size() != 0:
				_fail("rings leaked: %d" % get_tree().get_nodes_in_group("roar_ring").size())
				return
			print("ROARTEST PASS (rings=2 peak_trauma=%.2f)" % _trauma_peak)
			get_tree().quit(0)
