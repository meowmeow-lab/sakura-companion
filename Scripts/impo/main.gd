extends Node2D
## 桌面透明覆盖主场景控制器（纯小樱架构）

const SCREEN_POLL_INTERVAL := 2.0

var _last_usable_rect := Rect2i()
var _poll_timer := 0.0


func _ready() -> void:
	_apply_desktop_geometry(true)


func _process(delta: float) -> void:
	_poll_timer += delta
	if _poll_timer < SCREEN_POLL_INTERVAL:
		return
	_poll_timer = 0.0
	_apply_desktop_geometry(false)


func _apply_desktop_geometry(force: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var usable := DisplayServer.screen_get_usable_rect()
	if not force and usable == _last_usable_rect:
		return
	_last_usable_rect = usable
	if usable.size.x > 64 and usable.size.y > 64:
		# 保持比全屏小 1px，避免 Windows 将无边框窗口识别为独占全屏应用导致透明失效或闪烁
		DisplayServer.window_set_size(usable.size - Vector2i(1, 1))
		DisplayServer.window_set_position(usable.position)
	if OS.get_name() == "Linux":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)

	var sakura := get_node_or_null("SakuraPet")
	if not force and sakura and sakura.has_method("_clamp_pet_position"):
		sakura.base_position = sakura._clamp_pet_position(sakura.base_position)
		sakura.position = sakura.base_position


func position_panel_near_pet(panel: Control) -> void:
	if panel == null:
		return
	var screen := get_viewport().get_visible_rect().size
	if DisplayServer.get_name() != "headless":
		var usable := Vector2(DisplayServer.screen_get_usable_rect().size)
		if usable.x > screen.x or usable.y > screen.y:
			screen = usable
	var sakura := get_node_or_null("SakuraPet")
	if sakura == null:
		panel.position = Vector2(
			clampf(screen.x * 0.5 - panel.size.x * 0.5, 12.0, maxf(12.0, screen.x - panel.size.x - 12.0)),
			clampf(screen.y * 0.5 - panel.size.y * 0.5, 12.0, maxf(12.0, screen.y - panel.size.y - 12.0))
		)
		return
	var zoom := float(sakura.get("zoom_factor")) if ("zoom_factor" in sakura) else 1.0
	var side_gap := 175.0 * zoom + 16.0
	var pet_pos: Vector2 = sakura.global_position
	var left_x := pet_pos.x - side_gap - panel.size.x
	var right_x := pet_pos.x + side_gap
	var target_x := left_x
	if left_x < 12.0 and (right_x + panel.size.x <= screen.x - 12.0 or (screen.x - right_x) > (pet_pos.x - side_gap)):
		target_x = right_x
	target_x = clampf(target_x, 12.0, maxf(12.0, screen.x - panel.size.x - 12.0))
	var target_y := clampf(pet_pos.y - panel.size.y * 0.58, 12.0, maxf(12.0, screen.y - panel.size.y - 16.0))
	panel.position = Vector2(target_x, target_y)


func toggle_ollama_chat() -> void:
	var ui_layer: Node = get_node_or_null("CanvasLayer2")
	if ui_layer == null:
		ui_layer = self
	var existing := ui_layer.get_node_or_null("OllamaChat")
	if existing:
		existing.visible = not existing.visible
		if existing.visible and existing.has_method("focus_input"):
			existing.focus_input()
		return
	var chat := preload("res://Scripts/ui/ollama_chat.gd").new()
	chat.name = "OllamaChat"
	ui_layer.add_child(chat)


func toggle_settings_panel() -> void:
	var ui_layer: Node = get_node_or_null("CanvasLayer2")
	if ui_layer == null:
		ui_layer = self
	var existing := ui_layer.get_node_or_null("SakuraSettingsPanel")
	if existing:
		existing.visible = not existing.visible
		return
	var panel := preload("res://Scripts/ui/sakura_settings_panel.gd").new()
	panel.name = "SakuraSettingsPanel"
	ui_layer.add_child(panel)


func toggle_organizer_panel() -> void:
	var ui_layer: Node = get_node_or_null("CanvasLayer2")
	if ui_layer == null:
		ui_layer = self
	var existing := ui_layer.get_node_or_null("SakuraOrganizerPanel")
	if existing:
		existing.visible = not existing.visible
		return
	var panel := preload("res://Scripts/ui/organizer_panel.gd").new()
	panel.name = "SakuraOrganizerPanel"
	ui_layer.add_child(panel)
