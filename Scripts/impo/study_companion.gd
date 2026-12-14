extends Node
## 小樱的陪读与备忘手账（PRD P3-1 & P3-2）
## 包含：
## 1. 自定义时长番茄钟 + 当前专注任务标签联动
## 2. 苹果备忘录（Apple Notes）风格任务清单：左侧圆点从空心(○)变实心(●)，文字自动绘制清晰横线(删除线)并保留成就记录
## 3. 今日完成事件统计 + 本地桌面活跃时间、连续久坐时长、前台应用 Top 5 与近 7 日统计看板

enum StudyPhase { IDLE, FOCUS, BREAK, PAUSED }
enum TabPage { CHECKLIST, STATS }

const ENCOURAGE_INTERVAL := 600.0
const PANEL_SIZE := Vector2(372, 488)
const WARM_TINT := Color(1.0, 0.965, 0.92)
const PINK_BG := Color("fff1f8")
const CARD_BG := Color("fffafd")
const PINK_BORDER := Color("ef70ab")
const SOFT_BORDER := Color("f3bed7")
const TEXT_COLOR := Color("7d315c")
const MUTED_DONE_COLOR := Color("a98297")
const STRIKE_LINE_COLOR := Color("c46e99")

const FINISH_LINES: Array[String] = [
	"这一程专注圆满完成啦，喝口水歇一歇吧！",
	"哇，又稳稳陪你走完一轮专注咯！",
	"今天也很努力呢，我一直在旁边陪着你哦。",
]
const BREAK_LINES: Array[String] = [
	"休息时间到啦，起来活动一下肩膀吧～",
	"歇会儿也挺好，下一程我们继续加油！",
]
const ENCOURAGE_LINES: Array[String] = [
	"陪你读到这儿了，节奏真稳。",
	"房间里安安静静的，只有努力的声音。",
	"我会小声待在旁边陪着你的。",
	"慢慢来就好，每一步都算数哦。",
]


## 苹果备忘录风格左侧圆点控件：未完成绘制空心圆圈(○)，已完成绘制饱满实心圆点(●)
class AppleCircleToggle extends Control:
	signal toggled_request()

	var is_done := false:
		set(value):
			is_done = value
			queue_redraw()
	var _hovered := false

	func _init() -> void:
		custom_minimum_size = Vector2(26, 28)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func():
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func():
			_hovered = false
			queue_redraw()
		)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			toggled_request.emit()
			accept_event()

	func _draw() -> void:
		var center := Vector2(size.x * 0.5, size.y * 0.5)
		var radius := 8.0
		if is_done:
			# 实心圆点（●）：外层柔光圈 + 饱满樱花粉实心圆
			draw_circle(center, radius + 2.0, Color(0.93, 0.38, 0.64, 0.20))
			draw_circle(center, radius, Color("e85597"))
			draw_circle(center, 3.2, Color("fff5fa"))
		else:
			# 空心圆圈（○）：悬停时微微高亮预览
			if _hovered:
				draw_circle(center, radius, Color(0.94, 0.45, 0.68, 0.14))
			var ring_col := Color("d94f8e") if _hovered else Color("d17ba3")
			draw_arc(center, radius, 0.0, TAU, 28, ring_col, 2.0, true)


