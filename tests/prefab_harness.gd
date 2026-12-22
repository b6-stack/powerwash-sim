extends SceneTree
## Standalone Severable Single-Prefab Test Harness (base stats, exact 60Hz, baked NavMesh).
## Spawns ONE prefab .tscn on a clean flat test pad inside a walled box, runs static validate(),
## bakes a real NavigationRegion3D, then lets the Auto-Clean Bot wash it to 100% PASS!
## Caches passed prefabs in res://tests/cache_prefabs.json so passed prefabs are skipped automatically.
##
## Usage:
##   godot --headless --path . --script res://tests/prefab_harness.gd -- <res://prefabs/cat/name.tscn> [--all] [--profile pro] [--max-frames N]

const CACHE_PATH := "res://tests/cache_prefabs.json"
const PLAYER_RIG_PATH := "res://scenes/main.tscn"

var _prefab_path := "res://prefabs/_template/cleanable_prefab.tscn"
var _run_all := false
var _profile_id := "pro"
var _max_frames := 18000
var _frames := 0
var _room: Node3D
var _prefab: Node3D
var _bot: PlayerController
var _parts: Array[CleanableSurface] = []
var _cache: Dictionary = {}

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := args[i]
		if a == "--all":
			_run_all = true
		elif a == "--profile" and i + 1 < args.size():
			_profile_id = args[i + 1]
			i += 1
		elif a == "--max-frames" and i + 1 < args.size():
			_max_frames = args[i + 1].to_int()
			i += 1
		elif not a.begins_with("-"):
			_prefab_path = a
		i += 1
	Engine.time_scale = 8.0
	Engine.physics_ticks_per_second = 480
	Engine.max_physics_steps_per_frame = 32
	_load_cache()

