extends Panel
## 小樱的点心篮（Phase 2 点心背包与陪伴值兑换投喂抽屉，PRD §4.3.3 P2-3）

signal snack_selected(snack_id: String)

const PANEL_SIZE := Vector2(396, 360)

var pet: Node
var pixel_font: Font
var _header_summary: Label
var _list_box: VBoxContainer
var _dragging_panel := false
var _drag_offset := Vector2.ZERO
var _user_dragged := false


func _init(pet_node: Node = null) -> void:
	pet = pet_node


func _ready() -> void:
	size = PANEL_SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	pixel_font = load("res://assets/fonts/unifont-17.0.04.otf")
	if pixel_font:
		add_theme_font_override("font", pixel_font)
	add_theme_font_size_override("font_size", 14)

	_build_ui()
	InputRegionManager.register_control(self, 4.0)
	SakuraState.state_changed.connect(_refresh_items)
	visibility_changed.connect(_on_visibility_changed)
	_refresh_items()


func _exit_tree() -> void:
	InputRegionManager.set_pointer_capture(get_instance_id(), false)
	InputRegionManager.unregister_control(self)


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		visible = false
		get_viewport().set_input_as_handled()


func toggle_drawer() -> void:
	visible = not visible
	if visible:
		if not _user_dragged:
			_position_near_pet()
		else:
			_clamp_to_screen()
		_refresh_items()


func _on_visibility_changed() -> void:
	if visible:
		_refresh_items()
	else:
		_dragging_panel = false
		InputRegionManager.set_pointer_capture(get_instance_id(), false)


func _position_near_pet() -> void:
	var screen := get_viewport().get_visible_rect().size
	if pet != null and pet.has_method("_screen_size"):
		screen = pet._screen_size()
	if pet == null:
		position = Vector2(screen.x * 0.5 - size.x * 0.5, screen.y * 0.5 - size.y * 0.5)
		return
	var zoom := float(pet.get("zoom_factor")) if ("zoom_factor" in pet) else 1.0
	var side_gap := 175.0 * zoom + 14.0
	var target_x: float = pet.global_position.x - side_gap - size.x
	if target_x < 12.0:
		target_x = pet.global_position.x + side_gap
	target_x = clampf(target_x, 12.0, maxf(12.0, screen.x - size.x - 12.0))
	var target_y := clampf(pet.global_position.y - size.y * 0.55, 12.0, maxf(12.0, screen.y - size.y - 12.0))
	position = Vector2(target_x, target_y)


func _clamp_to_screen() -> void:
	var screen := get_viewport().get_visible_rect().size
	if pet != null and pet.has_method("_screen_size"):
		screen = pet._screen_size()
	position.x = clampf(position.x, 8.0, maxf(8.0, screen.x - size.x - 8.0))
	position.y = clampf(position.y, 8.0, maxf(8.0, screen.y - size.y - 8.0))


func _on_header_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging_panel = true
			_user_dragged = true
			_drag_offset = get_global_mouse_position() - global_position
			InputRegionManager.set_pointer_capture(get_instance_id(), true)
		else:
			_dragging_panel = false
			InputRegionManager.set_pointer_capture(get_instance_id(), false)
	elif event is InputEventMouseMotion and _dragging_panel:
		position = get_global_mouse_position() - _drag_offset
		_clamp_to_screen()


func _build_ui() -> void:
	var panel_style := _box(Color("fff1fa"), Color("f08abe"), 3, 16, 12)
	panel_style.shadow_color = Color(0.30, 0.06, 0.20, 0.26)
	panel_style.shadow_size = 8
	panel_style.shadow_offset = Vector2(2, 4)
	add_theme_stylebox_override("panel", panel_style)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_STOP
	header.mouse_default_cursor_shape = Control.CURSOR_MOVE
	header.gui_input.connect(_on_header_gui_input)
	root.add_child(header)

	var title := Label.new()
	title.text = "🍰  小樱的魔法点心篮"
	title.add_theme_color_override("font_color", Color("9b2f69"))
	title.add_theme_font_size_override("font_size", 19)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(title)

	var close := Button.new()
	close.text = "×"
	close.custom_minimum_size = Vector2(30, 28)
	close.add_theme_font_size_override("font_size", 18)
	_style_button(close, Color("f7b4d2"), Color("a42c69"))
	close.pressed.connect(func():
		SakuraAudio.play_sfx("click")
		visible = false
	)
	header.add_child(close)

	_header_summary = Label.new()
	_header_summary.add_theme_color_override("font_color", Color("8f3f6b"))
	_header_summary.add_theme_font_size_override("font_size", 13)
	root.add_child(_header_summary)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_list_box)


