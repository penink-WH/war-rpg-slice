class_name Sfx
## 音效播放門面：常用 SFX 快取 + 2D/3D 播放。缺檔靜默略過，不影響遊戲。

const DIR := "res://assets/audio/sfx/"

static var _cache := {}
static var _bus := ""


static func _ready_bus() -> void:
	if _bus == "":
		_bus = "Master" if AudioServer.get_bus_index("Master") >= 0 else ""


## 由 AudioBuses 指定實際 bus（預設 Master；Sfx bus 建立後切換）
static func set_bus(name: String) -> void:
	_bus = name


## 2D 播放（選單/HUD 類）
static func play(sound: StringName, volume_db := 0.0, pitch := 1.0) -> void:
	_play(sound, null, volume_db, pitch)


## 3D 播放（世界內定位音效）。delay_sec>0 時延後播放（用於疊層時機）
static func play_at(sound: StringName, pos: Vector3, volume_db := 0.0, pitch := 1.0, delay_sec := 0.0) -> void:
	_play(sound, pos, volume_db, pitch, delay_sec)


static func _play(sound: StringName, pos: Variant, volume_db: float, pitch: float, delay_sec := 0.0) -> void:
	_ready_bus()
	var tree := (Engine.get_main_loop() as SceneTree)
	if tree == null or tree.root == null:
		return
	var stream: AudioStream = _get_stream(sound)
	if stream == null:
		return
	var player: Node
	if pos == null:
		player = AudioStreamPlayer.new()
	else:
		var p3 := AudioStreamPlayer3D.new()
		# global_position 必須進樹後才有效（未進樹讀取變換會報
		# "!is_inside_tree()"）——先掛進 root 再設位置
		tree.root.add_child(p3)
		p3.global_position = pos
		p3.max_distance = 25.0
		player = p3
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch * randf_range(0.95, 1.05)
	player.bus = _bus
	if player.get_parent() == null:
		tree.root.add_child(player)
	player.finished.connect(player.queue_free)
	if delay_sec > 0.0:
		player.play(delay_sec)
	else:
		player.play()


static func _get_stream(sound: StringName) -> AudioStream:
	if _cache.has(sound):
		return _cache[sound]
	var path := DIR + String(sound) + ".wav"
	var st: AudioStream = null
	if ResourceLoader.exists(path):
		st = load(path)
	_cache[sound] = st
	return st
