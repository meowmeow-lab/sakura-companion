extends Panel
## 小樱的全局设置中心（L2 统一设置面板，对应 PRD P1-4）

var pixel_font: Font
var _dragging_panel := false
var _user_dragged_pos := false
var _drag_offset := Vector2.ZERO
var _syncing := false

var _zoom_slider: HSlider
var _zoom_value_lbl: Label
var _outfit_buttons: Dictionary = {}
var _left_mode_buttons: Dictionary = {}

var _chk_snap_taskbar: CheckBox
var _chk_lock_pos: CheckBox
var _chk_auto_dnd: CheckBox
var _chk_dnd: CheckBox
var _chk_startup: CheckBox
var _chk_wheel_zoom: CheckBox
var _chk_walk: CheckBox
var _chk_mute: CheckBox
var _chk_bubble_snd: CheckBox
var _chk_tts: CheckBox

var _sfx_slider: HSlider
var _sfx_val_lbl: Label
var _timer_slider: HSlider
var _timer_val_lbl: Label

var _chk_water_care: CheckBox
var _water_slider: HSlider
var _water_val_lbl: Label
var _chk_night_care: CheckBox


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	size = Vector2(450, 540)
	_snap_near_pet()
	mouse_filter = Control.MOUSE_FILTER_STOP

	pixel_font = load("res://assets/fonts/unifont-17.0.04.otf")
	if pixel_font:
		add_theme_font_override("font", pixel_font)
	add_theme_font_size_override("font_size", 15)

	_build_ui()
	InputRegionManager.register_control(self, 4.0)
	SakuraSettings.setting_changed.connect(_on_external_setting_changed)
	visibility_changed.connect(_on_visibility_changed)
	_sync_from_settings()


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
		_sync_from_settings()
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
	root.add_theme_constant_override("separation", 10)
	add_child(root)

	# 顶部可拖拽标题栏
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_STOP
	header.mouse_default_cursor_shape = Control.CURSOR_MOVE
	header.gui_input.connect(_on_header_gui_input)
	root.add_child(header)

	var title := Label.new()
	title.text = "⚙  小樱的全局设置"
	title.add_theme_color_override("font_color", Color("9b2f69"))
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(title)

	var close := Button.new()
	close.text = "×"
	close.tooltip_text = "关闭设置 (Esc)"
	close.custom_minimum_size = Vector2(36, 32)
	close.add_theme_font_size_override("font_size", 24)
	_style_button(close, Color("f7b4d2"), Color("a42c69"))
	close.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		visible = false
	)
	header.add_child(close)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)

	# ── 1. 外观与桌面 ──
	var sec_desktop := _make_section_card(content, "✦  外观与桌面")

	var zoom_row := HBoxContainer.new()
	zoom_row.add_theme_constant_override("separation", 8)
	sec_desktop.add_child(zoom_row)
	zoom_row.add_child(_make_label("角色大小", 78))

	_zoom_slider = HSlider.new()
	_zoom_slider.min_value = 0.50
	_zoom_slider.max_value = 1.50
	_zoom_slider.step = 0.05
	_zoom_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_zoom_slider.value_changed.connect(_on_zoom_slider_changed)
	zoom_row.add_child(_zoom_slider)

	_zoom_value_lbl = _make_label("100%", 46)
	_zoom_value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	zoom_row.add_child(_zoom_value_lbl)

	var reset_zoom_btn := Button.new()
	reset_zoom_btn.text = "重置"
	_style_button(reset_zoom_btn, Color("fce0ef"), Color("9b3d6d"))
	reset_zoom_btn.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		_apply_zoom(1.0)
	)
	zoom_row.add_child(reset_zoom_btn)

	sec_desktop.add_child(_make_label("小樱的衣橱"))
	var outfit_row := HBoxContainer.new()
	outfit_row.add_theme_constant_override("separation", 6)
	sec_desktop.add_child(outfit_row)
	for pair in [
		["default_pink", "樱花粉洋装"],
		["tomoeda_uniform", "友枝水手服"],
		["starlight_blue_dress", "星光天蓝裙"],
	]:
		var oid := str(pair[0])
		var btn := Button.new()
		btn.text = str(pair[1])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func(): _select_outfit(oid))
		outfit_row.add_child(btn)
		_outfit_buttons[oid] = btn

	_chk_snap_taskbar = _make_checkbox(sec_desktop, "靠近任务栏顶边时自动站立吸附", func(v: bool):
		SakuraSettings.set_value("window", "snap_to_taskbar", v)
	)
	_chk_lock_pos = _make_checkbox(sec_desktop, "锁定桌面位置（防止鼠标误触拖拽）", func(v: bool):
		SakuraSettings.set_value("window", "lock_position", v)
	)
	_chk_auto_dnd = _make_checkbox(sec_desktop, "其他软件/游戏全屏时自动静默免打扰", func(v: bool):
		SakuraSettings.set_value("window", "auto_dnd_fullscreen", v)
	)
	_chk_dnd = _make_checkbox(sec_desktop, "开启免打扰模式（暂停自发走动与声音）", func(v: bool):
		SakuraSettings.set_value("window", "dnd_enabled", v)
	)
	_chk_startup = _make_checkbox(sec_desktop, "Windows 开机自动启动小樱", func(v: bool):
		SakuraSettings.apply_launch_on_startup(v)
	)

	# ── 2. 互动与习惯 ──
	var sec_interact := _make_section_card(content, "✦  互动与习惯")
	sec_interact.add_child(_make_label("鼠标左键单击小樱时"))
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 6)
	sec_interact.add_child(mode_row)
	for pair in [
		["menu", "展开快捷菜单"],
		["pet", "直接抚摸（右键开菜单）"],
	]:
		var mid := str(pair[0])
		var btn := Button.new()
		btn.text = str(pair[1])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func():
			SakuraAudio.play_sfx("click")
			SakuraSettings.set_value("interaction", "left_click_mode", mid)
			_refresh_mode_buttons()
		)
		mode_row.add_child(btn)
		_left_mode_buttons[mid] = btn

	_chk_wheel_zoom = _make_checkbox(sec_interact, "允许按住 Ctrl + 鼠标滚轮快捷缩放大小", func(v: bool):
		SakuraSettings.set_value("interaction", "ctrl_wheel_zoom", v)
	)
	_chk_walk = _make_checkbox(sec_interact, "允许闲暇时在桌面上自由散步", func(v: bool):
		SakuraSettings.set_value("interaction", "ambient_walk_enabled", v)
	)

	# ── 3. 声音与提示 ──
	var sec_audio := _make_section_card(content, "✦  声音与提示")
	_chk_mute = _make_checkbox(sec_audio, "全局静音", func(v: bool):
		SakuraSettings.set_value("audio", "mute_all", v)
	)

	var sfx_row := HBoxContainer.new()
	sfx_row.add_theme_constant_override("separation", 8)
	sec_audio.add_child(sfx_row)
	sfx_row.add_child(_make_label("互动音效", 78))
	_sfx_slider = HSlider.new()
	_sfx_slider.min_value = 0.0
	_sfx_slider.max_value = 1.0
	_sfx_slider.step = 0.05
	_sfx_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sfx_slider.value_changed.connect(func(val: float):
		_sfx_val_lbl.text = "%d%%" % int(round(val * 100.0))
		if not _syncing:
			SakuraSettings.set_value("audio", "sfx_volume", val)
	)
	sfx_row.add_child(_sfx_slider)
	_sfx_val_lbl = _make_label("80%", 44)
	_sfx_val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sfx_row.add_child(_sfx_val_lbl)

	var test_snd_btn := Button.new()
	test_snd_btn.text = "试听 ♪"
	_style_button(test_snd_btn, Color("fce0ef"), Color("9b3d6d"))
	test_snd_btn.pressed.connect(func(): SakuraAudio.preview_chime())
	sfx_row.add_child(test_snd_btn)

	var timer_row := HBoxContainer.new()
	timer_row.add_theme_constant_override("separation", 8)
	sec_audio.add_child(timer_row)
	timer_row.add_child(_make_label("陪读风铃", 78))
	_timer_slider = HSlider.new()
	_timer_slider.min_value = 0.0
	_timer_slider.max_value = 1.0
	_timer_slider.step = 0.05
	_timer_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_timer_slider.value_changed.connect(func(val: float):
		_timer_val_lbl.text = "%d%%" % int(round(val * 100.0))
		if not _syncing:
			SakuraSettings.set_value("audio", "timer_volume", val)
	)
	timer_row.add_child(_timer_slider)
	_timer_val_lbl = _make_label("85%", 44)
	_timer_val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	timer_row.add_child(_timer_val_lbl)

	_chk_bubble_snd = _make_checkbox(sec_audio, "弹出说话气泡时播放轻响", func(v: bool):
		SakuraSettings.set_value("audio", "bubble_sound_enabled", v)
	)

	var tts_row := HBoxContainer.new()
	tts_row.add_theme_constant_override("separation", 8)
	sec_audio.add_child(tts_row)
	_chk_tts = _make_checkbox(tts_row, "开启小樱中文语音朗读（Windows 原生 TTS）", func(v: bool):
		SakuraSettings.set_value("audio", "tts_enabled", v)
		if not v:
			SakuraAudio.stop_tts()
	)
	_chk_tts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var test_tts_btn := Button.new()
	test_tts_btn.text = "试听语音 🔊"
	_style_button(test_tts_btn, Color("fce0ef"), Color("9b3d6d"))
	test_tts_btn.pressed.connect(func():
		SakuraAudio.speak_bubble("喵喵你好呀，我是小樱，今天也会一直陪着你哦！", true)
	)
	tts_row.add_child(test_tts_btn)

	# ── 4. 健康关怀提醒 ──
	var sec_care := _make_section_card(content, "✦  健康与作息关怀")
	_chk_water_care = _make_checkbox(sec_care, "开启久坐与喝水提醒（连续使用电脑满设定时长后轻声提醒）", func(v: bool):
		SakuraSettings.set_value("care", "water_reminder_enabled", v)
	)

	var water_row := HBoxContainer.new()
	water_row.add_theme_constant_override("separation", 8)
	sec_care.add_child(water_row)
	water_row.add_child(_make_label("提醒间隔", 78))
	_water_slider = HSlider.new()
	_water_slider.min_value = 30.0
	_water_slider.max_value = 120.0
	_water_slider.step = 15.0
	_water_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_water_slider.value_changed.connect(func(val: float):
		var mins := int(round(val))
		_water_val_lbl.text = "%d分" % mins
		if not _syncing:
			SakuraSettings.set_value("care", "water_interval_minutes", mins)
	)
	water_row.add_child(_water_slider)
	_water_val_lbl = _make_label("60分", 44)
	_water_val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	water_row.add_child(_water_val_lbl)

	_chk_night_care = _make_checkbox(sec_care, "开启深夜熬夜温柔提醒（23:30 后每 45 分钟关怀一次）", func(v: bool):
		SakuraSettings.set_value("care", "late_night_care_enabled", v)
	)


