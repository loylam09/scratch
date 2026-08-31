class_name Game
extends Control

## 刮刮乐地下城 —— 核心玩法控制器（阶段二：完整道具 + 动画 + 音效 + 可视化场景）。
## 场景结构见 game.tscn（HUD / 进度条 / 网格 / 结算面板 / Sfx 均为真实节点，可在编辑器内编辑）。
## 数值全部来自 balance.gd（对应《刮刮乐地下城_设计规划.md》第 7 节）。

signal level_changed(new_level: int)
signal game_over(tickets: int, final_score: int, monsters: int)

const TOTAL_CELLS: int = Balance.COLS * Balance.ROWS
const CardScene: PackedScene = preload("res://card.tscn")

## BONUS 关（每 5 关一次：第 5/10/15… 关）：3x3 = 9 张刮刮卡，纯金币/空白，无怪物、无过关门槛。
## 玩家可手刮全部，也可点「一次性全部刮开」；9 格全翻后结算：若任一面值出现 >=3 次则本关刮出金币之和 ×2，否则只送刮出之和。
const BONUS_COLS := 3
const BONUS_ROWS := 3
const BONUS_BLANK_PROB := 0.45        # 空白格生成概率（先以 0.45 试验调参）
const BONUS_HALF_W := 0.085           # 3x3 刮区在归一化坐标下的半宽
const BONUS_HALF_H := 0.055           # 3x3 刮区在归一化坐标下的半高
const BONUS_BRUSH_R := 26             # 奖励关刮笔半径（图像像素）：放大以支撑"大范围划动刮开"（普通关用默认 BRUSH_R=13）
const BONUS_REVEAL_THRESHOLD := 0.40  # 奖励关刮开阈值：略低于普通关 0.45，使一次划动更易刮开
## 9 个刮区的归一化中心（行主序，3x3 网格），居中铺在彩票底图中央区域。
const BONUS_SCRATCH_CENTERS: Array[Vector2] = [
	Vector2(0.30, 0.53), Vector2(0.50, 0.53), Vector2(0.70, 0.53),
	Vector2(0.30, 0.665), Vector2(0.50, 0.665), Vector2(0.70, 0.665),
	Vector2(0.30, 0.80), Vector2(0.50, 0.80), Vector2(0.70, 0.80),
]

const STATE_PLAYING: int = 1
const STATE_OVER: int = 2

## 弹窗模式：区分"攻击力提升提醒"与"跳关大奖"两种弹窗，确认后走不同后续逻辑。
const ALERT_NONE := 0
const ALERT_DAMAGE := 1
const ALERT_JACKPOT := 2

const COLOR_GOLD := Color(1.0, 0.84, 0.2)
const COLOR_RED := Color(1.0, 0.35, 0.3)
const COLOR_GREEN := Color(0.4, 0.9, 0.5)
const COLOR_BLUE := Color(0.4, 0.7, 1.0)
const COLOR_GRAY := Color(0.6, 0.6, 0.6)
const ENERGY_KNIGHT := Color(1.0, 0.22, 0.22)   # 骑士技能触发·能量环红
const ENERGY_MAGE := Color(0.72, 0.36, 1.0)     # 法师技能触发·能量环紫

## 提醒弹窗（弹窗.png）基础尺寸与黑色内容区内边距（按图片 1515x1022 实测黑框比例换算）。
const ALERT_BASE_WIDTH := 500.0
const ALERT_BASE_HEIGHT := 337.0
const ALERT_MARGIN_LEFT := 35
const ALERT_MARGIN_RIGHT := 35
const ALERT_MARGIN_TOP := 52
const ALERT_MARGIN_BOTTOM := 51

## 可选角色（与角色选择页卡片顺序一致：0=骑士 1=法师 2=盗贼 3=枪手）。
## 盗贼/枪手暂未实装，角色选择页以「？？」占位，不可选。
enum Character { KNIGHT, MAGE, THIEF, GUNNER }

## 右下角角色动画（替代原右下角骑士序列图）配置。
## 位置沿用原骑士动画坐标（用户最终锁定 1441,1232）；尺寸归一化到目标显示高度，与原骑士接近。
const CHAR_POS := Vector2(1330.0, 1110.0)  # 角色动画统一位置（骑士/兜底角色待机帧左上角）
const CHAR_SCALE := 0.83                    # 待机动画统一缩放（骑士/兜底角色）
const CHAR_SCALE_TRIGGER := 0.4            # 触发（技能/事件）动画缩放：比待机再缩小一倍
const KNIGHT_SCALE_TRIGGER := 0.46         # 骑士武装防御专用缩放
const MAGE_SCALE_TRIGGER := 0.6           # 法师施法专用缩放（0.6，与待机 MAGE_SCALE 同大、不忽大忽小）
const CHAR_FPS := 8.0                       # 角色动画帧率（原 12.0，用户要求放慢）
## 法师专用坐标：语义为 AnimatedSprite2D.position 本身（centered=true 的中心锚点），
## 与 Godot 编辑器里看到的 position 一致，【不再叠加帧尺寸推导的偏移】——
## 否则一旦更换精灵表（帧尺寸变化，如 待机.png 312x394 → 法师_gif.png 436x480），
## 偏移量随之变化，角色会莫名漂移。换图后位置保持不变。
const MAGE_POS := Vector2(1455.0, 1213.8)
const MAGE_SCALE := 0.6
var _char_idle_scale: float = CHAR_SCALE   # 当前角色待机缩放（法师单独 0.6，其余沿用 CHAR_SCALE）

## 背景动画配置：6x5 精灵表（背景 (2).png），共 29 帧（最后一格为空），
## 按「先正放 0..28、再倒放 27..1」拼成循环序列，铺满视口并保持比例。
const BG_TEX_PATH := "res://art/背景 (2).png"
const BG_COLS := 6
const BG_ROWS := 5
const BG_FRAME_COUNT := 29
const BG_FPS := 6.0
const BG_BRIGHTNESS := 1.25   # 背景整体提亮系数（>1 提亮，1 为原始亮度）

## 彩票背板切换：按文件名序号 1~5 排列，从第 1 关起每关换 1 张，第 5 张后再循环，顺序不变。
const BACKBOARDS := [
	"res://art/彩票背板/彩票背板1.png",
	"res://art/彩票背板/彩票背板2.png",
	"res://art/彩票背板/彩票背板3.png",
	"res://art/彩票背板/彩票背板4.png",
	"res://art/彩票背板/彩票背板5.png",
]

## 结算窗口基准尺寸（按 结算.png 原始 1608x1206 等比缩放）。
const SETTLEMENT_WIDTH := 700.0
const SETTLEMENT_RATIO := 1206.0 / 1608.0
const SETTLEMENT_MARGIN_LEFT := 90.0
const SETTLEMENT_MARGIN_RIGHT := 90.0
const SETTLEMENT_MARGIN_TOP := 175.0
const SETTLEMENT_MARGIN_BOTTOM := 110.0
const SETTLEMENT_LINE_DELAY := 0.4
const SETTLEMENT_FADE_DELAY := 0.5
const SETTLEMENT_FADE_DURATION := 0.5
const COMPLETION_REWARD_PER_TICKET := 50

@onready var level_label: Label = $UI/TopBar/LevelLabel
@onready var hp_bar: ProgressBar = $UI/TopBar/HpBar
@onready var hp_text: Label = $UI/TopBar/HpBar/HpText
# 血条动效层：扣血闪光的覆盖层 + 回血闪烁粒子的发射器（运行期挂到 hp_bar 下）。
var _hp_flash: ColorRect = null
var _hp_particles: CPUParticles2D = null
@onready var coin_icon: TextureRect = $UI/TopBar/CoinRow/CoinIcon
@onready var coin_value: Label = $UI/TopBar/CoinRow/CoinValue
@onready var top_bar: VBoxContainer = $UI/TopBar
@onready var goal_label: Label = $UI/GoalLabel
@onready var void_label: Label = $UI/VoidLabel
@onready var message_label: Label = $UI/MessageLabel
@onready var ticket_image: TextureRect = $TicketBoard/TicketImage
@onready var fade_overlay: ColorRect = $FadeOverlay
@onready var settlement_panel: Control = $SettlementPanel
@onready var background_anim: AnimatedSprite2D = $Background
@onready var settlement_bg: TextureRect = $SettlementPanel/SettlementBg
@onready var settlement_content: MarginContainer = $SettlementPanel/SettlementContent
@onready var coin_label: Label = $SettlementPanel/SettlementContent/SettlementVBox/CoinLabel
@onready var reward_label: Label = $SettlementPanel/SettlementContent/SettlementVBox/RewardLabel
@onready var total_label: Label = $SettlementPanel/SettlementContent/SettlementVBox/TotalLabel
@onready var record_label: Label = $SettlementPanel/SettlementContent/SettlementVBox/RecordLabel
@onready var again_button: Button = $SettlementPanel/ButtonHBox/AgainButton
@onready var menu_button: Button = $SettlementPanel/ButtonHBox/MenuButton
@onready var _name_prompt: Label = $SettlementPanel/SettlementContent/SettlementVBox/NamePrompt
@onready var _name_input: LineEdit = $SettlementPanel/SettlementContent/SettlementVBox/NameInput
@onready var _name_display: Label = $SettlementPanel/SettlementContent/SettlementVBox/NameDisplay
@onready var next_button: Button = $UI/NextButton
@onready var _ui: VBoxContainer = $UI
@onready var _sfx: Sfx = $Sfx
@onready var alert_panel: Control = $AlertPanel
@onready var alert_content: MarginContainer = $AlertPanel/AlertContent
@onready var alert_title: Label = $AlertPanel/AlertContent/AlertVBox/AlertTitle
@onready var alert_body: Label = $AlertPanel/AlertContent/AlertVBox/AlertBody
@onready var alert_button: Button = $AlertPanel/AlertContent/AlertVBox/AlertButton
@onready var alert_button_spacer: Control = $AlertPanel/AlertContent/AlertVBox/AlertButtonSpacer
@onready var alert_backdrop: ColorRect = $AlertBackdrop
@onready var character_sprite: AnimatedSprite2D = $CharacterSprite
@onready var settings_button: TextureButton = $SettingsButton
@onready var return_menu_button: TextureButton = $MenuButton

