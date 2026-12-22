class_name CleanablePrefab
extends Node3D

## Base script for reusable, self-contained GrimeBlast prefabs.
## Ground pivot MUST sit at local y = 0.0.
## Child CleanableSurface nodes with bot_role = AUTO inherit default_bot_role and category_tags.

enum OrientMode {
	FREE = 0,
	FACE_FOCAL = 1,
	FACE_WALL_OUT = 2,
	PAIR_WITH_SEAT = 3,
}

@export var prefab_id: String = "custom_prefab"
@export var footprint_size: Vector2 = Vector2(1.0, 1.0)
@export var clearance_margin: float = 0.25
@export var walkway_clearance: float = 0.70 ## Minimum aisle clearance around this prefab when placed in levels.
@export var keep_clear_front_depth: float = 0.0 ## Cleaning-vector corridor depth along local +Z (no prop may block it!).
@export var hot_zones: PackedStringArray = PackedStringArray() ## Priority/tricky child node names cleaned first inside this object.
@export var front_axis_is_plus_z: bool = true ## Spatial contract: local +Z is ALWAYS the front/facing side.
@export_enum("Free", "FaceFocal", "FaceWallOut", "PairWithSeat") var orient_mode: int = OrientMode.FREE
@export_enum("Auto", "Floor", "Wall", "ThinHorizStrip", "Prop360", "TwoSidedLowTrim", "DecorOnly") var default_bot_role: int = CleanableSurface.BotRole.PROP_360
@export var category_tags: PackedStringArray = PackedStringArray(["props"])
@export var allow_buried_below_zero: bool = false
@export var exclude_from_navmesh: bool = true ## Props/water exclude from walkable navmesh bake; floors stay walkable!


func _ready() -> void:
	apply_role_defaults()
	_ensure_obstacle_barrier()
	if not is_in_group("cleanable_prefab"):
		add_to_group("cleanable_prefab")


func _ensure_obstacle_barrier() -> void:
	## Auto-attaches a clean full-height layer-2 movement blocker matching footprint_size
	## on every obstacle prop (loungers, chairs, benches, tables, planters, bins, etc.).
	## Layer 2 blocks Player/Bot movement (mask=3) cleanly with vertical walls so low 0.29m frames
	## can NEVER wedge under the player capsule, while staying 100% invisible to spray/LOS rays (mask=1)!
	if not exclude_from_navmesh or default_bot_role == CleanableSurface.BotRole.FLOOR:
		return
	if prefab_id in ["wall_bay", "corner_post", "roof_eave"]:
		return
	if footprint_size.x <= 0.12 or footprint_size.y <= 0.12:
		return
	if get_node_or_null("PropObstacleBarrier") != null:
		return
	var sb := StaticBody3D.new()
	sb.name = "PropObstacleBarrier"
	sb.collision_layer = 2
	sb.collision_mask = 0
	sb.position = Vector3(0.0, 0.825, 0.0)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(footprint_size.x, 1.65, footprint_size.y)
	cs.shape = bs
	sb.add_child(cs)
	add_child(sb)


func apply_role_defaults() -> void:
	for p in get_cleanable_parts():
		if p.bot_role == CleanableSurface.BotRole.AUTO:
			p.bot_role = default_bot_role
		if p.category_tags.is_empty() and not category_tags.is_empty():
			p.category_tags = category_tags.duplicate()
		if exclude_from_navmesh and p.bot_role != CleanableSurface.BotRole.FLOOR:
			if not p.is_in_group("nav_exclude"):
				p.add_to_group("nav_exclude")
		elif p.bot_role == CleanableSurface.BotRole.FLOOR:
			if not p.is_in_group("nav_walkable"):
				p.add_to_group("nav_walkable")


func get_cleanable_parts() -> Array[CleanableSurface]:
	var out: Array[CleanableSurface] = []
	_collect_parts(self, out)
	return out


func _collect_parts(node: Node, out: Array[CleanableSurface]) -> void:
	for ch in node.get_children():
		if ch is CleanableSurface:
			out.append(ch as CleanableSurface)
		_collect_parts(ch, out)


func get_hot_zone_parts() -> Array[CleanableSurface]:
	var out: Array[CleanableSurface] = []
	for hz_name in hot_zones:
		var n := get_node_or_null(NodePath(hz_name))
		if n is CleanableSurface:
			out.append(n as CleanableSurface)
	return out


func is_hot_zone_part(surf: CleanableSurface) -> bool:
	if surf == null or hot_zones.is_empty():
		return false
	return hot_zones.has(surf.name) or hot_zones.has(surf.surface_title)


func get_footprint_world_rect() -> Rect2:
	var hw := footprint_size.x * 0.5
	var hd := footprint_size.y * 0.5
	var p0 := to_global(Vector3(-hw, 0.0, -hd))
	var p1 := to_global(Vector3(hw, 0.0, -hd))
	var p2 := to_global(Vector3(-hw, 0.0, hd))
	var p3 := to_global(Vector3(hw, 0.0, hd))
	var mn_x := minf(minf(p0.x, p1.x), minf(p2.x, p3.x))
	var mx_x := maxf(maxf(p0.x, p1.x), maxf(p2.x, p3.x))
	var mn_z := minf(minf(p0.z, p1.z), minf(p2.z, p3.z))
	var mx_z := maxf(maxf(p0.z, p1.z), maxf(p2.z, p3.z))
	return Rect2(mn_x, mn_z, mx_x - mn_x, mx_z - mn_z)


