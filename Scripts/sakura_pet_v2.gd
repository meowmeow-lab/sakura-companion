extends Node2D
## 小樱桌宠主控制器（Phase 1：多帧动画器、交互粒子、50%~150% 缩放、任务栏顶边站立吸附、全屏自动静默与音效联动）

enum PetMode { IDLE, WALKING, TALKING, SLEEPING, PETTED, EATING, DRAGGED }

const IDLE_LINES := [
	"喵喵，我在这里呀。",
	"今天也想黏着喵喵一会儿。",
	"唔……刚刚是不是有人偷偷看我？",
	"喵喵累了就休息一下吧，我陪你。",
	"嘿嘿，和喵喵待在一起就很开心。",
	"要不要摸摸我的头呀？",
]
const PET_LINES := ["嘿嘿，再摸一下也可以哦。", "唔……好舒服呀。", "喵喵的手好温暖。", "最喜欢喵喵啦。"]
const FEED_LINES := ["啊呜！是喵喵给我的，好吃！", "嘿嘿，肚肚满足啦。", "谢谢喵喵，我会好好吃掉的！"]
const WAKE_LINES := ["唔……睡得好舒服。喵喵还在呀。"]
const SLEEP_LINES := ["那我靠着喵喵睡一会儿……晚安呀。"]
const OUTFIT_LINES := {
	"default_pink": "换回最熟悉的樱花粉洋装啦，喵喵喜欢吗？",
	"tomoeda_uniform": "锵锵！是友枝小学的水手服校服哦，今天也要元气满满！",
	"starlight_blue_dress": "嘿嘿，换上了天蓝星光魔法裙，是不是很清爽呀？",
}
const AMBIENT_SYSTEM_PROMPT := "只用中文回复，气泡最多两句话，不要提AI、助手、系统、数据等词。你现在的状态数值是真实的——如果饱腹很低，要主动表现出饿、想吃东西；如果精力很低，要表现出困、没精神；如果心情很低，要表现出低落、需要安慰；如果好感度很高，可以更黏人一点。数值正常时才随意闲聊，不用刻意提数值本身，只表现出对应的感觉。"

const BASE_SCALE := Vector2(0.30, 0.30)
const FOOT_FROM_CENTER_PX := 430.0 # 1024x1024 画布中心 Y=512 到脚底基准线 Y=942 的精确像素距离
const TASKBAR_SNAP_THRESHOLD := 72.0
const WINGS_BASE_SCALE := Vector2.ONE
const WINGS_OFFSET := Vector2(0.0, -32.0)

@export var visual_root: Node2D
@export var body: Sprite2D
@export var wings: Sprite2D
@export var staff_effects: Sprite2D

var effects: Node2D
var animator: SakuraAnimator
var pose_textures: Dictionary = {}
var outfit_textures: Dictionary = {}
var current_outfit := "default_pink"
var current_pose := "idle"

var bubble: Panel
var bubble_text: Label
var sleep_label: Label
var status_label: Label
var action_menu: PanelContainer
var quick_chat_bar: PanelContainer
var quick_chat_input: LineEdit
var quick_chat_send_btn: Button
var _quick_chat_waiting := false

var mode := PetMode.IDLE
var zoom_factor := 1.0
var base_position := Vector2.ZERO
var walk_target := Vector2.ZERO
var next_action_at := 0.0
var next_state_save_at := 0.0
var next_fullscreen_poll_at := 0.0
var click_start := Vector2.ZERO
var click_started_at := 0.0
var dragging := false
var _last_drag_pos := Vector2.ZERO
var _drag_tilt := 0.0
var facing_direction := 1.0
var pose_return_at := 0.0
var next_face_at := 0.0
var bubble_generation := 0
var study: Node
var snack_drawer: Panel
var _desktop_hidden := false
var _fullscreen_dnd := false
var _pending_fallback_line := ""


func _ready() -> void:
	effects = get_node_or_null("Effects")
	animator = SakuraAnimator.new()
	animator.load_all(body.texture if body else null)
	pose_textures = animator.first_frames
	outfit_textures = animator.outfit_textures

	zoom_factor = _load_saved_zoom()
	_apply_visual_scale()

	current_outfit = str(SakuraSettings.get_value("window", "outfit", "default_pink"))
	current_outfit = animator.set_outfit(current_outfit, body)

	base_position = _resolve_initial_position()
	position = base_position
	walk_target = position

	var now := _now()
	next_action_at = now + 20.0
	next_state_save_at = now + 20.0
	next_fullscreen_poll_at = now + 3.0
	next_face_at = now + randf_range(4.0, 8.0)

	study = preload("res://Scripts/impo/study_companion.gd").new(self)
	add_child(study)
	_set_pose("idle")
	_create_bubble()

	InputRegionManager.register_rect_provider(get_instance_id(), _get_active_input_rect)
	OllamaMemory.ambient_response_received.connect(_on_ollama_ambient_response)
	OllamaMemory.ambient_request_failed.connect(_on_ollama_ambient_error)
	OllamaMemory.chat_response_received.connect(_on_quick_chat_response)
	OllamaMemory.chat_request_failed.connect(_on_quick_chat_error)
	SakuraSettings.setting_changed.connect(_on_setting_changed)
	SakuraState.state_changed.connect(_update_status)
	SakuraState.level_up.connect(_on_affection_level_up)

	if not bool(SakuraSettings.get_value("window", "first_launch_welcomed", false)):
		SakuraSettings.set_value("window", "first_launch_welcomed", true)
		if not _is_effective_dnd():
			show_bubble("初次见面呀！我是小樱🌸 左键点我展开菜单，F2 聊天、F5 打开备忘手账，右键随时换装哦～")
	elif not _is_effective_dnd():
		show_bubble(DialogueBank.pick_reunion(SakuraState.last_offline_minutes))