## 苹果备忘录风格带删除横线（Strikethrough）的任务文本控件：点击文字同样可切换完成状态
class AppleStrikeText extends Control:
	signal clicked()

	var task_text := ""
	var is_done := false
	var pixel_font: Font
	var font_size := 14
	var _label: Label

	func _init(font_ref: Font = null) -> void:
		pixel_font = font_ref
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		custom_minimum_size = Vector2(120, 28)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

		_label = Label.new()
		_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.clip_text = true
		_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if pixel_font:
			_label.add_theme_font_override("font", pixel_font)
		_label.add_theme_font_size_override("font_size", font_size)
		add_child(_label)
		resized.connect(queue_redraw)

	func setup(text_val: String, done_val: bool) -> void:
		task_text = text_val
		is_done = done_val
		if _label:
			_label.text = task_text
			_label.add_theme_color_override("font_color", MUTED_DONE_COLOR if is_done else TEXT_COLOR)
		tooltip_text = task_text + ("\n（已完成 · 点击取消划线）" if is_done else "\n（点击圆点或文字完成并划线）")
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			clicked.emit()
			accept_event()

	func _draw() -> void:
		if not is_done or task_text.is_empty():
			return
		var f: Font = pixel_font if pixel_font != null else ThemeDB.fallback_font
		if f == null:
			return
		var raw_w := f.get_string_size(task_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var line_w := clampf(raw_w + 2.0, 12.0, maxf(12.0, size.x - 2.0))
		var mid_y := roundf(size.y * 0.52)
		# 绘制苹果备忘录标志性的水平完成横线
		draw_line(Vector2(0.0, mid_y), Vector2(line_w, mid_y), STRIKE_LINE_COLOR, 2.0, false)


var pet: Node
var phase: int = StudyPhase.IDLE
var prev_phase: int = StudyPhase.FOCUS
var phase_left := 25.0 * 60.0
var _current_round_minutes := 25
var encourage_countdown := ENCOURAGE_INTERVAL

var panel: Panel
var pixel_font: Font
var current_tab: int = TabPage.CHECKLIST

var phase_label: Label
var tab_checklist_btn: Button
var tab_stats_btn: Button
var checklist_page: VBoxContainer
var stats_page: VBoxContainer

var time_label: Label
var run_button: Button
var duration_row: HBoxContainer
var preset_buttons: Dictionary = {}
var ambience_buttons: Dictionary = {}
var focus_target_label: Label
var complete_focus_btn: Button
var custom_tag_input: LineEdit

var todo_summary_badge: Label
var clear_done_btn: Button
var todo_input: LineEdit
var todo_list_box: VBoxContainer

var stat_done_val: Label
var stat_done_sub: Label
var stat_active_val: Label
var stat_active_sub: Label
var stat_focus_val: Label
var stat_focus_sub: Label
var top_apps_box: VBoxContainer
var history_7d_box: VBoxContainer

var _last_displayed_sec := -1
var _user_dragged_pos := false
var _dragging_panel := false
var _drag_offset := Vector2.ZERO


func _init(pet_node: Node) -> void:
	pet = pet_node


func _ready() -> void:
	_current_round_minutes = ProductivityStore.get_focus_minutes_setting()
	phase_left = float(_current_round_minutes) * 60.0
	_build_panel()

	ProductivityStore.todos_updated.connect(_refresh_todos_ui)
	ProductivityStore.todo_completed.connect(_on_todo_completed_celebrate)
	ProductivityStore.stats_updated.connect(_on_stats_updated)
	ProductivityStore.active_focus_task_changed.connect(func(_id: String, _txt: String):
		_refresh_focus_target_ui()
	)
	_refresh_all_ui()


func _exit_tree() -> void:
	if panel:
		InputRegionManager.set_pointer_capture(panel.get_instance_id(), false)
		InputRegionManager.unregister_control(panel)


func active() -> bool:
	return phase == StudyPhase.FOCUS or phase == StudyPhase.BREAK


func _process(_delta: float) -> void:
	if panel != null and panel.visible and not _user_dragged_pos and not _dragging_panel:
		_update_panel_position()
	if not active():
		return
	phase_left -= _delta
	if panel != null and panel.visible and int(maxf(ceilf(phase_left), 0.0)) != _last_displayed_sec:
		_update_time_label()
	if phase == StudyPhase.FOCUS:
		encourage_countdown -= _delta
		if encourage_countdown <= 0.0:
			encourage_countdown = ENCOURAGE_INTERVAL
			var focus_txt := ProductivityStore.get_active_focus_text()
			if focus_txt != "":
				pet.show_bubble("正在陪%s推进「%s」，节奏很棒哦！" % [OllamaMemory.user_nickname(), focus_txt])
			else:
				pet.show_bubble(ENCOURAGE_LINES.pick_random())
	if phase_left <= 0.0:
		_phase_finished()


func toggle_panel() -> void:
	if panel == null:
		return
	panel.visible = not panel.visible
	if panel.visible:
		if not _user_dragged_pos:
			_update_panel_position()
		else:
			_clamp_panel_to_screen()
		_refresh_all_ui()


func open_stats_tab() -> void:
	if panel == null:
		return
	panel.visible = true
	if not _user_dragged_pos:
		_update_panel_position()
	else:
		_clamp_panel_to_screen()
	_switch_tab(TabPage.STATS)


func start_study() -> void:
	if panel == null:
		return
	panel.visible = true
	if not _user_dragged_pos:
		_update_panel_position()
	else:
		_clamp_panel_to_screen()
	_switch_tab(TabPage.CHECKLIST)
	_refresh_all_ui()
	if active() or phase == StudyPhase.PAUSED:
		return
	_on_run_pressed()


func _switch_tab(tab: int) -> void:
	current_tab = tab
	if checklist_page:
		checklist_page.visible = (tab == TabPage.CHECKLIST)
	if stats_page:
		stats_page.visible = (tab == TabPage.STATS)
	if tab_checklist_btn:
		_apply_tab_style(tab_checklist_btn, tab == TabPage.CHECKLIST)
	if tab_stats_btn:
		_apply_tab_style(tab_stats_btn, tab == TabPage.STATS)
	if tab == TabPage.STATS:
		_refresh_stats_ui()
	else:
		_refresh_todos_ui()


func _phase_finished() -> void:
	SakuraAudio.play_timer_chime()
	if phase == StudyPhase.FOCUS:
		var focus_txt := ProductivityStore.get_active_focus_text()
		var gain := ProductivityStore.record_focus_session(_current_round_minutes, true)
		if pet.get("effects") and pet.effects.has_method("spawn_sparkles"):
			pet.effects.spawn_sparkles(5)
		if focus_txt != "":
			pet.show_bubble("「%s」专注 %d 分钟达成！(+%d 陪伴值) 休息一下吧～" % [focus_txt, _current_round_minutes, gain])
		else:
			pet.show_bubble("%s (+%d 陪伴值)" % [FINISH_LINES.pick_random(), gain])
		var break_sec := float(ProductivityStore.get_break_minutes_setting()) * 60.0
		_enter_phase(StudyPhase.BREAK, break_sec)
	else:
		pet.show_bubble(BREAK_LINES.pick_random())
		_current_round_minutes = ProductivityStore.get_focus_minutes_setting()
		_enter_phase(StudyPhase.FOCUS, float(_current_round_minutes) * 60.0)


func _enter_phase(new_phase: int, duration: float) -> void:
	phase = new_phase
	phase_left = duration
	if phase == StudyPhase.FOCUS:
		encourage_countdown = ENCOURAGE_INTERVAL
		_apply_focus_look()
	else:
		_clear_focus_look()
		if phase == StudyPhase.BREAK and pet.has_method("_set_pose"):
			pet._set_pose("rest" if pet.pose_textures.has("rest") else "idle")
	_update_phase_label()
	_update_run_button()
	_update_time_label()
	_refresh_duration_controls()


func _on_run_pressed() -> void:
	SakuraAudio.play_sfx("click")
	if phase == StudyPhase.FOCUS or phase == StudyPhase.BREAK:
		prev_phase = phase
		phase = StudyPhase.PAUSED
		_update_phase_label()
		_update_run_button()
		_refresh_duration_controls()
		return
	if pet.get("mode") == pet.PetMode.SLEEPING:
		pet.show_bubble("先叫醒我再一起专注嘛～")
		return
	var resuming := phase == StudyPhase.PAUSED
	phase = prev_phase if resuming else StudyPhase.FOCUS
	if not resuming:
		_current_round_minutes = ProductivityStore.get_focus_minutes_setting()
		var break_min := ProductivityStore.get_break_minutes_setting()
		phase_left = float(_current_round_minutes if phase == StudyPhase.FOCUS else break_min) * 60.0
		encourage_countdown = ENCOURAGE_INTERVAL
		_apply_focus_look()
		var focus_txt := ProductivityStore.get_active_focus_text()
		if focus_txt != "":
			pet.show_bubble("开始专注「%s」咯，我会安静陪着你的！" % focus_txt)
	_update_phase_label()
	_update_run_button()
	_update_time_label()
	_refresh_duration_controls()


func _on_stop_pressed() -> void:
	SakuraAudio.play_sfx("click")
	_current_round_minutes = ProductivityStore.get_focus_minutes_setting()
	_enter_phase(StudyPhase.IDLE, float(_current_round_minutes) * 60.0)
	phase = StudyPhase.IDLE
	_clear_focus_look()
	encourage_countdown = ENCOURAGE_INTERVAL
	_update_phase_label()
	_update_run_button()
	_update_time_label()
	_refresh_duration_controls()


func _select_focus_preset(focus_min: int, break_min: int) -> void:
	if active():
		return
	SakuraAudio.play_sfx("click")
	ProductivityStore.set_pomodoro_durations(focus_min, break_min)
	_current_round_minutes = ProductivityStore.get_focus_minutes_setting()
	phase = StudyPhase.IDLE
	phase_left = float(_current_round_minutes) * 60.0
	_update_phase_label()
	_update_run_button()
	_update_time_label()
	_refresh_duration_controls()


func _step_custom_focus_minutes(delta_min: int) -> void:
	if active():
		return
	var next_focus := clampi(ProductivityStore.get_focus_minutes_setting() + delta_min, 5, 120)
	var next_break := clampi(int(round(float(next_focus) / 5.0)), 3, 25)
	_select_focus_preset(next_focus, next_break)


func _on_add_todo_submitted(_unused: String = "") -> void:
	if todo_input == null:
		return
	var text_val := todo_input.text.strip_edges()
	if text_val == "":
		return
	SakuraAudio.play_sfx("click")
	todo_input.text = ""
	ProductivityStore.add_todo(text_val, false)


func _on_todo_completed_celebrate(task_text: String, rewarded: bool) -> void:
	SakuraAudio.play_sfx("eat")
	if pet != null:
		var fx = pet.get("effects")
		if fx != null:
			if fx.has_method("spawn_hearts"):
				fx.spawn_hearts(4)
			if fx.has_method("spawn_sparkles"):
				fx.spawn_sparkles(4)
		var counts := ProductivityStore.get_today_todo_counts()
		var done_today := int(counts.get("done_today", 1))
		var nick := OllamaMemory.user_nickname()
		if rewarded:
			pet.show_bubble("太棒啦%s！「%s」完成划掉咯！今天已完成 %d 件事 (+8 陪伴值)" % [nick, task_text, done_today])
		else:
			pet.show_bubble("「%s」重新标记完成啦！今天已完成 %d 件事～" % [task_text, done_today])


func _apply_focus_look() -> void:
	if pet != null and pet.has_method("_set_pose"):
		pet._set_pose("study" if pet.pose_textures.has("study") else "idle")
	_set_look(WARM_TINT)


func _clear_focus_look() -> void:
	_set_look(Color.WHITE)
	if pet != null and pet.get("mode") != pet.PetMode.SLEEPING and pet.has_method("_set_pose"):
		pet._set_pose("idle")


func _set_look(color: Color) -> void:
	for layer in [pet.get("body"), pet.get("wings"), pet.get("staff_effects")]:
		if layer is CanvasItem:
			layer.modulate = color


func _on_header_gui_input(event: InputEvent) -> void:
	if panel == null:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging_panel = true
			_user_dragged_pos = true
			_drag_offset = panel.get_global_mouse_position() - panel.global_position
			InputRegionManager.set_pointer_capture(panel.get_instance_id(), true)
		else:
			_dragging_panel = false
			InputRegionManager.set_pointer_capture(panel.get_instance_id(), false)
	elif event is InputEventMouseMotion and _dragging_panel:
		panel.position = panel.get_global_mouse_position() - _drag_offset
		_clamp_panel_to_screen()


func _build_panel() -> void:
	var layer: Node = pet._get_ui_layer() if pet.has_method("_get_ui_layer") else null
	if layer == null and pet.get_tree().current_scene != null:
		layer = pet.get_tree().current_scene.get_node_or_null("CanvasLayer2")
	if layer == null:
		return
	pixel_font = load("res://assets/fonts/unifont-17.0.04.otf")

	panel = Panel.new()
	panel.name = "StudyNotebookPanel"
	panel.size = PANEL_SIZE
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.visible = false
	panel.add_theme_stylebox_override("panel", _panel_style())
	layer.add_child(panel)
	InputRegionManager.register_control(panel, 4.0)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	root.add_theme_constant_override("separation", 8)
	panel.add_child(root)

	# ── 顶部可拖拽标题栏 ──
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 6)
	top_row.mouse_filter = Control.MOUSE_FILTER_STOP
	top_row.mouse_default_cursor_shape = Control.CURSOR_MOVE
	top_row.gui_input.connect(_on_header_gui_input)
	root.add_child(top_row)

	phase_label = _make_label("✦ 小樱的陪读与备忘手账", 15, HORIZONTAL_ALIGNMENT_LEFT)
	phase_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(phase_label)

	var close_button := _make_button("×", Vector2(28, 26), 15)
	close_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	close_button.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		panel.visible = false
	)
	top_row.add_child(close_button)

	# ── 双页签切换栏 ──
	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 6)
	root.add_child(tab_bar)

	tab_checklist_btn = _make_button("📝 专注与备忘清单", Vector2(150, 30), 13)
	tab_checklist_btn.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		_switch_tab(TabPage.CHECKLIST)
	)
	tab_bar.add_child(tab_checklist_btn)

	tab_stats_btn = _make_button("📊 今日与桌面统计", Vector2(150, 30), 13)
	tab_stats_btn.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		_switch_tab(TabPage.STATS)
	)
	tab_bar.add_child(tab_stats_btn)

	# ══════════════════════════════════════════════════
	# 页签 1：番茄钟专注 + 苹果备忘录风格任务清单
	# ══════════════════════════════════════════════════
	checklist_page = VBoxContainer.new()
	checklist_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	checklist_page.add_theme_constant_override("separation", 8)
	root.add_child(checklist_page)

	# 1A. 番茄钟与专注任务标签卡片
	var timer_card := PanelContainer.new()
	timer_card.add_theme_stylebox_override("panel", _card_style(CARD_BG, SOFT_BORDER, 8))
	checklist_page.add_child(timer_card)

	var timer_vbox := VBoxContainer.new()
	timer_vbox.add_theme_constant_override("separation", 6)
	timer_card.add_child(timer_vbox)

	var clock_row := HBoxContainer.new()
	clock_row.add_theme_constant_override("separation", 8)
	timer_vbox.add_child(clock_row)

	time_label = _make_label("25:00", 26, HORIZONTAL_ALIGNMENT_LEFT)
	time_label.custom_minimum_size = Vector2(92, 32)
	clock_row.add_child(time_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clock_row.add_child(spacer)

	run_button = _make_button("开始专注", Vector2(88, 32), 13)
	run_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	run_button.pressed.connect(_on_run_pressed)
	clock_row.add_child(run_button)

	var stop_button := _make_button("重置", Vector2(58, 32), 13)
	stop_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	stop_button.pressed.connect(_on_stop_pressed)
	clock_row.add_child(stop_button)

	# 番茄钟时长快捷预设 + 微调行
	duration_row = HBoxContainer.new()
	duration_row.add_theme_constant_override("separation", 4)
	timer_vbox.add_child(duration_row)

	var dur_hint := _make_label("时长:", 12, HORIZONTAL_ALIGNMENT_LEFT)
	dur_hint.add_theme_color_override("font_color", Color("9c5b7e"))
	duration_row.add_child(dur_hint)

	for pair in [[15, 3], [25, 5], [45, 10], [60, 10]]:
		var f_min := int(pair[0])
		var b_min := int(pair[1])
		var pbtn := _make_button("%dm" % f_min, Vector2(44, 24), 12)
		pbtn.pressed.connect(func(): _select_focus_preset(f_min, b_min))
		duration_row.add_child(pbtn)
		preset_buttons[f_min] = pbtn

	var minus_btn := _make_button("-5", Vector2(34, 24), 12)
	minus_btn.tooltip_text = "减少 5 分钟专注时长"
	minus_btn.pressed.connect(func(): _step_custom_focus_minutes(-5))
	duration_row.add_child(minus_btn)

	var plus_btn := _make_button("+5", Vector2(34, 24), 12)
	plus_btn.tooltip_text = "增加 5 分钟专注时长"
	plus_btn.pressed.connect(func(): _step_custom_focus_minutes(5))
	duration_row.add_child(plus_btn)

	# 陪读专注白噪音氛围切换条（v1.2）
	var amb_row := HBoxContainer.new()
	amb_row.add_theme_constant_override("separation", 4)
	timer_vbox.add_child(amb_row)
	var amb_hint := _make_label("氛围:", 12, HORIZONTAL_ALIGNMENT_LEFT)
	amb_hint.add_theme_color_override("font_color", Color("9c5b7e"))
	amb_row.add_child(amb_hint)
	for apair in [["off", "静音"], ["rain", "🌧雨声"], ["waves", "🌊海浪"], ["fireplace", "🔥暖炉"]]:
		var aid := str(apair[0])
		var abtn := _make_button(str(apair[1]), Vector2(58, 24), 11)
		abtn.pressed.connect(func():
			SakuraAudio.play_sfx("click")
			SakuraAudio.set_ambience(aid)
			_refresh_ambience_buttons()
		)
		amb_row.add_child(abtn)
		ambience_buttons[aid] = abtn

	# 当前专注任务标签行
	var focus_tag_row := HBoxContainer.new()
	focus_tag_row.add_theme_constant_override("separation", 6)
	timer_vbox.add_child(focus_tag_row)

	focus_target_label = _make_label("🎯 当前专注：未绑定", 13, HORIZONTAL_ALIGNMENT_LEFT)
	focus_target_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	focus_target_label.clip_text = true
	focus_target_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	focus_tag_row.add_child(focus_target_label)

	complete_focus_btn = _make_button("✓ 完成划线", Vector2(84, 24), 12)
	complete_focus_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	complete_focus_btn.visible = false
	complete_focus_btn.pressed.connect(func():
		if ProductivityStore.active_focus_todo_id != "":
			ProductivityStore.toggle_todo(ProductivityStore.active_focus_todo_id)
	)
	focus_tag_row.add_child(complete_focus_btn)

	custom_tag_input = LineEdit.new()
	custom_tag_input.placeholder_text = "🎯 输入自由专注标签，或在下方清单点 🎯 绑定..."
	custom_tag_input.add_theme_font_size_override("font_size", 12)
	if pixel_font:
		custom_tag_input.add_theme_font_override("font", pixel_font)
	_style_input(custom_tag_input)
	custom_tag_input.text_submitted.connect(func(txt: String):
		ProductivityStore.set_custom_focus_tag(txt)
		custom_tag_input.release_focus()
	)
	custom_tag_input.focus_exited.connect(func():
		if ProductivityStore.active_focus_todo_id == "":
			ProductivityStore.set_custom_focus_tag(custom_tag_input.text)
	)
	timer_vbox.add_child(custom_tag_input)

	# 1B. 苹果备忘录风格任务清单卡片
	var notes_card := PanelContainer.new()
	notes_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	notes_card.add_theme_stylebox_override("panel", _card_style(CARD_BG, SOFT_BORDER, 9))
	checklist_page.add_child(notes_card)

	var notes_vbox := VBoxContainer.new()
	notes_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	notes_vbox.add_theme_constant_override("separation", 6)
	notes_card.add_child(notes_vbox)

	var notes_header := HBoxContainer.new()
	notes_header.add_theme_constant_override("separation", 6)
	notes_vbox.add_child(notes_header)

	todo_summary_badge = _make_label("● 今日已完成 0 项 · 待办 0 项", 13, HORIZONTAL_ALIGNMENT_LEFT)
	todo_summary_badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	notes_header.add_child(todo_summary_badge)

	clear_done_btn = _make_button("清理已划线", Vector2(78, 24), 12)
	clear_done_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	clear_done_btn.tooltip_text = "归档移除列表中已完成划线的旧事项（不影响今日完成统计数）"
	clear_done_btn.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		ProductivityStore.clear_completed_todos()
	)
	notes_header.add_child(clear_done_btn)

	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 6)
	notes_vbox.add_child(add_row)

	todo_input = LineEdit.new()
	todo_input.placeholder_text = "○ 添加备忘事件（回车保存）..."
	todo_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	todo_input.add_theme_font_size_override("font_size", 13)
	if pixel_font:
		todo_input.add_theme_font_override("font", pixel_font)
	_style_input(todo_input)
	todo_input.text_submitted.connect(_on_add_todo_submitted)
	add_row.add_child(todo_input)

	var add_btn := _make_button("添加", Vector2(54, 28), 13)
	add_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	add_btn.pressed.connect(func(): _on_add_todo_submitted())
	add_row.add_child(add_btn)

	var todo_scroll := ScrollContainer.new()
	todo_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	todo_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	notes_vbox.add_child(todo_scroll)

	todo_list_box = VBoxContainer.new()
	todo_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	todo_list_box.add_theme_constant_override("separation", 4)
	todo_scroll.add_child(todo_list_box)

	# ══════════════════════════════════════════════════
	# 页签 2：今日完成事件与桌面使用时间状况看板
	# ══════════════════════════════════════════════════
	stats_page = VBoxContainer.new()
	stats_page.visible = false
	stats_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stats_page.add_theme_constant_override("separation", 8)
	root.add_child(stats_page)

	var metric_row := HBoxContainer.new()
	metric_row.add_theme_constant_override("separation", 6)
	stats_page.add_child(metric_row)

	var c1 := _build_metric_card(metric_row, "今日完成")
	stat_done_val = c1[0]
	stat_done_sub = c1[1]

	var c2 := _build_metric_card(metric_row, "桌面活跃")
	stat_active_val = c2[0]
	stat_active_sub = c2[1]

	var c3 := _build_metric_card(metric_row, "专注陪读")
	stat_focus_val = c3[0]
	stat_focus_sub = c3[1]

	var stats_scroll := ScrollContainer.new()
	stats_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stats_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stats_page.add_child(stats_scroll)

	var stats_content := VBoxContainer.new()
	stats_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_content.add_theme_constant_override("separation", 8)
	stats_scroll.add_child(stats_content)

	# 前台应用时长排行卡片
	var apps_card := PanelContainer.new()
	apps_card.add_theme_stylebox_override("panel", _card_style(CARD_BG, SOFT_BORDER, 8))
	stats_content.add_child(apps_card)

	var apps_vbox := VBoxContainer.new()
	apps_vbox.add_theme_constant_override("separation", 5)
	apps_card.add_child(apps_vbox)

	var apps_title := _make_label("🖥 今日桌面软件使用时长 Top 5（仅本地统计）", 13, HORIZONTAL_ALIGNMENT_LEFT)
	apps_vbox.add_child(apps_title)

	top_apps_box = VBoxContainer.new()
	top_apps_box.add_theme_constant_override("separation", 5)
	apps_vbox.add_child(top_apps_box)

	# 近 7 日趋势卡片
	var week_card := PanelContainer.new()
	week_card.add_theme_stylebox_override("panel", _card_style(CARD_BG, SOFT_BORDER, 8))
	stats_content.add_child(week_card)

	var week_vbox := VBoxContainer.new()
	week_vbox.add_theme_constant_override("separation", 4)
	week_card.add_child(week_vbox)

	var week_title := _make_label("📅 近 7 日完成事件与桌面活跃记录", 13, HORIZONTAL_ALIGNMENT_LEFT)
	week_vbox.add_child(week_title)

	history_7d_box = VBoxContainer.new()
	history_7d_box.add_theme_constant_override("separation", 3)
	week_vbox.add_child(history_7d_box)

	_switch_tab(TabPage.CHECKLIST)


