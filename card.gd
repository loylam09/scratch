class_name ScratchCard
extends Control

## 一张基于美术资源的刮刮乐圆形刮区。
## 表现层：彩票底图上方的圆形刮膜。玩家长按左键在某张刮区上划动即可刮除覆膜，
## 露出背后奖励。每次只能刮除一个区域（由 Game 的全局锁 claim_scratch/release_scratch 保证）。
## 奖励以美术图标显示：金币=对应面值图标（金币10~金币100）；空白/怪物/护盾/回复/极限2选1=各自事件图标；
## 跳关=跳关.png 图标（与其他事件同样用 _make_center_icon 居中填满灰圆）。所有选项统一居中缩放、与灰圆同心。
## 只向上发信号（card_revealed），不反向依赖父节点。

signal card_revealed(index: int)

const IMG_SIZE: int = 128               # 刮膜遮罩图像分辨率（与显示尺寸无关）
const BRUSH_R: int = 13                 # 刮除笔刷半径（图像像素）
const REVEAL_THRESHOLD: float = 0.45    # 刮除比例达到该值即视为刮开
const JACKPOT_REVEAL_THRESHOLD: float = 0.9   # 跳关事件需刮至此比例才视为刮开（等玩家刮出整图再弹窗）

static var _scratch_tex: Texture2D = null
static var _cover_base: Image = null
static var _question_tex: Texture2D = null
static var _question_cover_base: Image = null
static var _icon_monster: Texture2D = null
static var _icon_shield: Texture2D = null
static var _icon_blank: Texture2D = null
static var _icon_heal10: Texture2D = null
static var _icon_heal30: Texture2D = null
static var _icon_choose2: Texture2D = null
static var _icon_jackpot: Texture2D = null
static var _coin_textures: Dictionary = {}       # 面值(int) -> 居中缩小后的金币图标纹理
static var _icon_center_cache: Dictionary = {}   # tex -> 居中缩小后的事件图标纹理（_make_center_icon 缓存）
static var _highlight_shader: Shader = null      # 事件图标高光着色器（懒加载，所有图标共享）
static var _monster_flash_shader: Shader = null   # 怪物事件闪白着色器（懒加载，所有怪物图标共享）
static var _void_shader: Shader = null            # 作废卡去饱和+降明度着色器（懒加载，所有作废图标共享）
static var _heal_shine_shader: Shader = null       # 回复事件放射光芒着色器（懒加载，所有回复图标共享）
static var _energy_ring_shader: Shader = null       # 角色技能能量环着色器（懒加载，所有卡共享）
static var _electric_noise: ImageTexture = null      # 能量环着色器 noise 采样器用无缝噪声纹理（FastNoiseLite 环面采样）
static var _electric_noise2: ImageTexture = null     # 能量环着色器 noise2 采样器用无缝噪声纹理（不同种子）
static var _noise_tex: ImageTexture = null         # 默认噪声纹理（HEAL 光芒着色器 NOISE/NOISE2 sampler 的占位绑定；NOISE_magnitude=0 时不影响输出）
static var _mask_template: PackedByteArray = PackedByteArray()  # 0=需刮除, 1=初始透明
static var _cover_covered: int = 0                              # 每张卡初始需刮除的像素数

var cell_index: int = -1
var event: int = -1
var coin_value: int = 0
var mon_dmg: float = 0.0          # 建卡时按关卡算好的怪物伤害（文字/结算复用，避免刮开才出现字）
var heal_amt: float = 0.0          # 建卡时按关卡+随机档算好的回复量
var item_type: int = -1            # 建卡时按随机算好的道具类型
var is_revealed: bool = false
var is_pending: bool = false
var disabled: bool = false
var reveal_threshold: float = REVEAL_THRESHOLD   # 刮开判定阈值；跳关等需刮完整的事件用更高值

var brush_r: int = BRUSH_R   # 刮除笔刷半径（图像像素）；奖励关放大以支撑"大范围划动刮开"（普通关用默认 13）

var game: Node = null   # 指向 Game（用于"一次只刮一个"全局锁）

@onready var reward: TextureRect = $Reward
@onready var reward_label: Label = $RewardLabel
@onready var event_icon: TextureRect = $EventIcon
@onready var event_shine: TextureRect = $EventShine   # 回复事件光芒下层节点（位于 EventIcon 之下）
@onready var energy_ring: TextureRect = $EnergyRing   # 角色技能能量环节点（位于 EventIcon 之上、Cover 之下，平时隐藏）
@onready var cover: TextureRect = $Cover

var cover_img: Image
var cover_tex: ImageTexture
var mask: PackedByteArray = PackedByteArray()   # 0=仍被覆盖, 1=已刮开（含初始透明区）
var total_covered: int = 0                      # 初始需刮除的不透明像素数
var _erased_count: int = 0
var _scratching: bool = false
var _last_ix: int = -1
var _last_iy: int = -1
var _revealed_emitted: bool = false
var _reveal_tween: Tween
var _pending_tween: Tween
var _icon_fx_tween: Tween = null   # 事件图标附加动效补间（高光/闪白）；被 mark_consumed_shield 覆盖前先 kill，防止其结束回调清空材质

static var _solid_circle_cache: Dictionary = {}

