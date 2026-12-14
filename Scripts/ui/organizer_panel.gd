extends Panel
## 小樱的魔法整理助手 L2 独立面板（PRD P3-3）
## 支持：下载目录 / 系统桌面 / 自定义文件夹选择、扫描分类预览、快捷方式白名单保护、零覆盖整理与一键撤销。

var pixel_font: Font
var path_input: LineEdit
var preview_box: RichTextLabel
var organize_btn: Button
var undo_btn: Button
var history_hint_lbl: Label

var _dragging_panel := false
var _user_dragged_pos := false
var _drag_offset := Vector2.ZERO


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	size = Vector2(460, 460)
	_snap_near_pet()
	mouse_filter = Control.MOUSE_FILTER_STOP

	pixel_font = load("res://assets/fonts/unifont-17.0.04.otf")
	if pixel_font:
		add_theme_font_override("font", pixel_font)
	add_theme_font_size_override("font_size", 14)

	_build_ui()
	InputRegionManager.register_control(self, 4.0)
	DesktopOrganizer.history_changed.connect(_refresh_undo_state)
	visibility_changed.connect(_on_visibility_changed)

	path_input.text = DesktopOrganizer.downloads_path()
	_refresh_undo_state()
	_run_scan()


func _exit_tree() -> void:
	InputRegionManager.set_pointer_capture(get_instance_id(), false)
	InputRegionManager.unregister_control(self)


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		visible = false
		get_viewport().set_input_as_handled()


func _on_visibility_changed() -> void:
	if visible:
		if not _user_dragged_pos:
			_snap_near_pet()
		else:
			_clamp_to_screen()
		_refresh_undo_state()
	else:
		_dragging_panel = false
		InputRegionManager.set_pointer_capture(get_instance_id(), false)


func _snap_near_pet() -> void:
	var scene := get_tree().current_scene
	if scene and scene.has_method("position_panel_near_pet"):
		scene.position_panel_near_pet(self)
	else:
		_clamp_to_screen()


func _on_header_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging_panel = true
			_user_dragged_pos = true
			_drag_offset = get_global_mouse_position() - global_position
			InputRegionManager.set_pointer_capture(get_instance_id(), true)
		else:
			_dragging_panel = false
			InputRegionManager.set_pointer_capture(get_instance_id(), false)
	elif event is InputEventMouseMotion and _dragging_panel:
		position = get_global_mouse_position() - _drag_offset
		_clamp_to_screen()


func _clamp_to_screen() -> void:
	var screen := get_viewport().get_visible_rect().size
	position.x = clampf(position.x, 8.0, maxf(8.0, screen.x - size.x - 8.0))
	position.y = clampf(position.y, 8.0, maxf(8.0, screen.y - size.y - 8.0))


func _build_ui() -> void:
	var panel_style := _box(Color("fff1fa"), Color("f08abe"), 3, 18, 14)
	panel_style.shadow_color = Color(0.25, 0.05, 0.18, 0.28)
	panel_style.shadow_size = 10
	panel_style.shadow_offset = Vector2(3, 5)
	add_theme_stylebox_override("panel", panel_style)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	# 顶部拖拽栏
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_STOP
	header.mouse_default_cursor_shape = Control.CURSOR_MOVE
	header.gui_input.connect(_on_header_gui_input)
	root.add_child(header)

	var title := Label.new()
	title.text = "🧹  小樱的魔法文件夹整理助手"
	title.add_theme_color_override("font_color", Color("9b2f69"))
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(title)

	var close := Button.new()
	close.text = "×"
	close.tooltip_text = "关闭整理助手 (Esc)"
	close.custom_minimum_size = Vector2(34, 30)
	close.add_theme_font_size_override("font_size", 22)
	_style_button(close, Color("f7b4d2"), Color("a42c69"))
	close.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		visible = false
	)
	header.add_child(close)

	var safety_note := Label.new()
	safety_note.text = "🛡 安全承诺：自动跳过桌面快捷方式(.lnk)，同名文件自动编号绝不覆盖，支持一键原路撤销。"
	safety_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	safety_note.add_theme_color_override("font_color", Color("8f4e70"))
	safety_note.add_theme_font_size_override("font_size", 12)
	root.add_child(safety_note)

	# 快捷目标目录按钮
	var quick_row := HBoxContainer.new()
	quick_row.add_theme_constant_override("separation", 6)
	root.add_child(quick_row)

	var btn_dl := Button.new()
	btn_dl.text = "📥 下载目录"
	btn_dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(btn_dl, Color("fce0ef"), Color("9b3d6d"))
	btn_dl.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		path_input.text = DesktopOrganizer.downloads_path()
		_run_scan()
	)
	quick_row.add_child(btn_dl)

	var btn_desk := Button.new()
	btn_desk.text = "🖥 系统桌面"
	btn_desk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(btn_desk, Color("fce0ef"), Color("9b3d6d"))
	btn_desk.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		path_input.text = DesktopOrganizer.desktop_path()
		_run_scan()
	)
	quick_row.add_child(btn_desk)

	var btn_browse := Button.new()
	btn_browse.text = "📂 选择文件夹..."
	btn_browse.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(btn_browse, Color("fce0ef"), Color("9b3d6d"))
	btn_browse.pressed.connect(_open_folder_picker)
	quick_row.add_child(btn_browse)

	# 路径输入 + 扫描按钮
	var path_row := HBoxContainer.new()
	path_row.add_theme_constant_override("separation", 6)
	root.add_child(path_row)

	path_input = LineEdit.new()
	path_input.placeholder_text = "输入或选择要整理的文件夹路径..."
	path_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_input.add_theme_stylebox_override("normal", _box(Color("fffafd"), Color("e9a3c5"), 2, 9, 7))
	path_input.add_theme_stylebox_override("focus", _box(Color.WHITE, Color("d95c9a"), 2, 9, 7))
	path_input.add_theme_color_override("font_color", Color("5a2945"))
	path_input.text_submitted.connect(func(_t: String): _run_scan())
	path_row.add_child(path_input)

	var scan_btn := Button.new()
	scan_btn.text = "🔍 扫描预览"
	scan_btn.custom_minimum_size = Vector2(102, 34)
	_style_button(scan_btn, Color("f8cce0"), Color("8d2f60"))
	scan_btn.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		_run_scan()
	)
	path_row.add_child(scan_btn)

	# 预览结果框
	preview_box = RichTextLabel.new()
	preview_box.bbcode_enabled = false
	preview_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_box.add_theme_color_override("default_color", Color("573247"))
	preview_box.add_theme_stylebox_override("normal", _box(Color("fffafd"), Color("f4c2da"), 2, 12, 10))
	root.add_child(preview_box)

	history_hint_lbl = Label.new()
	history_hint_lbl.text = "暂无可撤销的整理记录"
	history_hint_lbl.add_theme_color_override("font_color", Color("9a5d7c"))
	history_hint_lbl.add_theme_font_size_override("font_size", 12)
	history_hint_lbl.clip_text = true
	history_hint_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	root.add_child(history_hint_lbl)

	# 底部执行与一键撤销按钮
	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 10)
	root.add_child(action_row)

	organize_btn = Button.new()
	organize_btn.text = "✨ 确认魔法整理"
	organize_btn.custom_minimum_size = Vector2(160, 38)
	organize_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(organize_btn, Color("ed78ad"), Color.WHITE)
	organize_btn.pressed.connect(_execute_organize)
	action_row.add_child(organize_btn)

	undo_btn = Button.new()
	undo_btn.text = "↩ 一键撤销上次整理"
	undo_btn.custom_minimum_size = Vector2(150, 38)
	undo_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(undo_btn, Color("fce0ef"), Color("9b3d6d"))
	undo_btn.pressed.connect(_execute_undo)
	action_row.add_child(undo_btn)


