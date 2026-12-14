extends Panel
## 小樱的魔法信箱（Phase 2：支持本地 Ollama / 云端 DeepSeek·OpenAI 兼容接口 / 离线模式、SSE 流式打字机输出、模型自动拉取与连接测试）

var transcript: RichTextLabel
var input: LineEdit
var send_button: Button
var status: Label
var pixel_font: Font

var persona_input: LineEdit
var nickname_input: LineEdit
var fact_input: LineEdit
var facts_list_box: VBoxContainer
var memory_panel: VBoxContainer
var settings_panel: VBoxContainer

var _provider_buttons: Dictionary = {}
var _ollama_box: VBoxContainer
var _cloud_box: VBoxContainer
var url_input: LineEdit
var model_input: LineEdit
var ollama_model_picker: OptionButton
var cloud_url_input: LineEdit
var cloud_key_input: LineEdit
var cloud_model_input: LineEdit
var test_conn_btn: Button

var _dragging_panel := false
var _user_dragged_pos := false
var _drag_offset := Vector2.ZERO
var _streaming_active := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	size = Vector2(520, 580)
	_snap_near_pet()
	mouse_filter = Control.MOUSE_FILTER_STOP
	pixel_font = load("res://assets/fonts/unifont-17.0.04.otf")
	if pixel_font:
		add_theme_font_override("font", pixel_font)
	add_theme_font_size_override("font_size", 16)
	_build_ui()
	InputRegionManager.register_control(self, 4.0)

	OllamaMemory.chat_stream_started.connect(_on_stream_started)
	OllamaMemory.chat_stream_chunk.connect(_on_stream_chunk)
	OllamaMemory.chat_response_received.connect(_on_response)
	OllamaMemory.chat_request_failed.connect(_on_error)
	OllamaMemory.ollama_models_fetched.connect(_on_ollama_models_fetched)
	OllamaMemory.connection_tested.connect(_on_connection_tested)
	OllamaMemory.memory_updated.connect(_on_memory_updated)
	visibility_changed.connect(_on_visibility_changed)

	_render_history()
	_refresh_facts_list()
	_refresh_provider_ui()
	call_deferred("focus_input")


func _exit_tree() -> void:
	InputRegionManager.set_pointer_capture(get_instance_id(), false)
	InputRegionManager.unregister_control(self)


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		visible = false
		get_viewport().set_input_as_handled()


func focus_input() -> void:
	if input and visible:
		input.grab_focus()


