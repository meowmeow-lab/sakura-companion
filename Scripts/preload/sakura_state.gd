extends Node
## 小樱核心养成状态中心 v2（PRD §4.3 & §5.1）
## 包含：四维数值、陪伴值货币、温和离线时间结算、每日互动软上限、5 种点心库存与 Lv.1~Lv.10 好感度等级体系。

signal state_changed()
signal level_up(new_level: int, title: String)

const STATE_PATH := "user://sakura_state.json"
const SCHEMA_VERSION := 2

const AFFECTION_LEVELS := [
	{"level": 1, "min_aff": 0.0, "title": "初遇星光"},
	{"level": 2, "min_aff": 50.0, "title": "桌面邻座"},
	{"level": 3, "min_aff": 150.0, "title": "熟悉伙伴"},
	{"level": 4, "min_aff": 350.0, "title": "贴心陪读"},
	{"level": 5, "min_aff": 700.0, "title": "秘密信箱"},
	{"level": 6, "min_aff": 1200.0, "title": "温柔挚友"},
	{"level": 7, "min_aff": 1900.0, "title": "樱色约定"},
	{"level": 8, "min_aff": 2900.0, "title": "梦境守望"},
	{"level": 9, "min_aff": 4200.0, "title": "永恒魔法"},
	{"level": 10, "min_aff": 6000.0, "title": "星之羁绊"},
]

const SNACK_ORDER := ["sakura_cookie", "warm_milk", "takoyaki", "star_tea", "sakura_cake"]

const SNACK_CATALOG := {
	"sakura_cookie": {
		"name": "小樱曲奇",
		"cost": 0,
		"min_level": 1,
		"hunger": 18.0,
		"mood": 3.0,
		"energy": 0.0,
		"affection": 2.0,
		"icon": "res://assets/textures/snacks/sakura_cookie.png",
		"desc": "免费无限 · 酥脆香甜的基础饼干",
	},
	"warm_milk": {
		"name": "魔法热牛奶",
		"cost": 10,
		"min_level": 1,
		"hunger": 12.0,
		"mood": 6.0,
		"energy": 15.0,
		"affection": 4.0,
		"icon": "res://assets/textures/snacks/warm_milk.png",
		"desc": "饱腹+12 心情+6 精力+15",
	},
	"takoyaki": {
		"name": "章鱼小丸子",
		"cost": 20,
		"min_level": 2,
		"hunger": 45.0,
		"mood": 8.0,
		"energy": 5.0,
		"affection": 6.0,
		"icon": "res://assets/textures/snacks/takoyaki.png",
		"desc": "饱腹+45 心情+8 精力+5",
	},
	"sakura_cake": {
		"name": "樱花草莓蛋糕",
		"cost": 25,
		"min_level": 3,
		"hunger": 35.0,
		"mood": 15.0,
		"energy": 5.0,
		"affection": 8.0,
		"icon": "res://assets/textures/snacks/sakura_cake.png",
		"desc": "小樱最爱 · 饱腹+35 心情+15",
	},
	"star_tea": {
		"name": "魔法星光茶",
		"cost": 15,
		"min_level": 4,
		"hunger": 8.0,
		"mood": 12.0,
		"energy": 20.0,
		"affection": 5.0,
		"icon": "res://assets/textures/snacks/star_tea.png",
		"desc": "陪读提神 · 心情+12 精力+20",
	},
}

var data: Dictionary = {
	"schema_version": SCHEMA_VERSION,
	"pet_name": "小樱",
	"user_nickname": "喵喵",
	"affection": 0.0,
	"affection_level": 1,
	"mood": 72.0,
	"hunger": 85.0,
	"energy": 80.0,
	"companion_value": 60,
	"total_companion_minutes": 0,
	"daily_pet_count": 0,
	"daily_reset_date": "",
	"is_sleeping": false,
	"inventory": {
		"warm_milk": 2,
		"takoyaki": 0,
		"sakura_cake": 1,
		"star_tea": 0,
	},
	"last_seen_unix": 0,
}

var last_offline_minutes := 0.0
var _online_minute_accum := 0.0


func _ready() -> void:
	load_state()


func _process(delta: float) -> void:
	_online_minute_accum += delta
	if _online_minute_accum >= 60.0:
		_online_minute_accum -= 60.0
		data["total_companion_minutes"] = int(data.get("total_companion_minutes", 0)) + 1
		save_state()


func load_state() -> void:
	var had_v2 := false
	if FileAccess.file_exists(STATE_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(STATE_PATH))
		if parsed is Dictionary:
			had_v2 = int(parsed.get("schema_version", 1)) >= 2
			for key in parsed.keys():
				if key == "inventory" and parsed[key] is Dictionary:
					for ik in parsed[key].keys():
						data["inventory"][ik] = int(parsed[key][ik])
				else:
					data[key] = parsed[key]

	if not had_v2:
		# v1 -> v2 新手福利迁移：赠送初始陪伴值与体验点心
		data["schema_version"] = SCHEMA_VERSION
		data["companion_value"] = maxi(int(data.get("companion_value", 0)), 60)
		if not (data.get("inventory") is Dictionary):
			data["inventory"] = {}
		data["inventory"]["warm_milk"] = maxi(int(data["inventory"].get("warm_milk", 0)), 2)
		data["inventory"]["sakura_cake"] = maxi(int(data["inventory"].get("sakura_cake", 0)), 1)

	_apply_offline_settlement()
	_check_daily_reset()
	data["affection_level"] = _compute_level_for(float(data.get("affection", 0.0)))
	save_state()


