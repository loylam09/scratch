extends Control

## 角色选择页：点击起始页 START 后进入。
## 黑色背景，4×1 排布四个角色卡（骑士/法师已实装，另两张以「？？」占位、不可选）。
## 鼠标悬停角色卡：出现白色方框边框 + 卡片下方显示角色与技能介绍文本（待更新角色显示「敬请期待」）。
## 左键点选已实装角色进入游戏并注入角色；点选待更新角色不进入游戏。
##
## 版面自适应：缩放系数同时受窗口「宽度」与「高度」约束，保证整行卡片始终落在窗口内，
## 不再因窗口过窄而两侧出画。

const FONT_PATH := "res://font/fusion-pixel-12px-proportional.ttf"
const PIXEL_FONT := preload("res://font/fusion-pixel-12px-proportional.ttf")

## 卡片基础尺寸（设计像素，运行时按自适应 _ui_scale 缩放）。
const CARD_SIZE := 240.0      # 角色卡为正方形
const DESC_H := 96.0          # 介绍文本区高度
const CARD_GAP := 40.0        # 卡片间距
const TITLE_H := 60.0         # 标题区高度
const NAME_H := 44.0          # 角色名字区高度
const NAME_FONT := 36.0       # 角色名字字号基准（介绍的 2 倍 → 放大一倍）

## 角色定义：id 与 game.gd 的 Character 枚举一致（0=骑士 1=法师 2=盗贼 3=枪手）。
enum Char { KNIGHT, MAGE, THIEF, GUNNER }
const CHARACTERS := [
	{ "id": Char.KNIGHT, "name": "骑士", "face": "res://art/角色/骑士/骑士.png", "selectable": true,
		"desc": "技能·武装防御\n每关额外 +1 护盾\n刮到首个怪物自动触发" },
	{ "id": Char.MAGE, "name": "法师", "face": "res://art/角色/法师/法师.png", "selectable": true,
		"desc": "技能·变化术\n每关将 1 个怪物转为 10 金币\n刮到首个怪物自动触发" },
	{ "id": Char.THIEF, "name": "？？", "face": "", "selectable": false,
		"desc": "敬请期待" },
	{ "id": Char.GUNNER, "name": "？？", "face": "", "selectable": false,
		"desc": "敬请期待" },
]

@onready var _title: Label = $Title
@onready var _cards_row: HBoxContainer = $CardsRow

## 自适应缩放系数（同时受宽高约束）。
var _ui_scale: float = 1.0

## 每张卡的可变引用，便于在窗口尺寸变化时重新缩放。
var _cards: Array[Dictionary] = []


func _ready() -> void:
	# 全局像素字体（含中文），保证介绍文本可读。
	var t := Theme.new()
	t.default_font = load(FONT_PATH)
	t.default_font_size = int(20.0 * _ui_scale)
	theme = t

	_build_cards()
	_layout()

	if not get_viewport().size_changed.is_connected(_on_size_changed):
		get_viewport().size_changed.connect(_on_size_changed)


func _on_size_changed() -> void:
	_layout()


## 构建 4 张角色卡（按 CHARACTERS 顺序，4×1 横向排布）。
func _build_cards() -> void:
	for data in CHARACTERS:
		_cards_row.add_child(_make_card(data))


## 单张角色卡：VBox（正方形面板 + 下方介绍文本）。
## 悬停时面板出现白色方框边框、下方介绍文本淡入；待更新角色面板显示「？？」。
func _make_card(data: Dictionary) -> VBoxContainer:
	var cell := VBoxContainer.new()
	cell.alignment = BoxContainer.ALIGNMENT_CENTER

	# 角色名字：始终可见（像卡片标题），放在立绘上方，字号放大一倍。
	var name_lbl := Label.new()
	name_lbl.text = data["name"]
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_override("font", PIXEL_FONT)
	name_lbl.add_theme_color_override("font_color", Color.WHITE)
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(name_lbl)

	var panel := Panel.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.10, 0.14, 0.55)
	sb.border_color = Color.WHITE
	sb.set_border_width_all(0)   # 默认无边框，悬停时显示白色方框
	panel.add_theme_stylebox_override("panel", sb)

	var face: TextureRect = null
	var qmark: Label = null
	if data["face"] != "":
		face = TextureRect.new()
		face.texture = load(data["face"])
		# 默认 stretch_mode 即 STRETCH_SCALE_ON_EXPAND（=0），配合 expand_mode 生效；
		# 该枚举名在部分 Godot 4 版本未导出，故不设显式常量，只用 expand_mode 实现 fit width。
		face.expand_mode = TextureRect.EXPAND_FIT_WIDTH
		face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(face)
	else:
		qmark = Label.new()
		qmark.text = "？？"
		qmark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		qmark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		qmark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		qmark.add_theme_font_override("font", PIXEL_FONT)
		qmark.add_theme_color_override("font_color", Color.WHITE)
		qmark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(qmark)

	# 介绍文本：始终占位（visible=true）但初始透明，避免悬停显隐造成布局抖动。
	var desc := Label.new()
	desc.text = data["desc"]
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_override("font", PIXEL_FONT)
	desc.add_theme_color_override("font_color", Color.WHITE)
	desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	desc.modulate = Color(1, 1, 1, 0)

	cell.add_child(panel)
	cell.add_child(desc)

	panel.mouse_entered.connect(func(): _on_card_hover(sb, desc, true))
	panel.mouse_exited.connect(func(): _on_card_hover(sb, desc, false))
	panel.gui_input.connect(func(ev: InputEvent): _on_card_input(ev, data))

	_cards.append({ "panel": panel, "sb": sb, "desc": desc, "face": face, "qmark": qmark, "name": name_lbl })
	_apply_card_scale(_cards.back())
	return cell