func _on_visibility_changed() -> void:
	if visible:
		if not _user_dragged_pos:
			_snap_near_pet()
		else:
			_clamp_to_screen()
		_refresh_provider_ui()
		call_deferred("focus_input")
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

	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_STOP
	header.mouse_default_cursor_shape = Control.CURSOR_MOVE
	header.gui_input.connect(_on_header_gui_input)
	root.add_child(header)

	var title := Label.new()
	title.text = "✦  小樱的魔法信箱"
	title.add_theme_color_override("font_color", Color("9b2f69"))
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(title)

	var close := Button.new()
	close.text = "×"
	close.tooltip_text = "收起聊天窗 (Esc)"
	close.custom_minimum_size = Vector2(36, 32)
	close.add_theme_font_size_override("font_size", 24)
	_style_button(close, Color("f7b4d2"), Color("a42c69"))
	close.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		visible = false
	)
	header.add_child(close)

	var hint := Label.new()
	hint.text = "%s，今天想和我说些什么呀？" % OllamaMemory.user_nickname()
	hint.add_theme_color_override("font_color", Color("9b5a79"))
	hint.add_theme_font_size_override("font_size", 14)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(hint)

	transcript = RichTextLabel.new()
	transcript.bbcode_enabled = true
	transcript.fit_content = false
	transcript.scroll_following = true
	transcript.size_flags_vertical = Control.SIZE_EXPAND_FILL
	transcript.custom_minimum_size.y = 185
	transcript.add_theme_color_override("default_color", Color("573247"))
	transcript.add_theme_stylebox_override("normal", _box(Color("fffafd"), Color("f4c2da"), 2, 12, 10))
	root.add_child(transcript)

	# ── 记忆与人设折叠区 ──
	var memory_toggle := Button.new()
	memory_toggle.text = "♡  小樱的记忆与人设  ·  点击展开"
	memory_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_style_button(memory_toggle, Color("fce0ef"), Color("9b3d6d"))
	memory_toggle.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		memory_panel.visible = not memory_panel.visible
		memory_toggle.text = "♡  小樱的记忆与人设  ·  " + ("点击收起" if memory_panel.visible else "点击展开")
	)
	root.add_child(memory_toggle)

	memory_panel = VBoxContainer.new()
	memory_panel.visible = false
	memory_panel.add_theme_constant_override("separation", 6)
	root.add_child(memory_panel)

	var nick_row := HBoxContainer.new()
	nick_row.add_theme_constant_override("separation", 6)
	memory_panel.add_child(nick_row)
	var nick_lbl := Label.new()
	nick_lbl.text = "称呼你为："
	nick_lbl.add_theme_font_size_override("font_size", 14)
	nick_lbl.add_theme_color_override("font_color", Color("6b3654"))
	nick_row.add_child(nick_lbl)

	nickname_input = LineEdit.new()
	nickname_input.placeholder_text = "默认：喵喵"
	nickname_input.text = OllamaMemory.user_nickname()
	nickname_input.custom_minimum_size.x = 120
	_style_input(nickname_input)
	nick_row.add_child(nickname_input)

	persona_input = LineEdit.new()
	persona_input.placeholder_text = "小樱的人设性格设定"
	persona_input.text = OllamaMemory.persona
	persona_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	persona_input.text_submitted.connect(func(_t: String): _save_persona())
	_style_input(persona_input)
	nick_row.add_child(persona_input)

	var save_persona_btn := Button.new()
	save_persona_btn.text = "保存人设"
	_style_button(save_persona_btn, Color("ef9ac1"), Color.WHITE)
	save_persona_btn.pressed.connect(_save_persona)
	nick_row.add_child(save_persona_btn)

	var fact_row := HBoxContainer.new()
	fact_row.add_theme_constant_override("separation", 6)
	memory_panel.add_child(fact_row)

	fact_input = LineEdit.new()
	fact_input.placeholder_text = "添加一条让小樱永远记住的事（按回车保存）"
	fact_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fact_input.text_submitted.connect(_remember_fact)
	_style_input(fact_input)
	fact_row.add_child(fact_input)

	var add_fact_btn := Button.new()
	add_fact_btn.text = "记住 +"
	_style_button(add_fact_btn, Color("fce0ef"), Color("9b3d6d"))
	add_fact_btn.pressed.connect(func(): _remember_fact(fact_input.text))
	fact_row.add_child(add_fact_btn)

	facts_list_box = VBoxContainer.new()
	facts_list_box.add_theme_constant_override("separation", 4)
	memory_panel.add_child(facts_list_box)

	var clear := Button.new()
	clear.text = "清空聊天记录与自定义记忆"
	_style_button(clear, Color("f8d2df"), Color("8b385e"))
	clear.pressed.connect(_clear_history)
	memory_panel.add_child(clear)

	# ── 聊天发送栏 ──
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	root.add_child(row)

	input = LineEdit.new()
	input.placeholder_text = "和小樱说点什么……"
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.text_submitted.connect(_send)
	_style_input(input)
	row.add_child(input)

	send_button = Button.new()
	send_button.text = "施放 ♡"
	send_button.custom_minimum_size.x = 95
	_style_button(send_button, Color("ed78ad"), Color.WHITE)
	send_button.pressed.connect(func(): _send(input.text))
	row.add_child(send_button)

	status = Label.new()
	status.text = "✦ 小樱在这里 · %s" % OllamaMemory.active_model_label()
	status.add_theme_color_override("font_color", Color("a25678"))
	status.add_theme_font_size_override("font_size", 13)
	root.add_child(status)

	# ── 双模 AI 引擎与整理工具折叠区 ──
	var settings_toggle := Button.new()
	settings_toggle.text = "⚙  AI 引擎切换（云端 API / 本地 Ollama / 离线）与整理工具"
	settings_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_style_button(settings_toggle, Color("f8e7f0"), Color("9b5a79"))
	settings_toggle.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		settings_panel.visible = not settings_panel.visible
		if settings_panel.visible and OllamaMemory.get_provider() == "ollama":
			OllamaMemory.fetch_ollama_models()
	)
	root.add_child(settings_toggle)

	settings_panel = VBoxContainer.new()
	settings_panel.visible = false
	settings_panel.add_theme_constant_override("separation", 6)
	root.add_child(settings_panel)

	var provider_row := HBoxContainer.new()
	provider_row.add_theme_constant_override("separation", 6)
	settings_panel.add_child(provider_row)
	for pair in [
		["cloud_openai", "☁ 云端 API (DeepSeek等)"],
		["ollama", "💻 本地 Ollama"],
		["offline", "🌸 纯离线陪伴"],
	]:
		var pid := str(pair[0])
		var pbtn := Button.new()
		pbtn.text = str(pair[1])
		pbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pbtn.add_theme_font_size_override("font_size", 13)
		pbtn.pressed.connect(func():
			SakuraAudio.play_sfx("click")
			OllamaMemory.set_provider(pid)
			_refresh_provider_ui()
			if pid == "ollama":
				OllamaMemory.fetch_ollama_models()
		)
		provider_row.add_child(pbtn)
		_provider_buttons[pid] = pbtn

	# 本地 Ollama 配置区
	_ollama_box = VBoxContainer.new()
	_ollama_box.add_theme_constant_override("separation", 5)
	settings_panel.add_child(_ollama_box)

	var ollama_row := HBoxContainer.new()
	ollama_row.add_theme_constant_override("separation", 6)
	_ollama_box.add_child(ollama_row)

	url_input = LineEdit.new()
	url_input.placeholder_text = "Ollama 地址 (http://127.0.0.1:11434)"
	url_input.text = OllamaMemory.base_url
	url_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_input(url_input)
	ollama_row.add_child(url_input)

	model_input = LineEdit.new()
	model_input.placeholder_text = "模型名"
	model_input.text = OllamaMemory.model
	model_input.custom_minimum_size.x = 105
	_style_input(model_input)
	ollama_row.add_child(model_input)

	ollama_model_picker = OptionButton.new()
	ollama_model_picker.custom_minimum_size.x = 120
	ollama_model_picker.tooltip_text = "选择本地已下载的 Ollama 模型"
	ollama_model_picker.add_item("自动检测模型")
	ollama_model_picker.item_selected.connect(func(idx: int):
		if idx > 0:
			model_input.text = ollama_model_picker.get_item_text(idx)
	)
	ollama_row.add_child(ollama_model_picker)

	# 云端 OpenAI 兼容 API 配置区
	_cloud_box = VBoxContainer.new()
	_cloud_box.add_theme_constant_override("separation", 5)
	settings_panel.add_child(_cloud_box)

	var cloud_row1 := HBoxContainer.new()
	cloud_row1.add_theme_constant_override("separation", 6)
	_cloud_box.add_child(cloud_row1)

	cloud_url_input = LineEdit.new()
	cloud_url_input.placeholder_text = "API Base URL (如 https://api.deepseek.com/v1)"
	cloud_url_input.text = str(SakuraSettings.get_value("ai", "cloud_base_url", OllamaMemory.DEFAULT_CLOUD_URL))
	cloud_url_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_input(cloud_url_input)
	cloud_row1.add_child(cloud_url_input)

	cloud_model_input = LineEdit.new()
	cloud_model_input.placeholder_text = "模型 (如 deepseek-chat)"
	cloud_model_input.text = str(SakuraSettings.get_value("ai", "cloud_model", OllamaMemory.DEFAULT_CLOUD_MODEL))
	cloud_model_input.custom_minimum_size.x = 135
	_style_input(cloud_model_input)
	cloud_row1.add_child(cloud_model_input)

	cloud_key_input = LineEdit.new()
	cloud_key_input.placeholder_text = "输入云端 API Key（本地掩码加密展示，不会明文打印）"
	cloud_key_input.secret = true
	cloud_key_input.text = str(SakuraSettings.get_value("ai", "cloud_api_key", ""))
	_style_input(cloud_key_input)
	_cloud_box.add_child(cloud_key_input)

	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 6)
	settings_panel.add_child(action_row)

	var apply := Button.new()
	apply.text = "保存 AI 配置"
	_style_button(apply, Color("ed78ad"), Color.WHITE)
	apply.pressed.connect(_apply_settings)
	action_row.add_child(apply)

	test_conn_btn = Button.new()
	test_conn_btn.text = "测试连接 ⚡"
	_style_button(test_conn_btn, Color("fce0ef"), Color("9b3d6d"))
	test_conn_btn.pressed.connect(_run_connection_test)
	action_row.add_child(test_conn_btn)

	var open_org := Button.new()
	open_org.text = "魔法整理助手 🧹"
	_style_button(open_org, Color("f8d2df"), Color("8b385e"))
	open_org.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		var scene := get_tree().current_scene
		if scene and scene.has_method("toggle_organizer_panel"):
			scene.toggle_organizer_panel()
	)
	action_row.add_child(open_org)