## 已加载的背板纹理缓存，避免每关重复 load。
var _backboard_cache: Dictionary = {}

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _level: int = 1
var _hp: float = Balance.MAX_HP
var _total_coins: int = 0
var _coin_goal: int = 0
var _coins_left: int = 0
var _tickets: int = 0
var _monsters: int = 0
var _shield_count: int = 0                 # 护盾层数（骑士被动每关 +1；SHIELD 道具再 +1）
var _shield_sources: Array[int] = []        # 护盾来源 FIFO：道具护盾记提供它的卡片下标，骑士被动记 -1（无对应卡）。
var _current_character: int = Character.KNIGHT   # 当前角色，由角色选择页通过 set_character 注入

var _mage_passive_available: bool = true        # 法师被动「变化术」本关是否可用（每关重置，首个被刮到的怪物触发后失效）
var _char_anim_timer: SceneTreeTimer = null # 技能/事件动画回待机的计时器（create_timer 返回 SceneTreeTimer）
var _state: int = 0
var _events: Array[int] = []
var _coin_values: Array[int] = []
var _cards: Array[ScratchCard] = []
var _choose2_active: bool = false
var _choose2_cells: Array[int] = []
var _voided_coins: int = 0    # 本关极限2选1中"作废的金币"累计数（仅金币未被刮到时计入），关卡结束后归零
var _await_next: bool = false
var _ui_scale: float = 1.0
var _save: SaveData
var _pending_final_score: int = 0   # 本局结算分，待玩家输入名字后写入排行榜（0 表示无待提交）。
var _name_confirmed: bool = false    # 玩家是否已按 Enter 确认名字（确认后输入框锁定、仅显示文本）。
var _active_scratch: ScratchCard = null   # 全局"一次只刮一个"锁：当前正在刮的卡片
var _alert_mode: int = ALERT_NONE          # 当前弹窗类型（0=无，1=攻击力提醒，2=跳关大奖）
var _pending_jackpot_coins: int = 0        # 跳关大奖待发放的本关剩余金币（刮出跳关时快照）
var _level_heal_mod: float = 1.0           # 本关回复倾向修正（进关时 roll_heal_mod 掷得，制造回复关间起伏）
var _level_heal_count: int = 0             # 本关已生成的回复格数（配合 MAX_LEVEL_HEALS 上限）

# BONUS 关状态
var _is_bonus_level: bool = false       # 当前是否为每 5 关一次的 bonus 关（3x3 纯金币/空白，无怪物）
var _cell_count: int = TOTAL_CELLS     # 当前关卡片数（普通 20 / bonus 9）
var _bonus_sum: int = 0                # bonus 关：已刮出的金币面值累计（结算时用于翻倍判定）
# （已移除 bonus 关「一次性全部刮开」按钮；改为按住左键大范围划动刮开）

# 连击系统：连续刮到相同面值金币给予递增 bonus（法师变化术转化的金币同样计入）。
var _combo_val: int = 0        # 上一次刮到的金币面值（0 表示尚无连击基准）
var _combo_streak: int = 0     # 当前同面值连击长度
var _combo_label: Label = null # 连击闪字（运行时动态创建）
var _combo_tween: Tween = null # 连击闪字淡出动画

## 设置面板（仅音效音量 + 静音，会话内有效，不写文件）：复用共享 SettingsPanel 场景。
var _settings_panel: SettingsPanel = null

func _ready() -> void:
	# 以 720 设计高度为基准，按窗口实际高度动态缩放字号与卡片尺寸。
	var vp := get_viewport()
	_ui_scale = vp.size.y / 720.0
	var t := Theme.new()
	t.default_font_size = int(20.0 * _ui_scale)
	# 统一 UI 字体：缝合像素字体（含中文），作为全局兜底字体应用给所有控件。
	t.default_font = load("res://font/fusion-pixel-12px-proportional.ttf")
	# 浅背景上使用深色文字 + 白色描边，确保在天空/城堡背景上可读。
	t.set_color("font_color", "Label", Color(0.12, 0.12, 0.18, 1.0))
	t.set_color("font_shadow_color", "Label", Color(1.0, 1.0, 1.0, 0.65))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)
	theme = t
	_ui.add_theme_constant_override("separation", int(14.0 * _ui_scale))
	# 关卡名：字号放大一倍（像素字体无独立粗体，用描边模拟加粗）。
	level_label.add_theme_font_size_override("font_size", int(40.0 * _ui_scale))
	level_label.add_theme_constant_override("outline_size", int(3.0 * _ui_scale))
	level_label.add_theme_color_override("font_outline_color", Color(0.12, 0.12, 0.18, 1.0))
	# 关卡名：白色字 + 右下方向 50% 透明度阴影（浅背景上保证可读且有立体感）。
	level_label.add_theme_color_override("font_color", Color.WHITE)
	level_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.5))

	# 连击闪字：独立 CanvasLayer 图层（不参与 VBox 布局），居中偏上，金色描边，刮出连击时短暂弹出。
	var combo_layer := CanvasLayer.new()
	combo_layer.name = "ComboLayer"
	combo_layer.layer = 128
	add_child(combo_layer)
	_combo_label = Label.new()
	_combo_label.name = "ComboLabel"
	_combo_label.visible = false
	_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_combo_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_combo_label.add_theme_font_size_override("font_size", int(40.0 * _ui_scale))
	_combo_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2, 1.0))
	_combo_label.add_theme_color_override("font_outline_color", Color(0.1, 0.1, 0.15, 1.0))
	_combo_label.add_theme_constant_override("outline_size", int(5.0 * _ui_scale))
	combo_layer.add_child(_combo_label)
	_combo_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	level_label.add_theme_constant_override("font_shadow_offset_x", int(3.0 * _ui_scale))
	level_label.add_theme_constant_override("font_shadow_offset_y", int(3.0 * _ui_scale))
	# 关卡名与血条行间距翻倍，其余文本随之下移。
	top_bar.add_theme_constant_override("separation", int(28.0 * _ui_scale))
	# 血条高度随字号缩放，避免居中文字比条高而溢出顶部。
	hp_bar.custom_minimum_size = Vector2(240.0 * _ui_scale, 40.0 * _ui_scale)
	# 金币图标高度与数值字号一致。
	coin_icon.custom_minimum_size = Vector2(0, int(20.0 * _ui_scale))
	# 提醒弹窗：按 UI 缩放调整尺寸与内容边距，文本/按钮限制在图片黑色区域内。
	_setup_alert_appearance()
	# 结算窗口：按 UI 缩放调整尺寸、边距、字号与字体颜色。
	_setup_settlement_appearance()
	# 初始化右下角角色动画（按当前角色加载待机/技能/事件姿态）。
	_setup_character_sprite()
	# 初始化背景循环动画（6x5 精灵表，先正放后倒放）。
	_setup_background()
	hp_bar.max_value = Balance.MAX_HP
	_setup_hp_effects()
	_rng.randomize()
	_save = SaveData.load_data()
	again_button.pressed.connect(_on_again_pressed)
	menu_button.pressed.connect(_on_menu_pressed)
	next_button.pressed.connect(_on_next_pressed)
	alert_button.pressed.connect(_on_alert_confirmed)
	_setup_settings_button()
	_setup_return_menu_button()
	_init_settings_panel()
	_setup_name_input()
	_begin_game()

## 设置按钮：固定 150x150、右上角，鼠标悬停弹性放大，点击开关设置面板。
func _setup_settings_button() -> void:
	settings_button.pivot_offset = settings_button.size * 0.5
	settings_button.mouse_entered.connect(_on_settings_mouse_entered)
	settings_button.mouse_exited.connect(_on_settings_mouse_exited)
	settings_button.pressed.connect(_on_settings_pressed)

func _on_settings_mouse_entered() -> void:
	var tween := create_tween().set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(settings_button, "scale", Vector2(1.25, 1.25), 0.35)

func _on_settings_mouse_exited() -> void:
	var tween := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(settings_button, "scale", Vector2(1.0, 1.0), 0.25)

func _on_settings_pressed() -> void:
	if _settings_panel != null:
		_settings_panel.toggle()

## 返回菜单按钮：位于设置按钮左侧、中心对齐（同 100x100、pivot 50,50），动效一致。
## 点击直接切回起始页，不写入排行榜（进度不保存）。
func _setup_return_menu_button() -> void:
	return_menu_button.pivot_offset = return_menu_button.size * 0.5
	return_menu_button.mouse_entered.connect(_on_return_menu_mouse_entered)
	return_menu_button.mouse_exited.connect(_on_return_menu_mouse_exited)
	return_menu_button.pressed.connect(_on_return_menu_pressed)

func _on_return_menu_mouse_entered() -> void:
	var tween := create_tween().set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(return_menu_button, "scale", Vector2(1.25, 1.25), 0.35)

func _on_return_menu_mouse_exited() -> void:
	var tween := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(return_menu_button, "scale", Vector2(1.0, 1.0), 0.25)

func _on_return_menu_pressed() -> void:
	# 直接返回主菜单，不写排行榜/不保存当前进度。
	get_node("/root/Transition").call("transition_to", "res://start_menu.tscn")

## 初始化并挂载共享设置面板（SettingsPanel）。
func _init_settings_panel() -> void:
	_settings_panel = SettingsPanel.new()
	add_child(_settings_panel)

