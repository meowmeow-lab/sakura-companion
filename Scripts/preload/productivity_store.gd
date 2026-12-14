extends Node
## 备忘任务清单（Apple Notes 圆点划线风格）+ 番茄钟专注统计 + 本地桌面活跃/应用时长统计中心（PRD P3-1 & P3-2）

signal todos_updated()
signal todo_completed(task_text: String, rewarded: bool)
signal stats_updated()
signal active_focus_task_changed(task_id: String, task_text: String)

const TODOS_PATH := "user://todos.json"
const STATS_PATH := "user://study_stats.json"
const POLL_INTERVAL_SEC := 5.0
const SAVE_INTERVAL_SEC := 60.0
const IDLE_THRESHOLD_SEC := 180.0 # 超过 3 分钟无键鼠输入视为离开休息
const BREAK_RESET_SEC := 300.0    # 离开超过 5 分钟自动重置连续久坐计时

var todos: Array[Dictionary] = []
var active_focus_todo_id := ""
var custom_focus_tag := ""

var stats: Dictionary = {
	"schema_version": 1,
	"focus_minutes_setting": 25,
	"break_minutes_setting": 5,
	"total_focus_minutes": 0,
	"total_focus_rounds": 0,
	"total_tasks_completed": 0,
	"daily": {}, # "YYYY-MM-DD" -> { "active_sec": 0, "idle_sec": 0, "focus_min": 0, "focus_rounds": 0, "tasks_done": 0, "apps": {} }
}

var continuous_active_seconds := 0.0
var _poll_accum := 0.0
var _save_accum := 0.0
var _dirty_stats := false
var _next_seq := 1


func _ready() -> void:
	_load_todos()
	_load_stats()
	_ensure_today_bucket()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		save_all()


func _process(delta: float) -> void:
	_poll_accum += delta
	_save_accum += delta
	if _poll_accum >= POLL_INTERVAL_SEC:
		var step := _poll_accum
		_poll_accum = 0.0
		_sample_desktop_usage(step)
	if _save_accum >= SAVE_INTERVAL_SEC:
		_save_accum = 0.0
		if _dirty_stats:
			save_stats()


func _sample_desktop_usage(elapsed_sec: float) -> void:
	var bucket := _ensure_today_bucket()
	var idle_sec := float(TransparentWindow.GetSystemIdleSeconds())
	var sec_int := maxi(1, int(round(elapsed_sec)))

	if idle_sec < IDLE_THRESHOLD_SEC:
		bucket["active_sec"] = int(bucket.get("active_sec", 0)) + sec_int
		continuous_active_seconds += elapsed_sec
		var app_name := str(TransparentWindow.GetForegroundAppName()).strip_edges()
		if app_name != "":
			var apps: Dictionary = bucket.get("apps", {})
			apps[app_name] = int(apps.get(app_name, 0)) + sec_int
			bucket["apps"] = apps
	else:
		bucket["idle_sec"] = int(bucket.get("idle_sec", 0)) + sec_int
		if idle_sec >= BREAK_RESET_SEC:
			continuous_active_seconds = 0.0

	_dirty_stats = true
	stats_updated.emit()


func reset_continuous_sitting() -> void:
	continuous_active_seconds = 0.0


# ── 备忘事项（Apple Notes 圆点 + 完成横线）管理 ──

func add_todo(raw_text: String, pin_as_focus: bool = false) -> Dictionary:
	var cleaned := raw_text.strip_edges()
	if cleaned == "":
		return {}
	_next_seq += 1
	var item := {
		"id": "todo_%d_%d" % [int(Time.get_unix_time_from_system()), _next_seq],
		"text": cleaned,
		"done": false,
		"rewarded": false,
		"created_date": Time.get_date_string_from_system(),
		"completed_date": "",
		"completed_unix": 0,
		"focus_minutes": 0,
	}
	# 新添加的未完成任务排在未完成列表顶部，已完成任务保持在下方，符合苹果备忘录直觉
	var insert_idx := 0
	for i in todos.size():
		if bool(todos[i].get("done", false)):
			insert_idx = i
			break
		insert_idx = i + 1
	todos.insert(insert_idx, item)
	if pin_as_focus or (active_focus_todo_id == "" and custom_focus_tag == ""):
		set_active_focus_todo(str(item["id"]))
	save_todos()
	todos_updated.emit()
	return item