func _process(delta: float) -> void:
	if _desktop_hidden:
		return
	var now := _now()
	if now >= next_fullscreen_poll_at:
		next_fullscreen_poll_at = now + 3.0
		_fullscreen_dnd = TransparentWindow.IsForegroundFullscreen()
		SakuraAudio.fullscreen_silenced = _fullscreen_dnd

	_update_pose(now)
	animator.tick(delta, body)
	_animate_layers(now, delta)

	if dragging:
		var mouse_pos := get_global_mouse_position()
		var vx := (mouse_pos.x - _last_drag_pos.x) / maxf(delta, 0.001)
		_drag_tilt = lerpf(_drag_tilt, clampf(vx * 0.00025, -0.14, 0.14), clampf(delta * 14.0, 0.0, 1.0))
		_last_drag_pos = mouse_pos
		position = _clamp_pet_position(mouse_pos)
		base_position = position
	elif mode == PetMode.WALKING:
		_drag_tilt = lerpf(_drag_tilt, 0.0, clampf(delta * 10.0, 0.0, 1.0))
		_walk(delta)
	elif mode != PetMode.SLEEPING:
		_drag_tilt = lerpf(_drag_tilt, 0.0, clampf(delta * 10.0, 0.0, 1.0))
		_idle_motion(now)

	if now >= next_action_at and not dragging and not OllamaMemory.ambient_busy:
		_choose_next_action(now)
	if now >= next_state_save_at:
		_tick_needs()
		next_state_save_at = now + 20.0
	_update_bubble_position()


func _exit_tree() -> void:
	InputRegionManager.set_pointer_capture(get_instance_id(), false)
	InputRegionManager.unregister_rect_provider(get_instance_id())
	if action_menu:
		InputRegionManager.unregister_control(action_menu)
	if quick_chat_bar:
		InputRegionManager.unregister_control(quick_chat_bar)


func _unhandled_input(event: InputEvent) -> void:
	if _desktop_hidden:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F2:
			open_chat()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_F3:
			toggle_sleep()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_F4:
			open_settings()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_F5:
			if study:
				study.toggle_panel()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_ESCAPE and quick_chat_bar and quick_chat_bar.visible:
			_hide_quick_chat()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_ESCAPE and action_menu and action_menu.visible:
			_hide_action_menu()
			get_viewport().set_input_as_handled()
			return

	if not (event is InputEventMouseButton):
		return

	# Ctrl + 滚轮快捷缩放（50% ~ 150%）
	if event.pressed and event.ctrl_pressed and bool(SakuraSettings.get_value("interaction", "ctrl_wheel_zoom", true)):
		if (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN) and _hit_test(get_global_mouse_position()):
			var step := 0.10 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -0.10
			set_zoom(zoom_factor + step, true)
			get_viewport().set_input_as_handled()
			return

	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and _hit_test(get_global_mouse_position()):
		_hide_action_menu()
		_hide_quick_chat()
		SystemTray.popup_context_menu(DisplayServer.mouse_get_position())
		get_viewport().set_input_as_handled()
		return

	if event.button_index != MOUSE_BUTTON_LEFT:
		return

	if event.pressed and _hit_test(get_global_mouse_position()):
		click_start = get_global_mouse_position()
		_last_drag_pos = click_start
		click_started_at = _now()
		get_viewport().set_input_as_handled()
	elif not event.pressed and click_started_at > 0.0:
		var was_dragging := dragging
		dragging = false
		click_started_at = 0.0
		InputRegionManager.set_pointer_capture(get_instance_id(), false)
		if was_dragging:
			mode = PetMode.IDLE
			_set_pose("idle")
			_finish_drop_with_taskbar_snap()
		else:
			# 左键点击小樱本体：直接触发抚摸互动，同时展开/收起极简三按钮胶囊（投喂 / 对话 / 手账）
			var menu_was_open := action_menu != null and action_menu.visible
			pet(not menu_was_open)
			if not menu_was_open:
				_show_action_menu()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if _desktop_hidden:
		return
	if click_started_at > 0.0 and event is InputEventMouseMotion and not dragging:
		if _is_position_locked():
			return
		if event.position.distance_to(click_start) > 12.0:
			var was_sleeping := (mode == PetMode.SLEEPING)
			dragging = true
			mode = PetMode.DRAGGED
			if was_sleeping:
				if sleep_label:
					sleep_label.visible = false
				_set_layer_modulate(Color.WHITE)
				_update_sleep_button()
				_sync_power_mode()
				_sync_effects_speed()
			_last_drag_pos = get_global_mouse_position()
			InputRegionManager.set_pointer_capture(get_instance_id(), true)
			_hide_action_menu()
			show_bubble("哇，飞起来啦！")


func _finish_drop_with_taskbar_snap() -> void:
	var floor_y := _taskbar_stand_y()
	var should_snap := bool(SakuraSettings.get_value("window", "snap_to_taskbar", true)) and absf(base_position.y - floor_y) <= TASKBAR_SNAP_THRESHOLD
	if should_snap:
		base_position.y = floor_y
		var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "position", base_position, 0.18)
		_save_current_position()
		show_bubble("稳稳落在任务栏上啦！")
	else:
		_save_current_position()
		show_bubble("呀，平稳落地啦！谢谢喵喵接住我。")


func set_zoom(new_zoom: float, announce: bool = false) -> void:
	var was_on_floor := absf(base_position.y - _taskbar_stand_y()) <= 14.0
	zoom_factor = clampf(snappedf(new_zoom, 0.05), 0.50, 1.50)
	_apply_visual_scale()
	if was_on_floor and bool(SakuraSettings.get_value("window", "snap_to_taskbar", true)):
		base_position.y = _taskbar_stand_y()
	base_position = _clamp_pet_position(base_position)
	position = base_position
	SakuraSettings.set_value("window", "pet_zoom", zoom_factor)
	SakuraSettings.set_value("window", "pet_scale", BASE_SCALE.x * zoom_factor)
	_save_current_position()
	_update_bubble_position()
	if announce:
		show_bubble("大小调整为 %d%% 啦！" % int(round(zoom_factor * 100.0)))


func _apply_visual_scale() -> void:
	if visual_root:
		visual_root.scale = Vector2(BASE_SCALE.x * zoom_factor * facing_direction, BASE_SCALE.y * zoom_factor)
	if effects and "zoom_scale" in effects:
		effects.zoom_scale = zoom_factor


