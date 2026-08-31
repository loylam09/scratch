class_name SettingsPanel
extends Control

## 设置面板：暗色弹窗 + 半透明遮罩，仅含「音效音量」滑块与「静音」开关两项。
## 会话内有效、不写文件；被 game 场景与起始页共用，统一管理音效总线（SFX）。
## 音量/静音记忆保存在 Sfx 的类级静态变量中，跨场景（进游戏/回菜单）仍保留，
## 但整个进程关闭后恢复默认。

const FONT_PATH := "res://font/fusion-pixel-12px-proportional.ttf"

var _ui_scale: float = 1.0
var _volume_slider: HSlider = null
var _volume_label: Label = null
var _mute_check: Button = null

func _ready() -> void:
	_ui_scale = get_viewport().size.y / 720.0
	_build()
	visible = false

## 构建暗色弹窗与控件，并初始化为 Sfx 当前记忆值。
func _build() -> void:
	name = "SettingsLayer"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	# 遮罩：点击关闭面板。
	var backdrop := Control.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(_on_backdrop_input)
	add_child(backdrop)

	# 面板本体。
	var panel := Panel.new()
	panel.name = "Panel"
	var pw := 520.0 * _ui_scale
	var ph := 360.0 * _ui_scale
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(pw, ph)
	panel.offset_left = -pw / 2.0
	panel.offset_top = -ph / 2.0
	panel.offset_right = pw / 2.0
	panel.offset_bottom = ph / 2.0
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.16, 0.18, 0.28, 0.96)
	psb.border_color = Color.WHITE
	psb.set_border_width_all(int(2.0 * _ui_scale))
	psb.corner_radius_top_left = int(10.0 * _ui_scale)
	psb.corner_radius_top_right = int(10.0 * _ui_scale)
	psb.corner_radius_bottom_left = int(10.0 * _ui_scale)
	psb.corner_radius_bottom_right = int(10.0 * _ui_scale)
	panel.add_theme_stylebox_override("panel", psb)
	add_child(panel)

	var title := Label.new()
	title.text = "设置"
	title.offset_left = int(28.0 * _ui_scale)
	title.offset_top = int(20.0 * _ui_scale)
	title.add_theme_font_override("font", load(FONT_PATH))
	title.add_theme_font_size_override("font_size", int(34.0 * _ui_scale))
	title.add_theme_color_override("font_color", Color.WHITE)
	panel.add_child(title)

	var vbox := VBoxContainer.new()
	vbox.name = "Content"
	vbox.anchor_top = 0.0
	vbox.anchor_left = 0.0
	vbox.anchor_right = 1.0
	vbox.anchor_bottom = 1.0
	vbox.offset_top = int(78.0 * _ui_scale)
	vbox.offset_left = int(28.0 * _ui_scale)
	vbox.offset_right = -int(28.0 * _ui_scale)
	vbox.offset_bottom = -int(28.0 * _ui_scale)
	vbox.add_theme_constant_override("separation", int(26.0 * _ui_scale))
	panel.add_child(vbox)

	# —— 音效音量行：加粗滑条 + 加粗滑块 ——
	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", int(16.0 * _ui_scale))
	var vol_label := Label.new()
	vol_label.text = "音效音量"
	vol_label.custom_minimum_size = Vector2(int(120.0 * _ui_scale), 0)
	vol_label.add_theme_font_override("font", load(FONT_PATH))
	vol_label.add_theme_font_size_override("font_size", int(22.0 * _ui_scale))
	vol_label.add_theme_color_override("font_color", Color.WHITE)
	vol_row.add_child(vol_label)

	_volume_slider = HSlider.new()
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 100.0
	_volume_slider.step = 1.0
	_volume_slider.value = Sfx._last_volume * 100.0
	# 加粗：整体高度加大（滑条更粗），滑块也随之更大。
	_volume_slider.custom_minimum_size = Vector2(int(220.0 * _ui_scale), int(42.0 * _ui_scale))
	_apply_slider_style(_volume_slider)
	_volume_slider.value_changed.connect(_on_volume_changed)
	vol_row.add_child(_volume_slider)

	_volume_label = Label.new()
	_volume_label.text = "%d%%" % int(Sfx._last_volume * 100.0)
	_volume_label.custom_minimum_size = Vector2(int(60.0 * _ui_scale), 0)
	_volume_label.add_theme_font_override("font", load(FONT_PATH))
	_volume_label.add_theme_font_size_override("font_size", int(20.0 * _ui_scale))
	_volume_label.add_theme_color_override("font_color", Color.WHITE)
	vol_row.add_child(_volume_label)
	vbox.add_child(vol_row)

	# —— 静音行：放大开关，高度与文字一致 ——
	var mute_row := HBoxContainer.new()
	mute_row.add_theme_constant_override("separation", int(16.0 * _ui_scale))
	var mute_label := Label.new()
	mute_label.text = "静音"
	mute_label.custom_minimum_size = Vector2(int(120.0 * _ui_scale), 0)
	mute_label.add_theme_font_override("font", load(FONT_PATH))
	mute_label.add_theme_font_size_override("font_size", int(22.0 * _ui_scale))
	mute_label.add_theme_color_override("font_color", Color.WHITE)
	mute_row.add_child(mute_label)
	_mute_check = Button.new()
	_mute_check.toggle_mode = true
	_mute_check.button_pressed = Sfx._last_muted
	# ON/OFF 文字按钮：点击区比文字行高，显式文字更易识别为可点击按钮。
	_mute_check.custom_minimum_size = Vector2(int(100.0 * _ui_scale), int(36.0 * _ui_scale))
	_apply_mute_style(_mute_check)
	_mute_check.text = "ON" if Sfx._last_muted else "OFF"
	_mute_check.toggled.connect(_on_mute_toggled)
	mute_row.add_child(_mute_check)
	vbox.add_child(mute_row)

	# —— 关闭按钮 ——
	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var close_btn := Button.new()
	close_btn.text = "关闭"
	close_btn.custom_minimum_size = Vector2(int(160.0 * _ui_scale), int(48.0 * _ui_scale))
	close_btn.add_theme_font_override("font", load(FONT_PATH))
	close_btn.add_theme_font_size_override("font_size", int(22.0 * _ui_scale))
	# 常态：透明底 + 白边 + 白字。
	close_btn.add_theme_color_override("font_color", Color.WHITE)
	# 悬停反色：按钮填充白色，文字转为面板深色（与常态互换，避免白底白字看不见）。
	close_btn.add_theme_color_override("font_hover_color", Color(0.16, 0.18, 0.28))
	close_btn.add_theme_color_override("font_pressed_color", Color(0.16, 0.18, 0.28))
	var cbtn := StyleBoxFlat.new()
	cbtn.bg_color = Color(0, 0, 0, 0)
	cbtn.border_color = Color.WHITE
	cbtn.set_border_width_all(int(2.0 * _ui_scale))
	cbtn.corner_radius_top_left = int(8.0 * _ui_scale)
	cbtn.corner_radius_top_right = int(8.0 * _ui_scale)
	cbtn.corner_radius_bottom_left = int(8.0 * _ui_scale)
	cbtn.corner_radius_bottom_right = int(8.0 * _ui_scale)
	close_btn.add_theme_stylebox_override("normal", cbtn)
	close_btn.add_theme_stylebox_override("focus", cbtn)
	# 悬停/按下反色：白色填充 + 白边。
	var cbtn_hover := StyleBoxFlat.new()
	cbtn_hover.bg_color = Color.WHITE
	cbtn_hover.border_color = Color.WHITE
	cbtn_hover.set_border_width_all(int(2.0 * _ui_scale))
	cbtn_hover.corner_radius_top_left = int(8.0 * _ui_scale)
	cbtn_hover.corner_radius_top_right = int(8.0 * _ui_scale)
	cbtn_hover.corner_radius_bottom_left = int(8.0 * _ui_scale)
	cbtn_hover.corner_radius_bottom_right = int(8.0 * _ui_scale)
	close_btn.add_theme_stylebox_override("hover", cbtn_hover)
	close_btn.add_theme_stylebox_override("pressed", cbtn_hover)
	close_btn.pressed.connect(close)
	close_row.add_child(close_btn)
	vbox.add_child(close_row)

	# 应用会话内记忆的当前设置（不写文件）。
	Sfx.set_volume_linear(Sfx._last_volume)
	Sfx.set_muted(Sfx._last_muted)