func _open_folder_picker() -> void:
	SakuraAudio.play_sfx("click")
	var start_dir := path_input.text.strip_edges()
	if start_dir == "" or not DirAccess.dir_exists_absolute(start_dir):
		start_dir = DesktopOrganizer.downloads_path()
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show(
			"选择需要小樱帮忙整理的文件夹",
			start_dir,
			"",
			false,
			DisplayServer.FILE_DIALOG_MODE_OPEN_DIR,
			PackedStringArray(),
			func(status: bool, selected_paths: PackedStringArray, _filter_idx: int):
				if status and selected_paths.size() > 0:
					path_input.text = selected_paths[0]
					_run_scan()
		)


func _run_scan() -> void:
	var target := path_input.text.strip_edges()
	if target == "":
		target = DesktopOrganizer.downloads_path()
		path_input.text = target
	var report := DesktopOrganizer.scan_folder(target)
	preview_box.text = report
	organize_btn.disabled = DesktopOrganizer.last_plan.is_empty()


func _execute_organize() -> void:
	SakuraAudio.play_sfx("outfit")
	var result_msg := DesktopOrganizer.organize_current_plan()
	preview_box.text = result_msg + "\n\n" + DesktopOrganizer.scan_folder(path_input.text)
	organize_btn.disabled = DesktopOrganizer.last_plan.is_empty()
	_refresh_undo_state()
	var sakura := _get_sakura()
	if sakura:
		if sakura.get("effects") and sakura.effects.has_method("spawn_sparkles"):
			sakura.effects.spawn_sparkles(5)
		sakura.show_bubble("锵锵！文件夹已经用魔法整理得干干净净啦！")


func _execute_undo() -> void:
	if not DesktopOrganizer.can_undo():
		return
	SakuraAudio.play_sfx("click")
	var res := DesktopOrganizer.undo_last_organize()
	var msg := str(res.get("message", ""))
	preview_box.text = msg + "\n\n" + DesktopOrganizer.scan_folder(path_input.text)
	organize_btn.disabled = DesktopOrganizer.last_plan.is_empty()
	_refresh_undo_state()
	var sakura := _get_sakura()
	if sakura:
		sakura.show_bubble("时光倒流！已经把上次整理的文件原封不动放回去啦～")


func _refresh_undo_state() -> void:
	if undo_btn:
		undo_btn.disabled = not DesktopOrganizer.can_undo()
	if history_hint_lbl:
		history_hint_lbl.text = DesktopOrganizer.get_last_batch_info()


func _get_sakura() -> Node:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("SakuraPet") if scene else null


func _box(background: Color, border: Color, border_width: int = 2, radius: int = 10, padding: int = 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = padding
	style.content_margin_right = padding
	style.content_margin_top = padding
	style.content_margin_bottom = padding
	return style


func _style_button(button: Button, background: Color, font_color: Color) -> void:
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_stylebox_override("normal", _box(background, background.darkened(0.12), 1, 9, 7))
	button.add_theme_stylebox_override("hover", _box(background.lightened(0.08), background.darkened(0.05), 1, 9, 7))
	button.add_theme_stylebox_override("pressed", _box(background.darkened(0.10), background.darkened(0.20), 1, 9, 7))
	button.add_theme_stylebox_override("disabled", _box(background.lerp(Color.WHITE, 0.35), background.lerp(Color.WHITE, 0.25), 1, 9, 7))
	button.add_theme_color_override("font_color", font_color)
	button.add_theme_color_override("font_hover_color", font_color)
	button.add_theme_color_override("font_pressed_color", font_color)
	button.add_theme_color_override("font_disabled_color", font_color.lerp(Color.WHITE, 0.45))
