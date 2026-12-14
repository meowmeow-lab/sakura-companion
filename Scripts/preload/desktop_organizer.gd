extends Node
## 小樱的魔法文件夹整理助手 v2（PRD P3-3 & §6.3 文件安全红线）
## 特性：
## 1. 支持多目标目录（下载目录 / 系统桌面 / 任意自定义文件夹）
## 2. 严格白名单保护：自动跳过 .lnk / .url 快捷方式、desktop.ini、Office 临时锁文件(~$)及未完成下载(.crdownload/.part/.tmp)
## 3. 同名冲突零覆盖保护：目标存在同名文件时自动重命名为 "文件名 (1).ext"
## 4. 完整事务记录与一键撤销（user://organize_history.json），可将上一批移动的文件原路撤回并清理空分类目录

signal history_changed()

const HISTORY_PATH := "user://organize_history.json"
const MAX_HISTORY_BATCHES := 10

const CATEGORIES := {
	"图片": ["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "ico", "psd"],
	"视频": ["mp4", "mkv", "mov", "avi", "webm", "flv"],
	"音频": ["mp3", "wav", "flac", "ogg", "m4a", "aac"],
	"文档": ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md", "csv", "epub", "rtf"],
	"压缩包": ["zip", "7z", "rar", "tar", "gz", "bz2", "xz"],
	"安装包": ["exe", "msi", "msix"],
	"代码与数据": ["json", "xml", "yaml", "yml", "sql", "py", "js", "ts", "html", "css"],
}

const PROTECTED_EXTENSIONS := [
	"lnk", "url", "ini", "deskthemepack",
	"crdownload", "part", "tmp", "opdownload", "download", "partial",
]

const PROTECTED_FILENAMES := [
	"desktop.ini", "thumbs.db", ".ds_store",
]

var current_target_dir := ""
var last_plan: Array[Dictionary] = []
var last_skipped_protected := 0
var history_batches: Array[Dictionary] = []


func _ready() -> void:
	current_target_dir = downloads_path()
	_load_history()


func downloads_path() -> String:
	var sys_dl := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if not sys_dl.is_empty() and DirAccess.dir_exists_absolute(sys_dl):
		return sys_dl
	return OS.get_environment("USERPROFILE").path_join("Downloads")


func desktop_path() -> String:
	var sys_desk := OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP)
	if not sys_desk.is_empty() and DirAccess.dir_exists_absolute(sys_desk):
		return sys_desk
	return OS.get_environment("USERPROFILE").path_join("Desktop")


## 兼容旧版快捷调用
func scan_downloads() -> String:
	return scan_folder(downloads_path())


func organize_downloads() -> String:
	if current_target_dir != downloads_path() and not last_plan.is_empty():
		pass
	return organize_current_plan()


func is_protected_file(file_name: String) -> bool:
	var trimmed := file_name.strip_edges()
	if trimmed.is_empty():
		return true
	var lower := trimmed.to_lower()
	if lower.begins_with(".") or lower.begins_with("~$"):
		return true
	if lower in PROTECTED_FILENAMES:
		return true
	var ext := lower.get_extension()
	if ext in PROTECTED_EXTENSIONS:
		return true
	return false