func _apply_offline_settlement() -> void:
	var prev_unix := int(data.get("last_seen_unix", 0))
	var now_unix := int(Time.get_unix_time_from_system())
	if prev_unix <= 0 or now_unix <= prev_unix:
		last_offline_minutes = 0.0
		return

	last_offline_minutes = float(now_unix - prev_unix) / 60.0
	if last_offline_minutes < 2.0:
		return

	# 温和离线衰减：最多按 8 小时（480 分钟）封顶，且保留保底值（绝不归零惩罚用户）
	var eff_min := minf(last_offline_minutes, 480.0)
	var cur_hunger := float(data.get("hunger", 85.0))
	var cur_mood := float(data.get("mood", 70.0))
	if cur_hunger > 25.0:
		data["hunger"] = maxf(25.0, cur_hunger - eff_min * 0.10)
	if cur_mood > 42.0:
		data["mood"] = maxf(42.0, cur_mood - eff_min * 0.04)

	# 若退出前在睡觉或离线 >= 3 小时，视为小樱乖乖睡饱了觉
	if bool(data.get("is_sleeping", false)) or last_offline_minutes >= 180.0:
		data["energy"] = clampf(maxf(float(data.get("energy", 75.0)), 60.0 + last_offline_minutes * 0.15), 85.0, 100.0)
		data["is_sleeping"] = false


func _check_daily_reset() -> void:
	var today := Time.get_date_string_from_system()
	if str(data.get("daily_reset_date", "")) != today:
		data["daily_reset_date"] = today
		data["daily_pet_count"] = 0
		# 每日首次见面奖励 +15 陪伴值
		data["companion_value"] = clampi(int(data.get("companion_value", 0)) + 15, 0, 999999)


func save_state() -> void:
	data["schema_version"] = SCHEMA_VERSION
	data["last_seen_unix"] = int(Time.get_unix_time_from_system())
	var file := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data, "\t"))


func change(key: String, amount: float, minimum: float = 0.0, maximum: float = 100.0) -> float:
	var prev_lv := get_affection_level()
	data[key] = clampf(float(data.get(key, 0.0)) + amount, minimum, maximum)
	if key == "affection":
		var next_lv := _compute_level_for(float(data["affection"]))
		data["affection_level"] = next_lv
		if next_lv > prev_lv:
			save_state()
			state_changed.emit()
			level_up.emit(next_lv, get_affection_title(next_lv))
			return float(data[key])
	save_state()
	state_changed.emit()
	return float(data[key])


## 记录一次抚摸互动（含每日前 15 次高收益软上限保护）
func record_pet_interaction() -> float:
	_check_daily_reset()
	var count := int(data.get("daily_pet_count", 0)) + 1
	data["daily_pet_count"] = count
	var aff_gain := 2.0 if count <= 15 else 0.2
	change("mood", 3.0)
	change("energy", 1.5)
	change("affection", aff_gain, 0.0, 99999.0)
	return aff_gain


## 执行点心投喂事务：返回 { "ok": bool, "reason": String, "snack": Dictionary }
func consume_or_buy_snack(snack_id: String) -> Dictionary:
	if not SNACK_CATALOG.has(snack_id):
		return {"ok": false, "reason": "unknown"}
	var spec: Dictionary = SNACK_CATALOG[snack_id]
	var lv := get_affection_level()
	var req_lv := int(spec.get("min_level", 1))
	if lv < req_lv:
		return {"ok": false, "reason": "locked", "min_level": req_lv, "snack": spec}

	# 过饱保护（饱腹 >= 95 且高饱腹食物不扣费不强塞）
	var cur_hunger := float(data.get("hunger", 85.0))
	if cur_hunger >= 95.0 and float(spec.get("hunger", 0.0)) >= 15.0:
		return {"ok": false, "reason": "overfed", "snack": spec}

	var cost := int(spec.get("cost", 0))
	if cost > 0:
		var inv: Dictionary = data.get("inventory", {})
		var owned := int(inv.get(snack_id, 0))
		if owned > 0:
			inv[snack_id] = owned - 1
			data["inventory"] = inv
		else:
			var balance := int(data.get("companion_value", 0))
			if balance < cost:
				return {"ok": false, "reason": "no_funds", "cost": cost, "snack": spec}
			data["companion_value"] = balance - cost

	change("hunger", float(spec.get("hunger", 10.0)))
	change("mood", float(spec.get("mood", 5.0)))
	change("energy", float(spec.get("energy", 0.0)))
	change("affection", float(spec.get("affection", 2.0)), 0.0, 99999.0)
	return {"ok": true, "reason": "fed", "snack": spec}


func get_snack_owned(snack_id: String) -> int:
	var inv = data.get("inventory", {})
	if inv is Dictionary:
		return int(inv.get(snack_id, 0))
	return 0


func get_affection_level() -> int:
	return _compute_level_for(float(data.get("affection", 0.0)))


func get_affection_title(level_override: int = -1) -> String:
	var lv := level_override if level_override > 0 else get_affection_level()
	for entry in AFFECTION_LEVELS:
		if int(entry["level"]) == lv:
			return str(entry["title"])
	return "初遇星光"


func get_next_level_threshold() -> int:
	var lv := get_affection_level()
	for entry in AFFECTION_LEVELS:
		if int(entry["level"]) == lv + 1:
			return int(entry["min_aff"])
	return int(AFFECTION_LEVELS[-1]["min_aff"])


func _compute_level_for(aff: float) -> int:
	var resolved := 1
	for entry in AFFECTION_LEVELS:
		if aff >= float(entry["min_aff"]):
			resolved = int(entry["level"])
	return resolved
