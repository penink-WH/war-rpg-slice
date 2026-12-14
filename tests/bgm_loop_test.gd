extends SceneTree
## BGM 循環點驗證（headless）：Main.load_bgm() 回傳的串流必須是
## LOOP_FORWARD、loop_begin=0、loop_end=132300（3 秒 @44.1kHz），
## 且落在 data 範圍內。整檔循環（舊行為 = data 尾端）視為 FAIL。

const EXPECT_END := 132300


func _process(_delta: float) -> bool:
	var main_script := load("res://scripts/main/Main.gd")
	var stream: AudioStreamWAV = main_script.load_bgm()
	if stream == null:
		print("BGMTEST FAIL: load_bgm() returned null")
		quit(1)
		return true
	var frames := stream.data.size() / 2
	var ok := true
	if stream.loop_mode != AudioStreamWAV.LOOP_FORWARD:
		print("BGMTEST FAIL: loop_mode=", stream.loop_mode)
		ok = false
	if stream.loop_begin != 0:
		print("BGMTEST FAIL: loop_begin=", stream.loop_begin)
		ok = false
	if stream.loop_end != EXPECT_END:
		print("BGMTEST FAIL: loop_end=", stream.loop_end, " expect ", EXPECT_END)
		ok = false
	if stream.loop_end <= 0 or stream.loop_end > frames:
		print("BGMTEST FAIL: loop_end out of range (frames=", frames, ")")
		ok = false
	print("BGMTEST ", "PASS" if ok else "FAIL",
		" (frames=", frames, " loop=", stream.loop_begin, "..", stream.loop_end, ")")
	quit(0 if ok else 1)
	return true
