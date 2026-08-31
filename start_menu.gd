extends Control

## 起始页（主菜单）
## 布局：上方标题图（art/标题.png），其下为 HIGH SCORE（取排行榜第一分数），再下为三个半透明黑色矩形按钮。
##   - HIGH SCORE ：历史最佳，以当前排行榜第一分数为准（旧版 best.score 已废弃）
##   - START   ：进入游戏（切换到 game.tscn）
##   - SETTING ：暂未接入，保留按钮与样式，点击暂无动作
##   - TOP 5   ：进入排行榜页面（切换到 ranking.tscn）

const FONT_PATH := "res://font/fusion-pixel-12px-proportional.ttf"
const PIXEL_FONT := preload("res://font/fusion-pixel-12px-proportional.ttf")

## 背景动画配置（与游戏一致）：6x5 精灵表（背景 (2).png），共 29 帧，先正放后倒放循环。
const BG_TEX_PATH := "res://art/背景 (2).png"
const BG_COLS := 6
const BG_ROWS := 5
const BG_FRAME_COUNT := 29
const BG_FPS := 6.0
const BG_BRIGHTNESS := 1.25   # 背景整体提亮系数（与游戏相同）

@onready var _background: AnimatedSprite2D = $Background
@onready var _title: TextureRect = $Title
@onready var _high_score: Label = $HighScore
@onready var _buttons: VBoxContainer = $Buttons
@onready var _start_button: Button = $Buttons/StartButton
@onready var _setting_button: Button = $Buttons/SettingButton
@onready var _top5_button: Button = $Buttons/Top5Button

var _ui_scale: float = 1.0
var _bg_frame_size := Vector2.ZERO   # 单帧像素尺寸，供 _fit_background 缩放使用。

## 设置面板：与游戏内共用的 SettingsPanel 实例。
var _settings_panel: SettingsPanel = null


func _ready() -> void:
	_ui_scale = get_viewport().size.y / 720.0

	# 全局字体（与游戏一致），保证中文可读。
	var t := Theme.new()
	t.default_font = load(FONT_PATH)
	t.default_font_size = int(20.0 * _ui_scale)
	theme = t

	_start_button.pressed.connect(_on_start_pressed)
	_setting_button.pressed.connect(_on_settings_pressed)
	_top5_button.pressed.connect(_on_top5_pressed)

	_setup_background()
	_apply_button_style()
	_refresh_high_score()
	_layout()
	_init_settings_panel()

	if not get_viewport().size_changed.is_connected(_on_size_changed):
		get_viewport().size_changed.connect(_on_size_changed)


func _on_size_changed() -> void:
	_ui_scale = get_viewport().size.y / 720.0
	theme.default_font_size = int(20.0 * _ui_scale)
	_apply_button_style()
	_layout()


## 标题置于上方居中，按钮列位于其下方居中。
func _layout() -> void:
	var vw := get_viewport_rect().size.x
	var vh := get_viewport_rect().size.y

	# 背景由 _setup_background / _fit_background 负责铺满，这里不再处理。

	# 标题：在前一版 60% 基础上再放大一倍（=120%），并夹紧到视口宽 96%；
	# 同时限制其高度不超过视口高 55%，避免在窄/矮窗口（如 16:9）下吃掉过多垂直空间、
	# 把按钮挤到窗口底边之外。
	var title_w := vw * 0.60 * 2.0
	title_w = min(title_w, vw * 0.96)
	var title_ratio := 0.43
	if _title.texture != null:
		title_ratio = float(_title.texture.get_height()) / float(_title.texture.get_width())
	title_w = min(title_w, (vh * 0.55) / title_ratio)
	var title_h := title_w * title_ratio
	var title_y := vh * 0.06
	_title.position = Vector2((vw - title_w) / 2.0, title_y)
	_title.size = Vector2(title_w, title_h)

	# 标题区域底边。
	var title_bottom := title_y + title_h

	# 历史最佳（HIGH SCORE）：位于标题与第一个按钮之间，水平居中、白字带阴影保证可读。
	var hs_font := int(32.0 * _ui_scale)
	_high_score.add_theme_font_override("font", PIXEL_FONT)
	_high_score.add_theme_font_size_override("font_size", hs_font)
	_high_score.add_theme_color_override("font_color", Color.WHITE)
	_high_score.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.6))
	_high_score.add_theme_constant_override("font_shadow_offset_x", int(2.0 * _ui_scale))
	_high_score.add_theme_constant_override("font_shadow_offset_y", int(2.0 * _ui_scale))
	var hs_h := hs_font * 1.2
	var hs_y := title_bottom + vh * 0.004
	_high_score.position = Vector2(0.0, hs_y)
	_high_score.size = Vector2(vw, hs_h)

	# 按钮列：固定为视口宽 ~40%（不再随标题放大而变宽），
	# 紧贴 HIGH SCORE 下方，并整体上移一点。
	var btn_w := vw * 0.40
	var btn_h := vh * 0.055
	var gap := vh * 0.017
	var block_h := 3.0 * btn_h + 2.0 * gap
	var buttons_y := hs_y + hs_h + vh * 0.003
	# 保证最下方按钮不碰到窗口底边（至少留 5% 余量），必要时整体上移。
	var min_bottom := vh * 0.05
	buttons_y = min(buttons_y, vh - block_h - min_bottom)
	_buttons.position = Vector2((vw - btn_w) / 2.0, buttons_y)
	_buttons.size = Vector2(btn_w, block_h)
	_buttons.add_theme_constant_override("separation", int(gap))

	for b in [_start_button, _setting_button, _top5_button]:
		b.custom_minimum_size = Vector2(btn_w, btn_h)
		b.add_theme_font_override("font", PIXEL_FONT)
		b.add_theme_font_size_override("font_size", int(28.0 * _ui_scale))