func scan_folder(target_dir: String) -> String:
	last_plan.clear()
	last_skipped_protected = 0
	var clean_root := target_dir.strip_edges().replace("\\", "/")
	if clean_root.ends_with("/") and clean_root.length() > 3:
		clean_root = clean_root.trim_suffix("/")
	current_target_dir = clean_root

	var dir := DirAccess.open(clean_root)
	if dir == null:
		return "找不到目标文件夹：" + clean_root

	var counts := {}
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir():
			if is_protected_file(fname):
				last_skipped_protected += 1
			else:
				var category := _category(fname)
				if category != "其他":
					last_plan.append({
						"root": clean_root,
						"source": clean_root.path_join(fname),
						"category": category,
						"name": fname,
					})
					counts[category] = int(counts.get(category, 0)) + 1
		fname = dir.get_next()
	dir.list_dir_end()

	last_plan.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if str(a["category"]) != str(b["category"]):
			return str(a["category"]) < str(b["category"])
		return str(a["name"]).to_lower() < str(b["name"]).to_lower()
	)

	var lines: Array[String] = ["📂 扫描目录：%s" % clean_root]
	if last_plan.is_empty():
		lines.append("✨ 当前目录已经很整洁啦，没有需要归类的散落文件。")
		if last_skipped_protected > 0:
			lines.append("🛡 已自动保护跳过 %d 个桌面快捷方式/系统文件。" % last_skipped_protected)
		return "\n".join(lines)

	lines.append("预览方案（确认前不会移动任何文件）：")
	for category in CATEGORIES.keys():
		if counts.has(category):
			lines.append("  · %s：%d 个文件" % [category, int(counts[category])])
	if last_skipped_protected > 0:
		lines.append("🛡 白名单保护：已跳过 %d 个快捷方式(.lnk)/临时文件" % last_skipped_protected)
	lines.append("────────────────────────")
	var preview_cap := mini(18, last_plan.size())
	for i in preview_cap:
		var it: Dictionary = last_plan[i]
		lines.append("  [%s] %s" % [str(it["category"]), str(it["name"])])
	if last_plan.size() > preview_cap:
		lines.append("  … 以及其余 %d 个文件" % (last_plan.size() - preview_cap))
	lines.append("共 %d 个可整理文件，点击「确认魔法整理」即可安全归类。" % last_plan.size())
	return "\n".join(lines)


func organize_current_plan() -> String:
	if last_plan.is_empty():
		return "请先点击「扫描预览」，确认整理方案后再执行哦。"

	var batch_root := str(last_plan[0].get("root", current_target_dir))
	var moves: Array[Dictionary] = []
	var created_dirs: Array[String] = []
	var renamed_collisions := 0

	for item: Dictionary in last_plan:
		var src := str(item.get("source", ""))
		if not FileAccess.file_exists(src):
			continue
		var root := str(item.get("root", batch_root))
		var folder := root.path_join(str(item.get("category", "其他")))
		if not DirAccess.dir_exists_absolute(folder):
			if DirAccess.make_dir_recursive_absolute(folder) == OK:
				if not (folder in created_dirs):
					created_dirs.append(folder)

		var raw_name := str(item.get("name", ""))
		var desired_dest := folder.path_join(raw_name)
		var safe_dest := resolve_non_conflicting_path(desired_dest)
		if safe_dest != desired_dest:
			renamed_collisions += 1

		if DirAccess.rename_absolute(src, safe_dest) == OK:
			moves.append({
				"from": src,
				"to": safe_dest,
			})

	last_plan.clear()
	if moves.is_empty():
		return "没有移动任何文件（源文件可能已被移动或正在被其他程序占用）。"

	var batch := {
		"timestamp": Time.get_datetime_string_from_system(false, true),
		"root": batch_root,
		"moves": moves,
		"categories": CATEGORIES.keys(),
	}
	history_batches.append(batch)
	while history_batches.size() > MAX_HISTORY_BATCHES:
		history_batches.pop_front()
	_save_history()
	history_changed.emit()

	var msg := "✨ 整理完成！已安全归类 %d 个文件。" % moves.size()
	if renamed_collisions > 0:
		msg += "（其中 %d 个同名文件已自动编号重命名，零覆盖）" % renamed_collisions
	msg += " 如需反悔可随时点击「一键撤销」。"
	return msg


