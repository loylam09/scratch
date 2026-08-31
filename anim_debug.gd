@tool
extends Node2D

## 角色动画调试器（编辑器内使用）：
## 两种用途：
##  1. 游戏画面预览（默认 preview_bg=true）：显示与游戏一致的 1920×1440 背景，
##     角色 PlayView 用游戏内真实缩放放在游戏坐标系——直接拖动 PlayView 即可调整角色在画面中的位置，
##     左下角 InfoLabel 实时给出「回填 game.gd 的常量」：
##       法师 → MAGE_POS（中心锚点，position 直填）
##       骑士 → CHAR_POS（待机帧左上角，由中心反算）
##  2. 切帧调试（preview_bg=false）：左侧整张精灵表 + 网格线，验证 cols×rows×count 切片；
##     右侧为当前动画循环播放。
## 动画模式（anim_mode）：待机 IDLE / 施法 CAST。
##   法师施法 = 变化术.png（3×3 共 9 帧），默认缩放 0.6（与实机 MAGE_SCALE_TRIGGER 对齐）；
##   骑士施法 = 武装防御.png（3×5 共 15 帧），默认缩放 0.49（与实机 KNIGHT_SCALE_TRIGGER 对齐）。
##   与待机同一位置，仅缩放不同——播一次不循环、并叠加近似能量环，使预览与 F5 实机一致；
##   InfoLabel 提示「回填 MAGE_SCALE_TRIGGER / CHAR_SCALE_TRIGGER」。
## 原理：主场景 CharacterSprite 的 sprite_frames 由 game.gd 运行时动态构建，编辑器里为空；
## 本场景用 @tool 在编辑器里执行同样的构建逻辑，实现所见即所得。

enum CharSel { KNIGHT, MAGE }
enum AnimMode { IDLE, CAST }   # 待机 / 施法（变化术）

const ARTS := {
	CharSel.KNIGHT: {
		"path": "res://art/角色/骑士/待机.png",
		"cols": 6, "rows": 5, "count": 26, "game_scale": 0.8,
		# 施法（武装防御）：3×5 共 15 帧；施法与待机同一位置（CHAR_POS），仅缩放不同（游戏内 KNIGHT_SCALE_TRIGGER=0.49）。
		"cast": {
			"path": "res://art/角色/骑士/武装防御.png",
			"cols": 3, "rows": 5, "count": 15, "game_scale": 0.49,
		},
	},
	CharSel.MAGE: {
		"path": "res://art/角色/法师/法师_gif.png",
		"cols": 5, "rows": 4, "count": 20, "game_scale": 0.6,
		# 施法（变化术）：3×3 共 9 帧；施法与待机同一位置（MAGE_POS），仅缩放不同（游戏内 MAGE_SCALE_TRIGGER）。
		"cast": {
			"path": "res://art/角色/法师/变化术.png",
			"cols": 3, "rows": 3, "count": 9, "game_scale": 0.6,
		},
	},
}
const BG_PATH := "res://art/背景 (2).png"
const BG_COLS := 6
const BG_ROWS := 5
const GAME_VIEW := Vector2(1920.0, 1440.0)
const TRIG_SCALE := 0.4   # 触发缩放（兜底角色）：与 game.gd CHAR_SCALE_TRIGGER 对齐
const KNIGHT_TRIG_SCALE := 0.49   # 骑士武装防御缩放：与 game.gd KNIGHT_SCALE_TRIGGER 对齐（实机骑士施法缩放）
const MAGE_TRIG_SCALE := 0.6   # 法师施法缩放：与 game.gd MAGE_SCALE_TRIGGER 对齐（实机法师变化术缩放）

# 与 game.gd 一致的角色默认位置（骑士 CHAR_POS=待机帧左上角；法师 MAGE_POS=中心锚点）。
const CHAR_POS := Vector2(1330.0, 1110.0)
const MAGE_POS := Vector2(1455.0, 1213.8)

