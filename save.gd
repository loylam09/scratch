class_name SaveData
extends RefCounted

## 本地最佳成绩存档（user://save.cfg，ConfigFile 格式）。
## 跨局持久化：最佳刮完彩票数、最佳最终成绩（通关后结算分）、Top 5 排行榜。

const SAVE_PATH := "user://save.cfg"
const MAX_LEADERBOARD_ENTRIES := 5

var best_tickets: int = 0
var best_score: int = 0

## 排行榜数组，每项为 Dictionary{"score": int, "name": String}，按 score 降序排列。
var leaderboard: Array[Dictionary] = []

static func load_data() -> SaveData:
	var d := SaveData.new()
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		d.best_tickets = int(cfg.get_value("best", "tickets", 0))
		# 旧存档用 "coins" 存最终成绩；新存档统一用 "score"。
		d.best_score = int(cfg.get_value("best", "score", cfg.get_value("best", "coins", 0)))
		# 加载排行榜数据。
		var lb: Array = cfg.get_value("leaderboard", "entries", [])
		for entry in lb:
			if entry is Dictionary and entry.has("score") and entry.has("name"):
				d.leaderboard.append({"score": int(entry["score"]), "name": str(entry["name"])})
	return d

## 提交本局成绩；若任一项刷新纪录则写盘并返回 true。
func submit(tickets: int, score: int) -> bool:
	var improved := false
	if tickets > best_tickets:
		best_tickets = tickets
		improved = true
	if score > best_score:
		best_score = score
		improved = true
	if improved:
		_flush()
	return improved


## 提交成绩到排行榜。返回新记录在榜单中的排名（1-based），未上榜返回 0。
## player_name 为玩家输入的名字；score 为最终总分。
func submit_leaderboard(score: int, player_name: String) -> int:
	# 找到插入位置（按分数降序，同分后排）。
	var insert_idx := leaderboard.size()
	for i in range(leaderboard.size()):
		if score > int(leaderboard[i]["score"]):
			insert_idx = i
			break
	# 未进入前 MAX_LEADERBOARD_ENTRIES 名。
	if insert_idx >= MAX_LEADERBOARD_ENTRIES:
		return 0

	leaderboard.insert(insert_idx, {"score": score, "name": player_name})
	# 截断至最多 MAX_LEADERBOARD_ENTRIES 条。
	if leaderboard.size() > MAX_LEADERBOARD_ENTRIES:
		leaderboard.resize(MAX_LEADERBOARD_ENTRIES)
	_flush()
	return insert_idx + 1


## 将所有数据写入磁盘。
func _flush() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("best", "tickets", best_tickets)
	cfg.set_value("best", "score", best_score)
	cfg.set_value("leaderboard", "entries", leaderboard)
	cfg.save(SAVE_PATH)
