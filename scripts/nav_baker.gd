class_name LevelNavBaker
extends RefCounted

## Runtime NavMesh builder shared by main.tscn, procedural_level.tscn, and prefab_harness.gd.
## Collects walkable floor/deck/patio geometry, respects obstacles (walls, pools, furniture),
## and assigns a clean NavigationRegion3D so NavigationAgent3D paths predictably without stalling.

static func bake_level_navmesh(scene_root: Node3D, exclude_water: bool = true) -> NavigationRegion3D:
	if scene_root == null or not scene_root.is_inside_tree():
		return null
	var existing := scene_root.find_child("LevelNavRegion", false, false) as NavigationRegion3D
	var region := existing if existing != null else NavigationRegion3D.new()
	region.name = "LevelNavRegion"
	if existing == null:
		scene_root.add_child(region)

	var nm := NavigationMesh.new()
	nm.agent_radius = 0.50
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.0
	nm.agent_max_slope = 30.0
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.edge_max_error = 1.0
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1

	var src := NavigationMeshSourceGeometryData3D.new()
	var playable_rect := _get_playable_rect(scene_root)
	_gather_geometry(scene_root, src, exclude_water, playable_rect)
	if src.has_data():
		NavigationServer3D.bake_from_source_geometry_data(nm, src)
	region.navigation_mesh = nm
	return region


static func _get_playable_rect(scene_root: Node) -> Rect2:
	var bw := scene_root.find_child("InvisibleBounds", true, false)
	if bw == null:
		bw = scene_root.find_child("BoundaryWalls", true, false)
	if bw == null:
		return Rect2()
	var x_vals: Array = []
	var z_vals: Array = []
	for ch in bw.get_children():
		var sb := ch as StaticBody3D
		if sb == null:
			continue
		for sub in sb.get_children():
			if sub is CollisionShape3D and (sub as CollisionShape3D).shape is BoxShape3D:
				var sz := ((sub as CollisionShape3D).shape as BoxShape3D).size
				var p := (sub as CollisionShape3D).global_position
				if sz.x > sz.z * 2.0:
					z_vals.append([p.z, sz.z * 0.5])
				elif sz.z > sz.x * 2.0:
					x_vals.append([p.x, sz.x * 0.5])
	if x_vals.size() < 2 or z_vals.size() < 2:
		return Rect2()
	x_vals.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	z_vals.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var x0 := float(x_vals[0][0]) + float(x_vals[0][1])
	var x1 := float(x_vals[x_vals.size() - 1][0]) - float(x_vals[x_vals.size() - 1][1])
	var z0 := float(z_vals[0][0]) + float(z_vals[0][1])
	var z1 := float(z_vals[z_vals.size() - 1][0]) - float(z_vals[z_vals.size() - 1][1])
	if x1 > x0 + 1.0 and z1 > z0 + 1.0:
		return Rect2(x0, z0, x1 - x0, z1 - z0)
	return Rect2()