func get_keep_clear_world_rect(front_only: bool = false) -> Rect2:
	if keep_clear_front_depth <= 0.01:
		return Rect2()
	var hw := footprint_size.x * 0.5 + (0.05 if front_only else 0.20)
	var z_start := (footprint_size.y * 0.5 + 0.06) if front_only else 0.0
	var z_end := (footprint_size.y * 0.5 + keep_clear_front_depth) if front_only else maxf(keep_clear_front_depth, footprint_size.y * 0.5 + keep_clear_front_depth)
	var p0 := to_global(Vector3(-hw, 0.0, z_start))
	var p1 := to_global(Vector3(hw, 0.0, z_start))
	var p2 := to_global(Vector3(-hw, 0.0, z_end))
	var p3 := to_global(Vector3(hw, 0.0, z_end))
	var mn_x := minf(minf(p0.x, p1.x), minf(p2.x, p3.x))
	var mx_x := maxf(maxf(p0.x, p1.x), maxf(p2.x, p3.x))
	var mn_z := minf(minf(p0.z, p1.z), minf(p2.z, p3.z))
	var mx_z := maxf(maxf(p0.z, p1.z), maxf(p2.z, p3.z))
	return Rect2(mn_x, mn_z, mx_x - mn_x, mx_z - mn_z)


func get_approach_anchors() -> Array[Dictionary]:
	## Returns explicit Marker3D anchors authored under ApproachAnchors/ (in world space),
	## or clean fallback ring/rail anchors derived from footprint_size + default_bot_role.
	var out: Array[Dictionary] = []
	var anchor_root := get_node_or_null("ApproachAnchors")
	if anchor_root != null:
		for ch in anchor_root.get_children():
			if ch is Marker3D:
				var m := ch as Marker3D
				var role_tag := str(m.get_meta("anchor_role", "view"))
				var tgt_name := str(m.get_meta("target_part", ""))
				out.append({
					"name": m.name,
					"pos": m.global_position,
					"role": role_tag,
					"target_part": tgt_name,
					"explicit": true,
				})
	if not out.is_empty():
		return out

	var hw := footprint_size.x * 0.5
	var hd := footprint_size.y * 0.5
	match default_bot_role:
		CleanableSurface.BotRole.WALL, CleanableSurface.BotRole.THIN_HORIZ_STRIP:
			var stand := 3.15 if default_bot_role == CleanableSurface.BotRole.WALL else 2.85
			var a := to_global(Vector3(-maxf(0.4, hw - 0.3), 0.0, hd + stand))
			var b := to_global(Vector3(maxf(0.4, hw - 0.3), 0.0, hd + stand))
			out.append({"name": "RailStart", "pos": a, "role": "rail_start", "target_part": "", "explicit": false})
			out.append({"name": "RailEnd", "pos": b, "role": "rail_end", "target_part": "", "explicit": false})
		CleanableSurface.BotRole.FLOOR:
			out.append({"name": "FloorEntry", "pos": to_global(Vector3(0.0, 0.0, hd * 0.6)), "role": "view", "target_part": "", "explicit": false})
		_:
			var r_x := hw + 1.55
			var r_z := hd + 1.55
			for pair in [
				["Front", Vector3(0.0, 0.0, r_z)],
				["Back", Vector3(0.0, 0.0, -r_z)],
				["Left", Vector3(-r_x, 0.0, 0.0)],
				["Right", Vector3(r_x, 0.0, 0.0)],
			]:
				out.append({"name": pair[0], "pos": to_global(pair[1]), "role": "view", "target_part": "", "explicit": false})
	return out


