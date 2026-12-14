extends Node
## 健康关怀与深夜熬夜温柔提醒控制器（PRD P3-2）
## 纯本地非侵入式气泡关怀：遵循免打扰、隐藏与睡眠状态，绝不打断全屏工作或游戏。

const CHECK_INTERVAL_SEC := 30.0
const LATE_NIGHT_COOLDOWN_SEC := 45.0 * 60.0 # 深夜每 45 分钟最多温柔提醒一次

const WATER_CARE_LINES: Array[String] = [
	"{nick}已经连续在电脑前忙了 {min} 分钟啦，喝口温水、伸个小懒腰吧～",
	"悄悄提醒{nick}：已经专注坐了 {min} 分钟咯，起来活动一下肩膀、喝口水好不好？",
	"{nick}辛苦啦！眼睛盯着屏幕 {min} 分钟啦，眨眨眼望望远处，喝口水歇十秒钟嘛～",
]

const LATE_NIGHT_LINES: Array[String] = [
	"唔……已经这么晚啦（{time}），{nick}忙完手头这一小段就早点休息好不好？",
	"夜深啦（{time}），星星都困得眨眼睛了，{nick}也要照顾好自己早点睡哦。",
	"{nick}还在熬夜呀……我会安静陪着你的，但答应我别熬太晚好不好？",
]

var _accum := 0.0
var _last_water_remind_unix := 0
var _last_night_remind_unix := 0


func _process(delta: float) -> void:
	_accum += delta
	if _accum < CHECK_INTERVAL_SEC:
		return
	_accum = 0.0
	_check_reminders()


func _check_reminders() -> void:
	var sakura := _get_sakura()
	if sakura == null:
		return
	if bool(sakura.get("_desktop_hidden")):
		return
	if sakura.has_method("_is_effective_dnd") and bool(sakura._is_effective_dnd()):
		return
	if int(sakura.get("mode")) == int(sakura.PetMode.SLEEPING):
		return

	var now_unix := int(Time.get_unix_time_from_system())
	var nick := OllamaMemory.user_nickname()

	# 1. 久坐 / 喝水健康提醒
	if bool(SakuraSettings.get_value("care", "water_reminder_enabled", false)):
		var interval_min := maxi(15, int(SakuraSettings.get_value("care", "water_interval_minutes", 60)))
		var threshold_sec := float(interval_min) * 60.0
		if ProductivityStore.continuous_active_seconds >= threshold_sec and (now_unix - _last_water_remind_unix) >= int(threshold_sec * 0.9):
			_last_water_remind_unix = now_unix
			var actual_min := maxi(interval_min, int(floor(ProductivityStore.continuous_active_seconds / 60.0)))
			ProductivityStore.reset_continuous_sitting()
			var line := str(WATER_CARE_LINES.pick_random()).replace("{nick}", nick).replace("{min}", str(actual_min))
			sakura.show_bubble(line)
			return

	# 2. 深夜熬夜关怀提醒（23:30 ~ 04:00）
	if bool(SakuraSettings.get_value("care", "late_night_care_enabled", true)):
		var dt := Time.get_time_dict_from_system()
		var hour := int(dt.get("hour", 12))
		var minute := int(dt.get("minute", 0))
		var is_late := (hour == 23 and minute >= 30) or (hour >= 0 and hour < 4)
		if is_late and (now_unix - _last_night_remind_unix) >= int(LATE_NIGHT_COOLDOWN_SEC):
			_last_night_remind_unix = now_unix
			var time_str := "%02d:%02d" % [hour, minute]
			var line := str(LATE_NIGHT_LINES.pick_random()).replace("{nick}", nick).replace("{time}", time_str)
			sakura.show_bubble(line)


func _get_sakura() -> Node:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("SakuraPet") if scene else null
