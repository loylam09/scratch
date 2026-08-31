class_name Sfx
extends Node

## 程序化音效：用 AudioStreamGenerator 实时合成短音，无需任何音频素材文件。
## 挂在场景里的 Sfx 节点上即可（game.tscn 已内置）。

const MIX_RATE: int = 44100

## 所有音效统一走的音频总线名；设置窗口用单滑块/静音控制它即可。
const SFX_BUS := "SFX"

## 会话内记忆（不写文件）：场景重载后仍能保持上一次调节的结果。
static var _last_volume: float = 1.0
static var _last_muted: bool = false

## 音量滑块感知曲线指数：p（滑块比例 0..1）→ 总线线性值 = p^VOLUME_TAPER。
## 人耳对响度是近似对数感知的，线性振幅滑块会让上半段（尤其 30%~100%）
## 的 dB 变化极小、几乎听不出，只有 30% 以下才明显变轻。用 >1 的指数做
## 「平方律」映射后，每移动一格滑块对应更均匀的响度变化，上半段灵敏度明显提升。
## 想更激进就调大（如 2.5），想更接近线性就调小（如 1.5）。
const VOLUME_TAPER := 2.0

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _coin_player: AudioStreamPlayer   # 真实金币音效播放器（music/金币.mp3），仅刮出金币时 play()
var _monster_player: AudioStreamPlayer   # 真实怪物音效播放器（music/怪物.mp3），仅刮出怪物时 play()
var _heal_player: AudioStreamPlayer   # 真实回复音效播放器（music/回复.mp3），刮出回复事件时 play()
var _win_player: AudioStreamPlayer    # 真实通关音效播放器（music/通关.mp3），关卡通过（出现下一关按钮）时 play()

func _ready() -> void:
	_ensure_sfx_bus()
	_player = AudioStreamPlayer.new()
	_player.bus = SFX_BUS
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 1.0
	_player.stream = gen
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback()
	# 真实金币音效播放器：加载 music/金币.mp3，仅在刮出金币时调用 play()。
	_coin_player = AudioStreamPlayer.new()
	_coin_player.bus = SFX_BUS
	_coin_player.stream = load("res://music/金币.mp3") as AudioStreamMP3
	add_child(_coin_player)
	# 真实怪物音效播放器：加载 music/怪物.mp3，刮出怪物时调用 play()。
	_monster_player = AudioStreamPlayer.new()
	_monster_player.bus = SFX_BUS
	_monster_player.stream = load("res://music/怪物.mp3") as AudioStreamMP3
	add_child(_monster_player)
	_monster_player.volume_linear = 0.8   # 怪物事件音效音量降低 20%（线性 0.8 = 原音量 80%）
	# 真实回复音效播放器：加载 music/回复.mp3，刮出回复事件时调用 play()。
	_heal_player = AudioStreamPlayer.new()
	_heal_player.bus = SFX_BUS
	_heal_player.stream = load("res://music/回复.mp3") as AudioStreamMP3
	add_child(_heal_player)
	# 真实通关音效播放器：加载 music/通关.mp3，关卡通过（出现下一关按钮）时调用 play()。
	_win_player = AudioStreamPlayer.new()
	_win_player.bus = SFX_BUS
	_win_player.stream = load("res://music/通关.mp3") as AudioStreamMP3
	add_child(_win_player)
	_apply_last_settings()

## 向环形缓冲推一帧带包络的正弦音。available 不足时自动截断，避免溢出。
func _push_tone(frequency: float, duration: float, volume: float, fade: float = 0.02) -> void:
	if _playback == null:
		return
	var frames: int = int(duration * MIX_RATE)
	frames = mini(frames, _playback.get_frames_available())
	var phase: float = 0.0
	for i in frames:
		var t: float = float(i) / float(MIX_RATE)
		var env: float = 1.0
		if t < fade:
			env = t / fade
		elif t > duration - fade:
			env = maxf(0.0, (duration - t) / fade)
		var sample: float = sin(phase) * volume * env
		_playback.push_frame(Vector2(sample, sample))
		phase += TAU * frequency / MIX_RATE

