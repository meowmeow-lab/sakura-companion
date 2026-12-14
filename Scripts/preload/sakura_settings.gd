extends Node
## 全局设置存储中心（对应 PRD §5.2 user://sakura_settings.json）

signal setting_changed(section: String, key: String, value: Variant)

const SETTINGS_PATH := "user://sakura_settings.json"
const SCHEMA_VERSION := 1

const DEFAULT_SETTINGS := {
	"schema_version": SCHEMA_VERSION,
	"window": {
		"monitor_index": 0,
		"pet_position_x": -1.0,
		"pet_position_y": -1.0,
		"pet_scale": 0.30,
		"pet_zoom": 1.0,
		"snap_to_taskbar": true,
		"lock_position": false,
		"auto_dnd_fullscreen": true,
		"dnd_enabled": false,
		"launch_on_startup": false,
		"first_launch_welcomed": false,
		"outfit": "default_pink",
	},
	"interaction": {
		"left_click_mode": "menu",
		"ctrl_wheel_zoom": true,
		"ambient_walk_enabled": true,
		"ambient_talk_interval_min": 45,
		"ambient_talk_interval_max": 90,
	},
	"audio": {
		"mute_all": false,
		"sfx_volume": 0.8,
		"voice_volume": 0.9,
		"timer_volume": 0.85,
		"bubble_sound_enabled": false,
		"tts_enabled": false,
	},
	"ai": {
		"provider": "ollama",
		"ollama_url": "http://127.0.0.1:11434",
		"ollama_model": "llama3.2",
		"cloud_base_url": "https://api.deepseek.com/v1",
		"cloud_api_key": "",
		"cloud_model": "deepseek-chat",
		"temperature": 0.75,
	},
	"care": {
		"water_reminder_enabled": false,
		"water_interval_minutes": 60,
		"late_night_care_enabled": true,
	},
}

var data: Dictionary = {}


func _ready() -> void:
	_migrate_legacy_user_dir_if_needed()
	load_settings()
	if OS.get_name() == "Windows":
		var actual_startup := is_windows_startup_file_present()
		if bool(get_value("window", "launch_on_startup", false)) != actual_startup:
			data["window"]["launch_on_startup"] = actual_startup


func _migrate_legacy_user_dir_if_needed() -> void:
	if FileAccess.file_exists(SETTINGS_PATH) or FileAccess.file_exists("user://sakura_state.json"):
		return
	var appdata := OS.get_environment("APPDATA")
	if appdata.is_empty():
		return
	var legacy_dir := appdata.path_join("deedee14/desksawPRE-RELEASE")
	if not DirAccess.dir_exists_absolute(legacy_dir):
		return
	var migrated_any := false
	for fname: String in [
		"sakura_settings.json",
		"sakura_state.json",
		"sakura_memory.json",
		"todos.json",
		"study_stats.json",
		"organize_history.json",
	]:
		var src: String = legacy_dir.path_join(fname)
		var dst: String = "user://" + fname
		if FileAccess.file_exists(src) and not FileAccess.file_exists(dst):
			var content := FileAccess.get_file_as_string(src)
			var out := FileAccess.open(dst, FileAccess.WRITE)
			if out:
				out.store_string(content)
				out.close()
				migrated_any = true
	if migrated_any and FileAccess.file_exists(SETTINGS_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
		if parsed is Dictionary:
			if not (parsed.get("window") is Dictionary):
				parsed["window"] = {}
			parsed["window"]["first_launch_welcomed"] = true
			var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
			if f:
				f.store_string(JSON.stringify(parsed, "\t"))
				f.close()


func _windows_startup_cmd_path() -> String:
	var appdata := OS.get_environment("APPDATA")
	if appdata.is_empty():
		return ""
	return appdata.path_join("Microsoft/Windows/Start Menu/Programs/Startup/SakuraCompanion.cmd")


func is_windows_startup_file_present() -> bool:
	if OS.get_name() != "Windows":
		return false
	var p := _windows_startup_cmd_path()
	return not p.is_empty() and FileAccess.file_exists(p)


func apply_launch_on_startup(enabled: bool) -> bool:
	if OS.get_name() != "Windows" or DisplayServer.get_name() == "headless":
		set_value("window", "launch_on_startup", enabled)
		return true
	var cmd_path := _windows_startup_cmd_path()
	if cmd_path.is_empty():
		return false
	if not enabled:
		if FileAccess.file_exists(cmd_path):
			DirAccess.remove_absolute(cmd_path)
		set_value("window", "launch_on_startup", false)
		return true

	var exe_path := OS.get_executable_path().replace("/", "\\")
	var lines := ["@echo off"]
	if OS.has_feature("editor"):
		var proj_dir := ProjectSettings.globalize_path("res://").trim_suffix("/").trim_suffix("\\").replace("/", "\\")
		lines.append('cd /d "%s"' % proj_dir)
		lines.append('start "" "%s"' % exe_path)
	else:
		var exe_dir := exe_path.get_base_dir()
		lines.append('cd /d "%s"' % exe_dir)
		lines.append('start "" "%s"' % exe_path)

	var f := FileAccess.open(cmd_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("\r\n".join(lines) + "\r\n")
	f.close()
	set_value("window", "launch_on_startup", true)
	return true


func load_settings() -> void:
	data = DEFAULT_SETTINGS.duplicate(true)
	if not FileAccess.file_exists(SETTINGS_PATH):
		save_settings()
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
	if parsed is Dictionary:
		_merge_dict(data, parsed)


func save_settings() -> void:
	data["schema_version"] = SCHEMA_VERSION
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data, "\t"))


func get_value(section: String, key: String, default_value: Variant = null) -> Variant:
	var sec = data.get(section)
	if sec is Dictionary and sec.has(key):
		return sec[key]
	return default_value


func set_value(section: String, key: String, value: Variant) -> void:
	if not (data.get(section) is Dictionary):
		data[section] = {}
	if data[section].get(key) == value:
		return
	data[section][key] = value
	save_settings()
	setting_changed.emit(section, key, value)


func _merge_dict(target: Dictionary, patch: Dictionary) -> void:
	for key in patch.keys():
		if target.has(key) and target[key] is Dictionary and patch[key] is Dictionary:
			_merge_dict(target[key], patch[key])
		else:
			target[key] = patch[key]