func _make_section_card(parent: Control, heading: String) -> VBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _box(Color("fffafd"), Color("f4c2da"), 2, 12, 12))
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)
	var lbl := Label.new()
	lbl.text = heading
	lbl.add_theme_color_override("font_color", Color("9b2f69"))
	lbl.add_theme_font_size_override("font_size", 16)
	box.add_child(lbl)
	return box


func _make_label(caption: String, min_w: float = 0.0) -> Label:
	var lbl := Label.new()
	lbl.text = caption
	if min_w > 0.0:
		lbl.custom_minimum_size.x = min_w
	lbl.add_theme_color_override("font_color", Color("6b3654"))
	lbl.add_theme_font_size_override("font_size", 14)
	return lbl


func _make_checkbox(parent: Control, caption: String, on_toggle: Callable) -> CheckBox:
	var chk := CheckBox.new()
	chk.text = caption
	chk.focus_mode = Control.FOCUS_NONE
	chk.add_theme_color_override("font_color", Color("5a2945"))
	chk.add_theme_color_override("font_hover_color", Color("9b2f69"))
	chk.add_theme_color_override("font_pressed_color", Color("9b2f69"))
	chk.add_theme_font_size_override("font_size", 14)
	chk.toggled.connect(func(pressed: bool):
		if _syncing:
			return
		SakuraAudio.play_sfx("click")
		on_toggle.call(pressed)
	)
	parent.add_child(chk)
	return chk


