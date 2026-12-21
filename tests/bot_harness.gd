extends SceneTree
## Incremental Bot Test Harness (base stats, exact 60Hz).
## Skips parts already marked PASS in res://tests/bot_pass_cache.json so follow-up
## runs test ONLY failed or newly added parts in seconds instead of minutes!
##
## Usage:
##   godot --headless --path . --script res://tests/bot_harness.gd -- <level_id> [--all] [--only pat1,pat2] [--max-frames N] [--stall-frames N]

const CACHE_DIR := "res://tests"

var _frames := 0
var _lvl_id := "backyard"
var _run_all := false
var _only_patterns: PackedStringArray = PackedStringArray()
var _max_frames := 180000
var _stall_limit := 18000
var _lvl_cfg: Dictionary = {}
var _inst: Node
var _bot: PlayerController
var _all_parts: Array[CleanableSurface] = []
var _active_parts: Array[CleanableSurface] = []
var _part_keys: Dictionary = {} # instance_id -> String
var _cache: Dictionary = {}
var _skipped_passed := 0
var _last_done := -1
var _no_done_frames := 0

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := args[i]
		if a == "--all":
			_run_all = true
		elif a == "--only" and i + 1 < args.size():
			_only_patterns = args[i + 1].split(",", false)
			i += 1
		elif a == "--max-frames" and i + 1 < args.size():
			_max_frames = args[i + 1].to_int()
			i += 1
		elif a == "--stall-frames" and i + 1 < args.size():
			_stall_limit = args[i + 1].to_int()
			i += 1
		elif not a.begins_with("-"):
			_lvl_id = a
		i += 1
	Engine.time_scale = 8.0
	Engine.physics_ticks_per_second = 480
	Engine.max_physics_steps_per_frame = 32
	_load_cache()

func _physics_process(_d: float) -> bool:
	_frames += 1
	if _frames == 1:
		var gs := root.get_node("GameState")
		gs.free_play = false
		gs.free_play_max_upgrades = false
		gs.upgrade_levels.clear()
		for cfg in gs.FIXED_LEVELS:
			if cfg["id"] == _lvl_id:
				_lvl_cfg = cfg
				break
		if _lvl_cfg.is_empty():
			print("[HARNESS] Unknown level: ", _lvl_id)
			quit(2)
			return true
		if _lvl_cfg.has("theme"): gs.proc_theme = _lvl_cfg["theme"]
		if _lvl_cfg.has("seed"): gs.proc_seed = int(_lvl_cfg["seed"])
		if _lvl_cfg.has("scale"): gs.proc_scale = float(_lvl_cfg["scale"])
		if _lvl_cfg.has("pool_mode"): gs.proc_pool_mode = _lvl_cfg["pool_mode"]
		gs.proc_density = 1.0
		gs.proc_dirt_level = 1.0
		_inst = (load(str(_lvl_cfg["scene"])) as PackedScene).instantiate()
		root.add_child(_inst)
		return false

	if _frames == 6:
		_bot = _inst.find_child("Player", true, false) as PlayerController
		_all_parts = _collect(_inst)
		var lvl_cache: Dictionary = _cache.get(_lvl_id, {})
		var active_cnt := 0
		for p in _all_parts:
			var k := _make_key(p)
			_part_keys[p.get_instance_id()] = k
			var in_slice := _only_patterns.is_empty()
			if not in_slice:
				for pat in _only_patterns:
					if p.surface_title.findn(pat.strip_edges()) >= 0:
						in_slice = true
						break
			if not in_slice:
				_force_complete_quiet(p)
				_skipped_passed += 1
			elif (not _run_all) and lvl_cache.has(k) and bool((lvl_cache[k] as Dictionary).get("pass", false)):
				# Already verified PASS -> complete silently so the bot skips straight to remaining work!
				_force_complete_quiet(p)
				_skipped_passed += 1
			elif p.is_completed:
				# Auto-completed by bake_reachability() (100% hidden/buried) -> treat as PASS
				_skipped_passed += 1
			else:
				_active_parts.append(p)
				active_cnt += 1

		print("[HARNESS:%s] total=%d skipped_pass=%d testing=%d mode=%s" % [
			_lvl_id, _all_parts.size(), _skipped_passed, active_cnt,
			"ALL" if _run_all else "FAILED_ONLY"
		])
		if active_cnt == 0:
			print("[HARNESS:%s] ALL_CLEAN (cached) %d/%d" % [_lvl_id, _all_parts.size(), _all_parts.size()])
			quit(0)
			return true

		var gs := root.get_node("GameState")
		gs.bot_active = true
		gs.bot_speed = 2.0
		_bot._bot_queue.clear()
		_bot._bot_target = null
		return false

	if _frames > 6 and _frames % 1500 == 0:
		var done_active := 0
		var sum_r := 0.0
		for p in _active_parts:
			sum_r += p.get_clean_ratio()
			if p.is_completed:
				done_active += 1
		var total_done := _skipped_passed + done_active
		var cur_n := _bot._bot_target.surface_title if (_bot._bot_target != null and is_instance_valid(_bot._bot_target)) else "NONE"
		var cur_r := _bot._bot_target.get_clean_ratio() if (_bot._bot_target != null and is_instance_valid(_bot._bot_target)) else 0.0
		print("[%s] f=%d sim_m=%.1f done=%d/%d (batch %d/%d, avg=%.1f%%) cur=%s(%.0f%%)" % [
			_lvl_id, _frames, float(_frames) / 3600.0, total_done, _all_parts.size(),
			done_active, _active_parts.size(), (sum_r / float(maxi(1, _active_parts.size()))) * 100.0,
			cur_n, cur_r * 100.0
		])
		if done_active == _active_parts.size():
			_record_results()
			print("[HARNESS:%s] ALL_CLEAN f=%d sim_m=%.1f done=%d/%d" % [
				_lvl_id, _frames, float(_frames) / 3600.0, _all_parts.size(), _all_parts.size()
			])
			quit(0)
			return true
		if done_active == _last_done:
			_no_done_frames += 1500
		else:
			_no_done_frames = 0
			_last_done = done_active

	if _frames >= _max_frames or _no_done_frames >= _stall_limit:
		_record_results()
		var done_active := 0
		var failed := []
		for p in _active_parts:
			if p.is_completed:
				done_active += 1
			else:
				failed.append([p.get_clean_ratio(), p.surface_title, p.mesh_shape, p._total_reachable, p._total_pixels])
		failed.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		print("[HARNESS:%s] DONE f=%d sim_m=%.1f total_pass=%d/%d new_pass=%d/%d remaining_fail=%d" % [
			_lvl_id, _frames, float(_frames) / 3600.0,
			_skipped_passed + done_active, _all_parts.size(),
			done_active, _active_parts.size(), failed.size()
		])
		for it in failed.slice(0, 20):
			print("  FAIL %.1f%% %s (shape=%d reach=%d/%d)" % [float(it[0]) * 100.0, str(it[1]), int(it[2]), int(it[3]), int(it[4])])
		quit(0 if failed.is_empty() else 1)
		return true
	return false