func toggle_todo(todo_id: String) -> Dictionary:
	for i in todos.size():
		var item: Dictionary = todos[i]
		if str(item.get("id", "")) != todo_id:
			continue
		var now_done := not bool(item.get("done", false))
		item["done"] = now_done
		var first_time_reward := false
		var today := Time.get_date_string_from_system()
		var bucket := _ensure_today_bucket()

		if now_done:
			item["completed_date"] = today
			item["completed_unix"] = int(Time.get_unix_time_from_system())
			if not bool(item.get("rewarded", false)):
				item["rewarded"] = true
				first_time_reward = true
				bucket["tasks_done"] = int(bucket.get("tasks_done", 0)) + 1
				stats["total_tasks_completed"] = int(stats.get("total_tasks_completed", 0)) + 1
				SakuraState.change("companion_value", 8.0, 0.0, 999999.0)
				SakuraState.change("mood", 4.0)
				SakuraState.change("affection", 2.5, 0.0, 99999.0)
				save_stats()
			# 若刚完成的是当前专注绑定的事项，自动切换到下一条未完成事项
			if active_focus_todo_id == todo_id:
				_auto_advance_focus_todo()
		else:
			item["completed_date"] = ""
			item["completed_unix"] = 0

		# 重新排序：未完成在前，已完成（带横线）沉底保留展示成就感
		_sort_todos_preserving_order()
		save_todos()
		todos_updated.emit()
		stats_updated.emit()
		if now_done:
			todo_completed.emit(str(item.get("text", "")), first_time_reward)
		return {"changed": true, "done": now_done, "text": str(item.get("text", "")), "rewarded": first_time_reward}
	return {"changed": false}


func delete_todo(todo_id: String) -> void:
	for i in todos.size():
		if str(todos[i].get("id", "")) == todo_id:
			todos.remove_at(i)
			if active_focus_todo_id == todo_id:
				active_focus_todo_id = ""
				_auto_advance_focus_todo()
			save_todos()
			todos_updated.emit()
			return


func clear_completed_todos() -> int:
	var removed := 0
	var kept: Array[Dictionary] = []
	for item in todos:
		if bool(item.get("done", false)):
			removed += 1
		else:
			kept.append(item)
	if removed > 0:
		todos = kept
		save_todos()
		todos_updated.emit()
	return removed


func set_active_focus_todo(todo_id: String) -> void:
	active_focus_todo_id = todo_id
	if todo_id != "":
		custom_focus_tag = ""
	active_focus_task_changed.emit(active_focus_todo_id, get_active_focus_text())
	todos_updated.emit()


func set_custom_focus_tag(tag_text: String) -> void:
	custom_focus_tag = tag_text.strip_edges()
	if custom_focus_tag != "":
		active_focus_todo_id = ""
	active_focus_task_changed.emit("", get_active_focus_text())
	todos_updated.emit()


func get_active_focus_text() -> String:
	if active_focus_todo_id != "":
		for item in todos:
			if str(item.get("id", "")) == active_focus_todo_id:
				return str(item.get("text", ""))
	return custom_focus_tag


func _auto_advance_focus_todo() -> void:
	active_focus_todo_id = ""
	for item in todos:
		if not bool(item.get("done", false)):
			active_focus_todo_id = str(item.get("id", ""))
			break
	active_focus_task_changed.emit(active_focus_todo_id, get_active_focus_text())


func _sort_todos_preserving_order() -> void:
	var pending: Array[Dictionary] = []
	var completed: Array[Dictionary] = []
	for item in todos:
		if bool(item.get("done", false)):
			completed.append(item)
		else:
			pending.append(item)
	todos.clear()
	todos.append_array(pending)
	todos.append_array(completed)


func get_today_todo_counts() -> Dictionary:
	var today := Time.get_date_string_from_system()
	var open_cnt := 0
	var done_in_list := 0
	for item in todos:
		if bool(item.get("done", false)):
			done_in_list += 1
		else:
			open_cnt += 1
	var bucket := _ensure_today_bucket()
	var done_today := maxi(int(bucket.get("tasks_done", 0)), _count_list_done_on(today))
	return {
		"done_today": done_today,
		"done_in_list": done_in_list,
		"open_count": open_cnt,
		"total_in_list": todos.size(),
		"all_time_done": int(stats.get("total_tasks_completed", 0)),
	}


func _count_list_done_on(date_str: String) -> int:
	var c := 0
	for item in todos:
		if bool(item.get("done", false)) and str(item.get("completed_date", "")) == date_str:
			c += 1
	return c


# ── 番茄钟设置与专注结算 ──

func get_focus_minutes_setting() -> int:
	return clampi(int(stats.get("focus_minutes_setting", 25)), 1, 180)


func get_break_minutes_setting() -> int:
	return clampi(int(stats.get("break_minutes_setting", 5)), 1, 60)


func set_pomodoro_durations(focus_min: int, break_min: int) -> void:
	stats["focus_minutes_setting"] = clampi(focus_min, 1, 180)
	stats["break_minutes_setting"] = clampi(break_min, 1, 60)
	save_stats()
	stats_updated.emit()


## 结算一轮或一段专注（动态奖励：每专注 1 分钟 +1 陪伴值 +0.4 好感，整轮完成额外 +5 陪伴值）
func record_focus_session(minutes: int, completed_full_round: bool = true) -> int:
	var valid_min := maxi(1, minutes)
	var bucket := _ensure_today_bucket()
	bucket["focus_min"] = int(bucket.get("focus_min", 0)) + valid_min
	stats["total_focus_minutes"] = int(stats.get("total_focus_minutes", 0)) + valid_min
	if completed_full_round:
		bucket["focus_rounds"] = int(bucket.get("focus_rounds", 0)) + 1
		stats["total_focus_rounds"] = int(stats.get("total_focus_rounds", 0)) + 1

	if active_focus_todo_id != "":
		for item in todos:
			if str(item.get("id", "")) == active_focus_todo_id:
				item["focus_minutes"] = int(item.get("focus_minutes", 0)) + valid_min
				save_todos()
				todos_updated.emit()
				break

	var cv_gain := valid_min + (5 if completed_full_round else 0)
	var aff_gain := float(valid_min) * 0.4
	SakuraState.change("companion_value", float(cv_gain), 0.0, 999999.0)
	SakuraState.change("affection", aff_gain, 0.0, 99999.0)
	save_stats()
	stats_updated.emit()
	return cv_gain