func _physics_process(_d: float) -> bool:
	_frames += 1
	if _frames == 1:
		var key := "%s|%s" % [_prefab_path, _profile_id]
		if (not _run_all) and _cache.has(key) and bool((_cache[key] as Dictionary).get("pass", false)):
			print("[PREFAB:%s] CACHED PASS (profile=%s) — skipping!" % [_prefab_path.get_file(), _profile_id])
			quit(0)
			return true

		var gs := root.get_node("GameState")
		gs.free_play = false
		gs.free_play_max_upgrades = false
		gs.upgrade_levels.clear()
		gs.set_bot_profile(_profile_id, true)
		gs.bot_active = false

		_room = Node3D.new()
		_room.name = "PrefabTestRoom"
		root.add_child(_room)

		# Flat solid test floor (20m x 20m, top at y = 0.0)
		var floor_body := StaticBody3D.new()
		floor_body.name = "TestFloor"
		floor_body.collision_layer = 1
		var fc := CollisionShape3D.new()
		var fbox := BoxShape3D.new()
		fbox.size = Vector3(22.0, 0.2, 22.0)
		fc.shape = fbox
		fc.position = Vector3(0, -0.1, 0)
		floor_body.add_child(fc)
		_room.add_child(floor_body)

		# Invisible boundary walls (layer 2, player containment ±10m)
		var bw := StaticBody3D.new()
		bw.name = "BoundaryWalls"
		bw.collision_layer = 2
		for spec in [
			[Vector3(0, 2.0, -10.0), Vector3(20.0, 4.0, 0.4)],
			[Vector3(0, 2.0, 10.0), Vector3(20.0, 4.0, 0.4)],
			[Vector3(-10.0, 2.0, 0), Vector3(0.4, 4.0, 20.0)],
			[Vector3(10.0, 2.0, 0), Vector3(0.4, 4.0, 20.0)],
		]:
			var bc := CollisionShape3D.new()
			var bsh := BoxShape3D.new()
			bsh.size = spec[1]
			bc.shape = bsh
			bc.position = spec[0]
			bw.add_child(bc)
		_room.add_child(bw)

		# Instantiate the prefab at origin (0, 0, 0)
		var ps := load(_prefab_path) as PackedScene
		if ps == null:
			print("[PREFAB] ERROR: Failed to load %s" % _prefab_path)
			quit(2)
			return true
		_prefab = ps.instantiate() as Node3D
		_room.add_child(_prefab)

		# Spawn player rig borrowed cleanly from main.tscn (guaranteed identical physics/nozzle/camera!)
		var main_ps := load(PLAYER_RIG_PATH) as PackedScene
		var temp_main := main_ps.instantiate()
		var pnode := temp_main.find_child("Player", true, false) as PlayerController
		pnode.get_parent().remove_child(pnode)
		temp_main.free()
		_bot = pnode
		_bot.position = Vector3(0.0, 0.95, 5.2)
		_room.add_child(_bot)
		current_scene = _room
		return false

	if _frames == 6:
		# 1. Static prefab validation
		var val_ok := true
		if _prefab is CleanablePrefab:
			var rep := (_prefab as CleanablePrefab).validate()
			val_ok = bool(rep["ok"])
			print("[PREFAB:%s] validate ok=%s parts=%d anchors=%d errors=%s warnings=%s" % [
				_prefab_path.get_file(), str(val_ok), int(rep["part_count"]), int(rep["anchor_count"]),
				str(rep["errors"]), str(rep["warnings"])
			])
			if not val_ok:
				print("[PREFAB:%s] FAIL static coherence/validation errors!" % _prefab_path.get_file())
				quit(1)
				return true
		# 2. Bake tiny runtime NavMesh for the test room
		LevelNavBaker.bake_level_navmesh(_room, true)
		_parts = _collect(_prefab)
		var active := 0
		for p in _parts:
			if p.bot_role != CleanableSurface.BotRole.DECOR_ONLY and not p.is_completed:
				active += 1
		if active == 0:
			print("[PREFAB:%s] FAIL: 0 active cleanable parts!" % _prefab_path.get_file())
			quit(1)
			return true
		var gs := root.get_node("GameState")
		gs.bot_active = true
		gs.bot_speed = 2.0
		_bot._bot_queue.clear()
		_bot._bot_target = null
		return false

	if _frames > 6 and _frames % 1200 == 0:
		var done := 0
		var total := 0
		var sum_r := 0.0
		for p in _parts:
			if p.bot_role == CleanableSurface.BotRole.DECOR_ONLY:
				continue
			total += 1
			sum_r += p.get_clean_ratio()
			if p.is_completed:
				done += 1
		print("[%s|%s] f=%d sim_m=%.1f done=%d/%d (avg=%.1f%%)" % [
			_prefab_path.get_file(), _profile_id, _frames, float(_frames) / 3600.0, done, total,
			(sum_r / float(maxi(1, total))) * 100.0
		])
		if done == total:
			_save_result(true, 1.0, float(_frames) / 60.0)
			print("[PREFAB:%s] PASS 100%% (profile=%s, sim=%.1fs)" % [_prefab_path.get_file(), _profile_id, float(_frames) / 60.0])
			quit(0)
			return true

	if _frames >= _max_frames:
		var done := 0
		var total := 0
		var fails := []
		var sum_r := 0.0
		for p in _parts:
			if p.bot_role == CleanableSurface.BotRole.DECOR_ONLY:
				continue
			total += 1
			sum_r += p.get_clean_ratio()
			if p.is_completed:
				done += 1
			else:
				fails.append("%.1f%% %s (reach=%d)" % [p.get_clean_ratio() * 100.0, p.surface_title, p._total_reachable])
		_save_result(false, sum_r / float(maxi(1, total)), float(_frames) / 60.0)
		print("[PREFAB:%s] FAIL %d/%d (profile=%s): %s" % [_prefab_path.get_file(), done, total, _profile_id, str(fails)])
		quit(1)
		return true
	return false

func _save_result(ok: bool, ratio: float, sim_s: float) -> void:
	var key := "%s|%s" % [_prefab_path, _profile_id]
	_cache[key] = {"pass": ok, "ratio": snappedf(ratio, 0.001), "sim_s": snappedf(sim_s, 0.1)}
	var f := FileAccess.open(CACHE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_cache, "\t"))
		f.flush()
		f.close()

func _load_cache() -> void:
	if not FileAccess.file_exists(CACHE_PATH):
		_cache = {}
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CACHE_PATH))
	_cache = parsed if parsed is Dictionary else {}

func _collect(n: Node) -> Array[CleanableSurface]:
	var out: Array[CleanableSurface] = []
	if n is CleanableSurface:
		out.append(n as CleanableSurface)
	for c in n.get_children():
		out.append_array(_collect(c))
	return out