func _make_key(p: CleanableSurface) -> String:
	var b: Dictionary = p.get_world_bounds_info()
	var c := (b["center"] as Vector3).snapped(Vector3(0.05, 0.05, 0.05))
	var s := (b["size"] as Vector3).snapped(Vector3(0.05, 0.05, 0.05))
	return "%s|sh%d|c%.2f,%.2f,%.2f|s%.2f,%.2f,%.2f" % [p.surface_title, p.mesh_shape, c.x, c.y, c.z, s.x, s.y, s.z]

func _force_complete_quiet(p: CleanableSurface) -> void:
	if p._mask_image != null:
		p._mask_image.fill(Color(1.0, 0.0, 0.0, 0.0))
	p._total_reachable = maxi(1, p._total_reachable)
	p._cleaned_count = p._total_reachable
	p.is_completed = true
	p._dirty_tex = false

func _record_results() -> void:
	var lvl_map: Dictionary = _cache.get(_lvl_id, {})
	# Only write results for parts actually tested in this run so --only slices never overwrite other parts!
	var targets := _active_parts if not _only_patterns.is_empty() else _all_parts
	for p in targets:
		var k: String = _part_keys.get(p.get_instance_id(), _make_key(p))
		lvl_map[k] = {
			"pass": bool(p.is_completed),
			"ratio": snappedf(p.get_clean_ratio(), 0.001),
		}
	_cache[_lvl_id] = lvl_map
	_save_cache()

func _cache_path() -> String:
	return "%s/cache_%s.json" % [CACHE_DIR, _lvl_id]


func _load_cache() -> void:
	var p := _cache_path()
	if not FileAccess.file_exists(p):
		_cache = {}
		return
	var txt := FileAccess.get_file_as_string(p)
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		_cache = parsed
	else:
		_cache = {}

func _save_cache() -> void:
	var abs_dir := ProjectSettings.globalize_path(CACHE_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var f := FileAccess.open(_cache_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_cache, "\t"))
		f.flush()
		f.close()

func _collect(n: Node) -> Array[CleanableSurface]:
	var out: Array[CleanableSurface] = []
	if n is CleanableSurface:
		out.append(n as CleanableSurface)
	for c in n.get_children():
		out.append_array(_collect(c))
	return out
