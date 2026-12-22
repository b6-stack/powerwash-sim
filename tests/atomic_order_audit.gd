extends SceneTree
## Verifies atomic object-cluster planning & hot-zone-first ordering across ALL themes.
## Ensures ZERO ping-ponging between objects in _rebuild_bot_queue() and _pop_next_bot_target().

const THEMES := ["city_alley", "office_courtyard", "restaurant_exterior", "backyard"]
var _idx := 0
var _step := 0
var _frames := 0
var _level: Node
var _bot: PlayerController
var _fails := 0

func _physics_process(_d: float) -> bool:
	_frames += 1
	if _step == 0:
		var gs := root.get_node("GameState")
		gs.proc_theme = THEMES[_idx]
		gs.proc_seed = 1042
		gs.proc_scale = 1.6 if THEMES[_idx] != "backyard" else 2.0
		gs.proc_pool_mode = "both" if THEMES[_idx] == "backyard" else "none"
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
		_step = 1
		_frames = 0
		return false
	if _step == 1 and _frames >= 5:
		_bot = _level.find_child("Player", true, false) as PlayerController
		if _bot == null:
			print("[ATOMIC:%s] ERROR: Player not found!" % THEMES[_idx])
			_fails += 1
		else:
			_bot._bot_skip.clear()
			_bot._bot_active_cluster_id = -1
			_bot._rebuild_bot_queue()
			var q: Array = _bot._bot_queue.duplicate()
			var seen_closed: Dictionary = {}
			var prev_cid: int = -1
			var ping_pongs := 0
			var hot_zone_inversions := 0
			var cur_cluster_saw_body := false
			var cluster_count := 0
			var sample_runs: Array[String] = []
			var run_parts: Array[String] = []
			var run_cid := -1

			for s in q:
				var cs := s as CleanableSurface
				var cid := _bot._get_object_cluster_id(cs)
				var hz := _bot._is_hot_zone_surface(cs)
				if cid != prev_cid:
					if not run_parts.is_empty() and sample_runs.size() < 4 and run_parts.size() >= 3:
						sample_runs.append("[%s]" % " -> ".join(run_parts))
					if prev_cid != -1:
						seen_closed[prev_cid] = true
					if seen_closed.has(cid):
						ping_pongs += 1
					cluster_count += 1
					prev_cid = cid
					cur_cluster_saw_body = false
					run_parts.clear()
					run_cid = cid
				if hz and cur_cluster_saw_body:
					hot_zone_inversions += 1
				if not hz:
					cur_cluster_saw_body = true
				run_parts.append(("%s*" if hz else "%s") % cs.surface_title)
			if not run_parts.is_empty() and sample_runs.size() < 4 and run_parts.size() >= 3:
				sample_runs.append("[%s]" % " -> ".join(run_parts))

			# Also verify _pop_next_bot_target() drains the entire first multi-part cluster atomically!
			var pop_ping_pongs := 0
			var p_closed: Dictionary = {}
			var p_prev := -1
			var pops := 0
			while pops < q.size():
				var nxt := _bot._pop_next_bot_target()
				if nxt == null:
					break
				var pc := _bot._get_object_cluster_id(nxt)
				if pc != p_prev:
					if p_prev != -1:
						p_closed[p_prev] = true
					if p_closed.has(pc):
						pop_ping_pongs += 1
					p_prev = pc
				pops += 1

			var ok := (ping_pongs == 0 and pop_ping_pongs == 0 and hot_zone_inversions == 0)
			if not ok:
				_fails += 1
			print("[ATOMIC:%s] parts=%d clusters=%d queue_ping_pongs=%d pop_ping_pongs=%d hz_inversions=%d ok=%s" % [
				THEMES[_idx], q.size(), cluster_count, ping_pongs, pop_ping_pongs, hot_zone_inversions, str(ok)
			])
			for sr in sample_runs:
				print("  sample: %s" % sr)

		_level.queue_free()
		_level = null
		_idx += 1
		if _idx >= THEMES.size():
			print("[ATOMIC ORDER AUDIT] fails=%d across %d themes" % [_fails, THEMES.size()])
			quit(0 if _fails == 0 else 1)
			return true
		_step = 0
		_frames = 0
	return false