func _on_setting_changed(section: String, key: String, value: Variant) -> void:
	if section == "window":
		if key == "pet_zoom":
			var target_z := clampf(float(value), 0.50, 1.50)
			if absf(target_z - zoom_factor) > 0.01:
				set_zoom(target_z, false)
		elif key == "outfit":
			var target_o := str(value)
			if target_o != current_outfit:
				set_outfit(target_o, false)
		elif key == "snap_to_taskbar" and bool(value):
			if absf(base_position.y - _taskbar_stand_y()) <= TASKBAR_SNAP_THRESHOLD:
				base_position.y = _taskbar_stand_y()
				position = base_position
				_save_current_position()


func set_desktop_hidden(hidden: bool) -> void:
	_desktop_hidden = hidden
	visible = not hidden
	if hidden:
		dragging = false
		click_started_at = 0.0
		InputRegionManager.set_pointer_capture(get_instance_id(), false)
		_hide_action_menu()
		_hide_quick_chat()
		if bubble:
			bubble.hide()
		if sleep_label:
			sleep_label.hide()
		if status_label:
			status_label.hide()
		if study and study.panel:
			study.panel.hide()
		if snack_drawer:
			snack_drawer.hide()
	else:
		if status_label:
			status_label.show()
		if sleep_label:
			sleep_label.visible = (mode == PetMode.SLEEPING)
	_sync_power_mode()


func summon_to_safe_spot() -> void:
	var screen := _screen_size()
	var target_y := _taskbar_stand_y() if bool(SakuraSettings.get_value("window", "snap_to_taskbar", true)) else (screen.y - 240.0)
	base_position = _clamp_pet_position(Vector2(screen.x * 0.78, target_y))
	position = base_position
	walk_target = position
	if mode == PetMode.WALKING or mode == PetMode.DRAGGED:
		mode = PetMode.IDLE
		_set_pose("idle")
	_save_current_position()
	_update_bubble_position()
	if effects and effects.has_method("spawn_sparkles"):
		effects.spawn_sparkles(5)
	SakuraAudio.play_sfx("wake")
	show_bubble("喵喵召唤我啦，我在这里哦！")


func pet(keep_menu_open: bool = false) -> void:
	if not keep_menu_open:
		_hide_action_menu()
	if mode == PetMode.SLEEPING:
		show_bubble("唔……%s，是你呀……" % OllamaMemory.user_nickname())
		return
	mode = PetMode.PETTED
	_set_pose_for("pet", 1.8)
	SakuraState.record_pet_interaction()
	_update_status()
	SakuraAudio.play_sfx("pet")
	if effects and effects.has_method("spawn_hearts"):
		effects.spawn_hearts(5)
	var eff := _effective_scale()
	var tween := create_tween().set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var pet_scale := Vector2(eff.x * 1.08 * facing_direction, eff.y * 0.94)
	var normal_scale := Vector2(eff.x * facing_direction, eff.y)
	tween.tween_property(visual_root, "scale", pet_scale, 0.10)
	tween.tween_property(visual_root, "scale", normal_scale, 0.30)
	if staff_effects:
		var staff_tween := create_tween().set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		staff_tween.tween_property(staff_effects, "rotation", -0.12, 0.12)
		staff_tween.tween_property(staff_effects, "rotation", 0.0, 0.30)
	_speak_ai("%s刚刚温柔地摸了摸你的头。" % OllamaMemory.user_nickname(), [DialogueBank.pick_pet()])


func open_snack_drawer() -> void:
	_hide_action_menu()
	SakuraAudio.play_sfx("click")
	if snack_drawer:
		snack_drawer.toggle_drawer()


func feed(snack_id: String = "sakura_cookie") -> void:
	feed_snack(snack_id)


func feed_snack(snack_id: String) -> void:
	_hide_action_menu()
	if mode == PetMode.SLEEPING:
		show_bubble("唔……先放在旁边嘛，我醒来就吃……")
		return
	var tx := SakuraState.consume_or_buy_snack(snack_id)
	if not bool(tx.get("ok", false)):
		var reason := str(tx.get("reason", ""))
		if reason == "overfed":
			SakuraAudio.play_sfx("click")
			show_bubble(DialogueBank.pick_eat("overfed"))
		elif reason == "no_funds":
			SakuraAudio.play_sfx("click")
			show_bubble("陪伴值还差一点点哦，陪我专注看会儿书就能攒够啦！")
		elif reason == "locked":
			SakuraAudio.play_sfx("click")
			show_bubble("要等我们的好感度升到 Lv.%d 才能解锁这道点心哦！" % int(tx.get("min_level", 2)))
		return

	var spec: Dictionary = tx.get("snack", {})
	var snack_name := str(spec.get("name", "点心"))
	mode = PetMode.EATING
	_set_pose_for("eat", 2.2)
	_update_status()
	SakuraAudio.play_sfx("eat")
	if effects and effects.has_method("spawn_notes"):
		effects.spawn_notes(5 if snack_id == "sakura_cake" else 4)
	if snack_id == "sakura_cake" and effects and effects.has_method("spawn_hearts"):
		effects.spawn_hearts(3)
	_speak_ai("%s刚刚喂你吃了美味的【%s】。" % [OllamaMemory.user_nickname(), snack_name], [DialogueBank.pick_eat(snack_id)])


func _on_affection_level_up(new_level: int, title: String) -> void:
	SakuraAudio.play_sfx("outfit")
	if effects:
		if effects.has_method("spawn_hearts"):
			effects.spawn_hearts(6)
		if effects.has_method("spawn_sparkles"):
			effects.spawn_sparkles(6)
	show_bubble(DialogueBank.pick_level_up(new_level, title))


func toggle_sleep() -> void:
	_hide_action_menu()
	if study and study.active():
		study._on_stop_pressed()
	if mode == PetMode.SLEEPING:
		mode = PetMode.IDLE
		SakuraState.data["is_sleeping"] = false
		sleep_label.visible = false
		_set_layer_modulate(Color.WHITE)
		_set_pose("idle")
		SakuraAudio.play_sfx("wake")
		_speak_ai("你刚刚睡醒，%s还在你身边。" % OllamaMemory.user_nickname(), [DialogueBank.pick_wake()])
	else:
		mode = PetMode.SLEEPING
		SakuraState.data["is_sleeping"] = true
		sleep_label.visible = not _desktop_hidden
		_set_layer_modulate(Color(0.82, 0.84, 1.0))
		_set_pose("sleep")
		SakuraAudio.play_sfx("sleep")
		_speak_ai("你准备靠着%s睡一会儿了。" % OllamaMemory.user_nickname(), [DialogueBank.pick_sleep()])
	_update_sleep_button()
	_sync_power_mode()
	_sync_effects_speed()
	SakuraState.save_state()