func _refresh_items() -> void:
	if _list_box == null:
		return
	var lv := SakuraState.get_affection_level()
	var lv_title := SakuraState.get_affection_title(lv)
	var aff := int(SakuraState.data.get("affection", 0))
	var next_aff := SakuraState.get_next_level_threshold()
	var cv := int(SakuraState.data.get("companion_value", 0))
	_header_summary.text = "✦ 陪伴值：%d   ·   好感 Lv.%d「%s」(%d/%d)" % [cv, lv, lv_title, aff, next_aff]

	for child in _list_box.get_children():
		child.queue_free()

	for snack_id: String in SakuraState.SNACK_ORDER:
		var spec: Dictionary = SakuraState.SNACK_CATALOG[snack_id]
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _box(Color("fffafd"), Color("f4c2da"), 2, 10, 7))
		_list_box.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)

		var icon_rect := TextureRect.new()
		icon_rect.custom_minimum_size = Vector2(44, 44)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var icon_path := str(spec.get("icon", ""))
		if icon_path != "" and ResourceLoader.exists(icon_path):
			icon_rect.texture = load(icon_path)
		row.add_child(icon_rect)

		var info_col := VBoxContainer.new()
		info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_col.add_theme_constant_override("separation", 2)
		row.add_child(info_col)

		var name_lbl := Label.new()
		var owned := SakuraState.get_snack_owned(snack_id)
		var cost := int(spec.get("cost", 0))
		var badge_txt := "（免费）" if cost == 0 else (("（持有 ×%d）" % owned) if owned > 0 else ("（%d 陪伴值）" % cost))
		name_lbl.text = str(spec["name"]) + " " + badge_txt
		name_lbl.add_theme_color_override("font_color", Color("7c2855"))
		name_lbl.add_theme_font_size_override("font_size", 14)
		info_col.add_child(name_lbl)

		var desc_lbl := Label.new()
		desc_lbl.text = str(spec["desc"])
		desc_lbl.add_theme_color_override("font_color", Color("9b5a79"))
		desc_lbl.add_theme_font_size_override("font_size", 12)
		info_col.add_child(desc_lbl)

		var feed_btn := Button.new()
		feed_btn.custom_minimum_size = Vector2(96, 36)
		var req_lv := int(spec.get("min_level", 1))
		if lv < req_lv:
			feed_btn.text = "Lv.%d 解锁" % req_lv
			feed_btn.disabled = true
			_style_button(feed_btn, Color("f1dfe8"), Color("a88999"))
		elif cost == 0 or owned > 0:
			feed_btn.text = "投喂 ♡"
			_style_button(feed_btn, Color("ed78ad"), Color.WHITE)
		elif cv >= cost:
			feed_btn.text = "兑换投喂"
			_style_button(feed_btn, Color("fce0ef"), Color("9b3d6d"))
		else:
			feed_btn.text = "陪伴值不足"
			feed_btn.disabled = true
			_style_button(feed_btn, Color("f1dfe8"), Color("a88999"))

		var target_id := snack_id
		feed_btn.pressed.connect(func(): snack_selected.emit(target_id))
		row.add_child(feed_btn)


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
	button.add_theme_stylebox_override("normal", _box(background, background.darkened(0.12), 1, 9, 6))
	button.add_theme_stylebox_override("hover", _box(background.lightened(0.08), background.darkened(0.05), 1, 9, 6))
	button.add_theme_stylebox_override("pressed", _box(background.darkened(0.10), background.darkened(0.20), 1, 9, 6))
	button.add_theme_stylebox_override("disabled", _box(background, background.darkened(0.06), 1, 9, 6))
	button.add_theme_color_override("font_color", font_color)
	button.add_theme_color_override("font_hover_color", font_color)
	button.add_theme_color_override("font_pressed_color", font_color)
	button.add_theme_color_override("font_disabled_color", font_color)