## 根据 UI 缩放设置提醒弹窗尺寸，并把标题/正文/按钮限制在弹窗图片的黑色内容区内。
func _setup_alert_appearance() -> void:
	var w := ALERT_BASE_WIDTH * _ui_scale
	var h := ALERT_BASE_HEIGHT * _ui_scale
	alert_panel.offset_left = -w / 2.0
	alert_panel.offset_top = -h / 2.0
	alert_panel.offset_right = w / 2.0
	alert_panel.offset_bottom = h / 2.0
	alert_content.add_theme_constant_override("margin_left", int(ALERT_MARGIN_LEFT * _ui_scale))
	alert_content.add_theme_constant_override("margin_right", int(ALERT_MARGIN_RIGHT * _ui_scale))
	alert_content.add_theme_constant_override("margin_top", int(ALERT_MARGIN_TOP * _ui_scale))
	alert_content.add_theme_constant_override("margin_bottom", int(ALERT_MARGIN_BOTTOM * _ui_scale))
	# 黑色背景上使用白色文字，避免与弹窗边框混淆。
	alert_title.add_theme_color_override("font_color", Color.WHITE)
	alert_body.add_theme_color_override("font_color", Color.WHITE)
	# 按钮文本改为「OK」（跳关、怪物加强两个弹窗复用同一按钮）。
	alert_button.text = "OK"
	alert_button.add_theme_color_override("font_color", Color.WHITE)        # 普通态：白字
	alert_button.add_theme_color_override("font_hover_color", Color.BLACK)  # 悬停态：黑字
	alert_button.add_theme_color_override("font_pressed_color", Color.BLACK)
	# 「OK」按钮：下移 1 倍行距（占位节点），并加一圈白色矩形边框（透明底、围绕文本）以区别于正文。
	alert_button_spacer.custom_minimum_size = Vector2(0, int(24.0 * _ui_scale))
	# 按钮不要横向撑满整个对话框——收缩到文字宽度并居中，使白框恰好围绕「OK」文本。
	alert_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# 普通态：透明底、白边框、白字。
	var btn_style := StyleBoxFlat.new()
	btn_style.bg_color = Color(0, 0, 0, 0)
	btn_style.border_color = Color.WHITE
	btn_style.set_border_width_all(int(1.0 * _ui_scale))
	btn_style.content_margin_left = int(10.0 * _ui_scale)
	btn_style.content_margin_right = int(10.0 * _ui_scale)
	btn_style.content_margin_top = int(8.0 * _ui_scale)
	btn_style.content_margin_bottom = int(8.0 * _ui_scale)
	# 悬停/按下态：白色填充底、白边框、黑字（鼠标悬停时框内填白、文字变黑）。
	var btn_hover := StyleBoxFlat.new()
	btn_hover.bg_color = Color.WHITE
	btn_hover.border_color = Color.WHITE
	btn_hover.set_border_width_all(int(1.0 * _ui_scale))
	btn_hover.content_margin_left = int(10.0 * _ui_scale)
	btn_hover.content_margin_right = int(10.0 * _ui_scale)
	btn_hover.content_margin_top = int(8.0 * _ui_scale)
	btn_hover.content_margin_bottom = int(8.0 * _ui_scale)
	alert_button.add_theme_stylebox_override("normal", btn_style)
	alert_button.add_theme_stylebox_override("hover", btn_hover)
	alert_button.add_theme_stylebox_override("pressed", btn_hover)
	alert_button.add_theme_stylebox_override("focus", btn_style)
	alert_button.add_theme_stylebox_override("disabled", btn_style)

## 根据 UI 缩放设置结算窗口尺寸、图片内边距与文本样式，使文字落在 结算.png 的黑色内容区。
func _setup_settlement_appearance() -> void:
	var w := SETTLEMENT_WIDTH * _ui_scale
	var h := w * SETTLEMENT_RATIO
	# 窗口水平居中、距顶 18%（居中偏上）；尺寸由锚点 + offset 控制，由代码按缩放设定。
	settlement_panel.offset_left = -w / 2.0
	settlement_panel.offset_right = w / 2.0
	settlement_panel.offset_top = 0.0
	settlement_panel.offset_bottom = h
	settlement_content.add_theme_constant_override("margin_left", int(SETTLEMENT_MARGIN_LEFT * _ui_scale))
	settlement_content.add_theme_constant_override("margin_right", int(SETTLEMENT_MARGIN_RIGHT * _ui_scale))
	settlement_content.add_theme_constant_override("margin_top", int(SETTLEMENT_MARGIN_TOP * _ui_scale))
	settlement_content.add_theme_constant_override("margin_bottom", int(SETTLEMENT_MARGIN_BOTTOM * _ui_scale))

	var base_size: int = int(22.0 * _ui_scale)
	var total_size: int = int(28.0 * _ui_scale)
	var record_size: int = int(24.0 * _ui_scale)
	var labels: Array[Label] = [coin_label, reward_label]
	for label in labels:
		label.add_theme_font_size_override("font_size", base_size)
		label.add_theme_color_override("font_color", Color.WHITE)
	total_label.add_theme_font_size_override("font_size", total_size)
	total_label.add_theme_color_override("font_color", Color.WHITE)
	record_label.add_theme_font_size_override("font_size", record_size)
	record_label.add_theme_color_override("font_color", Color.WHITE)

	# 结算按钮字号与颜色：白字 + 半透明深色描边，保证在天空背景上可读。
	var btn_size: int = int(20.0 * _ui_scale)
	again_button.add_theme_font_size_override("font_size", btn_size)
	menu_button.add_theme_font_size_override("font_size", btn_size)
	again_button.add_theme_color_override("font_color", Color.WHITE)
	menu_button.add_theme_color_override("font_color", Color.WHITE)

	# 下方两个按钮：透明底 + 白色矩形线框，明确标识"可点击按钮"功能。
	var btn_frame := StyleBoxFlat.new()
	btn_frame.bg_color = Color(0, 0, 0, 0)
	btn_frame.border_color = Color.WHITE
	btn_frame.set_border_width_all(int(3.0 * _ui_scale))
	btn_frame.corner_radius_top_left = int(8.0 * _ui_scale)
	btn_frame.corner_radius_top_right = int(8.0 * _ui_scale)
	btn_frame.corner_radius_bottom_left = int(8.0 * _ui_scale)
	btn_frame.corner_radius_bottom_right = int(8.0 * _ui_scale)
	btn_frame.content_margin_left = int(18.0 * _ui_scale)
	btn_frame.content_margin_right = int(18.0 * _ui_scale)
	btn_frame.content_margin_top = int(10.0 * _ui_scale)
	btn_frame.content_margin_bottom = int(10.0 * _ui_scale)
	for btn in [again_button, menu_button]:
		btn.add_theme_stylebox_override("normal", btn_frame)
		btn.add_theme_stylebox_override("hover", btn_frame)
		btn.add_theme_stylebox_override("pressed", btn_frame)
		btn.add_theme_stylebox_override("focus", btn_frame)
		btn.add_theme_stylebox_override("disabled", btn_frame)


## 设置结算页玩家名输入框：像素字体 + 深色背景 + 白色边框，与整体风格一致。
## 默认隐藏，仅在游戏结束时（结算面板出现）由 _show_settlement_buttons 显示。
func _setup_name_input() -> void:
	# 提示文字：白字 + 像素字体，避免继承游戏默认的深色 Label 颜色而看不见。
	_name_prompt.add_theme_font_override("font", load("res://font/fusion-pixel-12px-proportional.ttf"))
	_name_prompt.add_theme_font_size_override("font_size", int(22.0 * _ui_scale))
	_name_prompt.add_theme_color_override("font_color", Color.WHITE)
	_name_prompt.visible = false
	_name_input.visible = false
	_name_input.placeholder_text = "输入名字（最多8字）"
	_name_input.max_length = 8
	_name_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	# 输入框尺寸用设计空间像素（结算面板内容区约 560px 宽），避免按 ui_scale 放大后超出面板。
	_name_input.custom_minimum_size = Vector2(480.0, 50.0)
	_name_input.add_theme_font_override("font", load("res://font/fusion-pixel-12px-proportional.ttf"))
	_name_input.add_theme_font_size_override("font_size", int(24.0 * _ui_scale))
	_name_input.add_theme_color_override("font_color", Color.WHITE)
	_name_input.add_theme_color_override("font_placeholder_color", Color(0.6, 0.6, 0.6, 1.0))
	_name_input.add_theme_color_override("caret_color", Color.WHITE)
	_name_input.add_theme_color_override("selection_color", Color(0.4, 0.7, 1.0, 0.5))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.6)
	sb.border_color = Color.WHITE
	sb.set_border_width_all(int(2.0 * _ui_scale))
	sb.corner_radius_top_left = int(6.0 * _ui_scale)
	sb.corner_radius_top_right = int(6.0 * _ui_scale)
	sb.corner_radius_bottom_left = int(6.0 * _ui_scale)
	sb.corner_radius_bottom_right = int(6.0 * _ui_scale)
	sb.content_margin_left = int(12.0 * _ui_scale)
	sb.content_margin_right = int(12.0 * _ui_scale)
	sb.content_margin_top = int(6.0 * _ui_scale)
	sb.content_margin_bottom = int(6.0 * _ui_scale)
	_name_input.add_theme_stylebox_override("normal", sb)
	_name_input.add_theme_stylebox_override("focus", sb)
	_name_input.add_theme_stylebox_override("hover", sb)
	# 确认后只读展示用的名字标签（与提示文字同款白字）。
	_name_display.add_theme_font_override("font", load("res://font/fusion-pixel-12px-proportional.ttf"))
	_name_display.add_theme_font_size_override("font_size", int(24.0 * _ui_scale))
	_name_display.add_theme_color_override("font_color", Color.WHITE)
	_name_display.visible = false
	# 玩家按 Enter 即确认名字：锁定输入框并改为只读文本展示。
	_name_input.text_submitted.connect(_on_name_submitted)


## 玩家在结算面板按 Enter 确认名字：隐藏输入框、以只读文本展示所输名字，
## 此后不可再修改；名字归一化后与排行榜提交所用的值保持一致。
func _on_name_submitted(submitted_text: String) -> void:
	if _name_confirmed:
		return
	var player_name := submitted_text.strip_edges()
	if player_name.is_empty():
		player_name = "玩家"
	_name_input.text = player_name
	_name_display.text = player_name
	_name_display.visible = true
	_name_input.visible = false
	_name_input.editable = false
	_name_confirmed = true

