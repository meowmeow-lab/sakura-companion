extends RefCounted
class_name SakuraAnimator
## 小樱多帧关键帧与多套衣橱全动作动画播放器（v1.1）
## 1. 樱花粉洋装（default_pink）：优先加载 actions/keyframes/<pose>/<pose>_01..0n.png，回退 actions/<pose>.png
## 2. 友枝水手服 / 星光天蓝裙：优先加载 outfits/<outfit_id>/<pose>.png（及对应 keyframes/），回退 outfits/<outfit_id>.png

const ACTION_DIR := "res://assets/concepts/actions/"
const KEYFRAME_DIR := "res://assets/concepts/actions/keyframes/"
const OUTFIT_DIR := "res://assets/concepts/outfits/"

const POSE_CONFIG := {
	"idle": {"fps": 2.0, "loop": true},
	"blink": {"fps": 14.0, "loop": false},
	"wink": {"fps": 6.0, "loop": false},
	"hungry": {"fps": 3.0, "loop": true},
	"walk": {"fps": 7.0, "loop": true},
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

## default_pink: pose_name -> Array[Texture2D]
var sequences: Dictionary = {}
## pose_name -> Texture2D (首帧快捷索引，向后兼容 pose_textures)
var first_frames: Dictionary = {}
## outfit_id -> Texture2D (每套服装的默认待机基础图)
var outfit_textures: Dictionary = {}
## outfit_id -> { pose_name: Array[Texture2D] } (每套服装的独立全动作序列)
var outfit_sequences: Dictionary = {}

var current_pose := "idle"
var current_outfit := "default_pink"
var frame_index := 0
var frame_elapsed := 0.0


func load_all(fallback_body_tex: Texture2D = null) -> void:
	sequences.clear()
	first_frames.clear()
	outfit_textures.clear()
	outfit_sequences.clear()

	for pose_name: String in POSE_CONFIG.keys():
		var frames := _load_keyframe_sequence(KEYFRAME_DIR + pose_name, pose_name)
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
		var base_tex: Texture2D = null
		if ResourceLoader.exists(opath):
			var loaded := load(opath)
			if loaded is Texture2D:
				base_tex = loaded
				outfit_textures[outfit_id] = base_tex

		var o_seqs: Dictionary = {}
		var o_dir := OUTFIT_DIR + outfit_id + "/"
		for pose_name: String in POSE_CONFIG.keys():
			var frames := _load_keyframe_sequence(o_dir + "keyframes/" + pose_name, pose_name)
			if frames.is_empty():
				var single_pose := o_dir + pose_name + ".png"
				if ResourceLoader.exists(single_pose):
					var tex := load(single_pose)
					if tex is Texture2D:
						frames.append(tex)
			if not frames.is_empty():
				o_seqs[pose_name] = frames
		if not o_seqs.has("idle") and base_tex != null:
			o_seqs["idle"] = [base_tex]
		outfit_sequences[outfit_id] = o_seqs


func has_pose(pose_name: String) -> bool:
	if current_outfit != "default_pink" and outfit_sequences.has(current_outfit):
		var o_seqs: Dictionary = outfit_sequences[current_outfit]
		if o_seqs.has(pose_name):
			return true
	return sequences.has(pose_name)


func set_outfit(outfit_id: String, target_sprite: Sprite2D) -> String:
	if outfit_id != "default_pink" and not outfit_textures.has(outfit_id):
		outfit_id = "default_pink"
	current_outfit = outfit_id
	frame_index = 0
	frame_elapsed = 0.0
	_apply_current_frame(target_sprite)
	return current_outfit


func play(pose_name: String, target_sprite: Sprite2D, force_restart: bool = false) -> void:
	var resolved := pose_name if has_pose(pose_name) else "idle"
	if resolved != current_pose or force_restart:
		current_pose = resolved
		frame_index = 0
		frame_elapsed = 0.0
	_apply_current_frame(target_sprite)


func tick(delta: float, target_sprite: Sprite2D) -> void:
	var frames := _get_active_frames(current_pose)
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


func _get_active_frames(pose_name: String) -> Array:
	if current_outfit != "default_pink" and outfit_sequences.has(current_outfit):
		var o_seqs: Dictionary = outfit_sequences[current_outfit]
		if o_seqs.has(pose_name):
			return o_seqs[pose_name]
		if o_seqs.has("idle"):
			return o_seqs["idle"]
		if outfit_textures.has(current_outfit):
			return [outfit_textures[current_outfit]]
	return sequences.get(pose_name, sequences.get("idle", []))


func _apply_current_frame(target_sprite: Sprite2D) -> void:
	if target_sprite == null:
		return
	var frames := _get_active_frames(current_pose)
	if frames.is_empty():
		return
	var idx := clampi(frame_index, 0, frames.size() - 1)
	target_sprite.texture = frames[idx]


func _load_keyframe_sequence(folder: String, pose_name: String) -> Array[Texture2D]:
	var result: Array[Texture2D] = []
	for idx in range(1, 17):
		var candidate := "%s/%s_%02d.png" % [folder, pose_name, idx]
		if not ResourceLoader.exists(candidate):
			break
		var tex := load(candidate)
		if tex is Texture2D:
			result.append(tex)
	return result