func scratch() -> void:
	_push_tone(1200.0, 0.05, 0.12)

func coin() -> void:
	# 优先播放真实金币音效文件；若 mp3 未加载成功则回退到程序化合成音。
	if _coin_player != null and _coin_player.stream != null:
		_coin_player.play()
	else:
		_push_tone(880.0, 0.10, 0.35)
		_push_tone(1320.0, 0.10, 0.28)

func hit() -> void:
	_push_tone(110.0, 0.22, 0.5)
	_push_tone(80.0, 0.22, 0.35)

func monster() -> void:
	# 优先播放真实怪物音效文件；若 mp3 未加载成功则回退到程序化合成音（低沉受击音）。
	if _monster_player != null and _monster_player.stream != null:
		_monster_player.play()
	else:
		_push_tone(110.0, 0.22, 0.5)
		_push_tone(80.0, 0.22, 0.35)

func heal() -> void:
	# 优先播放真实回复音效文件（替代原程序化合成音）；若 mp3 未加载成功则回退到合成音。
	if _heal_player != null and _heal_player.stream != null:
		_heal_player.play()
	else:
		_push_tone(440.0, 0.16, 0.30)
		_push_tone(660.0, 0.18, 0.26)

func shield() -> void:
	_push_tone(300.0, 0.14, 0.40)
	_push_tone(450.0, 0.14, 0.30)

func item() -> void:
	_push_tone(660.0, 0.06, 0.30)
	_push_tone(990.0, 0.10, 0.30)

func win() -> void:
	_push_tone(523.0, 0.14, 0.40)
	_push_tone(659.0, 0.14, 0.40)
	_push_tone(784.0, 0.26, 0.40)

## 关卡通过（出现「进入下一关」按钮）时的通关音效：播放 music/通关.mp3；
## 若 mp3 未加载成功则回退到程序化合成的胜利三音。
func win_level() -> void:
	if _win_player != null and _win_player.stream != null:
		_win_player.play()
	else:
		win()

func lose() -> void:
	_push_tone(330.0, 0.30, 0.40)
	_push_tone(220.0, 0.45, 0.40)

## 若 SFX 总线不存在则创建（默认路由到 Master）。
func _ensure_sfx_bus() -> void:
	if AudioServer.get_bus_index(SFX_BUS) != -1:
		return
	AudioServer.add_bus(AudioServer.bus_count)
	AudioServer.set_bus_name(AudioServer.bus_count - 1, SFX_BUS)

## 把 SFX 总线音量设为滑块比例 v(0..1)；内部经 VOLUME_TAPER 感知曲线换算为线性值后
## 再转 dB，使滑块上半段灵敏度更高（详见 VOLUME_TAPER 注释）。v=0 视为极低音量而非 -inf。
## 静态方法：无需 Sfx 节点实例即可调用，供起始页设置面板等场景使用。
static func set_volume_linear(v: float) -> void:
	Sfx._last_volume = v
	var idx := AudioServer.get_bus_index(SFX_BUS)
	if idx == -1:
		return
	var lin := clampf(v, 0.0, 1.0) ** VOLUME_TAPER
	var db := -80.0 if lin <= 0.001 else linear_to_db(lin)
	AudioServer.set_bus_volume_db(idx, db)

## 设置 SFX 总线静音。静态方法，供无 Sfx 节点的场景直接调用。
static func set_muted(muted: bool) -> void:
	Sfx._last_muted = muted
	var idx := AudioServer.get_bus_index(SFX_BUS)
	if idx == -1:
		return
	AudioServer.set_bus_mute(idx, muted)

## 启动时应用会话内记忆的最后一次设置。
func _apply_last_settings() -> void:
	set_volume_linear(Sfx._last_volume)
	set_muted(Sfx._last_muted)