@export var character: CharSel = CharSel.KNIGHT: set = _set_character
@export var anim_mode: AnimMode = AnimMode.IDLE: set = _set_anim_mode   # 待机 / 施法切换
@export var preview_bg: bool = true: set = _set_preview_bg
@export_range(0.05, 2.0, 0.01) var sheet_scale: float = 0.30: set = _set_sheet_scale
@export_range(1.0, 30.0, 0.5) var fps: float = 6.0: set = _set_fps
@export var play_scale: float = 0.8: set = _set_play_scale
@export_range(0, 12, 1) var grid_cols: int = 0: set = _set_grid_cols    # 0 = 用角色默认列数
@export_range(0, 12, 1) var grid_rows: int = 0: set = _set_grid_rows    # 0 = 用角色默认行数
@export_range(-1, 64, 1) var frame_count: int = 0: set = _set_frame_count  # 0 = 默认有效帧；-1 = 全部
@export var show_grid: bool = true: set = _set_show_grid
@export var show_bounds: bool = true: set = _set_show_bounds
@export var show_ring: bool = true: set = _set_show_ring   # 施法模式：叠加近似能量环（实机套在怪物卡上，此处仅作位置近似）

var _tex: Texture2D = null
var _tex_size := Vector2.ZERO
var _idle_cell := Vector2.ONE
var _cols := 6
var _rows := 5
var _count := 26
var _is_cast := false   # 当前是否施法预览（决定 InfoLabel 回填项）

func _ready() -> void:
	_rebuild()

func _process(_delta: float) -> void:
	_update_info()   # 每帧刷新换算结果：编辑器里拖动 PlayView 时左下角实时更新

## 当前模式下游戏内真实缩放：施法=触发缩放常量（法师 MAGE_TRIG_SCALE=0.6 / 其余 TRIG_SCALE=0.4，与实机一致），待机=角色 game_scale。
## 让调试器默认即「真镜像」，用户仍可用 play_scale 滑块预览其他目标值后再回填 game.gd。
func _default_scale_for_mode() -> float:
	if anim_mode == AnimMode.CAST:
		if character == CharSel.KNIGHT:
			return KNIGHT_TRIG_SCALE
		if character == CharSel.MAGE:
			return MAGE_TRIG_SCALE
		return TRIG_SCALE
	return float(ARTS[character]["game_scale"])

func _set_character(v: int) -> void:
	if v == character:
		return
	character = v
	# 切换角色：套用该角色/模式游戏内默认缩放与默认位置（各角色独立摆放）。
	play_scale = _default_scale_for_mode()
	_reset_to_default_pos()
	_rebuild()

func _set_anim_mode(v: int) -> void:
	if v == anim_mode:
		return
	anim_mode = v
	# 切到施法：缩放对齐实机触发值（法师 0.4），位置同待机不变。
	play_scale = _default_scale_for_mode()
	_rebuild()

func _set_preview_bg(v: bool) -> void:
	preview_bg = v
	_apply_view_mode()

func _set_sheet_scale(v: float) -> void:
	sheet_scale = v
	_rebuild()

func _set_fps(v: float) -> void:
	fps = v
	_rebuild()

func _set_play_scale(v: float) -> void:
	play_scale = v
	var play_view := get_node_or_null("PlayView") as AnimatedSprite2D
	if play_view != null:
		play_view.scale = Vector2(play_scale, play_scale)
	_update_info()

func _set_grid_cols(v: int) -> void:
	grid_cols = v
	_rebuild()

func _set_grid_rows(v: int) -> void:
	grid_rows = v
	_rebuild()

func _set_frame_count(v: int) -> void:
	frame_count = v
	_rebuild()

func _set_show_grid(v: bool) -> void:
	show_grid = v
	queue_redraw()

func _set_show_bounds(v: bool) -> void:
	show_bounds = v
	queue_redraw()

func _set_show_ring(v: bool) -> void:
	show_ring = v
	queue_redraw()

