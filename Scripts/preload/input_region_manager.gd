extends Node
## 声明式桌面鼠标穿透与输入区域管理器
## 统一管理所有需要拦截鼠标的 UI Control 与自定义矩形提供者，彻底替代旧版 clickZoneSum 引用计数。

var _controls: Dictionary = {}
var _providers: Dictionary = {}
var _captured_ids: Dictionary = {}
var _use_x11_regions := false


func _ready() -> void:
	_use_x11_regions = TransparentWindow.UsesInputRegions()


## 注册一个 UI Control，当其在场景树中可见时自动将其包围盒纳入可点击区域
func register_control(control: Control, padding: float = 4.0) -> void:
	if control == null:
		return
	var id := control.get_instance_id()
	_controls[id] = {
		"ref": weakref(control),
		"padding": padding,
	}


func unregister_control(control: Control) -> void:
	if control == null:
		return
	var id := control.get_instance_id()
	_remove_id(id)
	_controls.erase(id)


## 注册动态矩形提供函数：provider() -> Rect2（返回面积 <= 0 的 Rect2 表示当前不拦截）
func register_rect_provider(id: int, provider: Callable) -> void:
	_providers[id] = provider


func unregister_rect_provider(id: int) -> void:
	_remove_id(id)
	_providers.erase(id)


## 在拖拽等连续指针操作期间锁定不穿透，防止鼠标快速移动越出包围盒时丢失拖拽焦点
func set_pointer_capture(id: int, captured: bool) -> void:
	if captured:
		_captured_ids[id] = true
	else:
		_captured_ids.erase(id)


func _remove_id(id: int) -> void:
	_captured_ids.erase(id)
	if _use_x11_regions:
		TransparentWindow.RemoveInputRect(id)


func _process(_delta: float) -> void:
	var stale_controls: Array[int] = []
	var stale_providers: Array[int] = []
	var mouse_pos := get_viewport().get_mouse_position()
	var hit_any := not _captured_ids.is_empty()

	for id: int in _controls.keys():
		var entry: Dictionary = _controls[id]
		var wr: WeakRef = entry["ref"]
		var ctrl := wr.get_ref() as Control
		if ctrl == null or not is_instance_valid(ctrl):
			stale_controls.append(id)
			continue
		var active := ctrl.is_inside_tree() and ctrl.is_visible_in_tree()
		var rect := ctrl.get_global_rect().grow(float(entry["padding"])) if active else Rect2()
		if _use_x11_regions:
			TransparentWindow.SetInputRect(id, rect, active)
		elif active and not hit_any and rect.has_point(mouse_pos):
			hit_any = true

	for id: int in _providers.keys():
		var provider: Callable = _providers[id]
		if not provider.is_valid():
			stale_providers.append(id)
			continue
		var rect: Rect2 = provider.call()
		var active := rect.size.x > 0.0 and rect.size.y > 0.0
		if _use_x11_regions:
			TransparentWindow.SetInputRect(id, rect, active)
		elif active and not hit_any and rect.has_point(mouse_pos):
			hit_any = true

	for id in stale_controls:
		_remove_id(id)
		_controls.erase(id)
	for id in stale_providers:
		_remove_id(id)
		_providers.erase(id)

	if not _use_x11_regions:
		TransparentWindow.SetClickThrough(not hit_any)