## 注入当前角色（角色选择页在 instantiate 后、_ready 前调用），决定角色美术/被动技能。
func set_character(c: int) -> void:
	_current_character = c

## 初始化右下角角色动画：按 _current_character 把「待机 / 技能触发 / 事件触发」三套精灵表
## 按其帧网格（列×行）切片为多帧动画——待机循环播放，技能/事件播放一次后回待机；
## 待机用 CHAR_SCALE / MAGE_SCALE；技能用触发缩放（骑士 CHAR_SCALE_TRIGGER / 法师 MAGE_SCALE_TRIGGER）；事件不播触发动画、回落待机。
## 位置（centered=true，position 即中心锚点）：法师直接用 MAGE_POS；骑士/兜底以 CHAR_POS 为
## 「待机帧左上角」换算出待机帧中心，使攻击等变尺寸帧围绕待机骑士中心播放。
func _setup_character_sprite() -> void:
	var art := _character_art(_current_character)
	var idle_tex := load(String(art["idle"])) as Texture2D
	if idle_tex == null:
		push_warning("角色待机图加载失败：" + String(art["idle"]))
		return
	var frames := SpriteFrames.new()
	# 待机：循环播放（按精灵表网格切片为多帧）。idle_count>0 时只取前 N 帧，剔除末尾空帧。
	_add_sheet_animation(frames, "idle", idle_tex, int(art["idle_cols"]), int(art["idle_rows"]), CHAR_FPS, true, int(art.get("idle_count", -1)))
	# 技能：用触发图播一次后回待机；事件默认回落待机（不注册 event 动画，除非美术单独提供）。仅法师有技能动画（变化术）。
	var trig_path: String = art.get("trigger", "")
	var trig_tex: Texture2D = null
	if trig_path != "":
		trig_tex = load(trig_path) as Texture2D
	if trig_tex != null:
		var trig_rects: Array = art.get("trig_rects", [])
		# 仅注册「技能」触发动画；「事件」默认回落待机（除非美术单独提供 event 源），
		# 使法师变化术只在实际技能触发时播放，怪物/回血等事件不误播施法。
		if trig_rects.size() > 0:
			# 变尺寸帧：按实测矩形逐一切片，避免均匀网格切到相邻帧（根除串帧）。
			_add_sheet_animation_rects(frames, "skill", trig_tex, trig_rects, CHAR_FPS, false)
			if art.has("event_rects"):
				_add_sheet_animation_rects(frames, "event", trig_tex, art["event_rects"], CHAR_FPS, false)
		else:
			_add_sheet_animation(frames, "skill", trig_tex, int(art["trig_cols"]), int(art["trig_rows"]), CHAR_FPS, false)
			if art.has("event_cols"):
				_add_sheet_animation(frames, "event", trig_tex, int(art["event_cols"]), int(art["event_rows"]), CHAR_FPS, false)
	character_sprite.sprite_frames = frames
	var idle_cols_f: float = float(art["idle_cols"])
	var idle_rows_f: float = float(art["idle_rows"])
	var idle_cell := Vector2(idle_tex.get_width(), idle_tex.get_height()) / Vector2(idle_cols_f, idle_rows_f)
	character_sprite.centered = true
	# 坐标语义分两类：
	#   法师：MAGE_POS 直接就是 position（中心锚点），与编辑器所见一致，换精灵表不漂移。
	#   骑士/兜底：CHAR_POS 是「待机帧左上角」，需换算成待机帧中心，保持历史上调好的位置不变。
	var char_scale: float = CHAR_SCALE
	if _current_character == Character.MAGE:
		char_scale = MAGE_SCALE
		character_sprite.position = MAGE_POS
	else:
		character_sprite.position = CHAR_POS + idle_cell * 0.5 * char_scale
	_char_idle_scale = char_scale
	character_sprite.scale = Vector2(char_scale, char_scale)
	character_sprite.play("idle")

## 把一张精灵表按 cols×rows 网格切片，作为名为 anim_name 的动画加入 frames。
## 单元格按行优先（左→右、上→下）依次添加，与原动画序列顺序一致。
## frame_count>0 时只取前 frame_count 帧（用于剔除末尾空帧，避免循环时闪空屏）。
func _add_sheet_animation(frames: SpriteFrames, anim_name: String, tex: Texture2D, cols: int, rows: int, fps: float, loop: bool, frame_count := -1) -> void:
	frames.add_animation(anim_name)
	frames.set_animation_loop(anim_name, loop)
	frames.set_animation_speed(anim_name, fps)
	var fw := int(tex.get_width() / float(cols))
	var fh := int(tex.get_height() / float(rows))
	var total := cols * rows
	if frame_count > 0:
		total = mini(frame_count, total)
	var idx := 0
	for r in rows:
		for c in cols:
			if idx >= total:
				return
			var at := AtlasTexture.new()
			at.atlas = tex
			at.region = Rect2(c * fw, r * fh, fw, fh)
			frames.add_frame(anim_name, at)
			idx += 1

## 变尺寸帧切片：直接按传入的矩形列表 [x0,y0,x1,y1]（含端点）逐一生成帧，
## 用于非均匀阵列的精灵表（备用：若某角色触发图为变尺寸帧时调用），切分点都是完全透明线，绝不会串到相邻帧。
func _add_sheet_animation_rects(frames: SpriteFrames, anim_name: String, tex: Texture2D, rects: Array, fps: float, loop: bool) -> void:
	frames.add_animation(anim_name)
	frames.set_animation_loop(anim_name, loop)
	frames.set_animation_speed(anim_name, fps)
	for r in rects:
		var x0: float = float(r[0]); var y0: float = float(r[1])
		var x1: float = float(r[2]); var y1: float = float(r[3])
		var at := AtlasTexture.new()
		at.atlas = tex
		at.region = Rect2(x0, y0, x1 - x0 + 1.0, y1 - y0 + 1.0)
		frames.add_frame(anim_name, at)

## 角色美术路径映射 + 各动画精灵表的帧网格（列×行）。
## 网格依据美术导出的实际帧布局填写（cols×rows，行优先切片）：
##   骑士待机 1536×1375 → 6×5，有效 26 帧；
##   法师待机以 art/角色/法师/法师.gif（436×480，20 帧）为准，用 Pillow 解码合成 法师_gif.png（2180×1920）→ 5×4，20 帧（无空帧）。
##   法师施法 变化术.png（1308×1440）→ 3×3 共 9 帧：举手蓄力→法杖发光→绿光爆发→收势。
##   （Godot 4 原生不播 GIF，故统一转精灵表 PNG；旧 待机.png 已不再引用，可删。）
## 骑士 trigger = 武装防御.png（3×5 共 15 帧），仅在骑士被动「武装防御」真正发动时播放（消耗 -1 被动盾）；
## 骑士挡道具盾 / 被怪打 / 回血等事件回落待机（不注册 event 动画）。法师 trigger = 变化术.png（3×3 共 9 帧），仅「技能触发」（变化术）时播放，怪物/回血等事件回落待机。
## 盗贼/枪手暂未实装，复用骑士美术作占位（角色选择页已禁止选入游戏）。

func _character_art(c: int) -> Dictionary:
	match c:
		Character.KNIGHT:
			return {
				"idle": "res://art/角色/骑士/待机.png", "idle_cols": 6, "idle_rows": 5, "idle_count": 26,
				# 骑士「武装防御」施法：3×5 共 15 帧（举剑防御→蓄力→横斩→击退→收势），单帧 836×480。
				# 仅在骑士被动「武装防御」真正发动（消耗 -1 被动盾）时播放，其它事件（挡道具盾/被怪打/回血）回落待机。
				"trigger": "res://art/角色/骑士/武装防御.png", "trig_cols": 3, "trig_rows": 5,
			}
		Character.MAGE:
			return {
				"idle": "res://art/角色/法师/法师_gif.png", "idle_cols": 5, "idle_rows": 4, "idle_count": 20,
				# 法师变化术施法：3×3 共 9 帧（举手蓄力→法杖发光→绿光爆发→收势），单帧约 436×480
				"trigger": "res://art/角色/法师/变化术.png", "trig_cols": 3, "trig_rows": 3,
			}
		_:
			return {
				"idle": "res://art/角色/骑士/待机.png", "idle_cols": 6, "idle_rows": 5, "idle_count": 26,
				"trigger": "",   # 兜底（骑士占位）同样恒为待机
			}

## 播放角色动画：skill=技能触发、event=刮出互动事件，二者共用触发姿态；
## 按该动画实际帧数/帧率播放一次后回到待机（基础状态）。
func _play_character_anim(anim: String) -> void:
	if character_sprite == null or character_sprite.sprite_frames == null:
		return
	# idle 或动画不存在（如骑士恒待机、未加载触发动画）时维持待机，不切换。
	if anim == "idle" or not character_sprite.sprite_frames.has_animation(anim):
		character_sprite.scale = Vector2(_char_idle_scale, _char_idle_scale)
		character_sprite.play("idle")
		return
	var trig_scale: float = CHAR_SCALE_TRIGGER
	if _current_character == Character.KNIGHT:
		trig_scale = KNIGHT_SCALE_TRIGGER
	elif _current_character == Character.MAGE:
		trig_scale = MAGE_SCALE_TRIGGER
	character_sprite.scale = Vector2(trig_scale, trig_scale)
	character_sprite.play(anim)
	# 回待机时长 = 该动画帧数 / 帧率（播放完一次后复位），避免固定时长截断或拖尾。
	var sf := character_sprite.sprite_frames
	var fc := sf.get_frame_count(anim)
	var sp := sf.get_animation_speed(anim)
	var dur: float = float(fc) / maxf(0.001, sp)
	if is_instance_valid(_char_anim_timer):
		if _char_anim_timer.timeout.is_connected(_on_char_anim_timeout):
			_char_anim_timer.timeout.disconnect(_on_char_anim_timeout)
	_char_anim_timer = get_tree().create_timer(dur)
	_char_anim_timer.timeout.connect(_on_char_anim_timeout)

