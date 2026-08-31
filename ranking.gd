extends Control

## 排行榜页面（Top 5 Score Ranking）
## 街机风格：纯黑背景 + 像素标题图 + 无框线表格 + 返回按钮。
## 布局：标题居上 → 5 行排名数据居中 → 返回按钮居下。

const FONT_PATH := "res://font/fusion-pixel-12px-proportional.ttf"
const PIXEL_FONT := preload("res://font/fusion-pixel-12px-proportional.ttf")
const ROW_COUNT := 5
const PLACEHOLDER := "---"

@onready var _title: TextureRect = $Title
@onready var _table: VBoxContainer = $Table
@onready var _back_button: Button = $BackButton

var _ui_scale: float = 1.0
var _row_labels: Array[Array] = []  # [rank_label, score_label, name_label] per row


func _ready() -> void:
	_ui_scale = get_viewport().size.y / 720.0

	# 全局字体：像素字体，保证中文可读。
	var t := Theme.new()
	t.default_font = load(FONT_PATH)
	t.default_font_size = int(20.0 * _ui_scale)
	theme = t

	_back_button.pressed.connect(_on_back_pressed)

	_build_table_rows()
	_apply_back_button_style()
	_layout()
	_refresh_data()

	if not get_viewport().size_changed.is_connected(_on_size_changed):
		get_viewport().size_changed.connect(_on_size_changed)


func _on_size_changed() -> void:
	_ui_scale = get_viewport().size.y / 720.0
	theme.default_font_size = int(20.0 * _ui_scale)
	_apply_back_button_style()
	_apply_table_style()
	_layout()
	_refresh_data()


## 构建表格行节点（运行时创建，避免 .tscn 过于冗长）。
func _build_table_rows() -> void:
	for i in range(ROW_COUNT):
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", int(60.0 * _ui_scale))

		var rank_lbl := Label.new()
		rank_lbl.text = str(i + 1)
		rank_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rank_lbl.custom_minimum_size.x = int(50.0 * _ui_scale)

		var score_lbl := Label.new()
		score_lbl.text = PLACEHOLDER
		score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		score_lbl.custom_minimum_size.x = int(180.0 * _ui_scale)

		var name_lbl := Label.new()
		name_lbl.text = PLACEHOLDER
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.custom_minimum_size.x = int(200.0 * _ui_scale)

		row.add_child(rank_lbl)
		row.add_child(score_lbl)
		row.add_child(name_lbl)
		_table.add_child(row)
		_row_labels.append([rank_lbl, score_lbl, name_lbl])


## 从存档加载榜单数据并刷新各行显示。
func _refresh_data() -> void:
	var save := SaveData.load_data()
	for i in range(ROW_COUNT):
		var labels: Array = _row_labels[i]
		var rank_lbl: Label = labels[0]
		var score_lbl: Label = labels[1]
		var name_lbl: Label = labels[2]

		rank_lbl.text = str(i + 1)

		if i < save.leaderboard.size():
			var entry: Dictionary = save.leaderboard[i]
			score_lbl.text = str(int(entry["score"]))
			name_lbl.text = str(entry["name"])
		else:
			score_lbl.text = PLACEHOLDER
			name_lbl.text = PLACEHOLDER

		_apply_row_style(rank_lbl, score_lbl, name_lbl)


## 设置单行文字样式（字号、颜色、字间距）。
func _apply_row_style(rank_lbl: Label, score_lbl: Label, name_lbl: Label) -> void:
	var font_size: int = int(28.0 * _ui_scale)
	var col := Color.WHITE
	for lbl in [rank_lbl, score_lbl, name_lbl]:
		lbl.add_theme_font_override("font", PIXEL_FONT)
		lbl.add_theme_font_size_override("font_size", font_size)
		lbl.add_theme_color_override("font_color", col)


## 统一设置所有行的样式（窗口缩放时调用）。
func _apply_table_style() -> void:
	for labels in _row_labels:
		_apply_row_style(labels[0], labels[1], labels[2])
		# 更新行内间距与最小宽度。
		var row: HBoxContainer = labels[0].get_parent()
		row.add_theme_constant_override("separation", int(60.0 * _ui_scale))
		labels[0].custom_minimum_size.x = int(50.0 * _ui_scale)
		labels[1].custom_minimum_size.x = int(180.0 * _ui_scale)
		labels[2].custom_minimum_size.x = int(200.0 * _ui_scale)