func _ready() -> void:
	if _scratch_tex == null:
		_scratch_tex = load("res://art/刮除区.png")
	if _question_tex == null:
		_question_tex = load("res://art/事件/问号.png")
	if _icon_monster == null:
		_icon_monster = load("res://art/事件/怪物.png")
	if _icon_shield == null:
		_icon_shield = load("res://art/事件/护盾.png")
	if _icon_blank == null:
		_icon_blank = load("res://art/事件/空白.png")
	if _icon_heal10 == null:
		_icon_heal10 = load("res://art/事件/回复+10.png")
	if _icon_heal30 == null:
		_icon_heal30 = load("res://art/事件/回复+30.png")
	if _icon_choose2 == null:
		_icon_choose2 = load("res://art/事件/极限2选1.png")
	if _icon_jackpot == null:
		_icon_jackpot = load("res://art/事件/跳关.png")
	if _coin_textures.is_empty():
		for v in Balance.COIN_VALUES:
			_coin_textures[v] = load("res://art/事件/金币%d.png" % v)
	if _cover_base == null:
		var img: Image = _scratch_tex.get_image()
		img.resize(IMG_SIZE, IMG_SIZE, Image.INTERPOLATE_LANCZOS)
		_cover_base = img
		_mask_template = PackedByteArray()
		_mask_template.resize(IMG_SIZE * IMG_SIZE)
		_cover_covered = 0
		for y in IMG_SIZE:
			for x in IMG_SIZE:
				var idx: int = y * IMG_SIZE + x
				if img.get_pixel(x, y).a > 0.1:
					_mask_template[idx] = 0
					_cover_covered += 1
				else:
					_mask_template[idx] = 1
	if _question_cover_base == null:
		_question_cover_base = _build_question_cover()
	cover_img = _cover_base.duplicate()
	cover_tex = ImageTexture.create_from_image(cover_img)
	cover.texture = cover_tex
	reward_label.add_theme_font_size_override("font_size", 16)
	resized.connect(_fit_text)

