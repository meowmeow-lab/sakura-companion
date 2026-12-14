extends Node
## Windows 系统托盘常驻控制器（基于 Godot 4 原生 StatusIndicator + PopupMenu）

enum MenuId {
	TOGGLE_VISIBLE = 1,
	SUMMON_CENTER = 2,
	OPEN_CHAT = 3,
	OPEN_STUDY = 4,
	TOGGLE_DND = 5,
	TOGGLE_LOCK_POS = 6,
	OPEN_SETTINGS = 7,
	OPEN_STATS = 8,
	OPEN_ORGANIZER = 9,
	OUTFIT_PINK = 21,
	OUTFIT_UNIFORM = 22,
	OUTFIT_BLUE = 23,
	QUIT_APP = 99,
}

var _indicator: StatusIndicator
var _menu: PopupMenu
var _pet_hidden := false


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var icon_image := _build_sakura_icon_image()
	if icon_image:
		DisplayServer.set_icon(icon_image)
	if not DisplayServer.has_feature(DisplayServer.FEATURE_STATUS_INDICATOR):
		return

	_menu = PopupMenu.new()
	_menu.name = "TrayPopupMenu"
	add_child(_menu)
	_rebuild_menu_items()
	_menu.id_pressed.connect(_on_menu_id_pressed)

	_indicator = StatusIndicator.new()
	_indicator.name = "SakuraTrayIndicator"
	_indicator.tooltip = "小樱桌宠 (Sakura Companion)"
	if icon_image:
		_indicator.icon = ImageTexture.create_from_image(icon_image)
	_indicator.pressed.connect(_on_indicator_pressed)
	add_child(_indicator)
	_indicator.menu = _menu.get_path()

	SakuraSettings.setting_changed.connect(_on_setting_changed)


func is_pet_hidden() -> bool:
	return _pet_hidden


func set_pet_hidden(hidden: bool) -> void:
	if _pet_hidden == hidden:
		return
	_pet_hidden = hidden
	var sakura := _get_sakura()
	if sakura and sakura.has_method("set_desktop_hidden"):
		sakura.set_desktop_hidden(_pet_hidden)
	_sync_menu_states()


func popup_context_menu(screen_pos: Vector2i) -> void:
	if _menu == null:
		return
	_sync_menu_states()
	_menu.position = screen_pos
	_menu.popup()


func _rebuild_menu_items() -> void:
	if _menu == null:
		return
	_menu.clear()
	_menu.add_item("显示小樱" if _pet_hidden else "隐藏小樱", MenuId.TOGGLE_VISIBLE)
	_menu.add_item("召唤回屏幕中央", MenuId.SUMMON_CENTER)
	_menu.add_separator()
	_menu.add_item("打开高级 AI 与记忆设置...", MenuId.OPEN_CHAT)
	_menu.add_item("陪读与备忘清单手账", MenuId.OPEN_STUDY)
	_menu.add_item("今日完成与桌面使用统计", MenuId.OPEN_STATS)
	_menu.add_item("魔法文件夹整理助手...", MenuId.OPEN_ORGANIZER)
	_menu.add_separator()
	_menu.add_radio_check_item("服装：樱花粉魔法洋装（全动作）", MenuId.OUTFIT_PINK)
	_menu.add_radio_check_item("服装：友枝小学水手服", MenuId.OUTFIT_UNIFORM)
	_menu.add_radio_check_item("服装：星光天蓝魔法裙", MenuId.OUTFIT_BLUE)
	_menu.add_separator()
	_menu.add_check_item("免打扰模式", MenuId.TOGGLE_DND)
	_menu.add_check_item("锁定位置", MenuId.TOGGLE_LOCK_POS)
	_menu.add_separator()
	_menu.add_item("全局设置...", MenuId.OPEN_SETTINGS)
	_menu.add_item("退出小樱", MenuId.QUIT_APP)
	_sync_menu_states()


func _sync_menu_states() -> void:
	if _menu == null:
		return
	var vis_idx := _menu.get_item_index(MenuId.TOGGLE_VISIBLE)
	if vis_idx >= 0:
		_menu.set_item_text(vis_idx, "显示小樱" if _pet_hidden else "隐藏小樱")
	var dnd_idx := _menu.get_item_index(MenuId.TOGGLE_DND)
	if dnd_idx >= 0:
		_menu.set_item_checked(dnd_idx, bool(SakuraSettings.get_value("window", "dnd_enabled", false)))
	var lock_idx := _menu.get_item_index(MenuId.TOGGLE_LOCK_POS)
	if lock_idx >= 0:
		_menu.set_item_checked(lock_idx, bool(SakuraSettings.get_value("window", "lock_position", false)))
	var cur_outfit := str(SakuraSettings.get_value("window", "outfit", "default_pink"))
	for pair in [
		[MenuId.OUTFIT_PINK, "default_pink"],
		[MenuId.OUTFIT_UNIFORM, "tomoeda_uniform"],
		[MenuId.OUTFIT_BLUE, "starlight_blue_dress"],
	]:
		var oidx := _menu.get_item_index(int(pair[0]))
		if oidx >= 0:
			_menu.set_item_checked(oidx, cur_outfit == str(pair[1]))