## 标题居中置顶；表格紧贴标题下方；返回按钮居底。
func _layout() -> void:
	var vw := get_viewport_rect().size.x
	var vh := get_viewport_rect().size.y

	# 标题：宽幅横幅，居中置顶。新标题图为横向横幅（约 1965x797，高宽比 0.41），
	# 故以「不超高、不超宽」双约束反推尺寸，优先按高度约束避免挤压下方表格。
	var title_ratio: float = 0.4056
	if _title.texture != null:
		title_ratio = float(_title.texture.get_height()) / float(_title.texture.get_width())
	var title_max_w: float = vw * 0.82
	var title_max_h: float = vh * 0.24
	var title_w: float = title_max_h / title_ratio
	if title_w > title_max_w:
		title_w = title_max_w
	var title_h: float = title_w * title_ratio
	var title_y: float = vh * 0.05
	_title.position = Vector2((vw - title_w) / 2.0, title_y)
	_title.size = Vector2(title_w, title_h)

	# 表格容器：水平居中，紧跟标题下方（留 6% 视口高度间距）。
	var table_y := title_y + title_h + vh * 0.06
	var table_h := vh * 0.48
	_table.position = Vector2(0.0, table_y)
	_table.size = Vector2(vw, table_h)
	_table.add_theme_constant_override("separation", int(18.0 * _ui_scale))

	# 返回按钮：水平居中，距底部约 12% 视口高度。
	var btn_w := vw * 0.18
	var btn_h := vh * 0.055
	_back_button.position = Vector2((vw - btn_w) / 2.0, vh * 0.88)
	_back_button.size = Vector2(btn_w, btn_h)
	_back_button.add_theme_font_override("font", PIXEL_FONT)
	_back_button.add_theme_font_size_override("font_size", int(26.0 * _ui_scale))


## 返回按钮样式：常态透明黑底+白色边框；hover/pressed 反色（白底黑字）。
func _apply_back_button_style() -> void:
	# 常态：透明底 + 白色边框。
	var sb_normal := StyleBoxFlat.new()
	sb_normal.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	sb_normal.border_color = Color.WHITE
	sb_normal.set_border_width_all(int(3.0 * _ui_scale))
	sb_normal.corner_radius_top_left = int(6.0 * _ui_scale)
	sb_normal.corner_radius_top_right = int(6.0 * _ui_scale)
	sb_normal.corner_radius_bottom_left = int(6.0 * _ui_scale)
	sb_normal.corner_radius_bottom_right = int(6.0 * _ui_scale)
	sb_normal.content_margin_left = int(20.0 * _ui_scale)
	sb_normal.content_margin_right = int(20.0 * _ui_scale)
	sb_normal.content_margin_top = int(10.0 * _ui_scale)
	sb_normal.content_margin_bottom = int(10.0 * _ui_scale)

	# 悬停/按下：白底 + 黑字（反色效果）。
	var sb_hover := StyleBoxFlat.new()
	sb_hover.bg_color = Color.WHITE
	sb_hover.border_color = Color.WHITE
	sb_hover.set_border_width_all(int(3.0 * _ui_scale))
	sb_hover.corner_radius_top_left = int(6.0 * _ui_scale)
	sb_hover.corner_radius_top_right = int(6.0 * _ui_scale)
	sb_hover.corner_radius_bottom_left = int(6.0 * _ui_scale)
	sb_hover.corner_radius_bottom_right = int(6.0 * _ui_scale)
	sb_hover.content_margin_left = int(20.0 * _ui_scale)
	sb_hover.content_margin_right = int(20.0 * _ui_scale)
	sb_hover.content_margin_top = int(10.0 * _ui_scale)
	sb_hover.content_margin_bottom = int(10.0 * _ui_scale)

	_back_button.add_theme_stylebox_override("normal", sb_normal)
	_back_button.add_theme_stylebox_override("hover", sb_hover)
	_back_button.add_theme_stylebox_override("pressed", sb_hover)
	_back_button.add_theme_stylebox_override("focus", sb_hover)

	# 常态白字；悬停/按下/聚焦（这几种状态均为白底）时反色为黑字。
	# 使用按钮自带的「状态专用主题色」，比 mouse_entered 信号切换更可靠。
	_back_button.add_theme_color_override("font_color", Color.WHITE)
	_back_button.add_theme_color_override("font_hover_color", Color.BLACK)
	_back_button.add_theme_color_override("font_pressed_color", Color.BLACK)
	_back_button.add_theme_color_override("font_focus_color", Color.BLACK)


func _on_back_pressed() -> void:
	# 返回主菜单。
	get_tree().change_scene_to_file("res://start_menu.tscn")
