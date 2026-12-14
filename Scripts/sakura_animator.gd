extends RefCounted
class_name SakuraAnimator
## 小樱多帧关键帧与单帧回退动画播放器（PRD §4.2.1 & §4.2.2）
## 优先加载 res://assets/concepts/actions/keyframes/<pose>/<pose>_01..0n.png，缺失时无缝回退至单张 <pose>.png。

const ACTION_DIR := "res://assets/concepts/actions/"
const KEYFRAME_DIR := "res://assets/concepts/actions/keyframes/"
const OUTFIT_DIR := "res://assets/concepts/outfits/"

const POSE_CONFIG := {
	"idle": {"fps": 2.0, "loop": true},
	"blink": {"fps": 10.0, "loop": false},
	"wink": {"fps": 6.0, "loop": false},
	"hungry": {"fps": 3.0, "loop": true},
	"walk": {"fps": 6.0, "loop": true},
	"study": {"fps": 2.0, "loop": true},
	"rest": {"fps": 2.0, "loop": true},
	"talk": {"fps": 7.0, "loop": true},
	"feed_wait": {"fps": 4.0, "loop": true},
	"pet": {"fps": 6.0, "loop": false},
	"eat": {"fps": 5.0, "loop": false},
	"sleep": {"fps": 1.5, "loop": true},
	"wake": {"fps": 5.0, "loop": false},
	"fly": {"fps": 6.0, "loop": true},
}

const OUTFIT_FILES := {
	"tomoeda_uniform": OUTFIT_DIR + "tomoeda_uniform.png",
	"starlight_blue_dress": OUTFIT_DIR + "starlight_blue_dress.png",
}

## pose_name -> Array[Texture2D]
var sequences: Dictionary = {}
## pose_name -> Texture2D (首帧快捷索引，向后兼容 pose_textures)
var first_frames: Dictionary = {}
## outfit_id -> Texture2D
var outfit_textures: Dictionary = {}

var current_pose := "idle"
var current_outfit := "default_pink"
var frame_index := 0
var frame_elapsed := 0.0


func load_all(fallback_body_tex: Texture2D = null) -> void:
	sequences.clear()
	first_frames.clear()
	outfit_textures.clear()

	for pose_name: String in POSE_CONFIG.keys():
		var frames := _load_keyframe_sequence(pose_name)
		if frames.is_empty():
			var single_path := ACTION_DIR + pose_name + ".png"
			if ResourceLoader.exists(single_path):
				var tex := load(single_path)
				if tex is Texture2D:
					frames.append(tex)
		if not frames.is_empty():
			sequences[pose_name] = frames
			first_frames[pose_name] = frames[0]

	if not sequences.has("idle") and fallback_body_tex != null:
		sequences["idle"] = [fallback_body_tex]
		first_frames["idle"] = fallback_body_tex

	for outfit_id: String in OUTFIT_FILES.keys():
		var opath: String = OUTFIT_FILES[outfit_id]
		if ResourceLoader.exists(opath):
			var otex := load(opath)
			if otex is Texture2D:
				outfit_textures[outfit_id] = otex


func has_pose(pose_name: String) -> bool:
	return sequences.has(pose_name)


func set_outfit(outfit_id: String, target_sprite: Sprite2D) -> String:
	if outfit_id != "default_pink" and not outfit_textures.has(outfit_id):
		outfit_id = "default_pink"
	current_outfit = outfit_id
	_apply_current_frame(target_sprite)
	return current_outfit


func play(pose_name: String, target_sprite: Sprite2D, force_restart: bool = false) -> void:
	var resolved := pose_name if sequences.has(pose_name) else "idle"
	if resolved != current_pose or force_restart:
		current_pose = resolved
		frame_index = 0
		frame_elapsed = 0.0
	_apply_current_frame(target_sprite)


func tick(delta: float, target_sprite: Sprite2D) -> void:
	if current_outfit != "default_pink" and outfit_textures.has(current_outfit):
		return
	var frames: Array = sequences.get(current_pose, [])
	if frames.size() <= 1:
		return
	var cfg: Dictionary = POSE_CONFIG.get(current_pose, {"fps": 4.0, "loop": true})
	var fps := maxf(0.5, float(cfg.get("fps", 4.0)))
	var frame_dur := 1.0 / fps
	frame_elapsed += delta
	if frame_elapsed < frame_dur:
		return
	frame_elapsed = fmod(frame_elapsed, frame_dur)
	if frame_index + 1 < frames.size():
		frame_index += 1
		_apply_current_frame(target_sprite)
	elif bool(cfg.get("loop", true)):
		frame_index = 0
		_apply_current_frame(target_sprite)


func _apply_current_frame(target_sprite: Sprite2D) -> void:
	if target_sprite == null:
		return
	if current_outfit != "default_pink" and outfit_textures.has(current_outfit):
		target_sprite.texture = outfit_textures[current_outfit]
		return
	var frames: Array = sequences.get(current_pose, sequences.get("idle", []))
	if frames.is_empty():
		return
	var idx := clampi(frame_index, 0, frames.size() - 1)
	target_sprite.texture = frames[idx]


func _load_keyframe_sequence(pose_name: String) -> Array[Texture2D]:
	var result: Array[Texture2D] = []
	var folder := KEYFRAME_DIR + pose_name
	for idx in range(1, 17):
		var candidate := "%s/%s_%02d.png" % [folder, pose_name, idx]
		if not ResourceLoader.exists(candidate):
			break
		var tex := load(candidate)
		if tex is Texture2D:
			result.append(tex)
	return result