func _build_metric_card(parent: Control, title_text: String) -> Array[Label]:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _card_style(CARD_BG, SOFT_BORDER, 7))
	parent.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	card.add_child(vb)

	var cap := _make_label(title_text, 12, HORIZONTAL_ALIGNMENT_CENTER)
	cap.add_theme_color_override("font_color", Color("9b5c7d"))
	vb.add_child(cap)

	var val := _make_label("0", 17, HORIZONTAL_ALIGNMENT_CENTER)
	vb.add_child(val)

	var sub := _make_label("-", 11, HORIZONTAL_ALIGNMENT_CENTER)
	sub.add_theme_color_override("font_color", Color("a86f8c"))
	vb.add_child(sub)

	return [val, sub]


func _refresh_all_ui() -> void:
	_update_phase_label()
	_update_run_button()
	_update_time_label()
	_refresh_duration_controls()
	_refresh_focus_target_ui()
	_refresh_todos_ui()
	_refresh_stats_ui()


func _refresh_duration_controls() -> void:
	var cur_focus := ProductivityStore.get_focus_minutes_setting()
	var locked := active()
	for f_min: int in preset_buttons.keys():
		var btn: Button = preset_buttons[f_min]
		btn.disabled = locked
		if f_min == cur_focus:
			_set_btn_colors(btn, Color("ed78ad"), Color("d64d8d"), Color.WHITE)
		else:
			_set_btn_colors(btn, Color("ffe2ef"), PINK_BORDER, TEXT_COLOR)
	_refresh_ambience_buttons()