## 把 art/事件/问号.png 缩放合成进刮奖区圆形遮罩（128x128），得到"问号圆盘"覆盖层：
## 与灰色刮膜同形（仅圆形区域不透明），正好盖住刮奖区、不会溢出到相邻区域。
## 待选时作为 cover 显示，沿用同一套擦除与刮开动效。
func _build_question_cover() -> Image:
	var qimg: Image = _question_tex.get_image()
	qimg = qimg.duplicate()
	var cx := float(IMG_SIZE) / 2.0
	var cy := float(IMG_SIZE) / 2.0
	# 刮奖区圆形半径：原图 212x212，先在原分辨率算半径再等比缩放到 128 空间（圆心对齐 IMG_SIZE/2）。
	var src_w := float(_cover_base.get_width())
	var src_h := float(_cover_base.get_height())
	var R_src := 0.0
	var ccx := src_w / 2.0
	var ccy := src_h / 2.0
	for y in int(src_h):
		for x in int(src_w):
			if _cover_base.get_pixel(x, y).a > 0.5:
				var d := Vector2(x - ccx, y - ccy).length()
				if d > R_src:
					R_src = d
	var R := R_src * (IMG_SIZE / src_w)
	# 问号.png 圆盘半径（原图空间）
	var qcx := float(qimg.get_width()) / 2.0
	var qcy := float(qimg.get_height()) / 2.0
	var qR := 0.0
	for y in qimg.get_height():
		for x in qimg.get_width():
			if qimg.get_pixel(x, y).a > 0.1:
				var d := Vector2(x - qcx, y - qcy).length()
				if d > qR:
					qR = d
	var out := Image.create(IMG_SIZE, IMG_SIZE, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	var sc := qR / R
	for y in IMG_SIZE:
		for x in IMG_SIZE:
			if Vector2(x - cx, y - cy).length() <= R:
				var sx := int(round(qcx + (x - cx) * sc))
				var sy := int(round(qcy + (y - cy) * sc))
				sx = clampi(sx, 0, qimg.get_width() - 1)
				sy = clampi(sy, 0, qimg.get_height() - 1)
				out.set_pixel(x, y, qimg.get_pixel(sx, sy))
	return out

func _gui_input(ev: InputEvent) -> void:
	if disabled or is_revealed:
		return
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			# 先抢全局锁：一次只能刮一个区域。
			if game == null or game.claim_scratch(self):
				_scratching = true
				var p: Vector2i = _to_img(ev.position)
				_last_ix = p.x
				_last_iy = p.y
				_erase_circle(p.x, p.y)
				cover_tex.update(cover_img)
				_maybe_reveal()
		else:
			if _scratching:
				_end_stroke()
	elif ev is InputEventMouseMotion:
		if _scratching:
			var p: Vector2i = _to_img(ev.position)
			_erase_line(_last_ix, _last_iy, p.x, p.y)
			_last_ix = p.x
			_last_iy = p.y
			_maybe_reveal()
		elif game != null and game.is_bonus_brush() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			# 奖励关：按住左键划过任意卡即刮（大范围划动，可一次划过多张）
			_scratching = true
			var p: Vector2i = _to_img(ev.position)
			_erase_circle(p.x, p.y)
			cover_tex.update(cover_img)
			_maybe_reveal()

func _process(_delta: float) -> void:
	# 鼠标在卡片外松开时卡片收不到 button-up，这里兜底停止当前笔触。
	# 注意：仅停止刮除，不释放全局锁——锁要等该卡真正刮开(reveal)才释放。
	if _scratching and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_end_stroke()

## 把卡片局部坐标转换到刮膜图像坐标。
func _to_img(local_pos: Vector2) -> Vector2i:
	var fx: float = clampf(local_pos.x / maxf(size.x, 1.0), 0.0, 1.0) * IMG_SIZE
	var fy: float = clampf(local_pos.y / maxf(size.y, 1.0), 0.0, 1.0) * IMG_SIZE
	return Vector2i(int(fx), int(fy))

## 沿两点连线擦除（避免快速划动留下断点）。一次只更新一次纹理。
func _erase_line(x0: int, y0: int, x1: int, y1: int) -> void:
	if x0 < 0 or y0 < 0:
		_erase_circle(x1, y1)
	else:
		var dx: int = absi(x1 - x0)
		var dy: int = absi(y1 - y0)
		var steps: int = maxi(dx, dy)
		if steps == 0:
			_erase_circle(x1, y1)
		else:
			for i in range(steps + 1):
				var t: float = float(i) / float(steps)
				var x: int = int(round(lerpf(float(x0), float(x1), t)))
				var y: int = int(round(lerpf(float(y0), float(y1), t)))
				_erase_circle(x, y)
	cover_tex.update(cover_img)

## 在 (cx,cy) 处擦除一个圆形区域（置透明）；只统计原本被覆盖的像素。
func _erase_circle(cx: int, cy: int) -> void:
	for dy in range(-brush_r, brush_r + 1):
		var yy: int = cy + dy
		if yy < 0 or yy >= IMG_SIZE:
			continue
		for dx in range(-brush_r, brush_r + 1):
			var xx: int = cx + dx
			if xx < 0 or xx >= IMG_SIZE:
				continue
			if dx * dx + dy * dy <= brush_r * brush_r:
				var idx: int = yy * IMG_SIZE + xx
				if mask[idx] == 0:
					mask[idx] = 1
					_erased_count += 1
				cover_img.set_pixel(xx, yy, Color(0, 0, 0, 0))

## 刮除比例达到阈值则视为刮开，发出信号（只发一次）。
## 这是全局锁【唯一】的释放点：该卡彻底刮开后才允许刮下一张。
func _maybe_reveal() -> void:
	if is_revealed or _revealed_emitted:
		return
	if total_covered > 0 and float(_erased_count) / float(total_covered) >= reveal_threshold:
		_revealed_emitted = true
		_scratching = false
		# 释放全局锁：本次提交完成，玩家可以去刮下一张了。
		if game != null:
			game.release_scratch(self)
		card_revealed.emit(cell_index)

## 结束一次划动：仅停止本笔刮除并检测是否刮开。
## 全局锁不再在此释放——必须等该卡真正刮开(reveal)才由 _maybe_reveal 释放，
## 从而强制「刮完一张才能刮下一张」。松开鼠标只是暂停，锁仍挂在已起笔的卡上。
func _end_stroke() -> void:
	_scratching = false
	_maybe_reveal()

## 初始化/重置一张刮区到未刮开状态。
## p_level 用于在建卡时就算好怪物伤害；p_heal/p_item 为已预掷好的回复量与道具类型，
## 这样文字在建卡时即存在于覆膜之下，刮开过程中就能陆续看到（与金币一致）。
func setup(p_index: int, p_event: int, p_coin: int, p_level: int = 1, p_heal: float = 0.0, p_item: int = -1) -> void:
	cell_index = p_index
	event = p_event
	coin_value = p_coin
	mon_dmg = Balance.monster_damage(p_level)
	heal_amt = p_heal
	item_type = p_item
	# 跳关事件需被"刮完整"再弹窗：用更高刮开阈值，玩家刮掉绝大多数才触发（其余事件保持默认 45%）。
	if event == Balance.CellEvent.ITEM and item_type == Balance.ItemType.JACKPOT:
		reveal_threshold = JACKPOT_REVEAL_THRESHOLD
	else:
		reveal_threshold = REVEAL_THRESHOLD
	is_revealed = false
	is_pending = false
	disabled = false
	_revealed_emitted = false
	_scratching = false
	_last_ix = -1
	_last_iy = -1
	brush_r = BRUSH_R
	self_modulate = Color.WHITE
	if reward != null:
		reward.texture = null
		reward.modulate = Color.WHITE
	if reward_label != null:
		reward_label.text = ""
		reward_label.modulate = Color.WHITE
		reward_label.visible = true
	if event_icon != null:
		event_icon.texture = null
		event_icon.visible = false
	if event_shine != null:
		event_shine.texture = null
		event_shine.visible = false
		event_shine.scale = Vector2(1.0, 1.0)
		event_shine.material = null
	# 重置刮膜与遮罩
	cover_img = _cover_base.duplicate()
	cover_tex = ImageTexture.create_from_image(cover_img)
	cover.texture = cover_tex
	cover.visible = true
	cover.modulate = Color.WHITE
	mask = _mask_template.duplicate()
	total_covered = _cover_covered
	_erased_count = 0
	_setup_reward_visual()
	_fit_text()

func _setup_reward_visual() -> void:
	if reward == null:
		return
	# 默认：隐藏事件图标；金币/空白/怪物/护盾/回复/极限2选1/跳关 均用各自美术图标（统一居中填满灰圆）。
	if event_icon != null:
		event_icon.visible = false
	match event:
		Balance.CellEvent.COIN:
			# 金币按面值映射到对应图标（金币10~金币100），图标自带面值数字。
			if _coin_textures.has(coin_value):
				_set_event_icon(_coin_textures[coin_value])
			else:
				reward.texture = _solid_circle(Color(1.0, 0.84, 0.2))
				reward.modulate = Color.WHITE
				if reward_label != null:
					reward_label.text = str(coin_value)
					reward_label.visible = true
		Balance.CellEvent.BLANK:
			_set_event_icon(_icon_blank)
		Balance.CellEvent.ITEM:
			# 道具类型在建卡时已预掷好（item_type）。护盾用专用图标，其余保留实心圆+文字。
			match item_type:
				Balance.ItemType.SHIELD:
					_set_event_icon(_icon_shield)
				Balance.ItemType.CHOOSE2:
					_set_event_icon(_icon_choose2)
				Balance.ItemType.JACKPOT:
					_set_event_icon(_icon_jackpot)
				_:
					reward.texture = _solid_circle(Color(0.22, 0.22, 0.22, 1.0))
					reward.modulate = Color.WHITE
					if reward_label != null:
						reward_label.text = "道具"
						reward_label.visible = true
		Balance.CellEvent.MONSTER:
			_set_event_icon(_icon_monster)
		Balance.CellEvent.HEAL:
			# 回复+10 / 回复+30 用两张不同图标，按建卡时算好的回复量选择。
			if heal_amt <= 20.0:
				_set_event_icon(_icon_heal10)
			else:
				_set_event_icon(_icon_heal30)
		_:
			reward.texture = _solid_circle(Color(0.25, 0.25, 0.25, 1.0))
			reward.modulate = Color.WHITE
			if reward_label != null:
				reward_label.visible = true

## 懒加载事件图标高光着色器（所有图标共享着色器对象；每次刮开时按卡片克隆一份 ShaderMaterial 做一次性扫描，
## 避免共享材质在并发刮开补间时互相串扰）。空白事件不加高光。
func _get_highlight_shader() -> Shader:
	if _highlight_shader == null:
		_highlight_shader = load("res://shaders/event_highlight.gdshader")
	return _highlight_shader

## 懒加载怪物事件闪白着色器（所有怪物图标共享着色器对象；每次刮开时按卡片克隆一份 ShaderMaterial 做限时闪白，
## 避免共享材质在并发刮开补间时互相串扰）。
func _get_monster_flash_shader() -> Shader:
	if _monster_flash_shader == null:
		_monster_flash_shader = load("res://shaders/monster_flash.gdshader")
	return _monster_flash_shader

## 懒加载作废卡去饱和+降明度着色器（所有作废图标共享着色器对象；每次刮开时按卡片克隆一份 ShaderMaterial）。
func _get_void_shader() -> Shader:
	if _void_shader == null:
		_void_shader = load("res://shaders/void_desaturate.gdshader")
	return _void_shader

## 懒加载回复事件放射光芒着色器（所有回复图标共享着色器对象；每次刮开时按卡片克隆一份 ShaderMaterial 做限时发光）。
func _get_heal_shine_shader() -> Shader:
	if _heal_shine_shader == null:
		_heal_shine_shader = load("res://shaders/heal_radial_shine.gdshader")
	return _heal_shine_shader

## 懒加载角色技能能量环着色器（所有卡共享着色器对象；触发时按卡片克隆一份 ShaderMaterial 做限时电弧环）。
func _get_energy_ring_shader() -> Shader:
	if _energy_ring_shader == null:
		_energy_ring_shader = load("res://shaders/energy_ring.gdshader")
	return _energy_ring_shader

## 生成一张 4x4 白色默认纹理，用于绑定 HEAL 光芒着色器的 NOISE/NOISE2 sampler2D（避免 Godot 报未绑定）。
## NOISE_magnitude 默认 0，故纹理内容不影响最终输出，仅作占位。
func _get_default_noise_tex() -> ImageTexture:
	if _noise_tex == null:
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_noise_tex = ImageTexture.create_from_image(img)
	return _noise_tex

## 生成一张"无缝"噪声纹理，供 electric-ball 能量环着色器的 noise/noise2 采样器使用。
## 关键：在 3D FastNoiseLite 的【环面参数面】上采样——点 = 环面上的 (θ, φ) 映射，
## 使纹理 u/v 双轴天然周期性闭合，配合着色器 sampler 的 repeat_enable 包裹后无接缝。
## 生成 128×128 灰度（RGBA 全通道同值），两种子各缓存一份，首次触发能量环时懒生成。
func _get_electric_noise(seed_v: int) -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = seed_v
	n.frequency = 2.5
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	var dim := 128
	var img := Image.create(dim, dim, false, Image.FORMAT_RGBA8)
	var R := 1.0   # 环面主半径
	var r := 0.45  # 环面管半径
	for y in dim:
		var phi := TAU * float(y) / float(dim)
		for x in dim:
			var theta := TAU * float(x) / float(dim)
			var px := (R + r * cos(phi)) * cos(theta)
			var py := (R + r * cos(phi)) * sin(theta)
			var pz := r * sin(phi)
			var g := n.get_noise_3d(px, py, pz) * 0.5 + 0.5
			img.set_pixel(x, y, Color(g, g, g, 1.0))
	return ImageTexture.create_from_image(img)

func _get_electric_noise_tex() -> ImageTexture:
	if _electric_noise == null:
		_electric_noise = _get_electric_noise(1337)
	return _electric_noise

func _get_electric_noise_tex2() -> ImageTexture:
	if _electric_noise2 == null:
		_electric_noise2 = _get_electric_noise(4242)
	return _electric_noise2

## 用事件图标替换实心圆：清空 reward（实心圆），隐藏文字标签，显示 EventIcon。
## EventIcon 节点与 Cover 完全重叠（锚点 0~1，与灰圆同心）；纹理由 _make_center_icon 生成，
## 图标不透明圆盘半径 = 灰刮膜圆，故刮开后恰好填满灰底面、灰边被覆盖，只见图标本身。
func _set_event_icon(tex: Texture2D) -> void:
	if reward != null:
		reward.texture = null
		reward.modulate = Color.WHITE
	if reward_label != null:
		reward_label.text = ""
		reward_label.visible = false
	if event_icon != null and tex != null:
		var ci := _make_center_icon(tex)
		event_icon.texture = ci
		event_icon.visible = true
		event_icon.material = null
		# 回复事件：下层 EventShine（光芒节点）只负责画光；复用图标纹理作绘制载体（TextureRect 无纹理不绘制），
		# 着色器不采样它故不会显示放大图标；reveal() 时以节点正中心为轴放大，使放射光晕伸到图标不透明圆之外。
		if event_shine != null:
			if event == Balance.CellEvent.HEAL:
				# TextureRect 必须有纹理才生成几何/UV，否则着色器永不执行（之前删纹理导致光芒完全不显示）。
				# 这里复用图标纹理仅作绘制载体：着色器不采样本节点纹理，只输出自己的放射光芒，故不会显示放大图标。
				# 先保持隐藏，等 reveal() 挂上着色器并放大中心后再显示。
				event_shine.texture = ci
				event_shine.stretch_mode = TextureRect.STRETCH_SCALE
				event_shine.scale = Vector2(1.0, 1.0)
				event_shine.visible = false
			else:
				event_shine.texture = null
				event_shine.scale = Vector2(1.0, 1.0)
				event_shine.visible = false
			event_shine.material = null
		# 能量环载体：复用图标纹理作绘制载体（同 EventShine 教训——TextureRect 无纹理不绘制），
		# 着色器不采样它、仅画环；平时隐藏，角色技能触发时由 play_energy_ring 显示。
		if energy_ring != null:
			energy_ring.texture = ci
			energy_ring.stretch_mode = TextureRect.STRETCH_SCALE
			energy_ring.scale = Vector2(1.0, 1.0)
			energy_ring.visible = false
			energy_ring.material = null
	else:
		if event_shine != null:
			event_shine.visible = false
			event_shine.material = null

## 把事件图标缩放并居中绘制到 128x128 的圆形遮罩中心（半径 = 灰圆，填满灰刮膜区域），
## 生成与灰圆同尺寸、同心的纹理。节点填满卡片即可保证图标在灰圆正中央、刮开后灰底面被覆盖。
func _make_center_icon(tex: Texture2D) -> Texture2D:
	if _icon_center_cache.has(tex):
		return _icon_center_cache[tex] as Texture2D
	var src: Image = tex.get_image().duplicate()
	var cx := float(IMG_SIZE) / 2.0
	var cy := float(IMG_SIZE) / 2.0
	# 灰刮膜（刮除区.png）原图 212x212，需先在原分辨率算半径，再等比缩放到 IMG_SIZE(128) 空间。
	# 之前直接用 IMG_SIZE 索引 212 原图导致圆心错位、半径被算大（>半宽），图标被裁成方形而越界/露灰边。
	var src_w := float(_cover_base.get_width())
	var src_h := float(_cover_base.get_height())
	var R_src := 0.0
	var ccx := src_w / 2.0
	var ccy := src_h / 2.0
	for y in int(src_h):
		for x in int(src_w):
			if _cover_base.get_pixel(x, y).a > 0.5:
				var d := Vector2(x - ccx, y - ccy).length()
				if d > R_src:
					R_src = d
	var R := R_src * (IMG_SIZE / src_w)
	var targetR := R * 0.92  # 基于实心灰圆半径；原 0.97→0.92 使图标再缩约 5%、边距扩到约 8%，确保盖住时图标边缘不透出刮膜被识别
	# 源图标内容半径
	var scx := float(src.get_width()) / 2.0
	var scy := float(src.get_height()) / 2.0
	var srcR := 0.0
	for y in src.get_height():
		for x in src.get_width():
			if src.get_pixel(x, y).a > 0.1:
				var d := Vector2(x - scx, y - scy).length()
				if d > srcR:
					srcR = d
	var sc := targetR / srcR if srcR > 0.0 else 1.0
	var out := Image.create(IMG_SIZE, IMG_SIZE, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	for y in IMG_SIZE:
		for x in IMG_SIZE:
			var d := Vector2(x - cx, y - cy).length()
			if d <= targetR:
				var sx := int(round(scx + (x - cx) / sc))
				var sy := int(round(scy + (y - cy) / sc))
				sx = clampi(sx, 0, src.get_width() - 1)
				sy = clampi(sy, 0, src.get_height() - 1)
				out.set_pixel(x, y, src.get_pixel(sx, sy))
	var t := ImageTexture.create_from_image(out)
	_icon_center_cache[tex] = t
	return t

## 刮开：覆膜淡出 + 轻微弹出，并按 p_content 更新文字标签（图片奖励可传空）。
## p_void=true 表示这是极限2选1中被作废的那张卡：图标在弹性动效触发同时去饱和变黑白+降30%明度，
## 永久保留以区分作废（事件效果不触发）；作废卡不叠加怪物闪白/高光。
## p_blocked=true 表示这是被护盾抵挡的怪物格：刮出后【先闪一下白，再落定成】去饱和黑白 + 降30%明度并永久保留，
## 以直观表达"怪物被挡下、未生效"（复用怪物闪白着色器做一次性白闪，再切换至与作废共用的去饱和着色器）；不叠加其他动效。
func reveal(p_content: String = "", p_tint: Color = Color.WHITE, p_void: bool = false, p_blocked: bool = false) -> void:
	is_revealed = true
	disabled = true
	_scratching = false
	if reward_label != null and p_content != "":
		reward_label.text = p_content
		reward_label.modulate = p_tint
		_fit_text()
	if is_instance_valid(_reveal_tween):
		_reveal_tween.kill()
	_reveal_tween = create_tween()
	_reveal_tween.tween_property(cover, "modulate:a", 0.0, 0.18)
	_reveal_tween.tween_callback(cover.hide)
	var pop := create_tween()
	pop.tween_property(self, "scale", Vector2(1.06, 1.06), 0.08)
	pop.tween_property(self, "scale", Vector2(1.0, 1.0), 0.12)
	# 刮开弹性动效触发时，事件图标的附加效果：
	#  - 作废卡（p_void）：直接去饱和变黑白 + 降30%明度，永久保留以区分作废（不叠加其他动效）。
	#  - 被护盾抵挡的怪物（p_blocked）：先闪一下白（复用怪物闪白着色器）→ 再落定成去饱和黑白 + 降30%明度，永久保留以区分被挡。
	#  - 回复事件（HEAL）：在【下层 EventShine】节点上叠加放射光芒环（Radial Shine），弹动 0.2s 上扬 → 保持 0.2s → 淡出 0.15s 后移除；图标本身无材质叠加。
	#  - 怪物事件（未被挡、扣血）：形状先逐渐变白 → 再闪烁（回落→再亮）→ 恢复本色（限时 0.2s 闪白，无倒计时）。
	#  - 其余非空白事件：一次性高光扫描（限时 0.2s）。
	#  - 空白事件：无附加效果。
	if event_icon != null:
		if p_void:
			# 作废卡：直接去饱和变黑白 + 降30%明度，永久保留以区分作废（不叠加其他动效）。
			var vm := ShaderMaterial.new()
			vm.shader = _get_void_shader()
			event_icon.material = vm
		elif p_blocked:
			# 被护盾抵挡的怪物：先闪一下白，再落定成去饱和黑白 + 降30%明度。
			# 复用怪物闪白着色器做一次限时白闪（0.2s），结束后立即挂上去饱和着色器，永久保留。
			var mf := ShaderMaterial.new()
			mf.shader = _get_monster_flash_shader()
			mf.set_shader_parameter("flash", 0.0)
			event_icon.material = mf
			var flash_tween := create_tween()
			# 0.08s 渐白 → 0.12s 回落恢复本色（"闪一下白"），结束即落定黑白。
			flash_tween.tween_property(mf, "shader_parameter/flash", 1.0, 0.08)
			flash_tween.tween_property(mf, "shader_parameter/flash", 0.0, 0.12)
			flash_tween.tween_callback(func():
				var vm := ShaderMaterial.new()
				vm.shader = _get_void_shader()
				event_icon.material = vm
			)
		elif event_icon.material == null:
			if event == Balance.CellEvent.HEAL:
				# 光芒挂在【下层 EventShine】节点，图标本身不加材质；旋转由 TIME 驱动。
				# 新 Shader 无 strength，改用 light_magnitude 充当整体强度：随弹动 0→满→保持→0 实现出现/保持/淡出。
				if event_shine != null:
					var hs := ShaderMaterial.new()
					hs.shader = _get_heal_shine_shader()
					# NOISE/NOISE2 为 sampler2D，必须绑定有效纹理否则 Godot 报未绑定；NOISE_magnitude=0 时其值不影响输出。
					hs.set_shader_parameter("NOISE", _get_default_noise_tex())
					hs.set_shader_parameter("NOISE2", _get_default_noise_tex())
					hs.set_shader_parameter("light_magnitude", 0.0)
					hs.set_shader_parameter("color", Color(1.0, 0.82, 0.28, 1.0))   # 金黄光芒
					event_shine.material = hs
					# 放射光晕要露在图标之外：图标不透明圆几乎填满卡片（半径≈0.97*半卡片），
					# 着色器圆盘半径=节点一半（≈0.5*半卡片），必须以节点正中心为轴放大才能超出图标边缘。
					# 范围较之前再扩大（scale 1.8），此时才显示下层节点（此前保持隐藏，避免无着色器时露出载体纹理）。
					event_shine.pivot_offset = event_shine.size * 0.5
					event_shine.scale = Vector2(1.8, 1.8)
					event_shine.visible = true
					var shine_tween := create_tween()
					# 弹动 0.20s 上扬(0→2.6) → 保持 0.20s(=2.6) → 淡出 0.15s(2.6→0)，结束隐藏下层节点并复位；亮度略提。
					shine_tween.tween_property(hs, "shader_parameter/light_magnitude", 2.6, 0.20)
					shine_tween.tween_interval(0.20)
					shine_tween.tween_property(hs, "shader_parameter/light_magnitude", 0.0, 0.15)
					shine_tween.tween_callback(func():
						event_shine.material = null
						event_shine.visible = false
						event_shine.scale = Vector2(1.0, 1.0)
					)
				# 原一次性高光扫描保留，与其他事件触发时机一致：弹动 0.20s 内出现（shine_progress 0→1），结束即移除。
				if _get_highlight_shader() != null:
					var m := ShaderMaterial.new()
					m.shader = _get_highlight_shader()
					m.set_shader_parameter("shine_duration", 0.0)   # 启用一次性扫描模式
					m.set_shader_parameter("shine_progress", 0.0)
					event_icon.material = m
					var hl_tween := create_tween()
					hl_tween.tween_property(m, "shader_parameter/shine_progress", 1.0, 0.20)
					hl_tween.tween_callback(func(): event_icon.material = null)
			elif event == Balance.CellEvent.MONSTER:
				var mf := ShaderMaterial.new()
				mf.shader = _get_monster_flash_shader()
				mf.set_shader_parameter("flash", 0.0)
				event_icon.material = mf
				var flash_tween := create_tween()
				# 0.06s 逐渐变白 → 0.04s 回落(闪烁下) → 0.04s 再亮(闪烁上) → 0.06s 恢复本色，共 0.20s
				flash_tween.tween_property(mf, "shader_parameter/flash", 1.0, 0.06)
				flash_tween.tween_property(mf, "shader_parameter/flash", 0.25, 0.04)
				flash_tween.tween_property(mf, "shader_parameter/flash", 1.0, 0.04)
				flash_tween.tween_property(mf, "shader_parameter/flash", 0.0, 0.06)
				flash_tween.tween_callback(func(): event_icon.material = null)
			elif event != Balance.CellEvent.BLANK and _get_highlight_shader() != null:
				var m := ShaderMaterial.new()
				m.shader = _highlight_shader
				m.set_shader_parameter("shine_duration", 0.0)   # 启用一次性扫描模式
				m.set_shader_parameter("shine_progress", 0.0)
				event_icon.material = m
				var shine_tween := create_tween()
				_icon_fx_tween = shine_tween
				shine_tween.tween_property(m, "shader_parameter/shine_progress", 1.0, 0.20)
				shine_tween.tween_callback(func():
					event_icon.material = null
					_icon_fx_tween = null
				)

## 极限2选1：标记为待选。用【问号圆盘】替换灰色刮膜——问号刚好盖住刮奖区圆形、绝不溢出相邻区域，
## 且沿用同一套擦除/刮开动效：玩家像普通刮区一样长按划动刮开其中一个，刮开即露出底层真实奖励；
## 刮开的那个才被选中，另一个作废。
func mark_pending() -> void:
	is_pending = true
	disabled = false
	_scratching = false
	# 用问号圆盘替换灰色刮膜：覆盖层与刮奖区圆形同形，可照常刮除、刮开。
	if _question_cover_base != null:
		cover_img = _question_cover_base.duplicate()
		cover_tex = ImageTexture.create_from_image(cover_img)
		cover.texture = cover_tex
		cover.visible = true
		cover.modulate = Color.WHITE
		mask = _mask_template.duplicate()
		total_covered = _cover_covered
		_erased_count = 0
	if is_instance_valid(_pending_tween):
		_pending_tween.kill()
	_pending_tween = create_tween()
	_pending_tween.set_loops()
	_pending_tween.tween_property(self, "self_modulate", Color(1.0, 0.9, 0.3), 0.35)
	_pending_tween.tween_property(self, "self_modulate", Color(1.0, 1.0, 1.0), 0.35)

## 法师「变化术」专用：把一张已被刮开的怪物格就地点化为金币。
## 仅刷新底层奖励图标为金币并标记已刮开，【不重新盖膜】——玩家无需再刮、不会二次计入、
## 也不改变剩余目标(_coins_left)。施法瞬间的 +10 由 Game 直接入账(_total_coins += 10)，
## 故表现为「总宝藏 +10、剩余不变」。与旧版 recover_as_gold 的区别：recover_as_gold 会重新盖膜让玩家再刮一次。
func transform_as_gold(p_coin: int) -> void:
	event = Balance.CellEvent.COIN
	coin_value = p_coin
	is_pending = false
	_revealed_emitted = true
	_scratching = false
	self_modulate = Color.WHITE
	if reward_label != null:
		reward_label.text = ""
		reward_label.visible = false
	if event_icon != null:
		event_icon.texture = null
		event_icon.visible = false
	if event_shine != null:
		event_shine.texture = null
		event_shine.visible = false
		event_shine.scale = Vector2(1.0, 1.0)
		event_shine.material = null
	# 按新事件（金币）刷新底层奖励图标；卡片已刮开，仅作展示，不再重新盖膜。
	_setup_reward_visual()
	_fit_text()

func clear_pending() -> void:
	is_pending = false
	if is_instance_valid(_pending_tween):
		_pending_tween.kill()
		_pending_tween = null
	self_modulate = Color.WHITE
	# 底层真实奖励/数字由建卡时设定，保持不动（避免金币数字被清空）。
	if not is_revealed and cover != null:
		cover.show()
		cover.modulate.a = 1.0

## 一次性反馈闪烁。
func flash(tint: Color) -> void:
	var f := create_tween()
	f.tween_property(self, "self_modulate", tint, 0.08)
	f.tween_property(self, "self_modulate", Color.WHITE, 0.25)

## 大奖专属反馈（bonus 关凑齐 3 同值时对中奖金币调用）：
## 在【保持原版刮开动画】基础上，额外叠加一次更夸张的弹性弹动 + 一次性高光扫描 + 金色亮闪。
func play_jackpot_fx() -> void:
	if not is_revealed or event_icon == null or not event_icon.visible:
		return
	# 先终止可能仍在运行的普通高光扫描补间，避免其结束回调把材质重置为 null 而清掉刚挂上的高光。
	if is_instance_valid(_icon_fx_tween):
		_icon_fx_tween.kill()
		_icon_fx_tween = null
	# 原版 reveal 的 pop 约 0.2s；先等其结束再叠加弹动，避免两路 scale 补间并发冲突。
	var seq := create_tween().set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	seq.tween_interval(0.22)
	seq.tween_callback(func():
		var b := create_tween().set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		b.tween_property(self, "scale", Vector2(1.3, 1.3), 0.45)
		b.tween_property(self, "scale", Vector2(1.0, 1.0), 0.35)
	)
	# 金色亮闪（self_modulate 不受 scale 补间影响，可立即播放）。
	flash(Color(1.0, 0.9, 0.3, 1.0))
	# 一次性高光扫描叠加（与 reveal 同款着色器，更长时长更显眼）。
	if _get_highlight_shader() != null:
		var m := ShaderMaterial.new()
		m.shader = _get_highlight_shader()
		m.set_shader_parameter("shine_duration", 0.0)
		m.set_shader_parameter("shine_progress", 0.0)
		event_icon.material = m
		var hl := create_tween()
		hl.tween_property(m, "shader_parameter/shine_progress", 1.0, 0.35)
		hl.tween_callback(func():
			if event_icon != null:
				event_icon.material = null
		)

## 角色技能能量环：在事件图标外围播放一圈带电弧的发光环（骑士红 / 法师紫，由 color 指定），
## 采用 electric-ball 原版着色器算法，球面半径由 ball_radius(0.42) 适配到事件图标大小；亮度已整体 +30%。
## 与 reveal 的高光/闪白动效同时触发：出现(0.12s 强度升、缩放到1.05) → 保持(0.42s) → 淡出(0.45s 强度归零、缩放回1)，结束隐藏（总时长≈0.99s）。
## 注意：缩放从 1.0 起步只向外微涨——若从 <1 起步，环半径会缩进图标内部把中心盖住（实测 0.85 起步时环落在 0.40<图标 0.422）。
## 节点需载体纹理才渲染（_set_event_icon 已挂图标纹理）；若缺失则兜底用默认白纹理。
func play_energy_ring(color: Color) -> void:
	if energy_ring == null:
		return
	if energy_ring.texture == null:
		energy_ring.texture = _get_default_noise_tex()
	energy_ring.stretch_mode = TextureRect.STRETCH_SCALE
	var mat := ShaderMaterial.new()
	mat.shader = _get_energy_ring_shader()
	mat.set_shader_parameter("ring_color", color)
	# electric-ball 需要两张无缝噪声纹理（repeat_enable 包裹、环面采样无接缝）。
	mat.set_shader_parameter("noise", _get_electric_noise_tex())
	mat.set_shader_parameter("noise2", _get_electric_noise_tex2())
	mat.set_shader_parameter("intensity", 0.0)
	energy_ring.material = mat
	energy_ring.pivot_offset = energy_ring.size * 0.5
	energy_ring.scale = Vector2(1.0, 1.0)
	energy_ring.visible = true
	var tw := create_tween()
	# 出现：强度 0→1、缩放 1.0→1.05（0.12s，与揭卡高光同步；环向外微涨，不缩进图标）
	tw.tween_property(mat, "shader_parameter/intensity", 1.0, 0.12)
	tw.parallel().tween_property(energy_ring, "scale", Vector2(1.05, 1.05), 0.12)
	tw.tween_interval(0.42)   # 保持（动画总时长在原 0.69s 基础上 +0.3s）
	# 淡出：强度 1→0、缩放 1.05→1.0（0.45s）
	tw.tween_property(mat, "shader_parameter/intensity", 0.0, 0.45)
	tw.parallel().tween_property(energy_ring, "scale", Vector2(1.0, 1.0), 0.45)
	tw.tween_callback(func():
		if energy_ring != null:
			energy_ring.visible = false
			energy_ring.material = null
			energy_ring.scale = Vector2(1.0, 1.0)
	)

## 护盾事件卡在被其护盾抵挡怪物后调用：图标变黑白 + 降30%明度，永久保留以标记"已消耗"。
## 与作废/被护盾抵挡的怪物共用同一去饱和着色器（void_desaturate.gdshader），仅对图标不透明处生效；不叠加其他动效。
func mark_consumed_shield() -> void:
	if event_icon == null or not event_icon.visible or event_icon.texture == null:
		return
	# 先终止可能仍在运行的高光扫描补间，避免其结束回调把材质重置为 null 而清掉刚挂上的去饱和着色器。
	if is_instance_valid(_icon_fx_tween):
		_icon_fx_tween.kill()
		_icon_fx_tween = null
	var vm := ShaderMaterial.new()
	vm.shader = _get_void_shader()
	event_icon.material = vm

## 文字按格子实际尺寸自适应。
func _fit_text() -> void:
	if reward_label == null:
		return
	var units := _visual_width(reward_label.text)
	if units <= 0.0:
		reward_label.add_theme_font_size_override("font_size", 10)
		return
	var fs := int(size.x / (units * 1.25))
	fs = mini(fs, int(size.y * 0.38))
	fs = maxi(fs, 8)
	reward_label.add_theme_font_size_override("font_size", fs)

func _visual_width(t: String) -> float:
	var w := 0.0
	for ch in t:
		if ch.unicode_at(0) > 0x2E80:
			w += 1.0
		else:
			w += 0.55
	return w

func _solid_circle(color: Color) -> Texture2D:
	if _solid_circle_cache.has(color):
		return _solid_circle_cache[color] as Texture2D
	var img := Image.create(IMG_SIZE, IMG_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	if _cover_base != null:
		# 关键修正：用刮膜遮罩（刮除区.png）的真实形状来画事件圆，
		# 并整体再内缩 5%（采样点相对圆心外扩 1/0.95 倍），
		# 保证事件圆比覆膜小一圈，四周留灰色边、绝不在边缘外露颜色。
		var cx := float(IMG_SIZE) / 2.0
		var cy := float(IMG_SIZE) / 2.0
		var inv := 1.0 / 0.95
		for y in IMG_SIZE:
			for x in IMG_SIZE:
				var sx := int(round(cx + (x - cx) * inv))
				var sy := int(round(cy + (y - cy) * inv))
				if sx < 0 or sx >= IMG_SIZE or sy < 0 or sy >= IMG_SIZE:
					continue
				if _cover_base.get_pixel(sx, sy).a > 0.1:
					img.set_pixel(x, y, color)
	else:
		# 兜底（极少触发）：画一个内切圆。
		var cx := float(IMG_SIZE) / 2.0
		var cy := float(IMG_SIZE) / 2.0
		var r := float(IMG_SIZE) / 2.0 - 1.0
		for y in IMG_SIZE:
			for x in IMG_SIZE:
				if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r:
					img.set_pixel(x, y, color)
	var tex := ImageTexture.create_from_image(img)
	_solid_circle_cache[color] = tex
	return tex