func _on_zoom_slider_changed(val: float) -> void:
	_zoom_value_lbl.text = "%d%%" % int(round(val * 100.0))
	if _syncing:
		return
	_apply_zoom(val)


func _apply_zoom(val: float) -> void:
	var sakura := _get_sakura()
	if sakura and sakura.has_method("set_zoom"):
		sakura.set_zoom(val, false)
	else:
		SakuraSettings.set_value("window", "pet_zoom", val)


func _select_outfit(outfit_id: String) -> void:
	var sakura := _get_sakura()
	if sakura and sakura.has_method("set_outfit"):
		sakura.set_outfit(outfit_id, true)
	else:
		SakuraSettings.set_value("window", "outfit", outfit_id)
	_refresh_outfit_buttons()


func _get_sakura() -> Node:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("SakuraPet") if scene else null


func _on_external_setting_changed(_section: String, _key: String, _value: Variant) -> void:
	if visible:
		_sync_from_settings()


func _sync_from_settings() -> void:
	_syncing = true
	var z := float(SakuraSettings.get_value("window", "pet_zoom", 1.0))
	_zoom_slider.value = clampf(z, 0.50, 1.50)
	_zoom_value_lbl.text = "%d%%" % int(round(_zoom_slider.value * 100.0))

	_chk_snap_taskbar.button_pressed = bool(SakuraSettings.get_value("window", "snap_to_taskbar", true))
	_chk_lock_pos.button_pressed = bool(SakuraSettings.get_value("window", "lock_position", false))
	_chk_auto_dnd.button_pressed = bool(SakuraSettings.get_value("window", "auto_dnd_fullscreen", true))
	_chk_dnd.button_pressed = bool(SakuraSettings.get_value("window", "dnd_enabled", false))
	_chk_startup.button_pressed = bool(SakuraSettings.get_value("window", "launch_on_startup", false))

	_chk_wheel_zoom.button_pressed = bool(SakuraSettings.get_value("interaction", "ctrl_wheel_zoom", true))
	_chk_walk.button_pressed = bool(SakuraSettings.get_value("interaction", "ambient_walk_enabled", true))

	_chk_mute.button_pressed = bool(SakuraSettings.get_value("audio", "mute_all", false))
	_sfx_slider.value = clampf(float(SakuraSettings.get_value("audio", "sfx_volume", 0.8)), 0.0, 1.0)
	_sfx_val_lbl.text = "%d%%" % int(round(_sfx_slider.value * 100.0))
	_timer_slider.value = clampf(float(SakuraSettings.get_value("audio", "timer_volume", 0.85)), 0.0, 1.0)
	_timer_val_lbl.text = "%d%%" % int(round(_timer_slider.value * 100.0))
	_chk_bubble_snd.button_pressed = bool(SakuraSettings.get_value("audio", "bubble_sound_enabled", false))
	if _chk_tts:
		_chk_tts.button_pressed = bool(SakuraSettings.get_value("audio", "tts_enabled", false))

	if _chk_water_care:
		_chk_water_care.button_pressed = bool(SakuraSettings.get_value("care", "water_reminder_enabled", false))
	if _water_slider:
		_water_slider.value = clampf(float(SakuraSettings.get_value("care", "water_interval_minutes", 60)), 30.0, 120.0)
		_water_val_lbl.text = "%d分" % int(round(_water_slider.value))
	if _chk_night_care:
		_chk_night_care.button_pressed = bool(SakuraSettings.get_value("care", "late_night_care_enabled", true))

	_refresh_outfit_buttons()
	_refresh_mode_buttons()
	_syncing = false


func _refresh_outfit_buttons() -> void:
	var cur := str(SakuraSettings.get_value("window", "outfit", "default_pink"))
	for oid: String in _outfit_buttons.keys():
		var btn: Button = _outfit_buttons[oid]
		if oid == cur:
			_style_button(btn, Color("ed78ad"), Color.WHITE)
		else:
			_style_button(btn, Color("fce0ef"), Color("9b3d6d"))


func _refresh_mode_buttons() -> void:
	var cur := str(SakuraSettings.get_value("interaction", "left_click_mode", "menu"))
	for mid: String in _left_mode_buttons.keys():
		var btn: Button = _left_mode_buttons[mid]
		if mid == cur:
			_style_button(btn, Color("ed78ad"), Color.WHITE)
		else:
			_style_button(btn, Color("fce0ef"), Color("9b3d6d"))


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
	button.add_theme_color_override("font_color", font_color)
	button.add_theme_color_override("font_hover_color", font_color)
	button.add_theme_color_override("font_pressed_color", font_color)