func _refresh_ambience_buttons() -> void:
	var cur := SakuraAudio.current_ambience
	for aid: String in ambience_buttons.keys():
		var btn: Button = ambience_buttons[aid]
		if aid == cur:
			_set_btn_colors(btn, Color("ed78ad"), Color("d64d8d"), Color.WHITE)
		else:
			_set_btn_colors(btn, Color("ffe2ef"), PINK_BORDER, TEXT_COLOR)


func _refresh_focus_target_ui() -> void:
	if focus_target_label == null:
		return
	var active_id := ProductivityStore.active_focus_todo_id
	var active_txt := ProductivityStore.get_active_focus_text()
	if active_id != "" and active_txt != "":
		focus_target_label.text = "🎯 正在专注：" + active_txt
		complete_focus_btn.visible = true
		if custom_tag_input:
			custom_tag_input.visible = false
	else:
		if active_txt != "":
			focus_target_label.text = "🎯 专注标签：" + active_txt
		else:
			focus_target_label.text = "🎯 当前专注：未绑定清单事项"
		complete_focus_btn.visible = false
		if custom_tag_input:
			custom_tag_input.visible = true
			if not custom_tag_input.has_focus() and custom_tag_input.text != ProductivityStore.custom_focus_tag:
				custom_tag_input.text = ProductivityStore.custom_focus_tag