func open_chat() -> void:
	_hide_action_menu()
	SakuraAudio.play_sfx("click")
	if quick_chat_bar == null:
		return
	quick_chat_bar.visible = not quick_chat_bar.visible
	if quick_chat_bar.visible:
		if mode != PetMode.SLEEPING:
			mode = PetMode.TALKING
			_set_pose_for("talk", 1.8)
		if quick_chat_input:
			quick_chat_input.grab_focus()
	else:
		_hide_quick_chat()


func _hide_quick_chat() -> void:
	if quick_chat_bar:
		quick_chat_bar.hide()


func _send_quick_chat(_unused: String = "") -> void:
	if quick_chat_input == null or _quick_chat_waiting:
		return
	var text := quick_chat_input.text.strip_edges()
	if text == "":
		return
	SakuraAudio.play_sfx("click")
	quick_chat_input.text = ""
	if mode == PetMode.SLEEPING:
		toggle_sleep()
	mode = PetMode.TALKING
	_set_pose_for("talk", 2.4)
	_quick_chat_waiting = true
	if quick_chat_send_btn:
		quick_chat_send_btn.disabled = true
	if OllamaMemory.get_provider() != "offline":
		show_bubble("唔……让我想想怎么回答你呀～")
	OllamaMemory.ask_chat(text)


func _on_quick_chat_response(reply: String) -> void:
	_quick_chat_waiting = false
	if quick_chat_send_btn:
		quick_chat_send_btn.disabled = false
	if quick_chat_bar and quick_chat_bar.visible:
		show_bubble(reply)
		if quick_chat_input:
			quick_chat_input.grab_focus()


func _on_quick_chat_error(_message: String) -> void:
	_quick_chat_waiting = false
	if quick_chat_send_btn:
		quick_chat_send_btn.disabled = false
	if quick_chat_bar and quick_chat_bar.visible:
		show_bubble(DialogueBank.pick_chat_fallback(""))


func _show_action_menu() -> void:
	if action_menu == null or _desktop_hidden:
		return
	_hide_quick_chat()
	action_menu.show()


func open_settings() -> void:
	_hide_action_menu()
	SakuraAudio.play_sfx("click")
	var root: Node = get_parent() if (get_parent() and get_parent().has_method("toggle_settings_panel")) else get_tree().current_scene
	if root and root.has_method("toggle_settings_panel"):
		root.toggle_settings_panel()


func open_organizer() -> void:
	_hide_action_menu()
	SakuraAudio.play_sfx("click")
	var root: Node = get_parent() if (get_parent() and get_parent().has_method("toggle_organizer_panel")) else get_tree().current_scene
	if root and root.has_method("toggle_organizer_panel"):
		root.toggle_organizer_panel()


func toggle_action_menu() -> void:
	if action_menu == null or _desktop_hidden:
		return
	action_menu.visible = not action_menu.visible
	if action_menu.visible:
		_hide_quick_chat()


func _hide_action_menu() -> void:
	if action_menu:
		action_menu.hide()


func show_bubble(message: String) -> void:
	if bubble == null or _desktop_hidden:
		return
	if mode == PetMode.IDLE or mode == PetMode.WALKING or mode == PetMode.TALKING:
		mode = PetMode.TALKING
		_set_pose_for("talk", clampf(2.0 + message.length() * 0.03, 2.0, 5.0))
	bubble_generation += 1
	var this_generation := bubble_generation
	bubble_text.text = message
	bubble.visible = true
	bubble.modulate.a = 1.0
	SakuraAudio.play_bubble_tick()
	SakuraAudio.speak_bubble(message)
	var tween := create_tween()
	tween.tween_interval(clampf(4.0 + message.length() * 0.045, 4.0, 11.0))
	tween.tween_property(bubble, "modulate:a", 0.0, 0.35)
	tween.tween_callback(func():
		if this_generation != bubble_generation:
			return
		bubble.visible = false
		if mode == PetMode.TALKING:
			mode = PetMode.IDLE
	)


func _choose_next_action(now: float) -> void:
	if _is_effective_dnd():
		next_action_at = now + 30.0
		return
	if study and study.active():
		next_action_at = now + 30.0
		return
	if action_menu and action_menu.visible:
		next_action_at = now + 10.0
		return
	if mode == PetMode.SLEEPING:
		# 精力恢复饱满后，小樱会自动自然醒来
		if float(SakuraState.data.get("energy", 80.0)) >= 95.0:
			toggle_sleep()
		next_action_at = now + 45.0
		return
	var cur_energy := float(SakuraState.data.get("energy", 75.0))
	if cur_energy < 15.0 or (cur_energy < 55.0 and randf() < 0.14):
		toggle_sleep()
		next_action_at = now + 75.0
		return
	var allow_walk := bool(SakuraSettings.get_value("interaction", "ambient_walk_enabled", true)) and not _is_position_locked()
	if allow_walk and randf() < 0.45:
		_start_walk()
	else:
		_speak_ai("你正安静地待在%s旁边，随口跟%s说一句现在的心情或想法。" % [OllamaMemory.user_nickname(), OllamaMemory.user_nickname()], [DialogueBank.pick_idle()])
	var min_sec := float(SakuraSettings.get_value("interaction", "ambient_talk_interval_min", 45.0))
	var max_sec := maxf(min_sec + 5.0, float(SakuraSettings.get_value("interaction", "ambient_talk_interval_max", 90.0)))
	next_action_at = now + randf_range(min_sec, max_sec)


