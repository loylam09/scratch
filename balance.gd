class_name Balance
extends RefCounted

## 数值与平衡配置（对应《刮刮乐地下城_设计规划.md》第 7 节）。
## 所有手感参数集中此处，方便调参，无需改动玩法代码。

enum CellEvent { COIN, MONSTER, HEAL, ITEM, BLANK }
enum HealTier { SMALL, MEDIUM }
enum ItemType { SHIELD, CHOOSE2, JACKPOT }

const MAX_HP: float = 100.0
const COLS: int = 5
const ROWS: int = 4

# 20 个刮区的归一化中心（按行主序，即 game.gd 中 grid index 0..19）。
# 由脚本在 5x4 网格上预先算好并归一化，运行时直接用于贴刮区，不再依赖任何底图素材文件。
const SCRATCH_CENTERS: Array[Vector2] = [
	Vector2(0.164000, 0.489937), Vector2(0.332000, 0.489937), Vector2(0.500000, 0.489937), Vector2(0.668000, 0.489937), Vector2(0.836000, 0.489937),
	Vector2(0.164000, 0.609979), Vector2(0.332000, 0.609979), Vector2(0.500000, 0.609979), Vector2(0.668000, 0.609979), Vector2(0.836000, 0.609979),
	Vector2(0.164000, 0.730021), Vector2(0.332000, 0.730021), Vector2(0.500000, 0.730021), Vector2(0.668000, 0.730021), Vector2(0.836000, 0.730021),
	Vector2(0.164000, 0.850063), Vector2(0.332000, 0.850063), Vector2(0.500000, 0.850063), Vector2(0.668000, 0.850063), Vector2(0.836000, 0.850063),
]
# 单个刮区在归一化坐标下的半宽/半高。按空白区 5x4 网格的单元格一半计算。
const SCRATCH_HALF_W: float = 0.084000
const SCRATCH_HALF_H: float = 0.060021

# 金币面值池与权重（低面高权，对应 7.3 节权重表）
const COIN_VALUES: Array[int] = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100]
const COIN_WEIGHTS: Array[int] = [18, 16, 14, 12, 10, 9, 8, 7, 4, 2]

# 每关「金币目标格数」随机区间（不随关卡递增，给玩家稳定获奖预期）
const MIN_COIN_GOAL: int = 4
const MAX_COIN_GOAL: int = 9

# 怪物攻击力：基础值与每 5 关的复利增幅（用户设定 10%）。
# 攻击力 = BASE_MONSTER_DMG × (1 + DMG_GROWTH_PER_5)^增强段，增强段 = floor((关卡-1)/5)。
# 第1-5关 seg=0（=基础10），第6关起 seg≥1 逐步增强（每5关复利 +10%）。
const BASE_MONSTER_DMG: float = 10.0
const DMG_GROWTH_PER_5: float = 0.10

# 难度档 tier 0..4：[金币%, 空白%, 怪物%, 回复%, 道具%, 怪物伤害(已弃用), 回复小, 回复中, 回复大, 金币达标线(已弃用)]
# 怪物攻击力现由 BASE_MONSTER_DMG + DMG_GROWTH_PER_5 复利公式驱动（见 monster_damage），不再读此表。
# 回复固定 +10 / +30（LARGE/+50 已移除，难度靠怪物出现频率递增）。
# TIERS 第9列（原 +50）保留为占位，roll_heal_tier 不再返回 LARGE。
const TIERS: Array[Array] = [
	[45, 14, 22, 13, 6, 10, 10, 30, 50, 260],
	[45, 15, 23, 12, 5, 10, 10, 30, 50, 260],
	[45, 16, 24, 11, 4, 10, 10, 30, 50, 260],
	[45, 17, 25, 10, 3, 10, 10, 30, 50, 260],
	[45, 18, 26, 9, 2, 10, 10, 30, 50, 260],
]
const MAX_TIER: int = 4

# 回复事件与进关血量的关联（A+D 组合，关卡边界生效）：
# A=概率随血量反比：进关血量越低，回复权重越高；满血无加成，0 血加成最大。
const HEAL_HP_BONUS_MAX: float = 12.0
# D=阈值保底：进关血量低于该比例时，本关保底至少 1 个回复事件。
const HEAL_SAFETY_HP_FRAC: float = 0.30

# 每关回复倾向的随机波动幅度（随机性增强）：
# 每关进关时掷一个 mod ∈ [1-HEAL_JITTER, 1+HEAL_JITTER]，本关全部回复权重 × mod。
# 效果：回复不再"每关稳定出几个"，而是有的关偏少（紧张）、有的关偏多（补给），起伏更明显。
# HEAL_JITTER=0.6 → mod ∈ [0.4, 1.6]。
const HEAL_JITTER: float = 0.6
# 每关回复格数量上限：抽中回复时若本关已达上限，该格转为空白，防止单关回复爆炸/满血溢出。
const MAX_LEVEL_HEALS: int = 2