func _refresh_provider_ui() -> void:
	var cur := OllamaMemory.get_provider()
	for pid: String in _provider_buttons.keys():
		var btn: Button = _provider_buttons[pid]
		if pid == cur:
			_style_button(btn, Color("ed78ad"), Color.WHITE)
		else:
			_style_button(btn, Color("fce0ef"), Color("9b3d6d"))
	if _ollama_box:
		_ollama_box.visible = (cur == "ollama")
	if _cloud_box:
		_cloud_box.visible = (cur == "cloud_openai")
	if status and not OllamaMemory.chat_busy:
		status.text = "✦ 小樱在这里 · %s" % OllamaMemory.active_model_label()


func _on_ollama_models_fetched(models: Array[String]) -> void:
	if ollama_model_picker == null:
		return
	ollama_model_picker.clear()
	if models.is_empty():
		ollama_model_picker.add_item("未检测到本地模型")
		return
	ollama_model_picker.add_item("选择本地模型 (%d)" % models.size())
	for m in models:
		ollama_model_picker.add_item(m)


func _run_connection_test() -> void:
	_apply_settings()
	test_conn_btn.disabled = true
	status.text = "正在测试连接 %s ……" % OllamaMemory.active_model_label()
	OllamaMemory.test_connection()


func _on_connection_tested(ok: bool, message: String) -> void:
	if test_conn_btn:
		test_conn_btn.disabled = false
	var color := "#15803d" if ok else "#e11d48"
	transcript.append_text("[color=%s]⚡ %s[/color]\n" % [color, message])
	status.text = ("✦ " if ok else "⚠ ") + message