func _refresh_todos_ui() -> void:
	if todo_list_box == null:
		return
	_refresh_focus_target_ui()

	var counts := ProductivityStore.get_today_todo_counts()
	var done_today := int(counts.get("done_today", 0))
	var open_cnt := int(counts.get("open_count", 0))
	var done_in_list := int(counts.get("done_in_list", 0))
	if todo_summary_badge:
		todo_summary_badge.text = "● 今日已完成 %d 项 · ○ 待办 %d 项" % [done_today, open_cnt]
	if clear_done_btn:
		clear_done_btn.visible = done_in_list > 0

	for child in todo_list_box.get_children():
		child.queue_free()

	if ProductivityStore.todos.is_empty():
		var empty_lbl := _make_label("还没有备忘事件哦～\n在上方输入想做的事，完成后点击前面小圆点 ○ 就能画上成就感满满的横线啦！", 12, HORIZONTAL_ALIGNMENT_CENTER)
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.custom_minimum_size.y = 76
		empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_color_override("font_color", Color("a7708c"))
		todo_list_box.add_child(empty_lbl)
		return

	var shown_completed_divider := false
	for item: Dictionary in ProductivityStore.todos:
		var tid := str(item.get("id", ""))
		var ttext := str(item.get("text", ""))
		var is_done := bool(item.get("done", false))
		var focus_logged := int(item.get("focus_minutes", 0))

		if is_done and not shown_completed_divider and open_cnt > 0:
			shown_completed_divider = true
			var div := _make_label("── 已完成事件（点击圆点可撤销） ──", 11, HORIZONTAL_ALIGNMENT_CENTER)
			div.add_theme_color_override("font_color", Color("b88aa2"))
			todo_list_box.add_child(div)

		var row_panel := PanelContainer.new()
		var is_pinned := (not is_done and ProductivityStore.active_focus_todo_id == tid)
		var row_bg := Color("ffe8f3") if is_pinned else (Color("faf2f6") if is_done else Color("fffdfd"))
		var row_bd := Color("eb6ba8") if is_pinned else Color("f2d3e2")
		row_panel.add_theme_stylebox_override("panel", _card_style(row_bg, row_bd, 5))
		todo_list_box.add_child(row_panel)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row_panel.add_child(row)

		# 左侧苹果备忘录圆点（空心 ○ -> 实心 ●）
		var circle := AppleCircleToggle.new()
		circle.is_done = is_done
		circle.tooltip_text = "取消完成划线" if is_done else "标记为已完成（画横线）"
		circle.toggled_request.connect(func():
			ProductivityStore.toggle_todo(tid)
		)
		row.add_child(circle)

		# 中间支持完成横线（删除线）的任务文本
		var strike_txt := AppleStrikeText.new(pixel_font)
		strike_txt.setup(ttext, is_done)
		strike_txt.clicked.connect(func():
			ProductivityStore.toggle_todo(tid)
		)
		row.add_child(strike_txt)

		if focus_logged > 0:
			var fbadge := _make_label("%dm" % focus_logged, 11, HORIZONTAL_ALIGNMENT_RIGHT)
			fbadge.add_theme_color_override("font_color", Color("b36b90"))
			row.add_child(fbadge)

		if not is_done:
			var pin_btn := _make_button("🎯", Vector2(28, 24), 12)
			pin_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
			pin_btn.tooltip_text = "正在专注此事件" if is_pinned else "绑定为当前番茄钟专注任务"
			if is_pinned:
				_set_btn_colors(pin_btn, Color("ed78ad"), Color("d64d8d"), Color.WHITE)
			pin_btn.pressed.connect(func():
				SakuraAudio.play_sfx("click")
				if ProductivityStore.active_focus_todo_id == tid:
					ProductivityStore.set_active_focus_todo("")
				else:
					ProductivityStore.set_active_focus_todo(tid)
			)
			row.add_child(pin_btn)

		var del_btn := _make_button("×", Vector2(24, 24), 13)
		del_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
		del_btn.tooltip_text = "删除此条备忘"
		del_btn.pressed.connect(func():
			SakuraAudio.play_sfx("click")
			ProductivityStore.delete_todo(tid)
		)
		row.add_child(del_btn)