## 把 PlayView 移到该角色在 game.gd 中的默认位置（中心锚点）。
func _reset_to_default_pos() -> void:
	var play_view := get_node_or_null("PlayView") as AnimatedSprite2D
	if play_view == null:
		return
	match character:
		CharSel.MAGE:
			play_view.position = MAGE_POS
		_:
			var art: Dictionary = ARTS[character]
			var tex := load(String(art["path"])) as Texture2D
			if tex != null:
				var cell := Vector2(tex.get_width(), tex.get_height()) / Vector2(int(art["cols"]), int(art["rows"]))
				play_view.position = CHAR_POS + cell * 0.5 * float(art["game_scale"])

## 重建：加载纹理、按网格切片、重建 SpriteFrames、铺背景、刷新换算信息。
func _rebuild() -> void:
	if not is_inside_tree():
		return
	var sheet_view := get_node_or_null("SheetView") as Sprite2D
	var play_view := get_node_or_null("PlayView") as AnimatedSprite2D
	if sheet_view == null or play_view == null:
		return
	var art: Dictionary = ARTS[character]
	# 施法动画：仅当该角色有 cast 且当前为施法模式时启用，否则回退待机（如骑士/兜底无 cast）。
	_is_cast = (anim_mode == AnimMode.CAST) and art.has("cast")
	var src: Dictionary = (art["cast"] if _is_cast else art)
	_tex = load(String(src["path"])) as Texture2D
	if _tex == null:
		push_warning("角色图加载失败：" + String(src["path"]))
		return
	_tex_size = _tex.get_size()
	_cols = int(src["cols"]) if grid_cols <= 0 else grid_cols
	_rows = int(src["rows"]) if grid_rows <= 0 else grid_rows
	_count = int(src["count"])
	if frame_count != 0:
		_count = frame_count
	_idle_cell = Vector2(_tex_size.x / float(_cols), _tex_size.y / float(_rows))

	# 左侧：整张精灵表 + 网格线（从原点显示，与 _draw 网格对齐）。
	sheet_view.texture = _tex
	sheet_view.centered = false
	sheet_view.scale = Vector2(sheet_scale, sheet_scale)

	# 右侧：当前动画（待机 / 施法），与 game.gd 的 _add_sheet_animation 相同切片逻辑。
	var frames := SpriteFrames.new()
	frames.add_animation("idle")
	frames.set_animation_loop("idle", not _is_cast)   # 待机循环（同实机）；施法播一次（同实机 skill 不循环）
	frames.set_animation_speed("idle", fps)
	var fw := int(_tex_size.x / float(_cols))
	var fh := int(_tex_size.y / float(_rows))
	var total := _cols * _rows
	if _count > 0:
		total = mini(_count, total)
	var idx := 0
	for r in _rows:
		for c in _cols:
			if idx >= total:
				break
			var at := AtlasTexture.new()
			at.atlas = _tex
			at.region = Rect2(c * fw, r * fh, fw, fh)
			frames.add_frame("idle", at)
			idx += 1
	play_view.sprite_frames = frames
	play_view.scale = Vector2(play_scale, play_scale)
	play_view.play("idle")
	_setup_bg()
	_apply_view_mode()
	queue_redraw()
	_update_info()

## 背景：取精灵表首帧，按 cover 铺满 1920×1440（与 game.gd 的 _fit_background 一致）。
func _setup_bg() -> void:
	var bg_view := get_node_or_null("BgView") as Sprite2D
	if bg_view == null:
		return
	var bg := load(BG_PATH) as Texture2D
	if bg == null:
		push_warning("背景图加载失败：" + BG_PATH)
		return
	var bfw := int(bg.get_width() / float(BG_COLS))
	var bfh := int(bg.get_height() / float(BG_ROWS))
	var at := AtlasTexture.new()
	at.atlas = bg
	at.region = Rect2(0, 0, bfw, bfh)
	bg_view.texture = at
	bg_view.centered = true
	bg_view.position = GAME_VIEW * 0.5
	bg_view.scale = Vector2(maxf(GAME_VIEW.x / bfw, GAME_VIEW.y / bfh), maxf(GAME_VIEW.x / bfw, GAME_VIEW.y / bfh))