## 按当前 _ui_scale 应用单张卡的尺寸/字体/立绘内边距。
func _apply_card_scale(entry: Dictionary) -> void:
	var s := _ui_scale
	var panel := entry["panel"] as Panel
	var sb := entry["sb"] as StyleBoxFlat
	var desc := entry["desc"] as Label
	var face := entry["face"] as TextureRect
	var qmark := entry["qmark"] as Label
	var name_lbl := entry["name"] as Label

	panel.custom_minimum_size = Vector2(CARD_SIZE * s, CARD_SIZE * s)
	sb.corner_radius_top_left = int(10.0 * s)
	sb.corner_radius_top_right = int(10.0 * s)
	sb.corner_radius_bottom_left = int(10.0 * s)
	sb.corner_radius_bottom_right = int(10.0 * s)

	if face != null:
		# 立绘填满选框：PRESET_FULL_RECT + expand_mode=EXPAND_FIT_WIDTH 自动按宽度适配。
		# 角色立绘为正方形（1024×1024），故恰好铺满选框且严格居中，宽高均不超过选框。
		face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	elif qmark != null:
		qmark.add_theme_font_size_override("font_size", int(72.0 * s))

	desc.custom_minimum_size = Vector2(CARD_SIZE * s, DESC_H * s)
	desc.add_theme_font_size_override("font_size", int(18.0 * s))

	name_lbl.custom_minimum_size = Vector2(CARD_SIZE * s, NAME_H * s)
	name_lbl.add_theme_font_size_override("font_size", int(NAME_FONT * s))


## 悬停反馈：白色方框边框 + 介绍文本淡入。
func _on_card_hover(sb: StyleBoxFlat, desc: Label, do_show: bool) -> void:
	sb.set_border_width_all(int(4.0 * _ui_scale) if do_show else 0)
	desc.modulate = Color(1, 1, 1, 1.0) if do_show else Color(1, 1, 1, 0.0)


## 左键点选：已实装角色进入游戏；待更新角色忽略。
func _on_card_input(ev: InputEvent, data: Dictionary) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
		if data["selectable"]:
			_select_character(data["id"])


## 进入游戏：实例化 game 场景、注入角色，替换当前场景。
func _select_character(id: int) -> void:
	get_node("/root/Transition").call("transition_with", func():
		var game = load("res://game.tscn").instantiate()
		game.set_character(id)
		get_tree().root.add_child(game)
		get_tree().current_scene.queue_free()
		get_tree().current_scene = game
	)


## 自适应版面：标题置于上方居中；卡片行整体居中于视口（横向 4×1）。
## 缩放系数取「宽度约束」与「高度约束」的较小值，保证整行不溢出窗口。
func _layout() -> void:
	var vw := get_viewport_rect().size.x
	var vh := get_viewport_rect().size.y

	# 宽度约束：整行（4 卡 + 3 间距）需落在左右各 4% 边距内。
	var margin_x := 0.04
	var avail_w := vw * (1.0 - 2.0 * margin_x)
	var scale_w := avail_w / (4.0 * CARD_SIZE + 3.0 * CARD_GAP)
	# 高度约束：标题 + 卡片 + 介绍需落在 82% 视口高度内。
	var avail_h := vh * 0.82
	var scale_h := avail_h / (CARD_SIZE + NAME_H + DESC_H)

	_ui_scale = clampf(min(scale_w, scale_h), 0.35, 1.8)
	theme.default_font_size = int(20.0 * _ui_scale)

	# 标题：顶部位居，居中。
	var title_y := vh * 0.04
	_title.position = Vector2(0.0, title_y)
	_title.size = Vector2(vw, TITLE_H * _ui_scale)
	_title.add_theme_font_override("font", PIXEL_FONT)
	_title.add_theme_font_size_override("font_size", int(40.0 * _ui_scale))
	_title.add_theme_color_override("font_color", Color.WHITE)

	# 应用缩放到每张卡（含立绘内边距）。
	for entry in _cards:
		_apply_card_scale(entry)

	var card_w := CARD_SIZE * _ui_scale
	var gap := CARD_GAP * _ui_scale
	var row_w := 4.0 * card_w + 3.0 * gap
	var row_h := (CARD_SIZE + NAME_H + DESC_H) * _ui_scale

	# 卡片行垂直居中，但保证不压到标题。
	var top_used := title_y + TITLE_H * _ui_scale + vh * 0.03
	var row_y := maxf((vh - row_h) / 2.0, top_used)
	var row_x := (vw - row_w) / 2.0

	_cards_row.position = Vector2(row_x, row_y)
	_cards_row.size = Vector2(row_w, row_h)
	_cards_row.add_theme_constant_override("separation", int(gap))