## 半透明黑色矩形按钮：常态半透明黑底 + 细白边；hover/pressed 提亮，给出可点击反馈。
func _apply_button_style() -> void:
	for b in [_start_button, _setting_button, _top5_button]:
		var sb := _new_button_stylebox(false)
		b.add_theme_stylebox_override("normal", sb)

		var sb_hover := _new_button_stylebox(true)
		b.add_theme_stylebox_override("hover", sb_hover)
		b.add_theme_stylebox_override("pressed", sb_hover)
		b.add_theme_stylebox_override("focus", sb_hover)

		b.add_theme_color_override("font_color", Color.WHITE)


## 生成单个按钮样式框（hover=true 时提亮）。
func _new_button_stylebox(hover: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if hover:
		sb.bg_color = Color(0.0, 0.0, 0.0, 0.8)
		sb.border_color = Color(1.0, 1.0, 1.0, 0.6)
	else:
		sb.bg_color = Color(0.0, 0.0, 0.0, 0.55)
		sb.border_color = Color(1.0, 1.0, 1.0, 0.28)
	sb.set_border_width_all(int(2.0 * _ui_scale))
	sb.corner_radius_top_left = int(10.0 * _ui_scale)
	sb.corner_radius_top_right = int(10.0 * _ui_scale)
	sb.corner_radius_bottom_left = int(10.0 * _ui_scale)
	sb.corner_radius_bottom_right = int(10.0 * _ui_scale)
	sb.content_margin_left = int(16.0 * _ui_scale)
	sb.content_margin_right = int(16.0 * _ui_scale)
	sb.content_margin_top = int(10.0 * _ui_scale)
	sb.content_margin_bottom = int(10.0 * _ui_scale)
	return sb


## 初始化背景循环动画（与游戏 game.gd 完全一致）：将 6x5 精灵表切为 29 帧，
## 按「先正放 0..28、再倒放 27..1」拼成乒乓循环，铺满视口并保持比例（cover）。
func _setup_background() -> void:
	var tex := load(BG_TEX_PATH) as Texture2D
	if tex == null:
		push_warning("背景精灵表加载失败：" + BG_TEX_PATH)
		return
	var img := tex.get_image()
	if img == null:
		push_warning("无法读取背景精灵表像素：" + BG_TEX_PATH)
		return
	var fw := int(img.get_width() / float(BG_COLS))
	var fh := int(img.get_height() / float(BG_ROWS))
	if fw <= 0 or fh <= 0:
		push_warning("背景精灵表尺寸无法均分为 %dx%d 网格" % [BG_COLS, BG_ROWS])
		return
	_bg_frame_size = Vector2(fw, fh)

	var frames := SpriteFrames.new()
	frames.add_animation("bg")
	frames.set_animation_loop("bg", true)
	frames.set_animation_speed("bg", BG_FPS)

	var order: Array[int] = []
	for i in range(BG_FRAME_COUNT):
		order.append(i)
	for i in range(BG_FRAME_COUNT - 2, 0, -1):
		order.append(i)
	for idx in order:
		var r := int(idx / float(BG_COLS))
		var c := int(idx % BG_COLS)
		var at := AtlasTexture.new()
		at.atlas = tex
		at.region = Rect2(c * fw, r * fh, fw, fh)
		frames.add_frame("bg", at)

	_background.sprite_frames = frames
	_background.centered = true
	_background.modulate = Color(BG_BRIGHTNESS, BG_BRIGHTNESS, BG_BRIGHTNESS, 1.0)
	_fit_background()
	_background.play("bg")

	# 窗体尺寸变化时重新铺满。
	if not get_viewport().size_changed.is_connected(_fit_background):
		get_viewport().size_changed.connect(_fit_background)


## 将背景动画缩放并居中，使其铺满整个视口（cover，不拉伸变形）。
func _fit_background() -> void:
	if _background == null or _background.sprite_frames == null:
		return
	var fw := _bg_frame_size.x
	var fh := _bg_frame_size.y
	var vp := get_viewport_rect().size
	if fw <= 0 or fh <= 0 or vp.x <= 0 or vp.y <= 0:
		return
	var s: float = max(vp.x / fw, vp.y / fh)
	_background.scale = Vector2(s, s)
	_background.position = vp / 2.0


## 历史最佳分数呈现：以当前排行榜第一名分数为准（旧版 best.score 已废弃，不再使用）。
func _refresh_high_score() -> void:
	var save := SaveData.load_data()
	if save.leaderboard.is_empty():
		_high_score.text = "HIGH SCORE   ---"
	else:
		_high_score.text = "HIGH SCORE   " + str(int(save.leaderboard[0]["score"]))


func _on_start_pressed() -> void:
	get_node("/root/Transition").call("transition_to", "res://character_select.tscn")


## TOP 5：跳转到排行榜页面（ranking.tscn）。
func _on_top5_pressed() -> void:
	get_tree().change_scene_to_file("res://ranking.tscn")


## SETTING：打开/关闭设置面板（与游戏内同一面板）。
func _on_settings_pressed() -> void:
	if _settings_panel != null:
		_settings_panel.toggle()

## 初始化并挂载共享设置面板（SettingsPanel）。
func _init_settings_panel() -> void:
	_settings_panel = SettingsPanel.new()
	add_child(_settings_panel)