func _on_memory_updated() -> void:
	_refresh_facts_list()
	_refresh_provider_ui()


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


func _style_input(field: LineEdit) -> void:
	field.add_theme_stylebox_override("normal", _box(Color("fffafd"), Color("e9a3c5"), 2, 9, 7))
	field.add_theme_stylebox_override("focus", _box(Color.WHITE, Color("d95c9a"), 2, 9, 7))
	field.add_theme_color_override("font_color", Color("5a2945"))
	field.add_theme_color_override("font_placeholder_color", Color("ad7d94"))


func _send(text: String) -> void:
	var cleaned := text.strip_edges()
	if cleaned.begins_with("/remember "):
		_remember_fact(cleaned.trim_prefix("/remember "))
		input.clear()
		return
	if OllamaMemory.chat_busy or cleaned == "":
		return
	input.clear()
	_streaming_active = false
	transcript.append_text("[color=#3b82f6]你：[/color]" + cleaned + "\n")
	status.text = "小樱正在想怎么回答%s……" % OllamaMemory.user_nickname()
	send_button.disabled = true
	if not OllamaMemory.ask_chat(cleaned, "像熟悉%s很久的小樱一样自然回应。不要使用AI、助手、数字世界、系统、观察、数据等词。" % OllamaMemory.user_nickname()):
		send_button.disabled = false


func _on_stream_started() -> void:
	_streaming_active = true
	transcript.append_text("[color=#d9468f]小樱：[/color]")


func _on_stream_chunk(delta_text: String) -> void:
	if not _streaming_active:
		_on_stream_started()
	transcript.append_text(delta_text)