## 角色动画结束：回到待机姿态（由 SceneTreeTimer 触发）。
func _on_char_anim_timeout() -> void:
	if character_sprite != null:
		character_sprite.scale = Vector2(_char_idle_scale, _char_idle_scale)
		character_sprite.play("idle")

## 初始化背景循环动画：将 6x5 精灵表切为 29 帧，按「先正放 0..28、再倒放 27..1」拼成循环序列，
## 铺满视口并保持比例（cover），窗体尺寸变化时重新适配。
var _bg_frame_size := Vector2.ZERO   # 单帧像素尺寸，供 _fit_background 缩放使用（避免依赖 AtlasTexture.get_width 歧义）。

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

	# 拼装乒乓顺序：正放 0..28，倒放 27..1（首尾帧在接缝处不重复，避免停顿/跳变）。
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

	background_anim.sprite_frames = frames
	background_anim.centered = true
	background_anim.modulate = Color(BG_BRIGHTNESS, BG_BRIGHTNESS, BG_BRIGHTNESS, 1.0)
	_fit_background()
	background_anim.play("bg")

	# 窗体尺寸变化时重新铺满。
	if not get_viewport().size_changed.is_connected(_fit_background):
		get_viewport().size_changed.connect(_fit_background)

## 将背景动画缩放并居中，使其铺满整个视口（cover，不拉伸变形）。
func _fit_background() -> void:
	if background_anim == null or background_anim.sprite_frames == null:
		return
	var fw := _bg_frame_size.x
	var fh := _bg_frame_size.y
	var vp := get_viewport_rect().size
	if fw <= 0 or fh <= 0 or vp.x <= 0 or vp.y <= 0:
		return
	var s: float = max(vp.x / fw, vp.y / fh)
	background_anim.scale = Vector2(s, s)
	background_anim.position = vp / 2.0

## 按关卡号切换彩票背板：第 1 关起每关换 1 张，第 5 张后循环，顺序不变。
func _apply_backboard(level: int) -> void:
	if BACKBOARDS.is_empty():
		return
	var idx := (level - 1) % BACKBOARDS.size()
	if idx < 0:
		idx = 0
	var path: String = BACKBOARDS[idx]
	if not _backboard_cache.has(path):
		var tex := load(path) as Texture2D
		if tex == null:
			push_warning("彩票背板加载失败（可能尚未被 Godot 导入）：" + path)
			return
		_backboard_cache[path] = tex
	ticket_image.texture = _backboard_cache[path]

func _begin_game() -> void:
	_state = STATE_PLAYING
	settlement_panel.visible = false
	fade_overlay.visible = false
	_new_run()

func _new_run() -> void:
	_level = 1
	_hp = Balance.MAX_HP
	_total_coins = 0
	_tickets = 0
	_monsters = 0
	_shield_count = 0
	_start_level()

func _start_level() -> void:
	_apply_backboard(_level)
	_await_next = false
	next_button.visible = false
	_choose2_active = false
	_choose2_cells.clear()
	_is_bonus_level = (_level % 5 == 0)   # 第 5/10/15… 关为 bonus 关
	if Balance.is_damage_up_level(_level):
		_show_damage_alert()
		return
	_build_level_now()

## 攻击力提升点关卡（第6/11/16…关）开局前弹窗告知，确认后再真正建关。
func _show_damage_alert() -> void:
	alert_title.text = "注意：怪物开始变强！"
	alert_body.text = "每5关怪物攻击力都会提升一点"
	_alert_mode = ALERT_DAMAGE
	alert_backdrop.visible = true
	alert_panel.visible = true

## 跳关大奖弹窗：先阻断本关刮卡，展示本关剩余金币，确认后再发放并过关。
## 复用与"攻击力提升提醒"完全相同的弹窗组件（同一 AlertPanel / 弹窗.png 背景 / 白字白框按钮），仅文案不同。
func _show_jackpot_alert(remaining: int) -> void:
	_pending_jackpot_coins = remaining
	alert_title.text = "恭喜，跳关大奖！"
	# 正文：括号部分（本关剩余金币数）单独换到下一行，与上方文案分行显示。
	alert_body.text = "本关全部金币送给你，直接过关！\n（本关剩余金币 %d 全部送给你）" % remaining
	# 阻断本关后续刮卡，避免弹窗期间玩家继续刮卡改变"剩余金币"快照。
	for c in _cards:
		c.disabled = true
	_alert_mode = ALERT_JACKPOT
	alert_backdrop.visible = true
	alert_panel.visible = true

## 计算本关尚未刮开的金币格面值之和（跳关大奖的发放额度）。
func _compute_remaining_coins() -> int:
	var sum := 0
	for i in _cell_count:
		if _events[i] == Balance.CellEvent.COIN and not _cards[i].is_revealed:
			sum += _coin_values[i]
	return sum

## 把跳关累计的剩余金币并入总金币计数器并刷新 UI（金币总数计数器同步）。
func _award_jackpot_coins() -> void:
	_total_coins += _pending_jackpot_coins
	_pending_jackpot_coins = 0
	_refresh_ui()

func _on_alert_confirmed() -> void:
	alert_panel.visible = false
	alert_backdrop.visible = false
	var mode := _alert_mode
	_alert_mode = ALERT_NONE
	match mode:
		ALERT_DAMAGE:
			_build_level_now()
		ALERT_JACKPOT:
			_award_jackpot_coins()
			_complete_level()
		_:
			pass

## 真正构建一关：生成棋盘 + 网格 + 刷新 UI。
func _build_level_now() -> void:
	_reset_combo()                       # 新关开始：连击基准清零
	if _is_bonus_level:
		_cell_count = BONUS_COLS * BONUS_ROWS
		_build_bonus_level()
		return
	_cell_count = TOTAL_CELLS
	_coin_goal = Balance.roll_coin_goal(_rng)
	_coins_left = _coin_goal
	_voided_coins = 0
	# 角色每关状态重置：
	_mage_passive_available = true          # 法师「变化术」本关重新可用
	_shield_count = 0                       # 护盾不跨关
	_shield_sources.clear()                 # 护盾来源 FIFO 同步清空（不跨关）
	if _current_character == Character.KNIGHT:
		_shield_count += 1                  # 骑士被动·武装防御：每关额外 +1 护盾
		_shield_sources.append(-1)          # 骑士被动护盾无对应卡，记 -1（消耗时不灰度）
	# 进关血量比例：用于回复事件 A+D（概率随血量反比 + 低血保底）。
	var hp_frac: float = clampf(_hp / Balance.MAX_HP, 0.0, 1.0)
	# 本关回复倾向：掷一次修正系数（随机起伏），并重置本关回复计数。
	_level_heal_mod = Balance.roll_heal_mod(_rng)
	_level_heal_count = 0
	_generate_card(_coin_goal, hp_frac)
	_build_ticket()
	_refresh_ui()
	message_label.text = "刮出 %d 个宝藏即可进入下一关" % _coin_goal
	_ui.queue_sort()   # 强制容器立即重排：避免首帧按旧布局渲染导致 UI 抖动/变形

## BONUS 关（每 5 关一次）：3x3 = 9 张刮刮卡，纯金币/空白，无怪物、无过关门槛。
## 玩家可手刮全部，也可点「一次性全部刮开」；9 格全翻后结算：
##   统计各面值出现次数（空白不算），若任一面值 >=3 则中奖，本关刮出金币之和 ×2，否则只送刮出之和。
## 连击系统在 bonus 关关闭（_register_coin_combo 直接返回）。
func _build_bonus_level() -> void:
	_coin_goal = 0
	_coins_left = 0
	_voided_coins = 0
	_bonus_sum = 0
	_mage_passive_available = false
	_shield_count = 0
	_shield_sources.clear()
	_generate_bonus()
	_build_ticket()
	_refresh_ui()
	message_label.text = "藏宝箱！凑齐3个相同金币可获得2倍奖励！"
	_ui.queue_sort()   # 强制容器立即重排：长文本换行后布局即时生效，不等待下一帧

## 生成 3x3 棋盘：以 BONUS_BLANK_PROB 概率为空白，其余随机金币面值。
func _generate_bonus() -> void:
	_events.clear()
	_coin_values.clear()
	for i in _cell_count:
		if _rng.randf() < BONUS_BLANK_PROB:
			_events.append(Balance.CellEvent.BLANK)
			_coin_values.append(0)
		else:
			_events.append(Balance.CellEvent.COIN)
			_coin_values.append(Balance.roll_coin_value(_rng))

## （已移除「一次性全部刮开」按钮；bonus 关改为按住左键大范围划动刮开，见 card.gd + claim_scratch）

## bonus 关单格结算：累加金币、播放原版刮开动画（不计入连击、不动 _total_coins）。
func _bonus_resolve(idx: int) -> void:
	var card: ScratchCard = _cards[idx]
	var ev: int = _events[idx]
	match ev:
		Balance.CellEvent.COIN:
			var v: int = _coin_values[idx]
			_bonus_sum += v
			card.reveal("", COLOR_GOLD)
			card.flash(COLOR_GOLD)
			_sfx.coin()
			message_label.text = "刮到金币 +%d（本关累计 %d）" % [v, _bonus_sum]
		Balance.CellEvent.BLANK:
			card.reveal("", COLOR_GRAY)
			_sfx.scratch()
			message_label.text = "空白，啥也没有"
	_refresh_ui()