func _start_walk() -> void:
	mode = PetMode.WALKING
	var screen := _screen_size()
	var margin := 150.0 * zoom_factor
	walk_target = Vector2(
		randf_range(margin, maxf(margin + 20.0, screen.x - margin)),
		_clamp_pet_position(base_position).y
	)
	facing_direction = -1.0 if walk_target.x < position.x else 1.0
	_apply_visual_scale()


func _walk(delta: float) -> void:
	position = position.move_toward(walk_target, delta * 55.0)
	if position.distance_to(walk_target) < 3.0:
		base_position = position
		mode = PetMode.IDLE
		_save_current_position()


func _idle_motion(now: float) -> void:
	var on_floor := bool(SakuraSettings.get_value("window", "snap_to_taskbar", true)) and absf(base_position.y - _taskbar_stand_y()) <= 6.0
	# 站在任务栏上时只向上轻微呼吸起伏，避免脚底穿入任务栏下方
	var bob_y := -absf(sin(now * 1.8)) * 2.5 if on_floor else sin(now * 2.0) * 3.0
	position = base_position + Vector2(0.0, bob_y)
	rotation = sin(now * 1.4) * 0.010


func _animate_layers(now: float, _delta: float) -> void:
	if visual_root == null:
		return
	if mode == PetMode.SLEEPING:
		visual_root.position = Vector2(0.0, sin(now * 0.9) * 1.5)
		visual_root.rotation = 0.0
		if wings:
			wings.scale = WINGS_BASE_SCALE
			wings.position = WINGS_OFFSET
			wings.rotation = 0.0
		if staff_effects:
			staff_effects.position = Vector2.ZERO
			staff_effects.rotation = 0.0
		return
	var movement_bob := sin(now * 11.0) * 2.5 if mode == PetMode.WALKING else sin(now * 2.2) * 1.5
	visual_root.position = Vector2(0.0, movement_bob)
	visual_root.rotation = _drag_tilt if dragging else (sin(now * 1.5) * 0.012)
	if wings:
		var flap := sin(now * 5.2)
		wings.scale = Vector2(WINGS_BASE_SCALE.x, WINGS_BASE_SCALE.y * (1.0 + flap * 0.075))
		wings.position = WINGS_OFFSET + Vector2(0.0, -flap * 7.0)
		wings.rotation = flap * 0.012
	if staff_effects:
		staff_effects.position = Vector2(sin(now * 1.8) * 2.0, cos(now * 2.2) * 1.3)
		staff_effects.rotation = sin(now * 1.7) * 0.025


func set_outfit(outfit_id: String, announce: bool = true) -> void:
	current_outfit = animator.set_outfit(outfit_id, body)
	SakuraSettings.set_value("window", "outfit", current_outfit)
	_set_pose(current_pose)
	if effects and effects.has_method("spawn_sparkles"):
		effects.spawn_sparkles(5)
	if visual_root:
		var eff := _effective_scale()
		var tw := create_tween().set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(visual_root, "scale", Vector2(eff.x * 1.08 * facing_direction, eff.y * 0.94), 0.10)
		tw.tween_property(visual_root, "scale", Vector2(eff.x * facing_direction, eff.y), 0.28)
	if announce:
		SakuraAudio.play_sfx("outfit")
		show_bubble(str(OUTFIT_LINES.get(current_outfit, "换好新衣服啦！")))


func _set_pose(pose_name: String) -> void:
	animator.play(pose_name, body)
	current_pose = animator.current_pose
	_sync_effects_speed()


func _set_pose_for(pose_name: String, duration: float) -> void:
	_set_pose(pose_name)
	pose_return_at = _now() + maxf(duration, 0.05)


func _update_pose(now: float) -> void:
	if mode == PetMode.SLEEPING:
		pose_return_at = 0.0
		if current_pose != "sleep":
			_set_pose("sleep")
		return

	if mode == PetMode.WALKING:
		if current_pose != "walk":
			_set_pose("walk" if animator.has_pose("walk") else "idle")
		return

	if mode == PetMode.DRAGGED:
		if current_pose != "fly":
			_set_pose("fly" if animator.has_pose("fly") else "idle")
		return

	if study and study.active():
		var target_study_pose := "study" if study.phase == study.StudyPhase.FOCUS else "rest"
		if current_pose != target_study_pose and pose_return_at <= 0.0:
			_set_pose(target_study_pose if animator.has_pose(target_study_pose) else "idle")
		if pose_return_at > 0.0 and now >= pose_return_at:
			pose_return_at = 0.0
			_set_pose(target_study_pose if animator.has_pose(target_study_pose) else "idle")
		return

	if pose_return_at > 0.0:
		if now < pose_return_at:
			return
		pose_return_at = 0.0
		if mode == PetMode.PETTED or mode == PetMode.EATING or mode == PetMode.TALKING:
			mode = PetMode.IDLE
		_set_pose("idle")
		next_face_at = now + randf_range(4.0, 8.0)
		return

	if mode != PetMode.IDLE or now < next_face_at:
		return
	if float(SakuraState.data.get("hunger", 85.0)) < 28.0 and animator.has_pose("hungry") and randf() < 0.55:
		_set_pose_for("hungry", 2.4)
		return
	var face_pose := "wink" if randf() < 0.25 else "blink"
	if not animator.has_pose(face_pose):
		if animator.has_pose("blink"):
			face_pose = "blink"
		elif animator.has_pose("wink"):
			face_pose = "wink"
		else:
			face_pose = ""
	if face_pose.is_empty():
		next_face_at = now + randf_range(4.0, 8.0)
		return
	if face_pose == "wink" and effects and effects.has_method("spawn_sparkles"):
		effects.spawn_sparkles(2)
	_set_pose_for(face_pose, 0.70 if face_pose == "wink" else 0.18)


func _sync_effects_speed() -> void:
	if effects == null or not ("ambient_speed_mult" in effects):
		return
	if mode == PetMode.SLEEPING:
		effects.ambient_speed_mult = 0.25
	elif study and study.active():
		effects.ambient_speed_mult = 0.55
	else:
		effects.ambient_speed_mult = 1.0


func _update_sleep_button() -> void:
	pass


func _set_layer_modulate(color: Color) -> void:
	for layer in [body, wings, staff_effects]:
		if layer:
			layer.modulate = color