func _on_stats_updated() -> void:
	if panel != null and panel.visible and current_tab == TabPage.STATS:
		_refresh_stats_ui()


func _refresh_stats_ui() -> void:
	if stat_done_val == null:
		return
	var summary := ProductivityStore.get_today_summary()
	var done_today := int(summary.get("tasks_done", 0))
	var all_done := int(summary.get("all_time_tasks_done", done_today))
	var active_sec := int(summary.get("active_seconds", 0))
	var idle_sec := int(summary.get("idle_seconds", 0))
	var cont_min := int(summary.get("continuous_minutes", 0))
	var focus_min := int(summary.get("focus_minutes", 0))
	var focus_rounds := int(summary.get("focus_rounds", 0))

	stat_done_val.text = "%d 项" % done_today
	stat_done_sub.text = "累计完成 %d" % all_done

	stat_active_val.text = _format_duration_sec(active_sec)
	stat_active_sub.text = "连续 %dm · 闲置 %s" % [cont_min, _format_duration_sec(idle_sec)]

	stat_focus_val.text = "%d 分钟" % focus_min
	stat_focus_sub.text = "今日 %d 轮 · 陪伴 %d" % [focus_rounds, int(SakuraState.data.get("companion_value", 0))]

	# Top 5 桌面软件使用情况
	for child in top_apps_box.get_children():
		child.queue_free()

	var top_apps := ProductivityStore.get_top_apps_today(5)
	if top_apps.is_empty():
		var wait_lbl := _make_label("正在安静记录前台窗口活跃时间（每 5 秒采样一次，切换到其他软件即可看到统计）～", 12, HORIZONTAL_ALIGNMENT_LEFT)
		wait_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		wait_lbl.add_theme_color_override("font_color", Color("a7708c"))
		top_apps_box.add_child(wait_lbl)
	else:
		for app_info: Dictionary in top_apps:
			var app_vbox := VBoxContainer.new()
			app_vbox.add_theme_constant_override("separation", 2)
			top_apps_box.add_child(app_vbox)

			var header_r := HBoxContainer.new()
			app_vbox.add_child(header_r)

			var aname := _make_label(str(app_info.get("name", "应用")), 12, HORIZONTAL_ALIGNMENT_LEFT)
			aname.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			header_r.add_child(aname)

			var sec := int(app_info.get("seconds", 0))
			var ratio := float(app_info.get("ratio", 0.0))
			var atime := _make_label("%s (%d%%)" % [_format_duration_sec(sec), int(round(ratio * 100.0))], 12, HORIZONTAL_ALIGNMENT_RIGHT)
			atime.add_theme_color_override("font_color", Color("9c577b"))
			header_r.add_child(atime)

			var bar := ProgressBar.new()
			bar.min_value = 0.0
			bar.max_value = 100.0
			bar.value = clampf(ratio * 100.0, 4.0, 100.0)
			bar.show_percentage = false
			bar.custom_minimum_size.y = 7
			var bg_sb := StyleBoxFlat.new()
			bg_sb.bg_color = Color("f9dfec")
			bg_sb.set_corner_radius_all(4)
			var fg_sb := StyleBoxFlat.new()
			fg_sb.bg_color = Color("ec6aa7")
			fg_sb.set_corner_radius_all(4)
			bar.add_theme_stylebox_override("background", bg_sb)
			bar.add_theme_stylebox_override("fill", fg_sb)
			app_vbox.add_child(bar)

	# 近 7 日趋势
	for child in history_7d_box.get_children():
		child.queue_free()

	var days := ProductivityStore.get_last_7_days()
	var today_str := Time.get_date_string_from_system()
	for d: Dictionary in days:
		var d_row := HBoxContainer.new()
		d_row.add_theme_constant_override("separation", 6)
		history_7d_box.add_child(d_row)

		var is_today: bool = str(d.get("date", "")) == today_str
		var day_caption := (str(d.get("short", "")) + " 今日") if is_today else str(d.get("short", ""))
		var dlbl := _make_label(day_caption, 12, HORIZONTAL_ALIGNMENT_LEFT)
		dlbl.custom_minimum_size.x = 76
		if is_today:
			dlbl.add_theme_color_override("font_color", Color("d43f84"))
		d_row.add_child(dlbl)

		var detail := "● 完成 %d 项  ·  ⏱ 专注 %dm  ·  🖥 活跃 %dm" % [
			int(d.get("tasks_done", 0)),
			int(d.get("focus_min", 0)),
			int(d.get("active_min", 0)),
		]
		var rlbl := _make_label(detail, 12, HORIZONTAL_ALIGNMENT_RIGHT)
		rlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if not is_today:
			rlbl.add_theme_color_override("font_color", Color("9a6581"))
		d_row.add_child(rlbl)


