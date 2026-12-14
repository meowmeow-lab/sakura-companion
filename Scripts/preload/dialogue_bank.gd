extends Node
## 结构化多维状态/时段/好感等级分层离线台词库（PRD §4.4.1 P2-2）

const BANK_PATH := "res://assets/data/dialogue_bank.json"

var _bank: Dictionary = {}
var _last_picked := ""


func _ready() -> void:
	_load_bank()


func _load_bank() -> void:
	if not FileAccess.file_exists(BANK_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(BANK_PATH))
	if parsed is Dictionary:
		_bank = parsed


func pick_idle() -> String:
	var idle_sec: Dictionary = _bank.get("idle", {})
	var hunger := float(SakuraState.data.get("hunger", 85.0))
	var energy := float(SakuraState.data.get("energy", 80.0))
	var mood := float(SakuraState.data.get("mood", 70.0))
	var lv := int(SakuraState.get_affection_level()) if SakuraState.has_method("get_affection_level") else 1

	if hunger < 28.0 and idle_sec.has("hungry"):
		return _pick_from(idle_sec["hungry"])
	if energy < 25.0 and idle_sec.has("tired"):
		return _pick_from(idle_sec["tired"])
	if mood < 30.0 and idle_sec.has("low_mood"):
		return _pick_from(idle_sec["low_mood"])

	if lv >= 4 and randf() < 0.35 and idle_sec.has("high_affection"):
		return _pick_from(idle_sec["high_affection"])

	var hour := int(Time.get_datetime_dict_from_system().get("hour", 12))
	if hour >= 23 or hour < 5:
		if idle_sec.has("late_night"):
			return _pick_from(idle_sec["late_night"])
	elif hour >= 5 and hour < 10:
		if randf() < 0.65 and idle_sec.has("morning"):
			return _pick_from(idle_sec["morning"])
	elif hour >= 18 and hour < 23:
		if randf() < 0.55 and idle_sec.has("evening"):
			return _pick_from(idle_sec["evening"])
	else:
		if idle_sec.has("daytime"):
			return _pick_from(idle_sec["daytime"])

	return _pick_from(idle_sec.get("default", ["{nick}，我在这里呀。"]))


func pick_pet() -> String:
	var pet_sec: Dictionary = _bank.get("pet", {})
	var lv := int(SakuraState.get_affection_level()) if SakuraState.has_method("get_affection_level") else 1
	if lv >= 5 and pet_sec.has("lv5_plus"):
		return _pick_from(pet_sec["lv5_plus"])
	if lv >= 3 and pet_sec.has("lv3_4"):
		return _pick_from(pet_sec["lv3_4"])
	return _pick_from(pet_sec.get("lv1_2", ["嘿嘿，好舒服呀。"]))


func pick_eat(snack_id: String = "default") -> String:
	var eat_sec: Dictionary = _bank.get("eat", {})
	if eat_sec.has(snack_id):
		return _pick_from(eat_sec[snack_id])
	return _pick_from(eat_sec.get("default", ["啊呜！真好吃！"]))


func pick_sleep() -> String:
	return _pick_from(_bank.get("sleep", ["那我睡一会儿……晚安呀。"]))


func pick_wake() -> String:
	return _pick_from(_bank.get("wake", ["唔……睡得好舒服！"]))


func pick_reunion(offline_minutes: float) -> String:
	var re_sec: Dictionary = _bank.get("reunion", {})
	if offline_minutes >= 4320.0 and re_sec.has("long_miss"): # >= 3 days
		return _pick_from(re_sec["long_miss"])
	if offline_minutes >= 30.0 and re_sec.has("daily"):
		return _pick_from(re_sec["daily"])
	return _pick_from(re_sec.get("short", ["{nick}，我来啦！"]))


func pick_level_up(level: int, title: String) -> String:
	var line := _pick_from(_bank.get("level_up", ["和{nick}升到 Lv.{level}「{title}」啦！"]))
	return line.replace("{level}", str(level)).replace("{title}", title)


func pick_chat_fallback(user_text: String) -> String:
	var chat_sec: Dictionary = _bank.get("chat_offline", {})
	var lower := user_text.to_lower()
	if lower.contains("累") or lower.contains("烦") or lower.contains("加班") or lower.contains("难过") or lower.contains("困"):
		return _pick_from(chat_sec.get("tired", chat_sec.get("default", [])))
	if lower.contains("晚安") or lower.contains("睡"):
		return _pick_from(chat_sec.get("night", chat_sec.get("default", [])))
	if lower.contains("喜欢") or lower.contains("爱你") or lower.contains("可爱"):
		return _pick_from(chat_sec.get("love", chat_sec.get("default", [])))
	if lower.contains("饿") or lower.contains("吃") or lower.contains("饭"):
		return _pick_from(chat_sec.get("hungry", chat_sec.get("default", [])))
	if lower.contains("早") or lower.contains("你好") or lower.contains("hi") or lower.contains("hello"):
		return _pick_from(chat_sec.get("greeting", chat_sec.get("default", [])))
	return _pick_from(chat_sec.get("default", ["嗯嗯，我在认真听{nick}说话呢！"]))


func _pick_from(pool: Variant) -> String:
	if not (pool is Array) or (pool as Array).is_empty():
		return _format("{nick}，我在这里呀。")
	var arr := pool as Array
	var chosen := str(arr.pick_random())
	if arr.size() > 1 and chosen == _last_picked:
		for candidate in arr:
			if str(candidate) != _last_picked:
				chosen = str(candidate)
				break
	_last_picked = chosen
	return _format(chosen)


func _format(raw: String) -> String:
	var nick := str(SakuraState.data.get("user_nickname", "喵喵")).strip_edges()
	if nick == "":
		nick = "喵喵"
	return raw.replace("{nick}", nick)
