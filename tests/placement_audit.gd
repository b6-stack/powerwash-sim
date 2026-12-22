extends SceneTree
## Permanent Multi-Seed Placement & Coherence Audit.
## Verifies across all 4 procedural themes x 6 seeds (24 levels):
##   1. Every CafeSet chair faces strictly inward toward its table (dot >= 0.90)
##   2. Every CleanablePrefab passes validate() (zero buried bases, zero bad nested seats, zero interior anchors)
##   3. Zero prop-vs-prop footprint overlaps
##   4. Zero props blocking front entry doorway aprons

const THEMES := ["office_courtyard", "city_alley", "restaurant_exterior", "backyard"]
const SEEDS := [1042, 2088, 3177, 4421, 7777, 9913]

var _t_idx := 0
var _s_idx := 0
var _step := 0
var _frames := 0
var _inst: Node
var _errors := 0

func _physics_process(_d: float) -> bool:
	_frames += 1
	if _step == 0:
		var gs := root.get_node("GameState")
		gs.proc_theme = THEMES[_t_idx]
		gs.proc_seed = SEEDS[_s_idx]
		gs.proc_scale = 1.6 if THEMES[_t_idx] != "backyard" else 2.0
		gs.proc_pool_mode = "both" if THEMES[_t_idx] == "backyard" else "none"
		gs.proc_density = 1.0
		gs.proc_dirt_level = 1.0
		_inst = (load("res://scenes/procedural_level.tscn") as PackedScene).instantiate()
		root.add_child(_inst)
		_step = 1
		_frames = 0
		return false
	if _step == 1 and _frames >= 4:
		var theme: String = THEMES[_t_idx]
		var seed_v: int = SEEDS[_s_idx]
		var prefabs: Array[CleanablePrefab] = []
		_gather_prefabs(_inst, prefabs)
		var chairs_checked := 0
		var chairs_bad := 0
		var val_fails := 0
		var door_blocks := 0
		for pf in prefabs:
			var rep := pf.validate()
			if not bool(rep["ok"]):
				val_fails += 1
				_errors += 1
				print("  [VALIDATE %s/%d] %s: %s" % [theme, seed_v, pf.prefab_id, str(rep["errors"])])
			if pf.prefab_id == "cafe_set":
				var t_pos := pf.global_position
				for cname in ["ChairL", "ChairR"]:
					var ch := pf.get_node_or_null(cname) as Node3D
					if ch != null:
						chairs_checked += 1
						var fwd := ch.global_transform.basis.z.normalized()
						var to_tbl := (t_pos - ch.global_position)
						to_tbl.y = 0.0
						if fwd.dot(to_tbl.normalized()) < 0.90:
							chairs_bad += 1
							_errors += 1
							print("  [CHAIR %s/%d] %s.%s faces AWAY from table!" % [theme, seed_v, pf.name, cname])

		# Entry doorway apron checks (matching level_generator.gd doorway positions)
		var door_apron := Rect2()
		if theme == "office_courtyard":
			door_apron = Rect2(-1.8, -4.0, 3.6, 2.1)
		elif theme == "restaurant_exterior":
			door_apron = Rect2(-1.6, -3.4, 3.2, 1.9)
		elif theme == "backyard":
			door_apron = Rect2(-1.9, -3.0, 3.8, 2.1)

		var props: Array[Dictionary] = []
		var corridors: Array[Dictionary] = []
		for pf in prefabs:
			if pf.prefab_id in ["wall_bay", "corner_post", "roof_eave", "patio_chair", "patio_slab_middle", "patio_slab_side", "patio_slab_corner"]:
				continue
			if pf.get_parent() is CleanablePrefab:
				continue
			var rect := pf.get_footprint_world_rect()
			if door_apron.size.x > 0.0 and pf.prefab_id in ["cafe_set", "park_bench", "trash_bin", "planter_box", "lamp_post"] and rect.intersects(door_apron):
				door_blocks += 1
				_errors += 1
				print("  [DOOR BLOCK %s/%d] %s blocks doorway apron!" % [theme, seed_v, pf.prefab_id])
			props.append({"id": pf.prefab_id, "name": pf.name, "rect": rect, "inst": pf})
			if pf.keep_clear_front_depth > 0.01:
				corridors.append({"id": pf.prefab_id, "name": pf.name, "rect": pf.get_keep_clear_world_rect(true), "inst": pf})

		var overlaps := 0
		for i in range(props.size()):
			for j in range(i + 1, props.size()):
				var ri: Rect2 = props[i]["rect"]
				var rj: Rect2 = props[j]["rect"]
				if ri.intersects(rj):
					var inter := ri.intersection(rj)
					if inter.size.x > 0.05 and inter.size.y > 0.05:
						overlaps += 1
						_errors += 1
						print("  [OVERLAP %s/%d] %s <-> %s size=%s" % [theme, seed_v, props[i]["id"], props[j]["id"], str(inter.size.snapped(Vector2(0.01,0.01)))])

		var corridor_blocks := 0
		for kc in corridors:
			var kr: Rect2 = kc["rect"]
			var owner_inst: Node = kc["inst"]
			for pr in props:
				if pr["inst"] == owner_inst:
					continue
				var pr_rect: Rect2 = pr["rect"]
				if kr.intersects(pr_rect):
					var iv := kr.intersection(pr_rect)
					if iv.size.x > 0.12 and iv.size.y > 0.12:
						corridor_blocks += 1
						_errors += 1
						print("  [CORRIDOR BLOCK %s/%d] %s blocks %s cleaning vector (%s)" % [
							theme, seed_v, pr["id"], kc["id"], str(iv.size.snapped(Vector2(0.01,0.01)))
						])
		if _s_idx == 0:
			print("[AUDIT:%s seed=%d] props=%d chairs=%d bad_chairs=%d overlaps=%d door_blocks=%d corridor_blocks=%d val_fails=%d" % [
				theme, seed_v, props.size(), chairs_checked, chairs_bad, overlaps, door_blocks, corridor_blocks, val_fails
			])
		_inst.queue_free()
		_inst = null
		_s_idx += 1
		if _s_idx >= SEEDS.size():
			_s_idx = 0
			_t_idx += 1
		if _t_idx >= THEMES.size():
			print("[PLACEMENT AUDIT] total_errors=%d across %d levels" % [_errors, THEMES.size() * SEEDS.size()])
			quit(0 if _errors == 0 else 1)
			return true
		_step = 0
		_frames = 0
	return false

func _gather_prefabs(n: Node, out: Array[CleanablePrefab]) -> void:
	if n is CleanablePrefab:
		out.append(n as CleanablePrefab)
	for c in n.get_children():
		_gather_prefabs(c, out)