## bonus 关结算：9 格全翻后调用。判定 3 同值大奖，发放奖励并展示下一关按钮。
func _bonus_settle() -> void:
	var counts: Dictionary = {}
	var winning_val: int = 0
	for i in _cell_count:
		if _events[i] == Balance.CellEvent.COIN:
			var v: int = _coin_values[i]
			counts[v] = counts.get(v, 0) + 1
			if counts[v] >= 3 and winning_val == 0:
				winning_val = v
	var jackpot: bool = winning_val != 0
	var awarded: int = _bonus_sum * (2 if jackpot else 1)
	_total_coins += awarded
	_refresh_ui()
	if jackpot:
		message_label.text = "★ 大奖！3 个 %d 金币，本关金币 ×2！获得 +%d" % [winning_val, awarded]
		_sfx.win()
		# 对应中奖金币：弹动叠加高光（额外一次，不覆盖原版刮开动画）
		for i in _cell_count:
			if _events[i] == Balance.CellEvent.COIN and _coin_values[i] == winning_val:
				_cards[i].play_jackpot_fx()
	else:
		message_label.text = "未中大奖，获得刮出金币 +%d" % awarded
		_sfx.coin()
	_await_next = true
	for c in _cards:
		c.disabled = true
	next_button.visible = true
	next_button.disabled = false

## （已移除「一次性全部刮开」按钮逻辑；bonus 关改用划动刮开）