func validate() -> Dictionary:
	## Static structural validator used by tests/prefab_harness.gd (< 10ms).
	## Flags buried bases, overlapping cleanable sibling AABBs, empty parts, and footprint mismatches.
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var parts := get_cleanable_parts()
	if parts.is_empty():
		errors.append("No CleanableSurface children found")
		return {"ok": false, "errors": errors, "warnings": warnings, "part_count": 0, "anchor_count": 0}

	var aabbs: Array[AABB] = []
	var titles: Array[String] = []
	var total_min := Vector3(1e9, 1e9, 1e9)
	var total_max := Vector3(-1e9, -1e9, -1e9)

	for p in parts:
		if p.bot_role == CleanableSurface.BotRole.DECOR_ONLY:
			continue
		var local_box := p.mesh.get_aabb() if p.mesh != null else AABB(Vector3(-0.05, -0.05, -0.05), Vector3(0.1, 0.1, 0.1))
		var rel_xf := global_transform.affine_inverse() * p.global_transform
		var wb := _transform_aabb(rel_xf, local_box)
		total_min = total_min.min(wb.position)
		total_max = total_max.max(wb.end)
		if (not allow_buried_below_zero) and wb.position.y < -0.03:
			errors.append("Part '%s' sinks below y=0 (min_y=%.3f)" % [p.surface_title, wb.position.y])
		aabbs.append(wb)
		titles.append(p.surface_title)

	# Detect meaningful (> 2cm in every axis) overlapping cleanable sibling AABBs
	for i in range(aabbs.size()):
		for j in range(i + 1, aabbs.size()):
			var inter := aabbs[i].intersection(aabbs[j])
			if inter.size.x > 0.025 and inter.size.y > 0.025 and inter.size.z > 0.025:
				warnings.append("Overlap between '%s' and '%s' (%s)" % [
					titles[i], titles[j], str(inter.size.snapped(Vector3(0.01, 0.01, 0.01)))
				])

	if total_min.x < 1e8:
		var actual_w := total_max.x - total_min.x
		var actual_d := total_max.z - total_min.z
		if actual_w > footprint_size.x + 0.35 or actual_d > footprint_size.y + 0.35:
			warnings.append("Mesh footprint (%.2fx%.2f) exceeds declared footprint_size (%.2fx%.2f)" % [
				actual_w, actual_d, footprint_size.x, footprint_size.y
			])

	# Placement coherence check #1: nested seating prefabs (e.g. chairs inside a cafe_set)
	# MUST face inward toward the parent set center (dot >= 0.85)!
	var nested_rects: Array[Dictionary] = []
	for ch in get_children():
		if ch is CleanablePrefab:
			var np := ch as CleanablePrefab
			var is_seat := np.category_tags.has("seating") or np.prefab_id.find("chair") >= 0
			if is_seat and np.front_axis_is_plus_z:
				var rel_pos := Vector3(np.position.x, 0.0, np.position.z)
				if rel_pos.length() > 0.25:
					var fwd := Vector3(np.transform.basis.z.x, 0.0, np.transform.basis.z.z).normalized()
					var to_ctr := (-rel_pos).normalized()
					var dot_val := fwd.dot(to_ctr)
					if dot_val < 0.85:
						errors.append("Nested seat '%s' faces away from set center (dot=%.2f; expected local +Z toward origin)" % [np.name, dot_val])
			var hw := np.footprint_size.x * 0.5
			var hd := np.footprint_size.y * 0.5
			var ang := np.rotation.y
			var r_hw := absf(cos(ang)) * hw + absf(sin(ang)) * hd
			var r_hd := absf(sin(ang)) * hw + absf(cos(ang)) * hd
			nested_rects.append({"name": np.name, "rect": Rect2(np.position.x - r_hw, np.position.z - r_hd, r_hw * 2.0, r_hd * 2.0)})

	# Placement coherence check #2: nested child prefabs must not overlap each other
	for i in range(nested_rects.size()):
		for j in range(i + 1, nested_rects.size()):
			var ri: Rect2 = nested_rects[i]["rect"]
			var rj: Rect2 = nested_rects[j]["rect"]
			if ri.intersects(rj):
				var iv := ri.intersection(rj)
				if iv.size.x > 0.05 and iv.size.y > 0.05:
					errors.append("Nested prefabs '%s' and '%s' overlap (%s)" % [nested_rects[i]["name"], nested_rects[j]["name"], str(iv.size.snapped(Vector2(0.01, 0.01)))])

	# Placement coherence check #3: explicit ApproachAnchors must sit outside solid prop footprint
	if default_bot_role == CleanableSurface.BotRole.PROP_360:
		var fp_rect := Rect2(-footprint_size.x * 0.45, -footprint_size.y * 0.45, footprint_size.x * 0.9, footprint_size.y * 0.9)
		var ar := get_node_or_null("ApproachAnchors")
		if ar != null:
			for m in ar.get_children():
				if m is Marker3D:
					var mp := (m as Marker3D).position
					if fp_rect.has_point(Vector2(mp.x, mp.z)):
						errors.append("ApproachAnchor '%s' sits inside solid footprint" % m.name)

	# Check declared hot_zones resolve to real CleanableSurface children
	for hz_name in hot_zones:
		var hn := get_node_or_null(NodePath(hz_name))
		if hn == null or not (hn is CleanableSurface):
			errors.append("HotZone '%s' does not match any CleanableSurface child" % hz_name)

	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"warnings": warnings,
		"part_count": parts.size(),
		"anchor_count": get_approach_anchors().size(),
	}


static func _transform_aabb(xf: Transform3D, box: AABB) -> AABB:
	var c0 := box.position
	var s := box.size
	var corners := [
		c0,
		c0 + Vector3(s.x, 0, 0),
		c0 + Vector3(0, s.y, 0),
		c0 + Vector3(0, 0, s.z),
		c0 + Vector3(s.x, s.y, 0),
		c0 + Vector3(s.x, 0, s.z),
		c0 + Vector3(0, s.y, s.z),
		c0 + s,
	]
	var mn: Vector3 = xf * (corners[0] as Vector3)
	var mx: Vector3 = mn
	for i in range(1, corners.size()):
		var pt: Vector3 = xf * (corners[i] as Vector3)
		mn = mn.min(pt)
		mx = mx.max(pt)
	return AABB(mn, mx - mn)