func _on_response(text: String) -> void:
	if _streaming_active:
		transcript.append_text("\n")
		_streaming_active = false
	else:
		transcript.append_text("[color=#d9468f]小樱：[/color]" + text + "\n")
	var scene := get_tree().current_scene
	var sakura := scene.get_node_or_null("SakuraPet") if scene else null
	if sakura and sakura.has_method("show_bubble"):
		sakura.show_bubble(text)
	status.text = "✦ 小樱在这里 · %s" % OllamaMemory.active_model_label()
	send_button.disabled = false


func _on_error(message: String) -> void:
	if _streaming_active:
		transcript.append_text("\n")
		_streaming_active = false
	transcript.append_text("[color=#e11d48]" + message + "[/color]\n")
	status.text = "⚠ 连接异常 · 可切换离线陪伴模式或检查 AI 配置"
	send_button.disabled = false


func _render_history() -> void:
	for message in OllamaMemory.messages:
		var is_user: bool = str(message.get("role", "")) == "user"
		var prefix := "[color=#3b82f6]你：[/color]" if is_user else "[color=#d9468f]小樱：[/color]"
		transcript.append_text(prefix + str(message.get("content", "")) + "\n")


func _refresh_facts_list() -> void:
	if facts_list_box == null:
		return
	for child in facts_list_box.get_children():
		child.queue_free()
	var items := OllamaMemory.custom_facts()
	if items.is_empty():
		var empty_label := Label.new()
		empty_label.text = "暂无自定义记忆（可在上方添加小樱需要记住的喜好、生日或日常）"
		empty_label.add_theme_font_size_override("font_size", 12)
		empty_label.add_theme_color_override("font_color", Color("ad7d94"))
		facts_list_box.add_child(empty_label)
		return
	for fact in items:
		var item_row := HBoxContainer.new()
		var lbl := Label.new()
		lbl.text = "♡ " + fact
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", Color("6b3654"))
		item_row.add_child(lbl)

		var del_btn := Button.new()
		del_btn.text = "×"
		del_btn.custom_minimum_size = Vector2(24, 22)
		del_btn.add_theme_font_size_override("font_size", 12)
		_style_button(del_btn, Color("f8d2df"), Color("8b385e"))
		var target_fact := fact
		del_btn.pressed.connect(func():
			SakuraAudio.play_sfx("click")
			OllamaMemory.forget_fact(target_fact)
		)
		item_row.add_child(del_btn)
		facts_list_box.add_child(item_row)


func _save_persona() -> void:
	SakuraAudio.play_sfx("click")
	var nick := nickname_input.text.strip_edges()
	if nick != "":
		SakuraState.data["user_nickname"] = nick
		SakuraState.save_state()
	OllamaMemory.set_persona(persona_input.text)
	persona_input.text = OllamaMemory.persona
	status.text = "✦ 已保存称呼与小樱的人设"


func _clear_history() -> void:
	SakuraAudio.play_sfx("click")
	OllamaMemory.clear_memory()
	transcript.clear()
	status.text = "✦ 已清空聊天记录与自定义记忆"


func _scan_downloads() -> void:
	SakuraAudio.play_sfx("click")
	transcript.append_text("[color=#b45309]" + DesktopOrganizer.scan_downloads() + "[/color]\n")


func _organize_downloads() -> void:
	SakuraAudio.play_sfx("click")
	transcript.append_text("[color=#b45309]" + DesktopOrganizer.organize_downloads() + "[/color]\n")


func _apply_settings() -> void:
	SakuraAudio.play_sfx("click")
	OllamaMemory.configure(url_input.text, model_input.text)
	OllamaMemory.configure_cloud(cloud_url_input.text, cloud_key_input.text, cloud_model_input.text)
	status.text = "✦ 已保存配置 · 当前：%s" % OllamaMemory.active_model_label()


func _remember_fact(fact: String) -> void:
	var cleaned := fact.strip_edges()
	if cleaned == "":
		return
	SakuraAudio.play_sfx("click")
	if OllamaMemory.remember(cleaned):
		transcript.append_text("[color=#b45309]已记住：[/color]" + cleaned + "\n")
		status.text = "✦ 小樱记住了新的事情"
	fact_input.clear()