# ── 桌面使用状况与近 7 日统计查询 ──

func get_today_summary() -> Dictionary:
	var bucket := _ensure_today_bucket()
	var counts := get_today_todo_counts()
	var active_sec := int(bucket.get("active_sec", 0))
	var idle_sec := int(bucket.get("idle_sec", 0))
	var active_min := int(round(float(active_sec) / 60.0))
	var idle_min := int(round(float(idle_sec) / 60.0))
	return {
		"active_seconds": active_sec,
		"idle_seconds": idle_sec,
		"active_minutes": active_min,
		"idle_minutes": idle_min,
		"continuous_minutes": int(floor(continuous_active_seconds / 60.0)),
		"focus_minutes": int(bucket.get("focus_min", 0)),
		"focus_rounds": int(bucket.get("focus_rounds", 0)),
		"tasks_done": int(counts["done_today"]),
		"tasks_open": int(counts["open_count"]),
		"all_time_tasks_done": int(counts["all_time_done"]),
		"total_focus_minutes": int(stats.get("total_focus_minutes", 0)),
	}


func get_top_apps_today(limit: int = 5) -> Array[Dictionary]:
	var bucket := _ensure_today_bucket()
	var apps: Dictionary = bucket.get("apps", {})
	var pairs: Array[Dictionary] = []
	var total_sec := 0
	for app_name: String in apps.keys():
		var sec := int(apps[app_name])
		if sec <= 0:
			continue
		total_sec += sec
		pairs.append({"name": app_name, "seconds": sec})

	pairs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["seconds"]) > int(b["seconds"])
	)

	var out: Array[Dictionary] = []
	var count := mini(limit, pairs.size())
	for i in count:
		var sec := int(pairs[i]["seconds"])
		var ratio := float(sec) / float(maxi(1, total_sec))
		out.append({
			"name": str(pairs[i]["name"]),
			"seconds": sec,
			"minutes": maxi(1, int(round(float(sec) / 60.0))),
			"ratio": ratio,
		})
	return out


func get_last_7_days() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var now_unix := int(Time.get_unix_time_from_system())
	var daily_map: Dictionary = stats.get("daily", {})
	for offset in range(6, -1, -1):
		var day_unix := now_unix - offset * 86400
		var dt := Time.get_date_dict_from_unix_time(day_unix)
		var key := "%04d-%02d-%02d" % [int(dt["year"]), int(dt["month"]), int(dt["day"])]
		var short_label := "%02d/%02d" % [int(dt["month"]), int(dt["day"])]
		var b: Dictionary = daily_map.get(key, {}) if daily_map.get(key) is Dictionary else {}
		result.append({
			"date": key,
			"short": short_label,
			"focus_min": int(b.get("focus_min", 0)),
			"active_min": int(round(float(b.get("active_sec", 0)) / 60.0)),
			"tasks_done": int(b.get("tasks_done", 0)),
		})
	return result


func _ensure_today_bucket() -> Dictionary:
	var today := Time.get_date_string_from_system()
	if not (stats.get("daily") is Dictionary):
		stats["daily"] = {}
	var daily_map: Dictionary = stats["daily"]
	if not (daily_map.get(today) is Dictionary):
		daily_map[today] = {
			"active_sec": 0,
			"idle_sec": 0,
			"focus_min": 0,
			"focus_rounds": 0,
			"tasks_done": 0,
			"apps": {},
		}
	return daily_map[today]


func save_all() -> void:
	save_todos()
	save_stats()


func save_todos() -> void:
	var f := FileAccess.open(TODOS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"todos": todos, "active_focus_todo_id": active_focus_todo_id, "custom_focus_tag": custom_focus_tag}, "\t"))


func save_stats() -> void:
	_dirty_stats = false
	var f := FileAccess.open(STATS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(stats, "\t"))


func _load_todos() -> void:
	todos.clear()
	if not FileAccess.file_exists(TODOS_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(TODOS_PATH))
	if parsed is Dictionary:
		active_focus_todo_id = str(parsed.get("active_focus_todo_id", ""))
		custom_focus_tag = str(parsed.get("custom_focus_tag", ""))
		for raw in parsed.get("todos", []):
			if raw is Dictionary and raw.has("id") and raw.has("text"):
				todos.append(raw)


func _load_stats() -> void:
	if not FileAccess.file_exists(STATS_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(STATS_PATH))
	if parsed is Dictionary:
		for k in parsed.keys():
			stats[k] = parsed[k]