func _tick_needs() -> void:
	SakuraState.change("energy", 4.0 if mode == PetMode.SLEEPING else -0.7)
	SakuraState.change("hunger", -0.35)
	SakuraState.change("mood", -0.08)
	_update_status()


func _speak_ai(instruction: String, fallback_pool: Array) -> void:
	var fallback := str(fallback_pool.pick_random()) if not fallback_pool.is_empty() else "喵喵，我在这里呀。"
	_pending_fallback_line = fallback
	if not OllamaMemory.ask_ambient(instruction + "\n" + _state_summary(), AMBIENT_SYSTEM_PROMPT):
		_pending_fallback_line = ""
		show_bubble(fallback)


func _state_summary() -> String:
	var mood := float(SakuraState.data.get("mood", 0))
	var hunger := float(SakuraState.data.get("hunger", 0))
	var energy := float(SakuraState.data.get("energy", 0))
	var affection := int(SakuraState.data.get("affection", 0))
	var needs: Array[String] = []
	if hunger < 30.0:
		needs.append("肚子很饿，很想吃东西")
	if energy < 30.0:
		needs.append("很累很困，精力快没了")
	if mood < 30.0:
		needs.append("心情不太好，有点低落")
	var needs_text := "，尤其是：" + "；".join(needs) if not needs.is_empty() else "，目前没有特别紧急的需求"
	return "当前状态：心情 %.0f/100，饱腹 %.0f/100，精力 %.0f/100，好感度 %d%s。" % [mood, hunger, energy, affection, needs_text]


func _on_ollama_ambient_response(text: String) -> void:
	_pending_fallback_line = ""
	show_bubble(text)


func _on_ollama_ambient_error(_message: String) -> void:
	var fallback := _pending_fallback_line if _pending_fallback_line != "" else str(IDLE_LINES.pick_random())
	_pending_fallback_line = ""
	show_bubble(fallback)


func _get_ui_layer() -> Node:
	if get_parent():
		var sibling := get_parent().get_node_or_null("CanvasLayer2")
		if sibling:
			return sibling
	var scene := get_tree().current_scene
	return scene.get_node_or_null("CanvasLayer2") if scene else null


func _create_bubble() -> void:
	var layer := _get_ui_layer()
	if layer == null:
		return
	bubble = Panel.new()
	bubble.size = Vector2(260, 72)
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("fff1f8")
	style.border_color = Color("ef76ad")
	style.set_border_width_all(3)
	style.set_corner_radius_all(12)
	style.shadow_color = Color(0.45, 0.12, 0.30, 0.20)
	style.shadow_size = 5
	style.shadow_offset = Vector2(0, 3)
	bubble.add_theme_stylebox_override("panel", style)

	bubble_text = Label.new()
	bubble_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	bubble_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bubble_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bubble_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bubble_text.add_theme_color_override("font_color", Color("8f3f6b"))
	var pixel_font: Font = load("res://assets/fonts/unifont-17.0.04.otf")
	if pixel_font:
		bubble_text.add_theme_font_override("font", pixel_font)
	bubble.add_child(bubble_text)
	layer.add_child(bubble)

	sleep_label = Label.new()
	sleep_label.text = "Z z z"
	sleep_label.add_theme_font_size_override("font_size", 22)
	sleep_label.add_theme_color_override("font_color", Color("f8d24a"))
	if pixel_font:
		sleep_label.add_theme_font_override("font", pixel_font)
	sleep_label.visible = false
	sleep_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(sleep_label)

	status_label = Label.new()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", 13)
	status_label.add_theme_color_override("font_color", Color("fff7fb"))
	var status_pill := StyleBoxFlat.new()
	status_pill.bg_color = Color(0.32, 0.12, 0.24, 0.82)
	status_pill.border_color = Color("f48fb1")
	status_pill.set_border_width_all(1)
	status_pill.set_corner_radius_all(8)
	status_pill.content_margin_left = 10
	status_pill.content_margin_right = 10
	status_pill.content_margin_top = 3
	status_pill.content_margin_bottom = 3
	status_label.add_theme_stylebox_override("normal", status_pill)
	if pixel_font:
		status_label.add_theme_font_override("font", pixel_font)
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(status_label)

	_create_action_menu(layer, pixel_font)
	snack_drawer = preload("res://Scripts/ui/snack_drawer.gd").new(self)
	snack_drawer.name = "SnackDrawer"
	snack_drawer.snack_selected.connect(feed_snack)
	layer.add_child(snack_drawer)
	_update_status()


func _create_action_menu(layer: Node, pixel_font: Font) -> void:
	action_menu = PanelContainer.new()
	action_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	var dock_style := StyleBoxFlat.new()
	dock_style.bg_color = Color(1.0, 0.96, 0.985, 0.96)
	dock_style.border_color = Color("ef70ab")
	dock_style.set_border_width_all(2)
	dock_style.set_corner_radius_all(18)
	dock_style.content_margin_left = 8
	dock_style.content_margin_right = 8
	dock_style.content_margin_top = 6
	dock_style.content_margin_bottom = 6
	dock_style.shadow_color = Color(0.45, 0.08, 0.28, 0.22)
	dock_style.shadow_size = 7
	dock_style.shadow_offset = Vector2(0, 3)
	action_menu.add_theme_stylebox_override("panel", dock_style)

	# 极简三按钮单排胶囊：投喂 · 对话 · 手账（整理与设置收纳在右键菜单中）
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	action_menu.add_child(row)

	var feed_action_button := _make_action_button("🍰 投喂", pixel_font, 74.0, true)
	feed_action_button.tooltip_text = "打开小樱的魔法点心篮"
	feed_action_button.pressed.connect(open_snack_drawer)
	row.add_child(feed_action_button)

	var chat_button := _make_action_button("💬 对话", pixel_font, 74.0, true)
	chat_button.tooltip_text = "和小樱聊两句 (F2)"
	chat_button.pressed.connect(open_chat)
	row.add_child(chat_button)

	var study_button := _make_action_button("📝 手账", pixel_font, 74.0, true)
	study_button.tooltip_text = "陪读番茄钟 · 备忘清单 · 桌面统计 (F5)"
	study_button.pressed.connect(func():
		_hide_action_menu()
		SakuraAudio.play_sfx("click")
		if study:
			study.toggle_panel()
	)
	row.add_child(study_button)

	action_menu.hide()
	layer.add_child(action_menu)
	action_menu.reset_size()
	InputRegionManager.register_control(action_menu, 4.0)

	_create_quick_chat_bar(layer, pixel_font)