## 预览模式切换：显示背景时隐藏精灵表调试区，反之显示。
func _apply_view_mode() -> void:
	var bg_view := get_node_or_null("BgView") as Sprite2D
	var sheet_view := get_node_or_null("SheetView") as Sprite2D
	if bg_view != null:
		bg_view.visible = preview_bg
	if sheet_view != null:
		sheet_view.visible = not preview_bg

## 左下角 InfoLabel：实时换算「拖到哪 / 缩放到多少 → 回填 game.gd 的哪个常量」。
func _update_info() -> void:
	var label := get_node_or_null("InfoLabel") as Label
	var play_view := get_node_or_null("PlayView") as AnimatedSprite2D
	if label == null or play_view == null:
		return
	var center: Vector2 = play_view.position
	var char_name: String = "骑士" if character == CharSel.KNIGHT else "法师"
	var anim_name: String = "施法" if _is_cast else "待机"
	var txt: String
	if _is_cast:
		# 施法：位置与待机同（MAGE_POS / CHAR_POS），回填项是触发缩放常量。
		var trig_const: String = "MAGE_SCALE_TRIGGER" if character == CharSel.MAGE else "CHAR_SCALE_TRIGGER"
		txt = "角色: %s | 动画: %s | 当前缩放: %.2f\n→ 游戏内施法缩放 %s = %.2f（直接回填）\n→ 位置同待机（法师 MAGE_POS / 骑士 CHAR_POS）\n网格: %d×%d\n* 紫色环=近似能量环（实机套在怪物卡上）" % [
			char_name, anim_name, play_scale, trig_const, play_scale, _cols, _rows,
		]
	else:
		var anchor: Vector2 = center - _idle_cell * 0.5 * play_scale
		txt = "角色: %s | 动画: %s | 缩放: %.2f (游戏内 %s)\n当前中心: (%.1f, %.1f)\n→ 法师 MAGE_POS(中心): (%.1f, %.1f)\n→ 骑士 CHAR_POS(左上角): (%.1f, %.1f)" % [
			char_name, anim_name, play_scale, str(float(ARTS[character]["game_scale"])),
			center.x, center.y, center.x, center.y, anchor.x, anchor.y,
		]
	if label.text != txt:
		label.text = txt

## 在左侧精灵表上叠加 cols×rows 网格线与外框，直观核对每帧切分位置。
func _draw() -> void:
	if _tex == null:
		return
	var w := _tex_size.x * sheet_scale
	var h := _tex_size.y * sheet_scale
	if show_bounds:
		draw_rect(Rect2(0, 0, w, h), Color(1.0, 0.85, 0.1, 0.9), false, 2.0)
	if not show_grid or _cols <= 0 or _rows <= 0:
		return
	var cw := w / float(_cols)
	var ch := h / float(_rows)
	var grid_col := Color(0.2, 0.9, 1.0, 0.7)
	for c in range(1, _cols):
		draw_line(Vector2(c * cw, 0.0), Vector2(c * cw, h), grid_col, 1.0)
	for r in range(1, _rows):
		draw_line(Vector2(0.0, r * ch), Vector2(w, r * ch), grid_col, 1.0)
	# 施法模式：在施法者中心叠加近似紫色能量环（实机套在怪物卡上，此处仅示意光效存在）。
	if _is_cast and show_ring:
		var pv := get_node_or_null("PlayView") as AnimatedSprite2D
		if pv != null:
			var rr: float = maxf(_idle_cell.x, _idle_cell.y) * 0.5 * play_scale * 1.15
			draw_arc(pv.position, rr, 0.0, TAU, 48, Color(0.72, 0.36, 1.0, 0.85), 4.0)
