extends SceneTree
## Verifies:
##   1. Bot admires a freshly COMPLETED object cluster (NOT between sibling legs/parts!)
##      using BotProfile.admire_object_sec (pro=1.0s, detailer=1.6s, speedrunner=0.0s).
##   2. Anti-clipping wand check retracts lance & blocks shooting through/inside foreign meshes.

const PLAYER_RIG_PATH := "res://scenes/main.tscn"
const CHAIR_PATH := "res://prefabs/props/patio_chair.tscn"

var _frames := 0
var _room: Node3D
var _bot: PlayerController
var _chair: Node3D
var _blocker: StaticBody3D
var _parts: Array[CleanableSurface] = []
var _fails := 0

func _physics_process(delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		var gs := root.get_node("GameState")
		gs.free_play = false
		gs.free_play_max_upgrades = false
		gs.upgrade_levels.clear()
		gs.bot_active = false
		gs.set_bot_profile("pro", true)

		_room = Node3D.new()
		_room.name = "BotFeaturesRoom"
		root.add_child(_room)

		var floor_b := StaticBody3D.new()
		floor_b.collision_layer = 1
		var fc := CollisionShape3D.new()
		var fbox := BoxShape3D.new()
		fbox.size = Vector3(20, 0.2, 20)
		fc.shape = fbox
		fc.position = Vector3(0, -0.1, 0)
		floor_b.add_child(fc)
		_room.add_child(floor_b)

		_chair = (load(CHAIR_PATH) as PackedScene).instantiate() as Node3D
		_chair.position = Vector3.ZERO
		_room.add_child(_chair)

		var temp_main := (load(PLAYER_RIG_PATH) as PackedScene).instantiate()
		var pnode := temp_main.find_child("Player", true, false) as PlayerController
		pnode.get_parent().remove_child(pnode)
		temp_main.free()
		_bot = pnode
		_bot.position = Vector3(0.0, 0.95, 2.4)
		_room.add_child(_bot)
		current_scene = _room
		return false

	if _frames == 6:
		_collect(_chair, _parts)
		# --- Test 1: Pro does NOT admire between sibling legs, DOES admire after final part ---
		var gs := root.get_node("GameState")
		gs.set_bot_profile("pro", true)
		_bot._bot_profile = gs.get_active_bot_profile()
		_bot._bot_admire_t = 0.0
		_bot._bot_admire_count = 0
		_bot._bot_queue.clear()
		_bot._rebuild_bot_queue()
		_bot._bot_target = _parts[0]

		# Complete only FIRST part while others remain dirty -> NO admire!
		_parts[0].is_completed = true
		_bot._step_bot(1.0 / 60.0)
		var no_mid_admire := (_bot._bot_admire_t == 0.0 and _bot._bot_admire_count == 0)
		print("[TEST:mid_part_no_admire] ok=%s admire_t=%.2f count=%d" % [str(no_mid_admire), _bot._bot_admire_t, _bot._bot_admire_count])
		if not no_mid_admire:
			_fails += 1

		# Complete ALL remaining parts except last, then finish last -> MUST admire ~1.0s!
		for i in range(1, _parts.size()):
			_parts[i].is_completed = true
		_bot._bot_target = _parts[_parts.size() - 1]
		_bot._step_bot(1.0 / 60.0)
		var pro_admires := (_bot._bot_admire_t >= 0.95 and _bot._bot_admire_count == 1 and not _bot._is_spraying)
		print("[TEST:pro_admire_on_complete] ok=%s admire_t=%.2f count=%d spraying=%s label='%s'" % [
			str(pro_admires), _bot._bot_admire_t, _bot._bot_admire_count, str(_bot._is_spraying), _bot._bot_admire_label
		])
		if not pro_admires:
			_fails += 1

		# --- Test 2: Detailer admires >= 1.5s ---
		gs.set_bot_profile("detailer", true)
		_bot._bot_profile = gs.get_active_bot_profile()
		_bot._bot_admire_t = 0.0
		_bot._bot_target = _parts[_parts.size() - 1]
		_bot._step_bot(1.0 / 60.0)
		var det_ok := (_bot._bot_admire_t >= 1.55)
		print("[TEST:detailer_admire] ok=%s admire_t=%.2f" % [str(det_ok), _bot._bot_admire_t])
		if not det_ok:
			_fails += 1

		# --- Test 3: Speedrunner skips admire ---
		gs.set_bot_profile("speedrunner", true)
		_bot._bot_profile = gs.get_active_bot_profile()
		_bot._bot_admire_t = 0.0
		_bot._bot_admire_count = 0
		_bot._bot_target = _parts[_parts.size() - 1]
		_bot._step_bot(1.0 / 60.0)
		var sr_ok := (_bot._bot_admire_t == 0.0 and _bot._bot_admire_count == 0)
		print("[TEST:speedrunner_no_admire] ok=%s admire_t=%.2f" % [str(sr_ok), _bot._bot_admire_t])
		if not sr_ok:
			_fails += 1

		# Spawn a solid wall directly between player/wand and chair for Test 4
		_blocker = StaticBody3D.new()
		_blocker.name = "ForeignBlocker"
		_blocker.collision_layer = 1
		var bcs := CollisionShape3D.new()
		var bbox := BoxShape3D.new()
		bbox.size = Vector3(2.4, 2.4, 0.35)
		bcs.shape = bbox
		_blocker.add_child(bcs)
		_blocker.position = Vector3(0.0, 1.2, 1.85) # 0.55m ahead of player (wand tip is ~0.85m ahead -> clips inside!)
		_room.add_child(_blocker)
		return false

	if _frames == 9:
		# Reset chair parts dirty and run bot aimed straight through ForeignBlocker
		for p in _parts:
			p.is_completed = false
		var gs := root.get_node("GameState")
		gs.set_bot_profile("pro", true)
		_bot._bot_profile = gs.get_active_bot_profile()
		_bot._bot_admire_t = 0.0
		_bot._bot_target = _parts[0]
		_bot._bot_target_pos = Vector3(0.0, 0.65, 0.0)
		_bot._bot_aim_pos = _bot._bot_target_pos
		_bot._bot_facing_dirty = true
		_bot._bot_orbit_moving = false
		_bot.position = Vector3(0.0, 0.95, 2.4)
		_bot.rotation.y = 0.0
		_bot.camera.rotation.x = -0.35
		for _k in range(8):
			_bot._step_bot(1.0 / 60.0)
		var clip_ok := (_bot._wand_blocked and _bot._wand_pullback_t > 0.05 and not _bot._is_spraying)
		print("[TEST:anti_clip_and_no_shoot_through] ok=%s wand_blocked=%s pullback=%.3f spraying=%s" % [
			str(clip_ok), str(_bot._wand_blocked), _bot._wand_pullback_t, str(_bot._is_spraying)
		])
		if not clip_ok:
			_fails += 1
		print("[BOT FEATURES AUDIT] fails=%d" % _fails)
		quit(0 if _fails == 0 else 1)
		return true
	return false

func _collect(n: Node, out: Array[CleanableSurface]) -> void:
	if n is CleanableSurface:
		out.append(n as CleanableSurface)
	for c in n.get_children():
		_collect(c, out)