func _create_quick_chat_bar(layer: Node, pixel_font: Font) -> void:
	quick_chat_bar = PanelContainer.new()
	quick_chat_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	var bar_style := StyleBoxFlat.new()
	bar_style.bg_color = Color(1.0, 0.96, 0.985, 0.97)
	bar_style.border_color = Color("ef70ab")
	bar_style.set_border_width_all(2)
	bar_style.set_corner_radius_all(18)
	bar_style.content_margin_left = 10
	bar_style.content_margin_right = 8
	bar_style.content_margin_top = 6
	bar_style.content_margin_bottom = 6
	bar_style.shadow_color = Color(0.45, 0.08, 0.28, 0.22)
	bar_style.shadow_size = 7
	bar_style.shadow_offset = Vector2(0, 3)
	quick_chat_bar.add_theme_stylebox_override("panel", bar_style)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	quick_chat_bar.add_child(row)

	quick_chat_input = LineEdit.new()
	quick_chat_input.placeholder_text = "和小樱说点什么…"
	quick_chat_input.custom_minimum_size = Vector2(188, 30)
	quick_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quick_chat_input.add_theme_font_size_override("font_size", 13)
	if pixel_font:
		quick_chat_input.add_theme_font_override("font", pixel_font)
	var in_norm := StyleBoxFlat.new()
	in_norm.bg_color = Color("fffdfd")
	in_norm.border_color = Color("e8a6c7")
	in_norm.set_border_width_all(1)
	in_norm.set_corner_radius_all(12)
	in_norm.content_margin_left = 10
	in_norm.content_margin_right = 10
	var in_focus := in_norm.duplicate()
	in_focus.border_color = Color("de5498")
	quick_chat_input.add_theme_stylebox_override("normal", in_norm)
	quick_chat_input.add_theme_stylebox_override("focus", in_focus)
	quick_chat_input.add_theme_color_override("font_color", Color("6b294c"))
	quick_chat_input.add_theme_color_override("font_placeholder_color", Color("b4819b"))
	quick_chat_input.text_submitted.connect(_send_quick_chat)
	row.add_child(quick_chat_input)

	quick_chat_send_btn = _make_action_button("发送", pixel_font, 48.0, true)
	quick_chat_send_btn.custom_minimum_size = Vector2(48, 30)
	quick_chat_send_btn.pressed.connect(func(): _send_quick_chat())
	row.add_child(quick_chat_send_btn)

	var close_btn := _make_action_button("×", pixel_font, 28.0, false)
	close_btn.custom_minimum_size = Vector2(28, 30)
	close_btn.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		_hide_quick_chat()
	)
	row.add_child(close_btn)

	quick_chat_bar.hide()
	layer.add_child(quick_chat_bar)
	quick_chat_bar.reset_size()
	InputRegionManager.register_control(quick_chat_bar, 4.0)


func _make_action_button(caption: String, pixel_font: Font, min_w: float = 72.0, primary: bool = true) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(min_w, 34 if primary else 30)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 13)
	button.add_theme_color_override("font_color", Color("8f2d62") if primary else Color("7c4262"))
	button.add_theme_color_override("font_hover_color", Color("7a1f52"))
	button.add_theme_color_override("font_pressed_color", Color("661643"))
	if pixel_font:
		button.add_theme_font_override("font", pixel_font)
	var bg_norm := Color("ffe3f0") if primary else Color("fff6fa")
	var bd_norm := Color("ef78b0") if primary else Color("e8b2cd")
	button.add_theme_stylebox_override("normal", _pink_style(bg_norm, bd_norm, 1, 10))
	button.add_theme_stylebox_override("hover", _pink_style(Color("ffc7e0"), Color("df4e94"), 1, 10))
	button.add_theme_stylebox_override("pressed", _pink_style(Color("f59ec5"), Color("c83a7d"), 1, 10))
	button.add_theme_stylebox_override("focus", _pink_style(bg_norm, bd_norm, 1, 10))
	return button