## 生成棋盘：随机选 goal 个位置作为金币格，其余按 tier 占比抽非金币事件。
func _generate_card(goal: int, hp_frac: float = 1.0) -> void:
	_events.clear()
	_coin_values.clear()
	var indices: Array[int] = []
	for i in _cell_count:
		indices.append(i)
	for i in range(_cell_count - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: int = indices[i]
		indices[i] = indices[j]
		indices[j] = tmp
	var coin_set: Dictionary = {}
	for k in goal:
		coin_set[indices[k]] = true
	for i in _cell_count:
		if coin_set.has(i):
			_events.append(Balance.CellEvent.COIN)
			_coin_values.append(Balance.roll_coin_value(_rng))
		else:
			var ev: int = Balance.roll_non_coin_event(_rng, _level, hp_frac, _level_heal_mod)
			# 每关回复数量上限：本关回复格已达上限时，抽中的回复转为空白，防止单关回复爆炸/满血溢出。
			if ev == Balance.CellEvent.HEAL:
				if _level_heal_count >= Balance.MAX_LEVEL_HEALS:
					ev = Balance.CellEvent.BLANK
				else:
					_level_heal_count += 1
			_events.append(ev)
			_coin_values.append(0)
	# D：进关血量低于阈值时，本关保底至少 1 个回复（预掷无回复则把一个空白/怪物格转为回复）。
	var safety_injected: bool = false
	if hp_frac < Balance.HEAL_SAFETY_HP_FRAC:
		var has_heal: bool = false
		for e in _events:
			if e == Balance.CellEvent.HEAL:
				has_heal = true
				break
		if not has_heal:
			var target: int = -1
			for i in _cell_count:
				if _events[i] == Balance.CellEvent.BLANK:
					target = i
					break
			if target < 0:
				for i in _cell_count:
					if _events[i] == Balance.CellEvent.MONSTER:
						target = i
						break
			if target >= 0:
				_events[target] = Balance.CellEvent.HEAL
				_level_heal_count += 1   # 保底注入的回复同样计入本关上限
				safety_injected = true
	# [测试用] 打印本关回复权重与保底状态，调参稳定后可删。
	var tier_heal: int = int(Balance.TIERS[Balance.tier_for_level(_level)][3])
	var adj_heal: int = Balance.heal_weight_for(_level, hp_frac)
	var safety_status: String = "未达阈值"
	if hp_frac < Balance.HEAL_SAFETY_HP_FRAC:
		safety_status = "触发(已注入)" if safety_injected else "触发(本关已有回复)"
	print("[balance-test] 进关HP=%.0f%%  回复权重=%d(tier原值%d+加成)  波动系数=%.2f  本关回复数=%d  保底:%s" % [
		hp_frac * 100.0, adj_heal, tier_heal, _level_heal_mod, _level_heal_count, safety_status])

func _build_ticket() -> void:
	_active_scratch = null
	for c in _cards:
		c.queue_free()
	_cards.clear()
	for i in _cell_count:
		var card: ScratchCard = CardScene.instantiate()
		_position_card(card, i)
		ticket_image.add_child(card)
		card.game = self
		card.card_revealed.connect(_on_card_revealed)
		# 建卡时就把回复量/道具类型预掷好，存到卡片上：文字随之在建卡时填好（覆膜之下），
		# 刮开过程中即可陆续看到，与金币一致；结算时直接复用，显示=效果。
		var heal_v: float = 0.0
		var item_v: int = -1
		if _events[i] == Balance.CellEvent.HEAL:
			heal_v = Balance.heal_amount(_level, Balance.roll_heal_tier(_rng))
		elif _events[i] == Balance.CellEvent.ITEM:
			item_v = Balance.roll_item(_rng)
		card.setup(i, _events[i], _coin_values[i], _level, heal_v, item_v)
		if _is_bonus_level:
			card.brush_r = BONUS_BRUSH_R                  # 放大笔刷，支撑大范围划动刮开
			card.reveal_threshold = BONUS_REVEAL_THRESHOLD
		_cards.append(card)

## 按归一化圆心，用 anchors 把刮区精确贴到彩票底图上。
## 普通关用 balance.gd 的 20 圆；bonus 关用 3x3 的 BONUS_SCRATCH_CENTERS。
func _position_card(card: ScratchCard, idx: int) -> void:
	var center: Vector2
	var hw: float
	var hh: float
	if _is_bonus_level:
		center = BONUS_SCRATCH_CENTERS[idx]
		hw = BONUS_HALF_W
		hh = BONUS_HALF_H
	else:
		center = Balance.SCRATCH_CENTERS[idx]
		hw = Balance.SCRATCH_HALF_W
		hh = Balance.SCRATCH_HALF_H
	card.anchor_left = center.x - hw
	card.anchor_right = center.x + hw
	card.anchor_top = center.y - hh
	card.anchor_bottom = center.y + hh

## 全局"一次只刮一个"锁（提交式）：一旦开始刮某张卡，锁就一直挂在该卡上，
## 直到它被完全刮开(reveal)才释放——期间其它卡无法起笔，杜绝逐张偷看。
## 返回 true 的条件：当前无锁，或请求的就是已被锁定的那张卡（允许同一张卡断断续续刮完）。
func claim_scratch(card: ScratchCard) -> bool:
	if _is_bonus_level:
		return true   # 奖励关：允许同时划过多张卡，无需排队等待
	if _active_scratch == null or _active_scratch == card:
		_active_scratch = card
		return true
	return false

## 卡片被完全刮开(reveal)时由 _maybe_reveal 调用，释放全局锁，允许刮下一张。
func release_scratch(card: ScratchCard) -> void:
	if _active_scratch == card:
		_active_scratch = null

## 奖励关「大范围划动刮开」开关：仅在 bonus 关进行中（未结算）为真。
## card.gd 据此允许按住左键划过任意卡即刮，支持一次划过多张。
func is_bonus_brush() -> bool:
	return _is_bonus_level and not _await_next

func _on_card_revealed(idx: int) -> void:
	if _state != STATE_PLAYING:
		return
	if _choose2_active:
		if idx in _choose2_cells:
			_resolve_choose2(idx)
		return
	if _cards[idx].is_revealed:
		return
	_reveal_and_resolve(idx)
	# 若刚弹出了"跳关大奖"窗口（已阻断本关刮卡），不再走常规的过关/结算检查。
	if _alert_mode != ALERT_NONE:
		return
	_post_reveal_check()

func _reveal_and_resolve(idx: int) -> void:
	if _is_bonus_level:
		_bonus_resolve(idx)
		return
	var card: ScratchCard = _cards[idx]
	var ev: int = _events[idx]
	match ev:
		Balance.CellEvent.COIN:
			var v: int = _coin_values[idx]
			_total_coins += v
			_register_coin_combo(v, card)
			_coins_left = maxi(_coins_left - 1, 0)
			card.reveal("", COLOR_GOLD)
			card.flash(COLOR_GOLD)
			_sfx.coin()
			message_label.text = "刮到金币 +%d（还需 %d 枚）" % [v, _coins_left]
		Balance.CellEvent.MONSTER:
			_monsters += 1
			_sfx.monster()
			# 法师被动·变化术：本关首个被刮到的怪物 -> 即时白送 +10 金币且不扣血（技能触发动画）。
			if _current_character == Character.MAGE and _mage_passive_available:
				_mage_passive_available = false
				# 变化术：怪物就地化作 10 金币（仅刷新图标、不重新盖膜）；施法瞬间【总宝藏 +10、剩余不变】。
				_events[idx] = Balance.CellEvent.COIN
				_coin_values[idx] = 10
				card.transform_as_gold(10)
				card.reveal("", COLOR_GOLD)
				card.flash(COLOR_GOLD)
				_sfx.coin()
				_total_coins += 10          # 施法即白送 +10（免费、即时入账；不改变剩余目标）
				_register_coin_combo(10, card)    # 变化术转化的金币同样计入连击
				message_label.text = "变化术：怪物化作 10 金币，白送 +%d！" % 10
				_play_character_anim("skill")
				card.play_energy_ring(ENERGY_MAGE)   # 法师技能触发：紫色能量环环绕图标
			# 骑士被动·武装防御 / 普通护盾：有护盾则抵挡并消耗一层（技能触发动画）。
			elif _shield_count > 0:
				_shield_count -= 1
				# 判断本次消耗的是否为骑士被动「武装防御」：_shield_sources FIFO 中 -1=被动（无对应卡）、>=0=护盾道具卡。
				# 只有骑士会把 -1 入队，故 knight_passive_used 为 true 即代表"技能真正发动"。
				var knight_passive_used := false
				if not _shield_sources.is_empty():
					var src: int = _shield_sources.pop_front()
					if src >= 0:
						_cards[src].mark_consumed_shield()
					else:
						knight_passive_used = true
				# 被护盾抵挡的怪物：刮出后图标变黑白+降30%明度（p_blocked），直观表达"被挡下、未生效"。
				card.reveal("", COLOR_BLUE, false, true)
				card.flash(COLOR_BLUE)
				_sfx.shield()
				# 骑士「武装防御」技能触发：仅当真正消耗的是骑士被动护盾才显示技能文本+红色能量环；
				# 用道具护盾（普通护盾事件）挡怪不触发技能演出（其它角色沿用常规护盾文本）。
				if knight_passive_used:
					message_label.text = "技能·武装防御，抵挡一次攻击"
					card.play_energy_ring(ENERGY_KNIGHT)   # 骑士技能触发：红色能量环环绕被挡怪物图标
				else:
					message_label.text = "护盾挡下了怪物！"
				if knight_passive_used:
					_play_character_anim("skill")
			else:
				var dmg: float = card.mon_dmg
				_hp = maxf(_hp - dmg, 0.0)
				_play_hp_hurt()
				card.reveal("", COLOR_RED)
				card.flash(COLOR_RED)
				message_label.text = "遭遇怪物 -%d 生命" % int(dmg)
				_play_character_anim("event")
		Balance.CellEvent.HEAL:
			var amt: float = card.heal_amt
			_hp = minf(_hp + amt, Balance.MAX_HP)
			_play_hp_heal()
			card.reveal("", COLOR_GREEN)
			card.flash(COLOR_GREEN)
			_sfx.heal()
			message_label.text = "回复生命 +%d" % int(amt)
			_play_character_anim("event")
		Balance.CellEvent.ITEM:
			_reset_combo()
			_grant_item(idx, card)
			return
		Balance.CellEvent.BLANK:
			card.reveal("", COLOR_GRAY)
			_sfx.scratch()
			message_label.text = "空白，啥也没有"
	if _events[idx] != Balance.CellEvent.COIN:
		_reset_combo()
	_refresh_ui()

## 连击结算：刮到一张金币（面值 v）时调用。连续相同面值累加 streak，>=2 触发递增 bonus。
## bonus 关关闭连击（按需求），直接返回。
func _register_coin_combo(v: int, card: ScratchCard) -> void:
	if _is_bonus_level:
		return
	if v == _combo_val:
		_combo_streak += 1
	else:
		_combo_val = v
		_combo_streak = 1
	if _combo_streak >= 2:
		var bonus: int = roundi(float(v) * float(_combo_streak - 1) * 0.5)
		if bonus > 0:
			_total_coins += bonus
			_show_combo(_combo_streak, bonus, card)

## 刮到非金币事件（怪物/回复/护盾/空白/道具）时清零连击基准。
func _reset_combo() -> void:
	_combo_val = 0
	_combo_streak = 0

## 弹出连击闪字「连击 ×N！+X」并淡出（复用金币音效强调）。
func _show_combo(streak: int, bonus: int, card: ScratchCard) -> void:
	_combo_label.text = "连击 ×%d！+%d" % [streak, bonus]
	_combo_label.size = _combo_label.get_minimum_size()
	# 定位到触发连击的那张金币卡正上方（卡牌全局坐标=视口像素，因项目无 Camera2D）。
	var r := card.get_global_rect()
	var label_w := _combo_label.size.x
	var label_h := _combo_label.size.y
	var target_x := r.get_center().x - label_w * 0.5
	var target_y := r.position.y - label_h - 6.0 * _ui_scale
	_combo_label.position = Vector2(target_x, maxf(target_y, 2.0))
	_combo_label.visible = true
	_combo_label.modulate.a = 1.0
	if is_instance_valid(_combo_tween):
		_combo_tween.kill()
	_combo_tween = create_tween()
	_combo_tween.tween_property(_combo_label, "modulate:a", 0.0, 1.2)
	_combo_tween.tween_callback(func(): _combo_label.visible = false)
	_sfx.coin()

func _grant_item(_idx: int, card: ScratchCard) -> void:
	match card.item_type:
		Balance.ItemType.SHIELD:
			_shield_count += 1
			_shield_sources.append(_idx)    # 记录这张护盾卡，待其被消耗（抵挡怪物）时变灰
			card.reveal("", COLOR_BLUE)
			card.flash(COLOR_BLUE)
			_sfx.shield()
			message_label.text = "获得护盾：抵挡下次怪物"
		Balance.ItemType.JACKPOT:
			# 跳关图标已由 _setup_reward_visual 在 EventIcon 上设好，这里只淡出刮膜、不再叠加文字。
			card.reveal("", COLOR_GOLD)
			card.flash(COLOR_GOLD)
			_sfx.win()
			message_label.text = "跳关大奖！"
			# 不直接跳关：先弹出"跳关大奖"窗口，玩家确认后再发放本关剩余金币并过关。
			_show_jackpot_alert(_compute_remaining_coins())
		Balance.ItemType.CHOOSE2:
			# 极限2选1图标已由 _setup_reward_visual 在 EventIcon 上设好，这里只淡出刮膜、不再叠加文字。
			card.reveal("", COLOR_GOLD)
			card.flash(COLOR_GOLD)
			_sfx.item()
			_start_choose2()

func _start_choose2() -> void:
	var candidates: Array[int] = []
	for i in _cell_count:
		if _cards[i].is_revealed:
			continue
		if _events[i] == Balance.CellEvent.ITEM:
			continue
		candidates.append(i)
	if candidates.size() < 2:
		message_label.text = "极限2选1：剩余格子不足，直接结算"
		return
	var a: int = candidates[_rng.randi_range(0, candidates.size() - 1)]
	candidates.erase(a)
	var b: int = candidates[_rng.randi_range(0, candidates.size() - 1)]
	var coin_idx: int = a if _rng.randf() < 0.5 else b
	var other_idx: int = b if coin_idx == a else a
	_events[coin_idx] = Balance.CellEvent.COIN
	_coin_values[coin_idx] = Balance.roll_coin_value(_rng)
	_events[other_idx] = Balance.roll_choose2_other(_rng)
	# 同步「剩余宝藏」计数：上面把一个候选格改成金币、另一个改成非金币事件，
	# 可能增减了「未揭示金币」数量。若不同步，后续作废/刮出这枚新金币时 _coins_left 会被错扣，
	# 表现为「作废+1 但剩余宝藏数不降、关卡不结束」。按真实未揭示金币数重算 _coins_left，
	# 使其始终等于「未揭示金币数」，与刮到/作废金币时的递减逻辑自洽。
	_coins_left = 0
	for i in _cell_count:
		if not _cards[i].is_revealed and _events[i] == Balance.CellEvent.COIN:
			_coins_left += 1
	_choose2_cells = [coin_idx, other_idx]
	_choose2_active = true
	_cards[coin_idx].setup(coin_idx, _events[coin_idx], _coin_values[coin_idx], _level)
	_cards[other_idx].setup(other_idx, _events[other_idx], 0, _level)
	_cards[coin_idx].mark_pending()
	_cards[other_idx].mark_pending()
	_set_interactive(true)
	message_label.text = "极限2选1：刮开其中一个，另一个作废！"
	_refresh_ui()   # 立即刷新「剩余宝藏」显示，避免 2 选1 创建/转换金币后计数未同步

func _resolve_choose2(chosen: int) -> void:
	_choose2_active = false
	var other: int = _choose2_cells[0] if _choose2_cells[1] == chosen else _choose2_cells[1]
	_cards[chosen].clear_pending()
	_cards[other].clear_pending()
	_reveal_and_resolve(chosen)
	if _hp > 0.0:
		_reveal_void(other)
	_set_interactive(false)
	_post_reveal_check()

func _reveal_void(idx: int) -> void:
	var card: ScratchCard = _cards[idx]
	# 作废格的图标在建卡时（_start_choose2 的 setup）已设好；这里淡出刮膜，并叠加作废去饱和动效（p_void=true）。
	card.reveal("", COLOR_GRAY, true)
	# 作废的是金币（极限2选1 里刮出其他事件、金币没刮到）：其面值不再可得，从剩余目标扣除，
	# 并累计"作废金币数"供 UI 标注；作废的是事件则不计入金币、且事件效果本就不触发。
	if _events[idx] == Balance.CellEvent.COIN:
		_voided_coins += 1
		_coins_left = maxi(_coins_left - 1, 0)
	_refresh_ui()

func _set_interactive(only_pending: bool) -> void:
	for i in _cards.size():
		if _cards[i].is_revealed:
			_cards[i].disabled = true
		elif only_pending:
			_cards[i].disabled = not (i in _choose2_cells)
		else:
			_cards[i].disabled = false

func _complete_level() -> void:
	_tickets += 1
	_level += 1
	level_changed.emit(_level)
	message_label.text = "过关！进入第 %d 关" % _level
	_start_level()

func _post_reveal_check() -> void:
	if _hp < 1.0:
		# 显示一致性兜底：HP 显示为 int(_hp)，若 _hp∈(0,1) 界面已显示 0，
		# 即便未来伤害/回复再出现小数，只要显示 0 就应立即结束，不留"假活"状态。
		_end_game()
		return
	if _is_bonus_level:
		# bonus 关：无 HP 损失、无过关门槛，仅当 9 格全翻时结算。
		if _all_revealed():
			_bonus_settle()
		return
	if _coins_left <= 0 or _all_revealed():
		_show_next_level()

## 本关所有卡片是否已刮开。
func _all_revealed() -> bool:
	for c in _cards:
		if not c.is_revealed:
			return false
	return true

## 全部刮完且仍有生命：停手，等待玩家点【进入下一关】。
func _show_next_level() -> void:
	_await_next = true
	for c in _cards:
		c.disabled = true
	next_button.visible = true
	next_button.disabled = false
	message_label.text = "找到所有宝藏！点击【进入下一关】继续"
	_sfx.win_level()   # 关卡通过（出现前往下一关按钮）时播放通关音效

func _on_next_pressed() -> void:
	if not _await_next:
		return
	_await_next = false
	next_button.visible = false
	_complete_level()

func _end_game() -> void:
	_reset_combo()                       # 结算：连击基准清零
	_state = STATE_OVER
	_set_interactive(false)

	var completion_reward: int = _tickets * COMPLETION_REWARD_PER_TICKET
	var final_score: int = _total_coins + completion_reward
	var improved: bool = _save.submit(_tickets, final_score)

	# 记录待提交成绩，等待玩家在结算面板输入名字后写入 Top 5 排行榜。
	_pending_final_score = final_score
	_name_input.text = ""
	_name_prompt.visible = false
	_name_input.visible = false
	_name_display.visible = false
	_name_confirmed = false

	_prepare_settlement_texts(_total_coins, completion_reward, final_score, improved)
	_play_settlement_sequence(improved)
	game_over.emit(_tickets, final_score, _monsters)

## 填入结算面板的三行数据与新纪录提示。
func _prepare_settlement_texts(coins: int, reward: int, total: int, improved: bool) -> void:
	coin_label.text = "获得金币：%d" % coins
	reward_label.text = "通关奖励：%d张彩票✖50=%d" % [_tickets, reward]
	total_label.text = "最终成绩：%d" % total
	if improved:
		record_label.text = "★ 新纪录！"
		record_label.add_theme_color_override("font_color", COLOR_GOLD)
	else:
		record_label.text = "最佳成绩：%d" % _save.best_score
		record_label.add_theme_color_override("font_color", Color.WHITE)

## 结算动画：延迟 0.5 秒 → 黑屏渐隐 → 弹出结算窗口 → 逐行显示文字 → 显示按钮。
func _play_settlement_sequence(improved: bool) -> void:
	var sfx_call: Callable = _sfx.win if improved else _sfx.lose
	settlement_panel.visible = false
	settlement_panel.modulate = Color(1.0, 1.0, 1.0, 0.0)
	settlement_panel.scale = Vector2(0.95, 0.95)
	settlement_panel.pivot_offset = settlement_panel.size * 0.5

	var labels: Array[Label] = [coin_label, reward_label, total_label, record_label]
	for label in labels:
		label.visible = true
		label.modulate = Color(1.0, 1.0, 1.0, 0.0)
	again_button.visible = true
	again_button.modulate = Color(1.0, 1.0, 1.0, 0.0)
	again_button.disabled = true
	menu_button.visible = true
	menu_button.modulate = Color(1.0, 1.0, 1.0, 0.0)
	menu_button.disabled = true
	_name_prompt.visible = true
	_name_prompt.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_name_input.visible = true
	_name_input.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_name_input.editable = true
	_name_input.clear()
	_name_display.visible = false
	_name_confirmed = false

	fade_overlay.visible = true
	fade_overlay.modulate = Color(1.0, 1.0, 1.0, 0.0)

	var seq := create_tween()
	seq.tween_interval(SETTLEMENT_FADE_DELAY)
	seq.tween_property(fade_overlay, "modulate:a", 1.0, SETTLEMENT_FADE_DURATION)
	seq.tween_callback(_show_settlement_window)
	seq.tween_callback(sfx_call)

## 结算窗口弹出，随后逐行显示文字与按钮。
func _show_settlement_window() -> void:
	settlement_panel.visible = true
	var panel_tween := create_tween()
	panel_tween.set_parallel()
	panel_tween.tween_property(settlement_panel, "modulate:a", 1.0, 0.25)
	panel_tween.tween_property(settlement_panel, "scale", Vector2(1.0, 1.0), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	var line_tween := create_tween()
	line_tween.tween_interval(0.2)
	line_tween.tween_callback(_reveal_settlement_label.bind(coin_label))
	line_tween.tween_interval(SETTLEMENT_LINE_DELAY)
	line_tween.tween_callback(_reveal_settlement_label.bind(reward_label))
	line_tween.tween_interval(SETTLEMENT_LINE_DELAY)
	line_tween.tween_callback(_reveal_settlement_label.bind(total_label))
	line_tween.tween_interval(SETTLEMENT_LINE_DELAY)
	line_tween.tween_callback(_reveal_settlement_label.bind(record_label))
	line_tween.tween_interval(SETTLEMENT_LINE_DELAY)
	line_tween.tween_callback(_show_settlement_buttons)

## 单行动画：淡入。标签必须已 visible，仅控制透明度。
func _reveal_settlement_label(label: Label) -> void:
	var t := create_tween()
	t.tween_property(label, "modulate:a", 1.0, 0.25)

## 按钮淡入，在结算文字全部显示后出现；同时显示玩家名输入框并自动聚焦。
func _show_settlement_buttons() -> void:
	again_button.disabled = false
	menu_button.disabled = false
	_name_input.grab_focus()
	var t := create_tween()
	t.set_parallel()
	t.tween_property(again_button, "modulate:a", 1.0, 0.25)
	t.tween_property(menu_button, "modulate:a", 1.0, 0.25)
	t.tween_property(_name_prompt, "modulate:a", 1.0, 0.25)
	t.tween_property(_name_input, "modulate:a", 1.0, 0.25)

## 返回菜单：先把成绩写入排行榜，再切回起始页（start_menu.tscn）。
func _on_menu_pressed() -> void:
	_submit_pending_leaderboard()
	get_node("/root/Transition").call("transition_to", "res://start_menu.tscn")


## 再来一次：先把成绩写入排行榜，再开始新一局（场景内重启，套用马赛克扫屏过渡）。
func _on_again_pressed() -> void:
	_submit_pending_leaderboard()
	get_node("/root/Transition").call("transition_with", _begin_game)


## 将本局最终成绩写入 Top 5 排行榜（若未进入前 5 名则自动忽略）。
## 名字取名字输入框内容，为空时回退为"玩家"。提交后清零待提交分数，避免重复写入。
func _submit_pending_leaderboard() -> void:
	if _pending_final_score <= 0:
		return
	var player_name := _name_input.text.strip_edges()
	if player_name.is_empty():
		player_name = "玩家"
	_save.submit_leaderboard(_pending_final_score, player_name)
	_pending_final_score = 0

func _refresh_ui() -> void:
	# bonus 关（藏宝箱）不显示 Level 编号，改用专属关卡名。
	if _is_bonus_level:
		level_label.text = "藏宝箱"
	else:
		level_label.text = "Level %d" % _level
	hp_bar.value = _hp
	hp_text.text = "HP %d/%d" % [int(_hp), int(Balance.MAX_HP)]
	coin_value.text = "%d" % _total_coins
	if _is_bonus_level:
		goal_label.text = "凑齐 3 个相同金币 → 本关金币 ×2！"
	else:
		goal_label.text = "还有 %d 个宝藏" % _coins_left
	# 极限2选1 中"金币没刮到"的作废标注：仅当本关有金币被作废（_voided_coins>0）时显示，
	# 关卡结束后 _voided_coins 归零、本函数下次调用即自动隐藏。
	if _voided_coins > 0:
		void_label.text = "作废 %d 个" % _voided_coins
		void_label.visible = true
	else:
		void_label.visible = false

# ---------- 血条动效 ----------
# 在 hp_bar 下挂两层：扣血闪光层（ColorRect 覆盖，平时透明）+ 回血粒子层（CPUParticles2D）。
# 两层的 size / 发射区都在播放时按当前血条实际尺寸同步，自适应撑满后的血条宽度。
func _setup_hp_effects() -> void:
	# 扣血闪光层：置于 HpText 之下（move_child 到首位），只闪填充区、不挡 HP 数字。
	_hp_flash = ColorRect.new()
	_hp_flash.name = "HpFlash"
	_hp_flash.color = Color(1.0, 0.3, 0.3)
	_hp_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_flash.modulate.a = 0.0
	hp_bar.add_child(_hp_flash)
	hp_bar.move_child(_hp_flash, 0)
	# 回血粒子：绿色小点从血条区域向上飘散后淡出（one_shot 播放一轮）。
	_hp_particles = CPUParticles2D.new()
	_hp_particles.name = "HpHalParticles"
	_hp_particles.amount = 16
	_hp_particles.lifetime = 0.7
	_hp_particles.one_shot = true
	_hp_particles.emitting = false
	_hp_particles.direction = Vector2(0.0, -1.0)
	_hp_particles.spread = 45.0
	_hp_particles.initial_velocity_min = 35.0
	_hp_particles.initial_velocity_max = 80.0
	_hp_particles.gravity = Vector2(0.0, 0.0)
	_hp_particles.color = Color(0.4, 1.0, 0.5, 1.0)
	@warning_ignore("int_as_enum_without_cast", "int_as_enum_without_match")
	_hp_particles.emission_shape = 2  # 2 = EMISSION_SHAPE_BOX（本 Godot 版本未暴露该枚举成员常量，直接用整数值）
	hp_bar.add_child(_hp_particles)

# 扣血：血条整体弹动（缩放 1.0->1.12->1.0）+ 红/白闪光覆盖层一闪。
func _play_hp_hurt() -> void:
	var tw := create_tween()
	tw.tween_property(hp_bar, "scale", Vector2(1.12, 1.12), 0.07).set_ease(Tween.EASE_OUT)
	tw.tween_property(hp_bar, "scale", Vector2(1.0, 1.0), 0.20).set_ease(Tween.EASE_IN)
	if is_instance_valid(_hp_flash):
		_hp_flash.size = hp_bar.size
		var ftw := create_tween()
		ftw.tween_property(_hp_flash, "modulate:a", 0.6, 0.05)
		ftw.tween_property(_hp_flash, "modulate:a", 0.0, 0.28)

# 回血：绿色闪烁粒子从血条区域向上飘散 + 血条轻微绿色脉冲（不改数值）。
func _play_hp_heal() -> void:
	if is_instance_valid(_hp_particles):
		_hp_particles.emission_rect_extents = Vector2(hp_bar.size.x * 0.5, hp_bar.size.y * 0.5)
		_hp_particles.position = Vector2(hp_bar.size.x * 0.5, hp_bar.size.y * 0.5)
		_hp_particles.emitting = false
		_hp_particles.restart()
		_hp_particles.emitting = true
	var gtw := create_tween()
	gtw.tween_property(hp_bar, "modulate", Color(0.7, 1.0, 0.7), 0.10)
	gtw.tween_property(hp_bar, "modulate", Color(1.0, 1.0, 1.0), 0.35)