func _format_duration_sec(total_sec: int) -> String:
	if total_sec <= 0:
		return "0分"
	if total_sec < 60:
		return "%d秒" % total_sec
	var mins := int(floor(float(total_sec) / 60.0))
	if mins < 60:
		return "%d分" % mins
	var hrs := mins / 60
	var rem := mins % 60
	return "%dh %dm" % [hrs, rem]


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PINK_BG
	style.border_color = PINK_BORDER
	style.set_border_width_all(3)
	style.set_corner_radius_all(14)
	style.anti_aliasing = true
	style.shadow_color = Color(0.45, 0.12, 0.30, 0.24)
	style.shadow_size = 7
	style.shadow_offset = Vector2(0, 3)
	return style


func _card_style(bg: Color, border: Color, pad: int = 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.content_margin_left = pad
	style.content_margin_right = pad
	style.content_margin_top = pad
	style.content_margin_bottom = pad
	return style


func _style_input(field: LineEdit) -> void:
	var normal := _card_style(Color("fffdfd"), Color("e8a6c7"), 6)
	var focus := _card_style(Color.WHITE, Color("de5498"), 6)
	field.add_theme_stylebox_override("normal", normal)
	field.add_theme_stylebox_override("focus", focus)
	field.add_theme_color_override("font_color", TEXT_COLOR)
	field.add_theme_color_override("font_placeholder_color", Color("b28099"))


func _make_label(text_value: String, font_size: int, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var label := Label.new()
	label.text = text_value
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", TEXT_COLOR)
	if pixel_font:
		label.add_theme_font_override("font", pixel_font)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_button(caption: String, min_size: Vector2 = Vector2(76, 30), font_size: int = 13) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = min_size
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", font_size)
	if pixel_font:
		button.add_theme_font_override("font", pixel_font)
	_set_btn_colors(button, Color("ffe2ef"), PINK_BORDER, TEXT_COLOR)
	return button


func _set_btn_colors(button: Button, bg: Color, border: Color, fg: Color) -> void:
	button.add_theme_color_override("font_color", fg)
	button.add_theme_color_override("font_hover_color", fg)
	button.add_theme_color_override("font_pressed_color", fg)
	button.add_theme_color_override("font_disabled_color", fg.lerp(Color.WHITE, 0.45))
	button.add_theme_stylebox_override("normal", _button_style(bg, border))
	button.add_theme_stylebox_override("hover", _button_style(bg.lightened(0.06), border.darkened(0.08)))
	button.add_theme_stylebox_override("pressed", _button_style(bg.darkened(0.08), border.darkened(0.16)))
	button.add_theme_stylebox_override("disabled", _button_style(bg.lerp(Color.WHITE, 0.35), border.lerp(Color.WHITE, 0.35)))
	button.add_theme_stylebox_override("focus", _button_style(bg, border))


func _apply_tab_style(btn: Button, selected: bool) -> void:
	if selected:
		_set_btn_colors(btn, Color("ed78ad"), Color("d64d8d"), Color.WHITE)
	else:
		_set_btn_colors(btn, Color("fce2ef"), Color("eaa2c5"), TEXT_COLOR)


func _button_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.anti_aliasing = true
	return style


func _update_panel_position() -> void:
	if panel == null:
		return
	var screen: Vector2 = pet._screen_size() if pet.has_method("_screen_size") else pet.get_viewport().get_visible_rect().size
	var zoom := float(pet.get("zoom_factor")) if ("zoom_factor" in pet) else 1.0
	var side_gap := 175.0 * zoom + 14.0
	var target_x: float = pet.global_position.x - side_gap - PANEL_SIZE.x
	if target_x < 12.0:
		target_x = pet.global_position.x + side_gap
	target_x = clampf(target_x, 12.0, maxf(12.0, screen.x - PANEL_SIZE.x - 12.0))
	var target_y := clampf(pet.global_position.y - PANEL_SIZE.y * 0.58, 12.0, maxf(12.0, screen.y - PANEL_SIZE.y - 16.0))
	panel.position = Vector2(target_x, target_y)


func _clamp_panel_to_screen() -> void:
	if panel == null:
		return
	var screen: Vector2 = pet._screen_size() if pet.has_method("_screen_size") else pet.get_viewport().get_visible_rect().size
	panel.position = Vector2(
		clampf(panel.position.x, 8.0, maxf(8.0, screen.x - PANEL_SIZE.x - 8.0)),
		clampf(panel.position.y, 8.0, maxf(8.0, screen.y - PANEL_SIZE.y - 8.0))
	)


func _update_time_label() -> void:
	if time_label == null:
		return
	var total := int(maxf(ceilf(phase_left), 0.0))
	_last_displayed_sec = total
	time_label.text = "%02d:%02d" % [total / 60, total % 60]


func _update_phase_label() -> void:
	if phase_label == null:
		return
	match phase:
		StudyPhase.FOCUS:
			phase_label.text = "✦ 陪读与备忘 · 专注中"
		StudyPhase.BREAK:
			phase_label.text = "✦ 陪读与备忘 · 休息中"
		StudyPhase.PAUSED:
			phase_label.text = "✦ 陪读与备忘 · 已暂停"
		_:
			phase_label.text = "✦ 小樱的陪读与备忘手账"


func _update_run_button() -> void:
	if run_button == null:
		return
	run_button.text = "暂停" if active() else ("继续" if phase == StudyPhase.PAUSED else "开始专注")