## 滑条加粗样式：更粗的轨道（白描边）与更大的圆形滑块（白色填充）。
func _apply_slider_style(slider: HSlider) -> void:
	# 轨道：铺满控件高度，形成粗条。
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.30, 0.32, 0.45, 1.0)
	track.border_color = Color.WHITE
	track.set_border_width_all(int(2.0 * _ui_scale))
	track.corner_radius_top_left = int(10.0 * _ui_scale)
	track.corner_radius_top_right = int(10.0 * _ui_scale)
	track.corner_radius_bottom_left = int(10.0 * _ui_scale)
	track.corner_radius_bottom_right = int(10.0 * _ui_scale)
	slider.add_theme_stylebox_override("slider", track)

	# 滑块：更大的白色圆形抓手，靠内容边距撑大。
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color.WHITE
	grab.corner_radius_top_left = int(12.0 * _ui_scale)
	grab.corner_radius_top_right = int(12.0 * _ui_scale)
	grab.corner_radius_bottom_left = int(12.0 * _ui_scale)
	grab.corner_radius_bottom_right = int(12.0 * _ui_scale)
	grab.content_margin_left = int(9.0 * _ui_scale)
	grab.content_margin_right = int(9.0 * _ui_scale)
	grab.content_margin_top = int(13.0 * _ui_scale)
	grab.content_margin_bottom = int(13.0 * _ui_scale)
	slider.add_theme_stylebox_override("grabber", grab)
	# 聚焦/悬停时滑块样式一致，避免跳动。
	slider.add_theme_stylebox_override("grabber_highlight", grab)
	var grab_area := StyleBoxFlat.new()
	grab_area.bg_color = Color(1.0, 1.0, 1.0, 0.15)
	grab_area.corner_radius_top_left = int(12.0 * _ui_scale)
	grab_area.corner_radius_top_right = int(12.0 * _ui_scale)
	grab_area.corner_radius_bottom_left = int(12.0 * _ui_scale)
	grab_area.corner_radius_bottom_right = int(12.0 * _ui_scale)
	grab_area.content_margin_left = int(9.0 * _ui_scale)
	grab_area.content_margin_right = int(9.0 * _ui_scale)
	grab_area.content_margin_top = int(13.0 * _ui_scale)
	grab_area.content_margin_bottom = int(13.0 * _ui_scale)
	slider.add_theme_stylebox_override("grabber_area", grab_area)