## 计算永不覆盖已有文件的安全目标路径：例如 report.pdf -> report (1).pdf
func resolve_non_conflicting_path(desired_path: String) -> String:
	if not FileAccess.file_exists(desired_path) and not DirAccess.dir_exists_absolute(desired_path):
		return desired_path

	var base_dir := desired_path.get_base_dir()
	var file_name := desired_path.get_file()
	var ext := file_name.get_extension()
	var stem := file_name.get_basename() if ext != "" else file_name

	for idx in range(1, 10000):
		var candidate_name := ("%s (%d).%s" % [stem, idx, ext]) if ext != "" else ("%s (%d)" % [stem, idx])
		var candidate_path := base_dir.path_join(candidate_name)
		if not FileAccess.file_exists(candidate_path) and not DirAccess.dir_exists_absolute(candidate_path):
			return candidate_path

	return desired_path + "_" + str(Time.get_ticks_usec())


func can_undo() -> bool:
	return not history_batches.is_empty()


func get_last_batch_info() -> String:
	if history_batches.is_empty():
		return "暂无可撤销的整理记录"
	var last: Dictionary = history_batches[history_batches.size() - 1]
	var moves: Array = last.get("moves", [])
	return "上次整理：%s（%s，共 %d 个文件）" % [
		str(last.get("timestamp", "")),
		str(last.get("root", "")).get_file(),
		moves.size(),
	]


func undo_last_organize() -> Dictionary:
	if history_batches.is_empty():
		return {"ok": false, "restored": 0, "message": "目前没有可以撤销的整理记录哦。"}

	var batch: Dictionary = history_batches.pop_back()
	var moves: Array = batch.get("moves", [])
	var batch_root := str(batch.get("root", ""))
	var restored := 0
	var missing := 0
	var touched_folders: Dictionary = {}

	# 逆序撤回
	for i in range(moves.size() - 1, -1, -1):
		var rec = moves[i]
		if not (rec is Dictionary):
			continue
		var from_orig := str(rec.get("from", ""))
		var moved_to := str(rec.get("to", ""))
		if moved_to == "" or from_orig == "":
			continue
		touched_folders[moved_to.get_base_dir()] = true
		if not FileAccess.file_exists(moved_to):
			missing += 1
			continue
		var restore_dir := from_orig.get_base_dir()
		if not DirAccess.dir_exists_absolute(restore_dir):
			DirAccess.make_dir_recursive_absolute(restore_dir)
		var safe_restore_dest := resolve_non_conflicting_path(from_orig)
		if DirAccess.rename_absolute(moved_to, safe_restore_dest) == OK:
			restored += 1

	# 清理因本次整理创建且现在已变为空目录的分类文件夹（绝不删除仍有文件的目录）
	for folder_path: String in touched_folders.keys():
		_remove_dir_if_empty(folder_path, batch_root)

	_save_history()
	history_changed.emit()

	var msg := "↩ 撤销成功！已将 %d 个文件原路放回「%s」。" % [restored, batch_root]
	if missing > 0:
		msg += "（有 %d 个文件已被你手动移动过，已自动跳过）" % missing
	return {"ok": true, "restored": restored, "missing": missing, "message": msg}


func _remove_dir_if_empty(folder_path: String, expected_parent: String) -> void:
	if folder_path.is_empty() or not DirAccess.dir_exists_absolute(folder_path):
		return
	if expected_parent != "" and folder_path.get_base_dir().replace("\\", "/") != expected_parent.replace("\\", "/"):
		return
	var d := DirAccess.open(folder_path)
	if d == null:
		return
	d.list_dir_begin()
	var entry := d.get_next()
	var has_any := false
	while entry != "":
		has_any = true
		break
	d.list_dir_end()
	if not has_any:
		DirAccess.remove_absolute(folder_path)


func _category(file_name: String) -> String:
	var ext := file_name.get_extension().to_lower()
	for category in CATEGORIES.keys():
		if ext in CATEGORIES[category]:
			return category
	return "其他"


func _save_history() -> void:
	var f := FileAccess.open(HISTORY_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"batches": history_batches}, "\t"))


func _load_history() -> void:
	history_batches.clear()
	if not FileAccess.file_exists(HISTORY_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(HISTORY_PATH))
	if parsed is Dictionary and parsed.get("batches") is Array:
		for b in parsed["batches"]:
			if b is Dictionary and b.has("moves"):
				history_batches.append(b)