static func _gather_geometry(node: Node, src: NavigationMeshSourceGeometryData3D, exclude_water: bool, playable_rect: Rect2 = Rect2()) -> void:
	# Skip player, HUD, particles, and explicitly excluded non-walkable nodes (shrubs, foliage, etc.)
	if node is CharacterBody3D or node is CanvasLayer or node is CPUParticles3D:
		return
	# CleanablePrefab props marked exclude_from_navmesh=true (loungers, benches, cafe sets, chairs,
	# planters, bins, barricades, jacuzzis, pools): carve an EXACT non-walkable hole for their rotated
	# footprint so Recast NEVER bakes a "walkable island" on top of a lounger backrest or table seat!
	if node is CleanablePrefab:
		var pf := node as CleanablePrefab
		if (pf.exclude_from_navmesh or pf.prefab_id == "inground_pool") and pf.default_bot_role != CleanableSurface.BotRole.FLOOR:
			if pf.prefab_id in ["wall_bay", "corner_post", "roof_eave"]:
				pass # Tall walls/eaves bake cleanly via their StaticBody3D colliders below
			else:
				var fp := pf.get_footprint_world_rect()
				if fp.size.x > 0.15 and fp.size.y > 0.15:
					var pad := 0.45 # + 0.50m agent_radius = 0.95m generous berth without sealing walkways!
					var verts := PackedVector3Array([
						Vector3(fp.position.x - pad, 0.0, fp.position.y - pad),
						Vector3(fp.end.x + pad, 0.0, fp.position.y - pad),
						Vector3(fp.end.x + pad, 0.0, fp.end.y + pad),
						Vector3(fp.position.x - pad, 0.0, fp.end.y + pad),
					])
					src.add_projected_obstruction(verts, -0.3, 2.4, true)
					return
	var nl := node.name.to_lower()
	# Carve pools/jacuzzis as exact projected holes so the NavMesh routes cleanly around water
	# (never bakes a walkable floor underneath OR on top of PoolWater!).
	if exclude_water and node is MeshInstance3D and nl.find("water") >= 0:
		var wm := (node as MeshInstance3D).mesh
		if wm != null:
			var aabb := wm.get_aabb()
			var xf := (node as Node3D).global_transform
			var mn := aabb.position - Vector3(0.28, 0.0, 0.28)
			var mx := aabb.end + Vector3(0.28, 0.0, 0.28)
			var verts := PackedVector3Array([
				xf * Vector3(mn.x, 0.0, mn.z),
				xf * Vector3(mx.x, 0.0, mn.z),
				xf * Vector3(mx.x, 0.0, mx.z),
				xf * Vector3(mn.x, 0.0, mx.z),
			])
			src.add_projected_obstruction(verts, -0.5, 2.5, true)
		return
	if exclude_water and (nl.find("foliage") >= 0 or nl.find("shrub") >= 0):
		return
	if node is StaticBody3D:
		var sb := node as StaticBody3D
		# Include BOTH solid geometry (layer 1) AND InvisibleBounds walls (layer 2)
		# so the NavMesh NEVER bakes walkable ground outside the playable arena!
		if (sb.collision_layer & 3) == 0:
			return
		var parent := sb.get_parent()
		if parent is CleanableSurface:
			var cs := parent as CleanableSurface
			# Universal rule: ALL standing/mid-height non-floor props (including legacy inline Dumpster,
			# Fountain, BikeRack, Barrel, Pallet, Heater, MenuBoard, Transformer) carve blocking NavMesh holes!
			if cs.bot_role != CleanableSurface.BotRole.FLOOR and cs.bot_role != CleanableSurface.BotRole.WALL and not cs.is_in_group("nav_walkable"):
				var bi := cs.get_world_bounds_info()
				var sz: Vector3 = bi["size"]
				var ctr: Vector3 = bi["center"]
				var min_y := ctr.y - sz.y * 0.5
				var max_y := ctr.y + sz.y * 0.5
				var is_wall_like := (sz.y >= 2.2 or maxf(sz.x, sz.z) >= 5.0)
				if not is_wall_like and min_y <= 1.0 and max_y >= 0.12 and sz.y >= 0.10:
					var pad := 0.35
					var hx := sz.x * 0.5 + pad
					var hz := sz.z * 0.5 + pad
					var verts := PackedVector3Array([
						Vector3(ctr.x - hx, 0.0, ctr.z - hz),
						Vector3(ctr.x + hx, 0.0, ctr.z - hz),
						Vector3(ctr.x + hx, 0.0, ctr.z + hz),
						Vector3(ctr.x - hx, 0.0, ctr.z + hz),
					])
					src.add_projected_obstruction(verts, -0.3, 2.4, true)
					return
		# Extract StaticBody3D collision shapes explicitly into source geometry
		for ch in sb.get_children():
			if ch is CollisionShape3D:
				var cshape := ch as CollisionShape3D
				if cshape.shape == null or cshape.disabled:
					continue
				if cshape.shape is BoxShape3D:
					var bm := BoxMesh.new()
					bm.size = (cshape.shape as BoxShape3D).size
					src.add_faces(bm.get_faces(), cshape.global_transform)
				elif cshape.shape is ConcavePolygonShape3D:
					var faces := (cshape.shape as ConcavePolygonShape3D).get_faces()
					if faces.size() >= 3:
						src.add_faces(faces, cshape.global_transform)
				elif cshape.shape is WorldBoundaryShape3D:
					var pm := PlaneMesh.new()
					var xf_wb := cshape.global_transform
					if playable_rect.size.x > 1.0 and playable_rect.size.y > 1.0:
						# Bake walkable ground STRICTLY inside InvisibleBounds/BoundaryWalls —
						# ZERO outer NavMesh donut outside the walls!
						pm.size = playable_rect.size
						xf_wb.origin = Vector3(
							playable_rect.position.x + playable_rect.size.x * 0.5,
							xf_wb.origin.y,
							playable_rect.position.y + playable_rect.size.y * 0.5
						)
					else:
						pm.size = Vector2(60.0, 60.0)
					src.add_faces(pm.get_faces(), xf_wb)
		return
	for ch in node.get_children():
		_gather_geometry(ch, src, exclude_water, playable_rect)


static func is_nav_ready(world: World3D) -> bool:
	if world == null:
		return false
	var map_rid := world.get_navigation_map()
	return map_rid.is_valid() and NavigationServer3D.map_get_iteration_id(map_rid) > 0


static func snap_to_navmesh(world: World3D, pos: Vector3, max_horiz_drift: float = 2.0) -> Vector3:
	if not is_nav_ready(world):
		return pos
	var snapped := NavigationServer3D.map_get_closest_point(world.get_navigation_map(), pos)
	if Vector2(snapped.x - pos.x, snapped.z - pos.z).length() <= max_horiz_drift:
		return snapped
	return pos