func _pink_style(background: Color, border: Color, border_width: int, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.anti_aliasing = true
	style.shadow_color = Color(0.55, 0.10, 0.32, 0.20)
	style.shadow_size = 2
	style.shadow_offset = Vector2(0, 2)
	return style


func _update_bubble_position() -> void:
	if bubble == null:
		return
	var screen := _screen_size()
	var head_top_offset := 158.0 * zoom_factor
	var foot_bottom_offset := _foot_offset_y()
	var bubble_lift := 0.0
	if quick_chat_bar and quick_chat_bar.visible:
		bubble_lift = quick_chat_bar.size.y + 8.0
	elif action_menu and action_menu.visible:
		bubble_lift = action_menu.size.y + 8.0
	bubble.position = Vector2(
		clampf(global_position.x - 130.0, 8.0, maxf(8.0, screen.x - 268.0)),
		maxf(8.0, global_position.y - head_top_offset - 82.0 - bubble_lift)
	)
	if sleep_label:
		sleep_label.visible = (mode == PetMode.SLEEPING and not _desktop_hidden)
		sleep_label.position = global_position + Vector2(96.0 * zoom_factor, -142.0 * zoom_factor)

	if quick_chat_bar:
		var chat_sz := quick_chat_bar.get_combined_minimum_size()
		if quick_chat_bar.size.x < chat_sz.x or quick_chat_bar.size.y < chat_sz.y:
			quick_chat_bar.size = chat_sz
		quick_chat_bar.position = Vector2(
			clampf(global_position.x - quick_chat_bar.size.x * 0.5, 8.0, maxf(8.0, screen.x - quick_chat_bar.size.x - 8.0)),
			maxf(8.0, global_position.y - head_top_offset - quick_chat_bar.size.y - 10.0)
		)

	if action_menu:
		var menu_sz := action_menu.get_combined_minimum_size()
		if action_menu.size.x < menu_sz.x or action_menu.size.y < menu_sz.y:
			action_menu.size = menu_sz
		var desired_y := global_position.y - head_top_offset - action_menu.size.y - 12.0
		if desired_y < 8.0:
			# 若小樱靠近屏幕最顶部，则自动贴靠在小樱侧方
			var side_x := global_position.x - 165.0 * zoom_factor - action_menu.size.x - 12.0
			if side_x < 8.0:
				side_x = global_position.x + 165.0 * zoom_factor + 12.0
			action_menu.position = Vector2(
				clampf(side_x, 8.0, maxf(8.0, screen.x - action_menu.size.x - 8.0)),
				clampf(global_position.y - action_menu.size.y * 0.5, 8.0, maxf(8.0, screen.y - action_menu.size.y - 8.0))
			)
		else:
			action_menu.position = Vector2(
				clampf(global_position.x - action_menu.size.x * 0.5, 8.0, maxf(8.0, screen.x - action_menu.size.x - 8.0)),
				desired_y
			)

	if status_label:
		var badge_w := maxf(186.0, status_label.size.x)
		var badge_h := maxf(24.0, status_label.size.y)
		var desired_status_y := global_position.y + foot_bottom_offset + 6.0
		if desired_status_y + badge_h > screen.y - 4.0:
			desired_status_y = screen.y - badge_h - 6.0
		var status_pos := Vector2(
			clampf(global_position.x - badge_w * 0.5, 8.0, maxf(8.0, screen.x - badge_w - 8.0)),
			maxf(8.0, desired_status_y)
		)
		status_label.position = status_pos
		var status_rect := Rect2(status_pos, Vector2(badge_w, badge_h))
		var overlapped := false
		if study and study.panel and study.panel.visible and study.panel.get_global_rect().intersects(status_rect):
			overlapped = true
		if snack_drawer and snack_drawer.visible and snack_drawer.get_global_rect().intersects(status_rect):
			overlapped = true
		status_label.visible = (not _desktop_hidden) and (not overlapped)


func _update_status() -> void:
	if status_label:
		var lv := SakuraState.get_affection_level()
		status_label.text = "Lv.%d  心情 %d  饱腹 %d  精力 %d" % [
			lv,
			int(SakuraState.data.get("mood", 0)),
			int(SakuraState.data.get("hunger", 0)),
			int(SakuraState.data.get("energy", 0)),
		]


func _get_active_input_rect() -> Rect2:
	if _desktop_hidden or not is_visible_in_tree():
		return Rect2()
	return _pet_input_rect()


func _hit_test(point: Vector2) -> bool:
	return not _desktop_hidden and _pet_input_rect().has_point(point)


func _pet_input_rect() -> Rect2:
	var half_w := 165.0 * zoom_factor
	var top_h := 165.0 * zoom_factor
	var bot_h := _foot_offset_y() + 12.0
	return Rect2(visual_root.global_position - Vector2(half_w, top_h), Vector2(half_w * 2.0, top_h + bot_h))


func _foot_offset_y() -> float:
	return FOOT_FROM_CENTER_PX * BASE_SCALE.y * zoom_factor


func _taskbar_stand_y() -> float:
	return _screen_size().y - _foot_offset_y() - 2.0


func _effective_scale() -> Vector2:
	return BASE_SCALE * zoom_factor


func _load_saved_zoom() -> float:
	var z := float(SakuraSettings.get_value("window", "pet_zoom", -1.0))
	if z >= 0.50 and z <= 1.50:
		return z
	var raw_scale := float(SakuraSettings.get_value("window", "pet_scale", 0.30))
	if raw_scale > 0.05 and raw_scale <= 0.48:
		return clampf(raw_scale / BASE_SCALE.x, 0.50, 1.50)
	return 1.0


func _resolve_initial_position() -> Vector2:
	var screen := _screen_size()
	var saved_x := float(SakuraSettings.get_value("window", "pet_position_x", -1.0))
	var saved_y := float(SakuraSettings.get_value("window", "pet_position_y", -1.0))
	if saved_x > 0.0 and saved_y > 0.0:
		var clamped := _clamp_pet_position(Vector2(saved_x, saved_y))
		if bool(SakuraSettings.get_value("window", "snap_to_taskbar", true)) and absf(clamped.y - _taskbar_stand_y()) <= TASKBAR_SNAP_THRESHOLD:
			clamped.y = _taskbar_stand_y()
		return clamped
	var default_y := _taskbar_stand_y() if bool(SakuraSettings.get_value("window", "snap_to_taskbar", true)) else (screen.y - 240.0)
	return _clamp_pet_position(Vector2(screen.x * 0.78, default_y))


func _clamp_pet_position(pos: Vector2) -> Vector2:
	var screen := _screen_size()
	var min_x := 105.0 * zoom_factor
	var min_y := 155.0 * zoom_factor
	var max_y := maxf(min_y, _taskbar_stand_y())
	return Vector2(
		clampf(pos.x, min_x, maxf(min_x, screen.x - min_x)),
		clampf(pos.y, min_y, max_y)
	)


func _save_current_position() -> void:
	SakuraSettings.set_value("window", "pet_position_x", base_position.x)
	SakuraSettings.set_value("window", "pet_position_y", base_position.y)


func _is_effective_dnd() -> bool:
	if bool(SakuraSettings.get_value("window", "dnd_enabled", false)):
		return true
	if _fullscreen_dnd and bool(SakuraSettings.get_value("window", "auto_dnd_fullscreen", true)):
		return true
	return false


func _is_position_locked() -> bool:
	return bool(SakuraSettings.get_value("window", "lock_position", false))


func _sync_power_mode() -> void:
	TransparentWindow.SetLowPowerMode(_desktop_hidden or mode == PetMode.SLEEPING)


func _screen_size() -> Vector2:
	var vp_size := get_viewport().get_visible_rect().size
	if DisplayServer.get_name() != "headless":
		var usable := Vector2(DisplayServer.screen_get_usable_rect().size)
		if usable.x > vp_size.x or usable.y > vp_size.y:
			return usable
	return vp_size


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