## 静音开关（ON/OFF 文字按钮）样式：未静音为深底白字「OFF」，已静音为白底深字「ON」；
## 与关闭按钮的悬停反色语言一致，显式文字明确指出其可点击状态。
func _apply_mute_style(cb: Button) -> void:
	var off := StyleBoxFlat.new()
	off.bg_color = Color(0.30, 0.32, 0.45, 1.0)
	off.border_color = Color.WHITE
	off.set_border_width_all(int(2.0 * _ui_scale))
	off.corner_radius_top_left = int(8.0 * _ui_scale)
	off.corner_radius_top_right = int(8.0 * _ui_scale)
	off.corner_radius_bottom_left = int(8.0 * _ui_scale)
	off.corner_radius_bottom_right = int(8.0 * _ui_scale)
	cb.add_theme_stylebox_override("normal", off)
	cb.add_theme_stylebox_override("hover", off)
	cb.add_theme_stylebox_override("focus", off)
	var on := StyleBoxFlat.new()
	on.bg_color = Color.WHITE
	on.border_color = Color.WHITE
	on.set_border_width_all(int(2.0 * _ui_scale))
	on.corner_radius_top_left = int(8.0 * _ui_scale)
	on.corner_radius_top_right = int(8.0 * _ui_scale)
	on.corner_radius_bottom_left = int(8.0 * _ui_scale)
	on.corner_radius_bottom_right = int(8.0 * _ui_scale)
	cb.add_theme_stylebox_override("pressed", on)
	cb.add_theme_stylebox_override("disabled", on)
	# 文字色：未静音白字、已静音深字（与白底反色匹配，避免白底白字看不见）。
	cb.add_theme_font_override("font", load(FONT_PATH))
	cb.add_theme_font_size_override("font_size", int(22.0 * _ui_scale))
	cb.add_theme_color_override("font_color", Color.WHITE)
	cb.add_theme_color_override("font_hover_color", Color.WHITE)
	cb.add_theme_color_override("font_focus_color", Color.WHITE)
	cb.add_theme_color_override("font_pressed_color", Color(0.16, 0.18, 0.28))

## 遮罩点击：关闭面板。
func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		visible = false

## 音量滑块：线性 0..1 → SFX 总线音量，并刷新百分比文字。
func _on_volume_changed(value: float) -> void:
	Sfx.set_volume_linear(value / 100.0)
	if _volume_label != null:
		_volume_label.text = "%d%%" % int(value)

## 静音开关：直接静音 SFX 总线，并同步 ON/OFF 文字。
func _on_mute_toggled(toggled_on: bool) -> void:
	Sfx.set_muted(toggled_on)
	if _mute_check != null:
		_mute_check.text = "ON" if toggled_on else "OFF"

## 切换面板显隐（齿轮 / SETTING 按钮调用）。
func toggle() -> void:
	visible = not visible

## 关闭面板（关闭按钮或遮罩点击调用）。
func close() -> void:
	visible = false
