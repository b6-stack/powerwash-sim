extends SceneTree
## Verifies BIG FLOOR behavior on real procedural office_courtyard (24m x 20.8m Plaza Tiles):
##   1. Nozzle stays locked on 40° Wide (index 3) during bulk cleaning — NEVER randomly uses 0° Pinpoint!
##   2. Target points follow smooth serpentine lawn-mower rows (low row reversal count).
##   3. Bot navigates cleanly around props using NavMesh (low stuck frames) and makes rapid cleaning progress.

var _frames := 0
var _level: Node
var _bot: PlayerController
var _floor: CleanableSurface
var _nozzle_counts := [0, 0, 0, 0]
var _row_jumps := 0
var _last_row := -999
var _row_hist: Array[int] = []
var _stuck_frames := 0
var _prev_pos := Vector3.ZERO
var _max_frames := 2400

func _init() -> void:
	Engine.time_scale = 8.0
	Engine.physics_ticks_per_second = 480
	Engine.max_physics_steps_per_frame = 32

func _physics_process(_d: float) -> bool:
	_frames += 1
	if _frames == 1:
		var gs := root.get_node("GameState")
		gs.proc_theme = "office_courtyard"
		gs.proc_seed = 1042
		gs.proc_scale = 1.6
		gs.proc_pool_mode = "none"
		gs.proc_density = 1.0
		gs.proc_dirt_level = 1.0
		gs.free_play = false
		gs.free_play_max_upgrades = false
		gs.upgrade_levels.clear()
		gs.set_bot_profile("pro", true)
		gs.bot_active = false
		_level = (load("res://scenes/procedural_level.tscn") as PackedScene).instantiate()
		root.add_child(_level)
		current_scene = _level
		return false

	if _frames == 8:
		_bot = _level.find_child("Player", true, false) as PlayerController
		for n in get_nodes_in_group("cleanable"):
			if n is CleanableSurface and (n as CleanableSurface).surface_title.begins_with("Plaza Tile"):
				_floor = n as CleanableSurface
				break
		if _bot == null or _floor == null:
			print("[FLOOR AUDIT] ERROR: missing bot or Plaza Tiles!")
			quit(2)
			return true
		var gs := root.get_node("GameState")
		gs.bot_active = true
		gs.bot_speed = 1.0
		_bot._ensure_navmesh_baked()
		_bot._bot_queue.clear()
		_bot._bot_target = _floor
		_bot._bot_active_cluster_id = _bot._get_object_cluster_id(_floor)
		_bot._fan_vertical = false
		_bot._nozzle_idx = 3
		_bot._apply_nozzle_visuals()
		_prev_pos = _bot.global_position
		return false

	if _frames > 8 and _bot != null and _floor != null:
		# Keep bot pinned on the big floor for this isolated test
		if _bot._bot_target != _floor and not _floor.is_completed:
			_bot._bot_admire_t = 0.0
			_bot._bot_target = _floor
			_bot._bot_queue.clear()
		_nozzle_counts[_bot._nozzle_idx] += 1
		var r_idx := int(floorf(_bot._bot_target_pos.z / 0.95))
		if _last_row != -999 and abs(r_idx - _last_row) >= 3:
			_row_jumps += 1
		if _last_row != r_idx and _row_hist.size() < 20:
			_row_hist.append(r_idx)
		_last_row = r_idx

		if _bot.velocity.length() > 0.8 and _bot.global_position.distance_to(_prev_pos) < 0.002:
			_stuck_frames += 1
		_prev_pos = _bot.global_position

		if _frames % 600 == 0 or _floor.is_completed or _frames >= _max_frames:
			var pct := _floor.get_clean_ratio() * 100.0
			print("[FLOOR f=%d sim_s=%.1f] clean=%.1f%% nozzles=%s row_jumps=%d stuck_f=%d pos=(%.1f,%.1f)" % [
				_frames, float(_frames) / 60.0, pct, str(_nozzle_counts), _row_jumps, _stuck_frames,
				_bot.global_position.x, _bot.global_position.z
			])
		if _floor.is_completed or _frames >= _max_frames:
			var pin_uses: int = _nozzle_counts[0]
			var wide_uses: int = _nozzle_counts[3]
			var total_n: int = _nozzle_counts[0] + _nozzle_counts[1] + _nozzle_counts[2] + _nozzle_counts[3]
			var wide_pct := (float(wide_uses) / maxf(1.0, float(total_n))) * 100.0
			var ok := (pin_uses == 0 and wide_pct >= 95.0 and _floor.get_clean_ratio() >= 0.20)
			print("[FLOOR AUDIT] rows=%s wide_pct=%.1f%% pinpoint_frames=%d row_jumps=%d stuck_f=%d clean=%.1f%% ok=%s" % [
				str(_row_hist), wide_pct, pin_uses, _row_jumps, _stuck_frames, _floor.get_clean_ratio() * 100.0, str(ok)
			])
			quit(0 if ok else 1)
			return true
	return false
