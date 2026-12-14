extends Node2D
## 环绕星粒与交互像素粒子系统（支持爱心、音符、闪光星粒与缩放自适应）

enum ParticleKind { HEART, NOTE, SPARKLE }

const HEART_ROWS := [
	"0110110",
	"1111111",
	"1111111",
	"0111110",
	"0011100",
	"0001000",
]

const NOTE_ROWS := [
	"001111",
	"001001",
	"001001",
	"111011",
	"111011",
]

var zoom_scale := 1.0
var ambient_speed_mult := 1.0
var _particles: Array[Dictionary] = []


func _process(delta: float) -> void:
	if not _particles.is_empty():
		var i := _particles.size() - 1
		while i >= 0:
			var p: Dictionary = _particles[i]
			p["age"] = float(p["age"]) + delta
			if float(p["age"]) >= float(p["lifetime"]):
				_particles.remove_at(i)
			else:
				var vy: float = float(p["vy"])
				var vx: float = float(p["vx"])
				var sway_amp: float = float(p["sway_amp"])
				var sway_freq: float = float(p["sway_freq"])
				var phase: float = float(p["phase"])
				var pos: Vector2 = p["pos"]
				pos.y += vy * delta
				pos.x += (vx + sin(float(p["age"]) * sway_freq + phase) * sway_amp) * delta
				p["pos"] = pos
			i -= 1
	queue_redraw()


func spawn_hearts(count: int = 4) -> void:
	for i in count:
		_particles.append({
			"kind": ParticleKind.HEART,
			"pos": Vector2(randf_range(-75.0, 75.0) * zoom_scale, randf_range(-135.0, -75.0) * zoom_scale),
			"vx": randf_range(-12.0, 12.0),
			"vy": randf_range(-58.0, -38.0) * zoom_scale,
			"sway_amp": randf_range(16.0, 28.0),
			"sway_freq": randf_range(4.0, 6.5),
			"phase": randf() * TAU,
			"age": 0.0,
			"lifetime": randf_range(0.95, 1.45),
			"color": Color("ff6fa8") if i % 2 == 0 else Color("ff94c2"),
			"pixel_size": 4.0 * zoom_scale,
		})


func spawn_notes(count: int = 3) -> void:
	for i in count:
		_particles.append({
			"kind": ParticleKind.NOTE if i % 2 == 0 else ParticleKind.SPARKLE,
			"pos": Vector2(randf_range(-80.0, 80.0) * zoom_scale, randf_range(-120.0, -60.0) * zoom_scale),
			"vx": randf_range(-14.0, 14.0),
			"vy": randf_range(-52.0, -34.0) * zoom_scale,
			"sway_amp": randf_range(14.0, 24.0),
			"sway_freq": randf_range(3.8, 5.8),
			"phase": randf() * TAU,
			"age": 0.0,
			"lifetime": randf_range(1.0, 1.5),
			"color": Color("ffd348") if i % 2 == 0 else Color("f472b6"),
			"pixel_size": 4.0 * zoom_scale,
		})


func spawn_sparkles(count: int = 4) -> void:
	for i in count:
		_particles.append({
			"kind": ParticleKind.SPARKLE,
			"pos": Vector2(randf_range(-95.0, 95.0) * zoom_scale, randf_range(-130.0, -30.0) * zoom_scale),
			"vx": randf_range(-18.0, 18.0),
			"vy": randf_range(-48.0, -26.0) * zoom_scale,
			"sway_amp": randf_range(10.0, 20.0),
			"sway_freq": randf_range(4.5, 7.0),
			"phase": randf() * TAU,
			"age": 0.0,
			"lifetime": randf_range(0.85, 1.3),
			"color": Color("ffd348") if i % 2 == 0 else Color("7dd3fc"),
			"pixel_size": 3.5 * zoom_scale,
		})


func _draw() -> void:
	var t := (Time.get_ticks_msec() / 1000.0) * ambient_speed_mult
	for i in 5:
		var angle := t * 0.7 + float(i) * TAU / 5.0
		var radius := (162.0 + sin(t * 1.7 + i) * 12.0) * zoom_scale
		var p := Vector2(cos(angle) * radius, sin(angle) * radius * 0.62 - 20.0 * zoom_scale)
		var color := Color(0.945, 0.373, 0.569, 0.85) if i % 2 == 0 else Color(1.0, 0.827, 0.282, 0.85)
		_draw_pixel_star(p, color, 4.5 * zoom_scale)

	for p: Dictionary in _particles:
		var ratio := clampf(1.0 - float(p["age"]) / float(p["lifetime"]), 0.0, 1.0)
		var col: Color = p["color"]
		col.a = sin(ratio * PI * 0.5)
		var pos: Vector2 = p["pos"]
		var ps: float = maxf(2.0, float(p["pixel_size"]))
		match int(p["kind"]):
			ParticleKind.HEART:
				_draw_bitmap(pos, HEART_ROWS, col, ps)
			ParticleKind.NOTE:
				_draw_bitmap(pos, NOTE_ROWS, col, ps)
			_:
				_draw_pixel_star(pos, col, ps * 1.35)


func _draw_pixel_star(p: Vector2, color: Color, s: float = 8.0) -> void:
	var center_col := Color(1.0, 0.957, 0.78, color.a)
	draw_rect(Rect2(p + Vector2(-s, -s * 3.0), Vector2(s * 2.0, s * 6.0)), color)
	draw_rect(Rect2(p + Vector2(-s * 3.0, -s), Vector2(s * 6.0, s * 2.0)), color)
	draw_rect(Rect2(p + Vector2(-s, -s), Vector2(s * 2.0, s * 2.0)), center_col)


func _draw_bitmap(center: Vector2, rows: Array, color: Color, px: float) -> void:
	var h := rows.size()
	if h == 0:
		return
	var w := str(rows[0]).length()
	var origin := center - Vector2(w * px * 0.5, h * px * 0.5)
	for ry in h:
		var row_str := str(rows[ry])
		for rx in row_str.length():
			if row_str[rx] == "1":
				draw_rect(Rect2(origin + Vector2(rx * px, ry * px), Vector2(px, px)), color)