func _on_setting_changed(section: String, _key: String, _value: Variant) -> void:
	if section == "window":
		_sync_menu_states()


func _on_indicator_pressed(mouse_button: int, _mouse_position: Vector2i) -> void:
	if mouse_button != MOUSE_BUTTON_LEFT:
		return
	if _pet_hidden:
		set_pet_hidden(false)
		return
	var sakura := _get_sakura()
	if sakura and sakura.has_method("toggle_action_menu"):
		sakura.toggle_action_menu()


func _on_menu_id_pressed(id: int) -> void:
	var sakura := _get_sakura()
	match id:
		MenuId.TOGGLE_VISIBLE:
			set_pet_hidden(not _pet_hidden)
		MenuId.SUMMON_CENTER:
			set_pet_hidden(false)
			if sakura and sakura.has_method("summon_to_safe_spot"):
				sakura.summon_to_safe_spot()
		MenuId.OPEN_CHAT:
			set_pet_hidden(false)
			var scene := get_tree().current_scene
			if scene and scene.has_method("toggle_ollama_chat"):
				scene.toggle_ollama_chat()
		MenuId.OPEN_STUDY:
			set_pet_hidden(false)
			if sakura and sakura.get("study") != null:
				sakura.study.toggle_panel()
		MenuId.OPEN_STATS:
			set_pet_hidden(false)
			if sakura and sakura.get("study") != null and sakura.study.has_method("open_stats_tab"):
				sakura.study.open_stats_tab()
		MenuId.OPEN_ORGANIZER:
			set_pet_hidden(false)
			var scene := get_tree().current_scene
			if scene and scene.has_method("toggle_organizer_panel"):
				scene.toggle_organizer_panel()
		MenuId.TOGGLE_DND:
			var next_dnd := not bool(SakuraSettings.get_value("window", "dnd_enabled", false))
			SakuraSettings.set_value("window", "dnd_enabled", next_dnd)
		MenuId.TOGGLE_LOCK_POS:
			var next_lock := not bool(SakuraSettings.get_value("window", "lock_position", false))
			SakuraSettings.set_value("window", "lock_position", next_lock)
		MenuId.OPEN_SETTINGS:
			set_pet_hidden(false)
			var scene := get_tree().current_scene
			if scene and scene.has_method("toggle_settings_panel"):
				scene.toggle_settings_panel()
		MenuId.OUTFIT_PINK:
			set_pet_hidden(false)
			if sakura and sakura.has_method("set_outfit"):
				sakura.set_outfit("default_pink")
		MenuId.OUTFIT_UNIFORM:
			set_pet_hidden(false)
			if sakura and sakura.has_method("set_outfit"):
				sakura.set_outfit("tomoeda_uniform")
		MenuId.OUTFIT_BLUE:
			set_pet_hidden(false)
			if sakura and sakura.has_method("set_outfit"):
				sakura.set_outfit("starlight_blue_dress")
		MenuId.QUIT_APP:
			SakuraState.save_state()
			SakuraSettings.save_settings()
			ProductivityStore.save_all()
			get_tree().quit()


func _get_sakura() -> Node:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	return scene.get_node_or_null("SakuraPet")


func _build_sakura_icon_image() -> Image:
	for candidate in ["res://assets/concepts/layers/head-transparent.png", "res://assets/concepts/actions/idle.png"]:
		if not ResourceLoader.exists(candidate):
			continue
		var tex := load(candidate) as Texture2D
		if tex == null:
			continue
		var src := tex.get_image()
		if src == null or src.is_empty():
			continue
		var used := src.get_used_rect()
		if used.size.x <= 0 or used.size.y <= 0:
			continue
		var side := maxi(used.size.x, used.size.y)
		var square := Image.create(side, side, false, Image.FORMAT_RGBA8)
		square.fill(Color(0, 0, 0, 0))
		var dst_offset := Vector2i((side - used.size.x) / 2, (side - used.size.y) / 2)
		square.blit_rect(src, used, dst_offset)
		square.resize(64, 64, Image.INTERPOLATE_NEAREST)
		return square

	# 程序化像素星章兜底图标
	var fallback := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	fallback.fill(Color(0, 0, 0, 0))
	fallback.fill_rect(Rect2i(26, 8, 12, 48), Color("ef70ab"))
	fallback.fill_rect(Rect2i(8, 26, 48, 12), Color("ef70ab"))
	fallback.fill_rect(Rect2i(20, 20, 24, 24), Color("ffd348"))
	fallback.fill_rect(Rect2i(26, 26, 12, 12), Color("fff4c7"))
	return fallback