static func tier_for_level(level: int) -> int:
	return mini(int((level - 1) / 5.0), MAX_TIER)

## 本关回复倾向修正系数：均匀分布在 [1-HEAL_JITTER, 1+HEAL_JITTER]，均值 1.0。
static func roll_heal_mod(rng: RandomNumberGenerator) -> float:
	return 1.0 + HEAL_JITTER * (rng.randf() * 2.0 - 1.0)

## 怪物攻击力：基础值 × (1 + 每5关增幅)^增强段。
## 第1-5关 seg=0（=基础10），第6关起 seg≥1 逐步增强（每5关复利 +10%）。
## 返回四舍五入的整数：保证「显示(-13) = 实际扣血 = HP判定」三者一致，
## 避免小数伤害让 HP 停在 (0,1) 区间——显示 HP 0 却不触发 game over。
static func monster_damage(level: int) -> float:
	var seg: int = int((level - 1) / 5.0)
	return roundi(BASE_MONSTER_DMG * pow(1.0 + DMG_GROWTH_PER_5, float(seg)))

## 是否为攻击力提升点关卡（第6/11/16…关：第6关起每5关一次）。
static func is_damage_up_level(level: int) -> bool:
	return level >= 6 and (level - 1) % 5 == 0

static func heal_amount(level: int, tier: HealTier) -> float:
	var row: Array = TIERS[tier_for_level(level)]
	match tier:
		HealTier.SMALL:
			return float(row[6])
		HealTier.MEDIUM:
			return float(row[7])
	return 0.0

## 每关金币目标格数：随机，且与关卡无关（不随难度递减）。
static func roll_coin_goal(rng: RandomNumberGenerator) -> int:
	return rng.randi_range(MIN_COIN_GOAL, MAX_COIN_GOAL)

## 回复事件权重（A）：进关血量越低权重越高。hp_frac=1（满血）时等于 tier 原值，无加成。
static func heal_weight_for(level: int, hp_frac: float) -> int:
	var hp_f: float = clampf(hp_frac, 0.0, 1.0)
	var tier_heal: int = int(TIERS[tier_for_level(level)][3])
	return tier_heal + int(round(HEAL_HP_BONUS_MAX * (1.0 - hp_f)))

## 非金币事件：在 空白/怪物/回复/道具 中按 tier 占比归一无金币地抽取。
## hp_frac 为进关时血量比例（默认 1.0=满血，不改变原行为）；低于 1 时回复权重随血量反比提升（A）。
## heal_mod 为本关回复倾向修正（roll_heal_mod 掷得），乘在回复权重上制造关间起伏。
static func roll_non_coin_event(rng: RandomNumberGenerator, level: int, hp_frac: float = 1.0, heal_mod: float = 1.0) -> int:
	var row: Array = TIERS[tier_for_level(level)]
	var blank_p: int = int(row[1])
	var monster_p: int = int(row[2])
	var heal_p: int = maxi(0, roundi(heal_weight_for(level, hp_frac) * heal_mod))
	var item_p: int = int(row[4])
	var total: int = blank_p + monster_p + heal_p + item_p
	var roll: int = rng.randi_range(1, total)
	if roll <= blank_p:
		return CellEvent.BLANK
	roll -= blank_p
	if roll <= monster_p:
		return CellEvent.MONSTER
	roll -= monster_p
	if roll <= heal_p:
		return CellEvent.HEAL
	return CellEvent.ITEM

static func roll_coin_value(rng: RandomNumberGenerator) -> int:
	var total: int = 0
	for w in COIN_WEIGHTS:
		total += w
	var roll: int = rng.randi_range(1, total)
	var accum: int = 0
	for i in COIN_VALUES.size():
		accum += COIN_WEIGHTS[i]
		if roll <= accum:
			return COIN_VALUES[i]
	return COIN_VALUES[0]

static func roll_heal_tier(rng: RandomNumberGenerator) -> HealTier:
	# 仅 SMALL(+10) / MEDIUM(+30)，60/40 分配；+50(LARGE) 已移除。
	var roll: int = rng.randi_range(1, 100)
	if roll <= 60:
		return HealTier.SMALL
	return HealTier.MEDIUM

static func roll_item(rng: RandomNumberGenerator) -> ItemType:
	var roll: int = rng.randi_range(1, 100)
	if roll <= 50:
		return ItemType.SHIELD
	if roll <= 85:
		return ItemType.CHOOSE2
	return ItemType.JACKPOT

## 极限2选1：另一格只能是怪物或空白（非金币/非道具/非回复）。
static func roll_choose2_other(rng: RandomNumberGenerator) -> int:
	if rng.randf() < 0.5:
		return CellEvent.MONSTER
	return CellEvent.BLANK
