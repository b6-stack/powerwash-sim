class_name LevelGenerator
extends Node3D

## Builds high-density, articulated, multi-part cleanable environments for:
##   - office_courtyard
##   - city_alley
##   - restaurant_exterior
##   - backyard (procedural variant)
## Supports both deterministic fixed seeds and randomized procedural options.

const CLEANABLE_SCRIPT := preload("res://scripts/cleanable_surface.gd")

const URN_PROFILE := [Vector2(0.19, 0.0), Vector2(0.21, 0.06), Vector2(0.31, 0.22), Vector2(0.33, 0.38), Vector2(0.27, 0.48), Vector2(0.34, 0.54), Vector2(0.30, 0.57), Vector2(0.22, 0.52)]
const BUSH_PROFILE := [Vector2(0.01, 0.0), Vector2(0.26, 0.06), Vector2(0.39, 0.20), Vector2(0.41, 0.36), Vector2(0.32, 0.52), Vector2(0.16, 0.61), Vector2(0.01, 0.65)]
const UMBRELLA_PROFILE := [Vector2(1.15, 0.0), Vector2(0.84, 0.17), Vector2(0.44, 0.33), Vector2(0.06, 0.43), Vector2(0.01, 0.45), Vector2(0.42, 0.31), Vector2(0.82, 0.15), Vector2(1.12, -0.01)]
const FOUNTAIN_BASE := [Vector2(0.55, 0.0), Vector2(0.55, 0.12), Vector2(0.36, 0.22), Vector2(0.22, 0.48), Vector2(0.24, 0.72), Vector2(0.34, 0.80)]
const FOUNTAIN_BOWL := [Vector2(0.24, 0.0), Vector2(0.75, 0.10), Vector2(0.92, 0.22), Vector2(0.88, 0.28), Vector2(0.80, 0.25), Vector2(0.42, 0.14), Vector2(0.01, 0.11)]
const HEATER_DOME := [Vector2(0.48, 0.0), Vector2(0.38, 0.08), Vector2(0.20, 0.14), Vector2(0.02, 0.16), Vector2(0.20, 0.12), Vector2(0.46, -0.01)]
const CONE_PROFILE := [Vector2(0.16, 0.0), Vector2(0.12, 0.22), Vector2(0.08, 0.44), Vector2(0.045, 0.64), Vector2(0.01, 0.66)]

const BRICK := Color(0.74, 0.43, 0.34)
const BRICK_DARK := Color(0.52, 0.32, 0.27)
const CONCRETE := Color(0.74, 0.75, 0.76)
const CONCRETE_DARK := Color(0.50, 0.52, 0.55)
const STONE := Color(0.78, 0.76, 0.72)
const STONE_LIGHT := Color(0.86, 0.84, 0.80)
const WOOD := Color(0.76, 0.54, 0.32)
const WOOD_DARK := Color(0.50, 0.34, 0.20)
const METAL := Color(0.26, 0.29, 0.34)
const METAL_LIGHT := Color(0.68, 0.72, 0.76)
const GRATE := Color(0.46, 0.49, 0.52)
const TERRACOTTA := Color(0.76, 0.40, 0.25)
const FOLIAGE := Color(0.24, 0.56, 0.23)
const SOIL := Color(0.36, 0.24, 0.16)
const ORANGE_SAFE := Color(0.95, 0.42, 0.10)
const GLASS_CLEAN := Color(0.78, 0.91, 0.98)
const GLASS_DIRT := Color(0.35, 0.31, 0.24)
const GLASS_GRIME := Color(0.22, 0.27, 0.19)
const DIRT_STD := Color(0.26, 0.21, 0.15)
const GRIME_STD := Color(0.15, 0.20, 0.11)

var _rng := RandomNumberGenerator.new()
var _init_thickness: float = 0.0
var _density: float = 1.0
var _dirt_mult: float = 1.0
var _scale: float = 1.6
var _pool_mode: String = "auto"
var _part_idx: int = 0
var _occupied: Array[Rect2] = []
var _floor_cutouts: Array[Rect2] = []


func generate(theme: String, seed_val: int, density: float, dirt_level: float, player_node: Node3D, size_mult: float = 1.6, pool_mode: String = "auto") -> void:
	for child in get_children():
		child.queue_free()
	_rng.seed = seed_val
	_density = clampf(density, 0.5, 1.6)
	_dirt_mult = clampf(dirt_level, 0.5, 1.6)
	_scale = clampf(size_mult, 1.2, 2.8)
	_pool_mode = pool_mode
	# Only seed initial sludge on explicit "Thick Sludge" mode (>1.2); normal/dusty levels clean crisply!
	_init_thickness = clampf((_dirt_mult - 1.15) * 0.9, 0.0, 0.45) if _dirt_mult > 1.15 else 0.0
	_part_idx = 0
	_occupied.clear()
	_floor_cutouts.clear()

	# Ground collider
	var ground := StaticBody3D.new()
	ground.name = "GroundCollider"
	var col := CollisionShape3D.new()
	col.shape = WorldBoundaryShape3D.new()
	ground.add_child(col)
	add_child(ground)

	match theme:
		"office_courtyard":
			_build_office_courtyard(player_node)
		"city_alley":
			_build_city_alley(player_node)
		"restaurant_exterior":
			_build_restaurant_exterior(player_node)
		_:
			_build_procedural_backyard(player_node)


func _reserve(cx: float, cz: float, hw: float, hd: float, pad: float = 0.0) -> bool:
	var check := Rect2(cx - (hw + pad), cz - (hd + pad), (hw + pad) * 2.0, (hd + pad) * 2.0)
	for o in _occupied:
		if o.intersects(check):
			return false
	_occupied.append(Rect2(cx - hw, cz - hd, hw * 2.0, hd * 2.0))
	return true


func _mark_occupied(cx: float, cz: float, hw: float, hd: float) -> void:
	_occupied.append(Rect2(cx - hw, cz - hd, hw * 2.0, hd * 2.0))


func _reserve_prefab(pf: Node3D, fallback_hw: float = 0.0, fallback_hd: float = 0.0) -> void:
	## Universally reserves a CleanablePrefab's rotated footprint AND its declared
	## +Z cleaning-vector keep-clear corridor so no other prop can block its sightline.
	if pf is CleanablePrefab:
		var cp := pf as CleanablePrefab
		var fp := cp.get_footprint_world_rect()
		if fp.size.x > 0.01 and fp.size.y > 0.01:
			_occupied.append(fp)
		var kc := cp.get_keep_clear_world_rect(false)
		if kc.size.x > 0.01 and kc.size.y > 0.01:
			_occupied.append(kc)
		return
	if fallback_hw > 0.0 and fallback_hd > 0.0:
		_mark_occupied(pf.position.x, pf.position.z, fallback_hw, fallback_hd)


func _reserve_rect(x0: float, z0: float, x1: float, z1: float) -> void:
	_occupied.append(Rect2(minf(x0, x1), minf(z0, z1), absf(x1 - x0), absf(z1 - z0)))


func _reserve_entry_apron(door_z: float, half_w: float = 2.2, depth: float = 2.8) -> void:
	_reserve_rect(-half_w, door_z, half_w, door_z + depth)


func _yaw_toward(from_pos: Vector3, target_pos: Vector3) -> float:
	# Chair/bench prefabs face local +Z (backrest is at -Z).
	return rad_to_deg(atan2(target_pos.x - from_pos.x, target_pos.z - from_pos.z))


func _find_open_spot(x_min: float, x_max: float, z_min: float, z_max: float, hw: float, hd: float, pad: float = 0.75, tries: int = 16) -> Dictionary:
	for _t in range(tries):
		var sx := _rng.randf_range(x_min, x_max)
		var sz := _rng.randf_range(z_min, z_max)
		if _reserve(sx, sz, hw, hd, pad):
			return {"ok": true, "pos": Vector3(sx, 0.0, sz)}
	return {"ok": false, "pos": Vector3.ZERO}


func _add_part(
	parent: Node3D,
	title: String,
	pos: Vector3,
	size: Vector3 = Vector3.ZERO,
	clean_col: Color = STONE,
	style: int = 0,
	shape: int = 3,
	res: int = 56,
	bevel: float = 0.02,
	slats: int = 4,
	slat_gap: float = 0.02,
	cyl: Array = [],
	lathe: Array = [],
	is_glass: bool = false,
	rot_deg: Vector3 = Vector3.ZERO,
	uv_scale: float = 1.0,
	custom_mesh: Mesh = null
) -> MeshInstance3D:
	_part_idx += 1
	var node := MeshInstance3D.new()
	node.name = "%s_%d" % [title.replace(" ", ""), _part_idx]
	node.set_script(CLEANABLE_SCRIPT)
	node.set("surface_title", title)
	node.set("mask_resolution", res)
	node.set("clean_color", clean_col)
	node.set("dirt_color", GLASS_DIRT if is_glass else DIRT_STD)
	node.set("grime_accent", GLASS_GRIME if is_glass else GRIME_STD)
	node.set("uv_scale", uv_scale)
	node.set("surface_style", style)
	node.set("is_glass", is_glass)
	node.set("initial_thickness", _init_thickness * (0.4 if is_glass else 1.0))
	if custom_mesh != null:
		node.mesh = custom_mesh
	else:
		node.set("mesh_shape", shape)
		node.set("box_size", size)
		node.set("bevel_size", bevel)
		node.set("slat_count", slats)
		node.set("slat_gap", slat_gap)
		if cyl.size() == 4:
			node.set("cyl_top_radius", cyl[0])
			node.set("cyl_bottom_radius", cyl[1])
			node.set("cyl_height", cyl[2])
			node.set("cyl_segments", cyl[3])
		if lathe.size() == 2:
			node.set("lathe_profile", PackedVector2Array(lathe[0]))
			node.set("cyl_segments", lathe[1])
	if is_glass:
		node.set("completion_threshold", 0.92)
	node.position = pos
	node.rotation_degrees = rot_deg
	parent.add_child(node)
	return node


func _add_decor_box(parent: Node3D, pos: Vector3, size: Vector3, col: Color, rough: float = 0.7, metal: float = 0.0, emission: Color = Color.BLACK, emit_energy: float = 0.0, solid: bool = false) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = metal
	if emit_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = emit_energy
	m.material_override = mat
	m.position = pos
	parent.add_child(m)
	if solid:
		var sb := StaticBody3D.new()
		sb.collision_layer = 2 # Blocks Player/Bot (mask=3) & NavMesh without interfering with spray rays!
		sb.collision_mask = 0
		sb.position = pos
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		sb.add_child(cs)
		parent.add_child(sb)


func _add_decor_cyl(parent: Node3D, pos: Vector3, rt: float, rb: float, h: float, col: Color, rough: float = 0.5, metal: float = 0.0, emission: Color = Color.BLACK, emit_energy: float = 0.0, alpha: float = 1.0) -> void:
	var m := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = rt
	cm.bottom_radius = rb
	cm.height = h
	cm.radial_segments = 14
	m.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(col.r, col.g, col.b, alpha)
	if alpha < 0.99:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = rough
	mat.metallic = metal
	if emit_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = emit_energy
	m.material_override = mat
	m.position = pos
	parent.add_child(m)


func _add_omni(parent: Node3D, pos: Vector3, col: Color, energy: float, rng_m: float) -> void:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng_m
	l.shadow_enabled = false
	parent.add_child(l)


# ─── Shared Articulated Props ─────────────────────────────────────────────────

const PREFAB_SAFETY_CONE := preload("res://prefabs/props/safety_cone.tscn")
const PREFAB_BARRICADE := preload("res://prefabs/props/barricade.tscn")
const PREFAB_BOLLARD := preload("res://prefabs/props/bollard.tscn")
const PREFAB_CAFE_SET := preload("res://prefabs/props/cafe_set.tscn")
const PREFAB_AC_UNIT := preload("res://prefabs/props/ac_unit.tscn")

func _spawn_safety_cone(parent: Node3D, pos: Vector3) -> void:
	var grp := PREFAB_SAFETY_CONE.instantiate() as Node3D
	grp.position = pos
	parent.add_child(grp)
	_reserve_prefab(grp, 0.25, 0.25)


func _spawn_barricade(parent: Node3D, pos: Vector3, yaw: float = 0.0) -> void:
	var grp := PREFAB_BARRICADE.instantiate() as Node3D
	grp.position = pos
	grp.rotation_degrees.y = yaw
	parent.add_child(grp)
	_reserve_prefab(grp, 0.90, 0.35)


func _spawn_bollard(parent: Node3D, pos: Vector3, col: Color = METAL) -> void:
	var grp := PREFAB_BOLLARD.instantiate() as Node3D
	grp.position = pos
	parent.add_child(grp)
	var post := grp.find_child("Post", false, false) as CleanableSurface
	if post != null:
		post.clean_color = col
	_reserve_prefab(grp, 0.25, 0.25)


const PREFAB_LAMP_POST := preload("res://prefabs/props/lamp_post.tscn")
const PREFAB_PLANTER_BOX := preload("res://prefabs/props/planter_box.tscn")
const PREFAB_PARK_BENCH := preload("res://prefabs/props/park_bench.tscn")
const PREFAB_TRASH_BIN := preload("res://prefabs/props/trash_bin.tscn")
const PREFAB_LOUNGER := preload("res://prefabs/props/lounger.tscn")

func _spawn_lamp_post(parent: Node3D, pos: Vector3) -> void:
	var grp := PREFAB_LAMP_POST.instantiate() as Node3D
	grp.position = pos
	parent.add_child(grp)
	_add_omni(grp, Vector3(0, 2.52, 0), Color(1.0, 0.86, 0.62), 1.4, 7.0)
	_reserve_prefab(grp, 0.35, 0.35)


func _spawn_cafe_set(parent: Node3D, pos: Vector3, umbrella_col: Color, with_umbrella: bool = true, yaw: float = 0.0) -> void:
	var grp := PREFAB_CAFE_SET.instantiate() as Node3D
	grp.position = pos
	grp.rotation_degrees.y = yaw
	parent.add_child(grp)
	if with_umbrella:
		_add_part(grp, "Umbrella Pole", Vector3(0, 1.68, 0), Vector3.ZERO, WOOD_DARK, 3, 2, 32, 0.0, 4, 0.02, [0.028, 0.028, 1.80, 10])
		_add_part(grp, "Umbrella Canopy", Vector3(0, 2.28, 0), Vector3.ZERO, umbrella_col, 0, 5, 72, 0.0, 4, 0.02, [], [UMBRELLA_PROFILE, 8])
	_reserve_prefab(grp, 1.25, 0.75)


func _spawn_urn_planter(parent: Node3D, pos: Vector3, bush_col: Color = FOLIAGE) -> void:
	var grp := PREFAB_PLANTER_BOX.instantiate() as Node3D
	grp.position = pos
	parent.add_child(grp)
	var shrub := grp.find_child("Shrub", false, false) as CleanableSurface
	if shrub != null:
		shrub.clean_color = bush_col
	_reserve_prefab(grp, 0.55, 0.55)


func _spawn_bench(parent: Node3D, pos: Vector3, yaw: float = 0.0) -> void:
	var grp := PREFAB_PARK_BENCH.instantiate() as Node3D
	grp.position = pos
	grp.rotation_degrees.y = yaw
	parent.add_child(grp)
	_reserve_prefab(grp, 0.98, 0.40)


func _spawn_bench_with_bin(parent: Node3D, pos: Vector3, yaw: float = 0.0, bin_col: Color = METAL) -> void:
	## Common-sense seating set: pairs a trash bin neatly beside the right end of a bench.
	_spawn_bench(parent, pos, yaw)
	var right_dir := Vector3(cos(deg_to_rad(yaw)), 0.0, -sin(deg_to_rad(yaw)))
	_spawn_trash_bin(parent, pos + right_dir * 1.68, bin_col)


func _spawn_trash_bin(parent: Node3D, pos: Vector3, col: Color = METAL) -> void:
	var grp := PREFAB_TRASH_BIN.instantiate() as Node3D
	grp.position = pos
	parent.add_child(grp)
	for n in ["Body", "Lid"]:
		var part := grp.find_child(n, false, false) as CleanableSurface
		if part != null:
			part.clean_color = col
	_reserve_prefab(grp, 0.40, 0.40)


func _spawn_drain_strip(parent: Node3D, pos: Vector3, length: float, segs: int, along_z: bool = false) -> void:
	var seg_len := length / float(segs)
	for i in range(segs):
		var offset := -length * 0.5 + seg_len * (float(i) + 0.5)
		var p := pos + (Vector3(0, 0, offset) if along_z else Vector3(offset, 0, 0))
		p.y = maxf(p.y, 0.045)
		var sz := Vector3(0.34, 0.06, seg_len - 0.03) if along_z else Vector3(seg_len - 0.03, 0.06, 0.34)
		_add_part(parent, "Drain Grate", p, sz, GRATE, 8, 3, 48, 0.008, 4, 0.02, [], [], false, Vector3.ZERO, 1.8)


func _add_boundary_and_horizon(hw: float, z_min: float, z_max: float, theme: String) -> void:
	## Adds 4 solid invisible StaticBody3D walls to pen the player in, PLUS a 360° ring
	## of distant horizon-blocking buildings/trees so no level ever ends in an empty drop-off.
	var cx := 0.0
	var cz := (z_min + z_max) * 0.5
	var full_w := hw * 2.0
	var full_d := z_max - z_min

	var bounds := Node3D.new()
	bounds.name = "InvisibleBounds"
	add_child(bounds)
	var walls_def := [
		[Vector3(cx, 5.0, z_min + 0.45), Vector3(full_w + 2.0, 12.0, 0.8)],
		[Vector3(cx, 5.0, z_max - 0.45), Vector3(full_w + 2.0, 12.0, 0.8)],
		[Vector3(-hw + 0.45, 5.0, cz), Vector3(0.8, 12.0, full_d + 2.0)],
		[Vector3(hw - 0.45, 5.0, cz), Vector3(0.8, 12.0, full_d + 2.0)],
	]
	for wd in walls_def:
		var sb := StaticBody3D.new()
		# Layer 2 blocks the Player (mask=3) while spray raycasts (mask=1) pass straight through to cleanable walls!
		sb.collision_layer = 2
		sb.collision_mask = 0
		sb.position = wd[0]
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = wd[1]
		cs.shape = bs
		sb.add_child(cs)
		bounds.add_child(sb)

	# Horizon-blocking skyline / surrounding rooftops / trees outside the walls
	var horizon := Node3D.new()
	horizon.name = "HorizonBackdrop"
	add_child(horizon)

	var bldg_palette: Array[Color]
	if theme == "city_alley":
		bldg_palette = [Color(0.30, 0.31, 0.34), Color(0.38, 0.32, 0.30), Color(0.26, 0.29, 0.33), Color(0.35, 0.34, 0.32)]
	elif theme == "office_courtyard":
		bldg_palette = [Color(0.42, 0.50, 0.58), Color(0.52, 0.56, 0.60), Color(0.38, 0.46, 0.54), Color(0.60, 0.62, 0.64)]
	elif theme == "restaurant_exterior":
		bldg_palette = [Color(0.58, 0.48, 0.42), Color(0.54, 0.50, 0.46), Color(0.46, 0.40, 0.38), Color(0.62, 0.54, 0.46)]
	else:
		bldg_palette = [Color(0.44, 0.50, 0.46), Color(0.52, 0.56, 0.50), Color(0.38, 0.46, 0.36), Color(0.58, 0.54, 0.48)]

	# Surrounding outer ground skirt so zero void shows between walls and skyline
	_add_decor_box(horizon, Vector3(0, -0.30, cz), Vector3(full_w + 56.0, 0.4, full_d + 56.0), Color(0.30, 0.34, 0.30), 0.96)

	var dist := 6.5
	var sides := [
		# [start_x, start_z, step_x, step_z, count, depth_x, depth_z]
		[-hw - 10.0, z_min - dist - 6.0, 7.5, 0.0, int(ceil((full_w + 26.0) / 7.5)), 7.0, 7.5],
		[-hw - 10.0, z_max + dist + 3.0, 7.5, 0.0, int(ceil((full_w + 26.0) / 7.5)), 7.0, 7.5],
		[-hw - dist - 3.0, z_min - 4.0, 0.0, 7.5, int(ceil((full_d + 16.0) / 7.5)), 7.5, 7.0],
		[hw + dist + 3.0, z_min - 4.0, 0.0, 7.5, int(ceil((full_d + 16.0) / 7.5)), 7.5, 7.0],
	]
	var bi := 0
	for s in sides:
		for i in range(int(s[4])):
			var bx: float = float(s[0]) + float(s[2]) * float(i)
			var bz: float = float(s[1]) + float(s[3]) * float(i)
			var bh := 9.0 + float((bi * 37) % 10) * 1.1 if theme != "backyard" else 5.5 + float((bi * 29) % 5) * 0.9
			var bcol := bldg_palette[bi % bldg_palette.size()]
			_add_decor_box(horizon, Vector3(bx, bh * 0.5 - 0.2, bz), Vector3(float(s[5]), bh, float(s[6])), bcol, 0.88)
			if theme == "backyard" and bi % 2 == 0:
				_add_decor_cyl(horizon, Vector3(bx + 1.5, 3.8, bz + (3.8 if bz < cz else -3.8)), 0.0, 2.2, 4.4, Color(0.22, 0.38, 0.22), 0.92)
			bi += 1


func _spawn_downspout(parent: Node3D, x: float, z_wall: float, height: float) -> void:
	_add_part(parent, "Collector Box", Vector3(x, height - 0.14, z_wall + 0.28), Vector3(0.20, 0.18, 0.20), METAL_LIGHT, 5, 3, 32, 0.015)
	_add_part(parent, "Downspout Elbow", Vector3(x, height - 0.28, z_wall + 0.16), Vector3(0.11, 0.11, 0.36), METAL_LIGHT, 5, 3, 32, 0.012)
	_add_part(parent, "Downspout Pipe", Vector3(x, height * 0.5 - 0.10, z_wall + 0.08), Vector3.ZERO, METAL_LIGHT, 5, 2, 48, 0.0, 4, 0.02, [0.052, 0.052, height - 0.42, 12])
	_add_part(parent, "Pipe Strap", Vector3(x, height * 0.65, z_wall + 0.06), Vector3(0.16, 0.06, 0.14), METAL, 5, 3, 24, 0.008)
	_add_part(parent, "Splash Block", Vector3(x, 0.04, z_wall + 0.42), Vector3(0.34, 0.07, 0.60), STONE, 4, 3, 36, 0.015)


# ─── Pools & Jacuzzis (In-Ground, Above-Ground, Cedar Hot Tub) ────────────────

func _spawn_pool_lounger(parent: Node3D, pos: Vector3, yaw: float = 0.0) -> void:
	var lg := PREFAB_LOUNGER.instantiate() as Node3D
	lg.position = pos
	lg.rotation_degrees.y = yaw
	parent.add_child(lg)


const PREFAB_INGROUND_POOL := preload("res://prefabs/pools/inground_pool.tscn")
const PREFAB_JACUZZI := preload("res://prefabs/pools/jacuzzi.tscn")
const PREFAB_WALL_BAY := preload("res://prefabs/structures/wall_bay.tscn")
const PREFAB_CORNER_POST := preload("res://prefabs/structures/corner_post.tscn")
const PREFAB_ROOF_EAVE := preload("res://prefabs/structures/roof_eave.tscn")
const PREFAB_SLAB_MIDDLE := preload("res://prefabs/floors/patio_slab_middle.tscn")
const PREFAB_SLAB_SIDE := preload("res://prefabs/floors/patio_slab_side.tscn")
const PREFAB_SLAB_CORNER := preload("res://prefabs/floors/patio_slab_corner.tscn")

func _spawn_inground_pool(parent: Node3D, pos: Vector3) -> void:
	var p := PREFAB_INGROUND_POOL.instantiate() as Node3D
	p.name = "InGroundPool"
	p.position = pos
	parent.add_child(p)
	# Reserve full pool deck AND south patio lounger strip so nothing spawns inches from loungers!
	_reserve_rect(pos.x - 4.5, pos.z - 3.3, pos.x + 4.5, pos.z + 7.1)
	# Register exact outer deck rect (8.4x6.2) so adjoining floor prefabs butt flush around the pool!
	_floor_cutouts.append(Rect2(pos.x - 4.2, pos.z - 3.1, 8.4, 6.2))

	# Stainless steel pool ladder (mounted cleanly at east pool edge) & poolside loungers facing the pool!
	var pw := 6.2
	var pd := 4.0
	var lx := pw * 0.5 - 0.38
	for lz in [-0.26, 0.26]:
		_add_part(p, "Pool Ladder Rail", Vector3(lx + 0.26, 0.52, lz), Vector3.ZERO, METAL_LIGHT, 5, 2, 28, 0.0, 4, 0.02, [0.028, 0.028, 0.84, 10])
		_add_part(p, "Pool Ladder Top", Vector3(lx + 0.04, 0.92, lz), Vector3(0.46, 0.055, 0.055), METAL_LIGHT, 5, 3, 24, 0.01)
		_add_part(p, "Pool Ladder Drop", Vector3(lx - 0.16, 0.52, lz), Vector3.ZERO, METAL_LIGHT, 5, 2, 28, 0.0, 4, 0.02, [0.026, 0.026, 0.82, 10])
	for ry in [0.24, 0.48]:
		_add_part(p, "Pool Ladder Rung", Vector3(lx - 0.16, ry, 0), Vector3(0.08, 0.03, 0.52), METAL_LIGHT, 5, 3, 24, 0.008)
	# Loungers sit cleanly on patio with generous 1.6m aisle north of the pool deck (zero V-pocket!) & 1.8m between them!
	for lx_pos in [-1.95, 0.65]:
		var lpos := Vector3(lx_pos, 0.0, pd * 0.5 + 3.65)
		_spawn_pool_lounger(p, lpos, _yaw_toward(lpos, Vector3.ZERO))


func _spawn_aboveground_pool(parent: Node3D, pos: Vector3) -> void:
	var p := Node3D.new()
	p.name = "AboveGroundPool"
	p.position = pos
	parent.add_child(p)
	_reserve(pos.x, pos.z, 3.0, 3.0)
	# Inscribed cutout safely inside r=2.25m circular pool wall -> zero buried dirt & zero corner void!
	_floor_cutouts.append(Rect2(pos.x - 1.55, pos.z - 1.55, 3.10, 3.10))

	# Elevated round cedar-clad pool wall with steel hoop bands & coping rim
	_add_part(p, "Pool Wall Timber", Vector3(0, 0.62, 0), Vector3.ZERO, WOOD, 3, 2, 96, 0.0, 4, 0.02, [2.25, 2.25, 1.22, 20])
	_add_part(p, "Pool Steel Hoop Low", Vector3(0, 0.24, 0), Vector3.ZERO, METAL_LIGHT, 5, 2, 56, 0.0, 4, 0.02, [2.29, 2.29, 0.08, 20])
	_add_part(p, "Pool Steel Hoop High", Vector3(0, 1.02, 0), Vector3.ZERO, METAL_LIGHT, 5, 2, 56, 0.0, 4, 0.02, [2.29, 2.29, 0.08, 20])
	_add_part(p, "Pool Top Rim", Vector3(0, 1.26, 0), Vector3.ZERO, STONE_LIGHT, 11, 2, 72, 0.0, 4, 0.02, [2.36, 2.36, 0.10, 20])
	_add_decor_cyl(p, Vector3(0, 1.24, 0), 2.16, 2.16, 0.15, Color(0.16, 0.66, 0.86), 0.08, 0.15)

	# Entry A-frame pool ladder & filter pump
	for lx in [-0.28, 0.28]:
		_add_part(p, "Pool Ladder Rail", Vector3(lx, 0.78, 2.48), Vector3.ZERO, METAL_LIGHT, 5, 2, 28, 0.0, 4, 0.02, [0.028, 0.028, 1.54, 10], [], false, Vector3(-8, 0, 0))
	for ry in [0.30, 0.62, 0.94]:
		_add_part(p, "Pool Step", Vector3(0, ry, 2.55 - ry * 0.10), Vector3(0.54, 0.05, 0.18), STONE_LIGHT, 4, 3, 28, 0.008)
	_add_part(p, "Filter Pump Pad", Vector3(2.65, 0.06, 0.4), Vector3(0.82, 0.10, 0.82), CONCRETE, 4, 3, 36, 0.015)
	_add_part(p, "Sand Filter Tank", Vector3(2.65, 0.48, 0.4), Vector3.ZERO, Color(0.32, 0.36, 0.40), 5, 2, 44, 0.0, 4, 0.02, [0.28, 0.30, 0.76, 14])
	_add_part(p, "Filter Pipe", Vector3(2.38, 0.44, 0.4), Vector3(0.42, 0.07, 0.07), METAL_LIGHT, 5, 3, 24, 0.01)


func _spawn_jacuzzi(parent: Node3D, pos: Vector3) -> void:
	var j := PREFAB_JACUZZI.instantiate() as Node3D
	j.name = "CedarJacuzzi"
	j.position = pos
	parent.add_child(j)
	_reserve(pos.x, pos.z, 2.1, 2.1)
	# Exact SpaBase rect (2.36x2.36) so patio slabs butt flush around the jacuzzi skirt!
	_floor_cutouts.append(Rect2(pos.x - 1.18, pos.z - 1.18, 2.36, 2.36))


# ─── Theme 1: Office Courtyard Plaza ──────────────────────────────────────────

func _subtract_rect(r: Rect2, cut: Rect2) -> Array[Rect2]:
	## Splits rectangle `r` around `cut` into up to 4 flush, non-overlapping adjoining slabs.
	if not r.intersects(cut):
		return [r]
	var inter := r.intersection(cut)
	if inter.size.x <= 0.01 or inter.size.y <= 0.01:
		return [r]
	var out: Array[Rect2] = []
	# North band (full width)
	if inter.position.y > r.position.y + 0.25:
		out.append(Rect2(r.position.x, r.position.y, r.size.x, inter.position.y - r.position.y))
	# South band (full width)
	if r.end.y > inter.end.y + 0.25:
		out.append(Rect2(r.position.x, inter.end.y, r.size.x, r.end.y - inter.end.y))
	# West band (between north/south cut edges)
	if inter.position.x > r.position.x + 0.25:
		out.append(Rect2(r.position.x, inter.position.y, inter.position.x - r.position.x, inter.size.y))
	# East band (between north/south cut edges)
	if r.end.x > inter.end.x + 0.25:
		out.append(Rect2(inter.end.x, inter.position.y, r.end.x - inter.end.x, inter.size.y))
	return out


func _spawn_tiled_floor(base_title: String, center_z: float, fw: float, fd: float, clean_col: Color, style: int, uv_scale: float) -> void:
	## Splits ground into modular CleanablePrefab slabs (middle / side / corner),
	## carving exact flush cutouts for every pool/jacuzzi so ZERO floor pixels are ever buried!
	var cols := clampi(int(round(fw / 8.0)), 2, 4)
	var rows := clampi(int(round(fd / 8.0)), 2, 4)
	var tw := fw / float(cols)
	var td := fd / float(rows)
	var z0 := center_z - fd * 0.5
	var x0 := -fw * 0.5
	var slabs: Array[Rect2] = []
	for r in range(rows):
		for c in range(cols):
			var cur_list: Array[Rect2] = [Rect2(x0 + float(c) * tw, z0 + float(r) * td, tw, td)]
			for cut in _floor_cutouts:
				var next_list: Array[Rect2] = []
				for cr in cur_list:
					next_list.append_array(_subtract_rect(cr, cut))
				cur_list = next_list
			slabs.append_array(cur_list)

	var idx := 0
	for sr in slabs:
		idx += 1
		var touches_x := false
		var touches_z := false
		for cut in _floor_cutouts:
			var exp_c := cut.grow(0.08)
			if sr.intersects(exp_c):
				var iv := sr.intersection(exp_c)
				if iv.size.y >= 0.20:
					touches_x = true
				if iv.size.x >= 0.20:
					touches_z = true
		var is_corner := (touches_x and touches_z) or (
			(absf(sr.position.x - x0) < 0.08 or absf(sr.end.x - (x0 + fw)) < 0.08)
			and (absf(sr.position.y - z0) < 0.08 or absf(sr.end.y - (z0 + fd)) < 0.08)
		)
		var is_side := (not is_corner) and (touches_x or touches_z)
		var pf_scene: PackedScene = PREFAB_SLAB_CORNER if is_corner else (PREFAB_SLAB_SIDE if is_side else PREFAB_SLAB_MIDDLE)
		var kind := "Corner" if is_corner else ("Side" if is_side else "Tile")
		var pf := pf_scene.instantiate() as CleanablePrefab
		pf.position = Vector3(sr.position.x + sr.size.x * 0.5, 0.0, sr.position.y + sr.size.y * 0.5)
		pf.footprint_size = sr.size
		pf.name = "%s_%s_%d" % [base_title.replace(" ", ""), kind, idx]
		var surf := pf.get_node_or_null("Slab") as CleanableSurface
		if surf != null:
			var pm := PlaneMesh.new()
			pm.size = sr.size
			surf.box_size = Vector3.ZERO
			surf.mesh = pm
			surf.surface_title = "%s %s %d" % [base_title, kind, idx]
			surf.clean_color = clean_col
			surf.surface_style = style
			surf.uv_scale = uv_scale
			surf.initial_thickness = _init_thickness
		add_child(pf)


func _build_office_courtyard(player_node: Node3D) -> void:
	var fw := 15.0 * _scale
	var fd := 13.0 * _scale
	var center_z := -4.0 + fd * 0.5

	# Modern concrete + glass office facade at z = -4.0
	var fz := -4.0
	var accent_col := Color(0.20, 0.34, 0.48).lerp(Color(0.24, 0.42, 0.38), _rng.randf())
	_add_part(self, "Office Column L", Vector3(-6.4, 2.2, fz), Vector3(2.2, 4.4, 0.55), CONCRETE, 4, 3, 80, 0.03)
	_add_part(self, "Office Column MidL", Vector3(-2.6, 2.2, fz), Vector3(0.9, 4.4, 0.55), CONCRETE, 4, 3, 64, 0.03)
	_add_part(self, "Office Column MidR", Vector3(2.6, 2.2, fz), Vector3(0.9, 4.4, 0.55), CONCRETE, 4, 3, 64, 0.03)
	_add_part(self, "Office Column R", Vector3(6.4, 2.2, fz), Vector3(2.2, 4.4, 0.55), CONCRETE, 4, 3, 80, 0.03)
	# Seamless side wing walls extending to perimeter walls when _scale > 1.0!
	var wing_span := maxf(0.0, (fw * 0.5) - 7.5)
	if wing_span > 0.1:
		_add_part(self, "Office Wing Wall L", Vector3(-7.5 - wing_span * 0.5, 2.2, fz), Vector3(wing_span + 0.6, 4.4, 0.55), CONCRETE, 4, 3, 80, 0.03)
		_add_part(self, "Office Wing Wall R", Vector3(7.5 + wing_span * 0.5, 2.2, fz), Vector3(wing_span + 0.6, 4.4, 0.55), CONCRETE, 4, 3, 80, 0.03)
	_add_part(self, "Office Header", Vector3(0, 3.85, fz + 0.05), Vector3(fw + 0.6, 1.15, 0.65), CONCRETE_DARK, 4, 3, 96, 0.03)
	_add_part(self, "Office Canopy", Vector3(0, 3.22, fz + 0.95), Vector3(6.2, 0.16, 1.85), METAL, 5, 3, 80, 0.02)
	_add_part(self, "Office Gutter", Vector3(0, 3.24, fz + 1.86), Vector3(6.3, 0.12, 0.14), METAL_LIGHT, 5, 3, 56, 0.015)

	# Grimy Glass Curtain Walls & Wide Walkable Open Lobby Doorway!
	_add_part(self, "Office Glass Wing L", Vector3(-4.2, 1.65, fz + 0.04), Vector3(2.3, 3.1, 0.02), GLASS_CLEAN, 0, 1, 80, 0.0, 4, 0.02, [], [], true)
	_add_part(self, "Office Glass Wing R", Vector3(4.2, 1.65, fz + 0.04), Vector3(2.3, 3.1, 0.02), GLASS_CLEAN, 0, 1, 80, 0.0, 4, 0.02, [], [], true)
	_add_part(self, "Door Trim L", Vector3(-1.35, 1.55, fz + 0.12), Vector3(0.12, 3.1, 0.18), METAL, 5, 3, 32, 0.01)
	_add_part(self, "Door Trim R", Vector3(1.35, 1.55, fz + 0.12), Vector3(0.12, 3.1, 0.18), METAL, 5, 3, 32, 0.01)

	# Visible & Walkable Warm Corporate Lobby Interior with Filthy Color-Changing Carpets!
	var lob := Node3D.new()
	lob.name = "OfficeLobby"
	add_child(lob)
	_add_decor_box(lob, Vector3(0, 0.015, -6.2), Vector3(12.6, 0.03, 4.4), Color(0.84, 0.82, 0.78), 0.25)
	_add_decor_box(lob, Vector3(0, 2.0, -8.3), Vector3(12.6, 4.0, 0.2), Color(0.88, 0.86, 0.82), 0.85, 0.0, Color.BLACK, 0.0, true)
	_add_decor_box(lob, Vector3(-6.2, 2.0, -6.2), Vector3(0.2, 4.0, 4.4), Color(0.86, 0.84, 0.80), 0.85, 0.0, Color.BLACK, 0.0, true)
	_add_decor_box(lob, Vector3(6.2, 2.0, -6.2), Vector3(0.2, 4.0, 4.4), Color(0.86, 0.84, 0.80), 0.85, 0.0, Color.BLACK, 0.0, true)
	_add_decor_box(lob, Vector3(0, 3.7, -6.2), Vector3(12.6, 0.2, 4.4), Color(0.95, 0.94, 0.92), 0.9)
	# Filthy carpets inside the lobby that transform into vibrant royal blue / slate teal!
	_add_part(lob, "Lobby Entry Runner Carpet", Vector3(0, 0.04, -4.6), Vector3(2.3, 0.03, 2.2), Color(0.14, 0.34, 0.62), 12, 1, 96)
	_add_part(lob, "Lobby Lounge Carpet L", Vector3(-3.8, 0.04, -5.8), Vector3(3.2, 0.03, 2.6), Color(0.18, 0.42, 0.56), 12, 1, 96)
	_add_part(lob, "Lobby Lounge Carpet R", Vector3(3.8, 0.04, -5.8), Vector3(3.2, 0.03, 2.6), Color(0.18, 0.42, 0.56), 12, 1, 96)
	_add_part(self, "Entry Welcome Mat", Vector3(0, 0.035, fz + 0.55), Vector3(2.2, 0.025, 0.95), Color(0.42, 0.22, 0.16), 12, 1, 64)
	_add_decor_box(lob, Vector3(0, 0.55, -7.2), Vector3(3.4, 1.05, 0.85), Color(0.54, 0.36, 0.22), 0.35)
	_add_decor_box(lob, Vector3(0, 1.10, -7.2), Vector3(3.55, 0.08, 0.95), Color(0.92, 0.90, 0.86), 0.2)
	_add_decor_box(lob, Vector3(0, 2.35, -8.15), Vector3(3.2, 0.75, 0.08), accent_col, 0.3, 0.4, accent_col, 0.6)
	_add_decor_box(lob, Vector3(-4.0, 0.42, -7.4), Vector3(2.2, 0.55, 0.9), accent_col, 0.85)
	_add_decor_box(lob, Vector3(4.0, 0.42, -7.4), Vector3(2.2, 0.55, 0.9), accent_col, 0.85)
	_add_omni(lob, Vector3(0, 2.9, -5.8), Color(1.0, 0.90, 0.74), 2.8, 10.5)
	_add_omni(lob, Vector3(-3.8, 2.8, -5.8), Color(1.0, 0.88, 0.70), 1.8, 7.5)
	_add_omni(lob, Vector3(3.8, 2.8, -5.8), Color(1.0, 0.88, 0.70), 1.8, 7.5)

	_spawn_downspout(self, -5.4, fz + 0.25, 3.25)
	_spawn_downspout(self, 5.4, fz + 0.25, 3.25)
	_spawn_drain_strip(self, Vector3(0, 0.025, fz + 1.15), 5.6, 4, false)

	# Perimeter Enclosed Courtyard Walls (scaled by _scale!)
	var hw := fw * 0.5
	var south_z := -4.0 + fd
	for sx in [-hw, hw]:
		_add_part(self, "Courtyard Wall", Vector3(sx, 1.35, center_z), Vector3(0.42, 2.7, fd + 0.8), CONCRETE, 4, 3, 112, 0.03)
		_add_part(self, "Wall Coping", Vector3(sx, 2.76, center_z), Vector3(0.54, 0.12, fd + 0.9), STONE_LIGHT, 4, 3, 80, 0.025)
	_add_part(self, "South Wall", Vector3(0, 1.35, south_z), Vector3(fw + 0.8, 2.7, 0.42), CONCRETE, 4, 3, 128, 0.03)
	_add_part(self, "South Coping", Vector3(0, 2.76, south_z), Vector3(fw + 0.9, 0.12, 0.54), STONE_LIGHT, 4, 3, 96, 0.025)

	# Central Tiered Fountain (non-overlapping vertical spacing + opaque glossy water = zero flicker!)
	var fnt := Node3D.new()
	fnt.position = Vector3(0, 0, 1.6)
	add_child(fnt)
	_reserve(0, 1.6, 1.8, 1.8)
	_add_part(fnt, "Fountain Base Curb", Vector3(0, 0.22, 0), Vector3.ZERO, STONE, 4, 2, 72, 0.0, 4, 0.02, [1.55, 1.62, 0.42, 12])
	_add_decor_cyl(fnt, Vector3(0, 0.465, 0), 1.44, 1.44, 0.06, Color(0.20, 0.68, 0.86), 0.06, 0.14)
	_add_part(fnt, "Fountain Pedestal", Vector3(0, 0.495, 0), Vector3.ZERO, STONE_LIGHT, 4, 5, 56, 0.0, 4, 0.02, [], [FOUNTAIN_BASE, 14])
	_add_part(fnt, "Fountain Basin", Vector3(0, 1.24, 0), Vector3.ZERO, STONE_LIGHT, 4, 5, 64, 0.0, 4, 0.02, [], [FOUNTAIN_BOWL, 16])

	# Articulated Bike Rack (West side)
	var br := Node3D.new()
	br.position = Vector3(-5.0, 0, 1.6)
	add_child(br)
	_reserve(-5.0, 1.6, 0.8, 1.8)
	_add_part(br, "Bike Rack Rail", Vector3(0, 0.03, 0), Vector3(0.55, 0.05, 2.8), METAL, 5, 3, 40, 0.01)
	for i in range(4):
		var bz := -1.05 + float(i) * 0.70
		_add_part(br, "Bike Loop L", Vector3(-0.22, 0.38, bz), Vector3.ZERO, METAL_LIGHT, 5, 2, 24, 0.0, 4, 0.02, [0.026, 0.026, 0.72, 8])
		_add_part(br, "Bike Loop R", Vector3(0.22, 0.38, bz), Vector3.ZERO, METAL_LIGHT, 5, 2, 24, 0.0, 4, 0.02, [0.026, 0.026, 0.72, 8])
		_add_part(br, "Bike Loop Top", Vector3(0, 0.74, bz), Vector3(0.50, 0.052, 0.052), METAL_LIGHT, 5, 3, 24, 0.01)

	# Keep front lobby doorway clear & place benches facing inward toward the fountain!
	_reserve_entry_apron(fz, 2.3, 3.0)
	# Fixed bollards + lamp posts
	for bx in [-3.2, -1.6, 1.6, 3.2]:
		_spawn_bollard(self, Vector3(bx, 0, -1.5))
	_spawn_lamp_post(self, Vector3(-5.9, 0, -1.6))
	_spawn_lamp_post(self, Vector3(5.9, 0, -1.6))
	_spawn_urn_planter(self, Vector3(-3.8, 0, -2.5))
	_spawn_urn_planter(self, Vector3(3.8, 0, -2.5))
	_spawn_trash_bin(self, Vector3(-5.9, 0, 5.8), accent_col)
	_spawn_trash_bin(self, Vector3(-5.0, 0, 5.8), Color(0.24, 0.52, 0.34))
	_spawn_bench(self, Vector3(-4.2, 0, 4.2), _yaw_toward(Vector3(-4.2, 0, 4.2), Vector3(0, 0, 1.6)))
	_spawn_bench(self, Vector3(4.2, 0, 4.2), _yaw_toward(Vector3(4.2, 0, 4.2), Vector3(0, 0, 1.6)))

	# Optional decorative pool/spa in large office plazas
	if _pool_mode == "inground" or _pool_mode == "both":
		_spawn_inground_pool(self, Vector3(0, 0, minf(south_z - 5.2, 7.5)))
	elif _pool_mode == "aboveground":
		_spawn_aboveground_pool(self, Vector3(minf(hw - 3.6, 5.2), 0, minf(south_z - 4.0, 6.8)))
	elif _pool_mode == "jacuzzi":
		_spawn_jacuzzi(self, Vector3(minf(hw - 3.0, 4.8), 0, minf(south_z - 3.2, 6.4)))

	_spawn_tiled_floor("Plaza", center_z, fw, fd, Color(0.76, 0.78, 0.80), 1, 1.5)

	# Procedural Cafe Sets with generous walkway clearance (>= 0.85m gap between furniture sets!)
	var num_cafes := maxi(2, int(round(3.0 * _density * _scale * 0.75)))
	for _i in range(num_cafes):
		var spot := _find_open_spot(-hw + 2.4, hw - 2.4, -0.5, south_z - 2.4, 1.35, 0.90, 0.85, 18)
		if bool(spot["ok"]):
			_spawn_cafe_set(self, spot["pos"], accent_col.lightened(0.25), true)

	var extra_planters := int(round(4.0 * _density * _scale * 0.8))
	for _i in range(extra_planters):
		var pspot := _find_open_spot(-hw + 1.5, hw - 1.5, -1.0, south_z - 1.6, 0.65, 0.65, 0.70, 14)
		if bool(pspot["ok"]):
			_spawn_urn_planter(self, pspot["pos"])

	if player_node:
		player_node.position = Vector3(0.0, 0.95, minf(south_z - 2.0, 7.6))
		player_node.rotation.y = 0.0
	_add_boundary_and_horizon(hw, -8.1, south_z, "office_courtyard")


# ─── Theme 2: Enclosed City Service Alley (Cones & Barricades!) ───────────────

func _build_city_alley(player_node: Node3D) -> void:
	var alley_len := 16.0 * _scale
	var alley_w := 9.2
	var half_len := alley_len * 0.5
	var center_z := 1.0
	var north_z := center_z - half_len
	var south_z := center_z + half_len
	_spawn_tiled_floor("Alley Asphalt", center_z, alley_w, alley_len, Color(0.42, 0.43, 0.45), 4, 1.8)
	_spawn_drain_strip(self, Vector3(0, 0.025, center_z), alley_len - 4.0, maxi(6, int(round(alley_len * 0.45))), true)

	# Tall Brick Alley Walls flanking both sides
	for side_i in range(2):
		var sx := -4.4 if side_i == 0 else 4.4
		var face_in := 1.0 if side_i == 0 else -1.0
		_add_part(self, "Alley Brick Wall N", Vector3(sx, 2.1, center_z - half_len * 0.5), Vector3(0.45, 4.2, half_len + 0.2), BRICK if side_i == 0 else BRICK_DARK, 2, 3, 128, 0.02)
		_add_part(self, "Alley Brick Wall S", Vector3(sx, 2.1, center_z + half_len * 0.5), Vector3(0.45, 4.2, half_len + 0.2), BRICK if side_i == 0 else BRICK_DARK, 2, 3, 128, 0.02)
		_add_part(self, "Alley Coping", Vector3(sx, 4.26, center_z), Vector3(0.58, 0.14, alley_len + 0.4), CONCRETE, 4, 3, 96, 0.025)
		_spawn_downspout(self, sx + face_in * 0.25, north_z + 2.4, 4.0)
		_spawn_downspout(self, sx + face_in * 0.25, south_z - 2.4, 4.0)

		# Wall-mounted AC Condenser Units (Lego prefab with hot zones & keep-clear corridor!)
		for az in [-1.8, 3.2]:
			var ac := PREFAB_AC_UNIT.instantiate() as Node3D
			ac.position = Vector3(sx + face_in * 0.22, 1.72, az)
			ac.rotation_degrees.y = 90.0 if face_in > 0.0 else -90.0
			add_child(ac)
			_reserve_prefab(ac)

		# Utility Metal Doors
		var dz := 0.8 if side_i == 0 else -3.6
		_add_part(self, "Utility Door Frame", Vector3(sx + face_in * 0.24, 1.15, dz), Vector3(0.12, 2.28, 1.18), METAL, 5, 3, 40, 0.015)
		_add_part(self, "Utility Door", Vector3(sx + face_in * 0.27, 1.12, dz), Vector3(0.08, 2.12, 0.98), Color(0.32, 0.42, 0.48), 5, 3, 64, 0.015)
		_add_part(self, "Door Handle", Vector3(sx + face_in * 0.34, 1.05, dz + 0.36), Vector3(0.06, 0.06, 0.18), METAL_LIGHT, 5, 3, 24, 0.008)

		# Moody Wall Lanterns
		for lz in [-3.4, 2.6]:
			_add_decor_cyl(self, Vector3(sx + face_in * 0.42, 2.85, lz), 0.12, 0.10, 0.22, Color(1.0, 0.86, 0.56), 0.3, 0.0, Color(1.0, 0.78, 0.42), 1.5)
			_add_omni(self, Vector3(sx + face_in * 0.72, 2.75, lz), Color(1.0, 0.80, 0.48), 1.4, 6.5)

	# Both Alley Ends Enclosed with Brick Walls + Striped Barricades + Safety Cones!
	for ez in [north_z, south_z]:
		_add_part(self, "Alley End Wall", Vector3(0, 1.85, ez), Vector3(9.2, 3.7, 0.48), CONCRETE_DARK, 4, 3, 96, 0.03)
		_add_part(self, "Alley End Coping", Vector3(0, 3.76, ez), Vector3(9.3, 0.14, 0.60), CONCRETE, 4, 3, 64, 0.02)
	_spawn_barricade(self, Vector3(-1.4, 0, north_z + 1.6), 0)
	_spawn_barricade(self, Vector3(1.4, 0, north_z + 1.6), 0)
	_spawn_barricade(self, Vector3(-1.4, 0, south_z - 1.2), 180)
	_spawn_barricade(self, Vector3(1.4, 0, south_z - 1.2), 180)
	for cx in [-3.1, -1.8, -0.5, 0.8, 2.1, 3.2]:
		_spawn_safety_cone(self, Vector3(cx, 0, north_z + 2.95 + _rng.randf_range(-0.12, 0.12)))
	for cx in [-3.0, 0.0, 3.0]:
		_spawn_safety_cone(self, Vector3(cx, 0, south_z - 2.60 + _rng.randf_range(-0.12, 0.12)))

	# Rolling Commercial Dumpster (Articulated!)
	var dump := Node3D.new()
	dump.position = Vector3(-2.6, 0, -1.2)
	_reserve(-2.6, -1.2, 1.2, 1.5)
	add_child(dump)
	_add_part(dump, "Dumpster Body", Vector3(0, 0.82, 0), Vector3(1.38, 1.22, 2.15), Color(0.20, 0.42, 0.28), 5, 3, 96, 0.03)
	_add_part(dump, "Dumpster Rim", Vector3(0, 1.44, 0), Vector3(1.48, 0.10, 2.24), Color(0.16, 0.34, 0.22), 5, 3, 64, 0.015)
	_add_part(dump, "Dumpster Lid L", Vector3(0, 1.52, -0.52), Vector3(1.44, 0.07, 1.04), Color(0.18, 0.19, 0.21), 5, 3, 56, 0.015, 4, 0.02, [], [], false, Vector3(4, 0, 0))
	_add_part(dump, "Dumpster Lid R", Vector3(0, 1.52, 0.52), Vector3(1.44, 0.07, 1.04), Color(0.18, 0.19, 0.21), 5, 3, 56, 0.015, 4, 0.02, [], [], false, Vector3(-4, 0, 0))
	for wx in [-0.56, 0.56]:
		for wz in [-0.82, 0.82]:
			_add_part(dump, "Dumpster Wheel", Vector3(wx, 0.12, wz), Vector3.ZERO, Color(0.16, 0.16, 0.18), 4, 2, 24, 0.0, 4, 0.02, [0.11, 0.11, 0.08, 12], [], false, Vector3(0, 0, 90))

	# Electrical Transformer Box
	_add_part(self, "Transformer Cabinet", Vector3(3.4, 0.72, 1.2), Vector3(0.75, 1.42, 1.15), Color(0.36, 0.44, 0.40), 5, 3, 64, 0.025)
	_reserve(3.4, 1.2, 0.9, 0.9)

	# Keep both utility door aprons clear so barrels/pallets never block alley doors!
	_reserve_rect(-4.2, -0.3, -2.5, 1.9)
	_reserve_rect(2.5, -4.7, 4.2, -2.5)

	# Stacked Wooden Pallets & Metal Drums with walkway clearance (scaled by density!)
	var extra_drums := int(round(5.0 * _density))
	for i in range(extra_drums):
		var dspot := _find_open_spot(-3.1, 3.1, -3.6, 5.2, 0.42, 0.42, 0.55, 16)
		if bool(dspot["ok"]):
			var dp: Vector3 = dspot["pos"]
			var dcols := [Color(0.24, 0.42, 0.66), Color(0.72, 0.26, 0.20), Color(0.78, 0.66, 0.22)]
			var dcol: Color = dcols[i % 3]
			_add_part(self, "Metal Barrel", Vector3(dp.x, 0.45, dp.z), Vector3.ZERO, dcol, 5, 2, 44, 0.0, 4, 0.02, [0.28, 0.28, 0.88, 14])

	var extra_pallets := int(round(3.0 * _density))
	for i in range(extra_pallets):
		var pspot := _find_open_spot(-2.8, 2.8, -3.2, 4.8, 0.72, 0.62, 0.65, 16)
		if bool(pspot["ok"]):
			var pp: Vector3 = pspot["pos"]
			_add_part(self, "Wood Pallet", Vector3(pp.x, 0.09, pp.z), Vector3(1.22, 0.16, 1.02), WOOD, 3, 4, 52, 0.01, 5, 0.04, [], [], false, Vector3(0, _rng.randf_range(-18, 18), 0))
			if i == 0:
				_add_part(self, "Wood Crate", Vector3(pp.x, 0.44, pp.z), Vector3(0.68, 0.54, 0.68), WOOD_DARK, 3, 3, 48, 0.018)

	# Extra safety cones scattered near hazards with clean spacing
	for _i in range(int(round(4.0 * _density))):
		var cspot := _find_open_spot(-2.6, 2.6, -2.8, 5.2, 0.28, 0.28, 0.50, 14)
		if bool(cspot["ok"]):
			_spawn_safety_cone(self, cspot["pos"])

	if player_node:
		player_node.position = Vector3(0.0, 0.95, 5.8)
		player_node.rotation.y = 0.0
	_add_boundary_and_horizon(4.4, north_z, south_z, "city_alley")


# ─── Theme 3: Bistro / Restaurant Exterior ────────────────────────────────────

func _build_restaurant_exterior(player_node: Node3D) -> void:
	var fw := 14.0 * _scale
	var fd := 11.0 * _scale
	var hw := fw * 0.5
	var fz := -3.2
	var south_z := fz + fd
	var center_z := fz + fd * 0.5
	_spawn_tiled_floor("Bistro Tile", center_z, fw, fd, Color(0.80, 0.72, 0.64), 1, 2.0)

	var awning_a := Color(0.68, 0.18, 0.20) if _rng.randf() < 0.5 else Color(0.16, 0.42, 0.28)
	var awning_b := Color(0.95, 0.92, 0.86)

	# Storefront brick base + warm cream upper wall
	_add_part(self, "Store Wainscot L", Vector3(-4.5, 0.50, fz), Vector3(5.0, 1.0, 0.38), BRICK, 2, 3, 72, 0.02)
	_add_part(self, "Store Wainscot R", Vector3(4.5, 0.50, fz), Vector3(5.0, 1.0, 0.38), BRICK, 2, 3, 72, 0.02)
	_add_part(self, "Store Pier FarL", Vector3(-6.4, 1.85, fz), Vector3(1.2, 3.7, 0.42), BRICK, 2, 3, 64, 0.02)
	_add_part(self, "Store Pier MidL", Vector3(-1.55, 1.85, fz), Vector3(0.9, 3.7, 0.42), BRICK, 2, 3, 56, 0.02)
	_add_part(self, "Store Pier MidR", Vector3(1.55, 1.85, fz), Vector3(0.9, 3.7, 0.42), BRICK, 2, 3, 56, 0.02)
	_add_part(self, "Store Pier FarR", Vector3(6.4, 1.85, fz), Vector3(1.2, 3.7, 0.42), BRICK, 2, 3, 64, 0.02)
	var r_wing := maxf(0.0, hw - 7.0)
	if r_wing > 0.1:
		_add_part(self, "Store Wing L", Vector3(-7.0 - r_wing * 0.5, 1.85, fz), Vector3(r_wing + 0.2, 3.7, 0.42), BRICK, 2, 3, 72, 0.02)
		_add_part(self, "Store Wing R", Vector3(7.0 + r_wing * 0.5, 1.85, fz), Vector3(r_wing + 0.2, 3.7, 0.42), BRICK, 2, 3, 72, 0.02)
	_add_part(self, "Store Header", Vector3(0, 3.15, fz), Vector3(fw + 0.4, 1.15, 0.44), STONE_LIGHT, 4, 3, 96, 0.02)

	# Striped Canvas Awning across the storefront!
	for i in range(10):
		var ax := -5.85 + float(i) * 1.30
		var acol := awning_a if (i % 2 == 0) else awning_b
		_add_part(self, "Awning Stripe", Vector3(ax, 2.75, fz + 0.90), Vector3(1.28, 0.08, 1.65), acol, 0, 3, 40, 0.015, 4, 0.02, [], [], false, Vector3(24, 0, 0))
	for sx in [-5.8, -2.0, 2.0, 5.8]:
		_add_part(self, "Awning Bracket", Vector3(sx, 2.52, fz + 0.72), Vector3(0.06, 0.06, 1.35), METAL, 5, 3, 24, 0.008)

	_spawn_downspout(self, -6.7, fz + 0.25, 3.55)
	_spawn_downspout(self, 6.7, fz + 0.25, 3.55)
	_spawn_drain_strip(self, Vector3(0, 0.025, fz + 1.15), 6.0, 4, false)

	# Grimy Storefront Windows & Wide Walkable Bistro Doorway
	_add_part(self, "Bistro Window L", Vector3(-3.9, 1.78, fz + 0.06), Vector3(3.6, 1.56, 0.02), GLASS_CLEAN, 0, 1, 96, 0.0, 4, 0.02, [], [], true)
	_add_part(self, "Bistro Window R", Vector3(3.9, 1.78, fz + 0.06), Vector3(3.6, 1.56, 0.02), GLASS_CLEAN, 0, 1, 96, 0.0, 4, 0.02, [], [], true)
	_add_part(self, "Bistro Door Trim L", Vector3(-1.05, 1.25, fz + 0.12), Vector3(0.10, 2.42, 0.14), WOOD_DARK, 3, 3, 32, 0.01)
	_add_part(self, "Bistro Door Trim R", Vector3(1.05, 1.25, fz + 0.12), Vector3(0.10, 2.42, 0.14), WOOD_DARK, 3, 3, 32, 0.01)

	# Walkable Warm Cozy Bistro Interior with Filthy Color-Changing Carpets!
	var bi := Node3D.new()
	bi.name = "BistroInterior"
	add_child(bi)
	_add_decor_box(bi, Vector3(0, 0.015, -5.4), Vector3(13.2, 0.03, 4.4), Color(0.46, 0.28, 0.16), 0.45)
	_add_decor_box(bi, Vector3(0, 1.85, -7.5), Vector3(13.2, 3.7, 0.2), Color(0.84, 0.72, 0.56), 0.88, 0.0, Color.BLACK, 0.0, true)
	_add_decor_box(bi, Vector3(-6.5, 1.85, -5.4), Vector3(0.2, 3.7, 4.4), Color(0.82, 0.70, 0.54), 0.88, 0.0, Color.BLACK, 0.0, true)
	_add_decor_box(bi, Vector3(6.5, 1.85, -5.4), Vector3(0.2, 3.7, 4.4), Color(0.82, 0.70, 0.54), 0.88, 0.0, Color.BLACK, 0.0, true)
	_add_decor_box(bi, Vector3(0, 3.55, -5.4), Vector3(13.2, 0.2, 4.4), Color(0.32, 0.24, 0.18), 0.9)
	# Filthy carpets inside the Bistro that wash clean to rich burgundy wine & warm terracotta!
	_add_part(bi, "Bistro Entry Carpet", Vector3(0, 0.04, -4.4), Vector3(2.2, 0.03, 2.4), Color(0.58, 0.14, 0.20), 12, 1, 96)
	_add_part(bi, "Bistro Dining Carpet L", Vector3(-3.4, 0.04, -5.3), Vector3(3.2, 0.03, 2.4), Color(0.66, 0.22, 0.18), 12, 1, 96)
	_add_part(bi, "Bistro Dining Carpet R", Vector3(3.4, 0.04, -5.3), Vector3(3.2, 0.03, 2.4), Color(0.66, 0.22, 0.18), 12, 1, 96)
	_add_part(self, "Bistro Welcome Mat", Vector3(0, 0.035, fz + 0.55), Vector3(1.9, 0.025, 0.85), Color(0.36, 0.22, 0.14), 12, 1, 64)
	# Counter & glowing hanging Edison pendants
	_add_decor_box(bi, Vector3(0, 0.55, -6.5), Vector3(4.6, 1.05, 0.82), Color(0.38, 0.22, 0.14), 0.45)
	_add_decor_box(bi, Vector3(0, 2.0, -7.35), Vector3(3.4, 1.15, 0.06), Color(0.14, 0.17, 0.16), 0.9)
	for lx in [-3.8, -1.6, 1.6, 3.8]:
		_add_decor_cyl(bi, Vector3(lx, 2.55, -5.2), 0.08, 0.18, 0.20, Color(1.0, 0.88, 0.62), 0.3, 0.0, Color(1.0, 0.80, 0.46), 1.6)
		_add_decor_cyl(bi, Vector3(lx, 0.72, -5.4), 0.42, 0.42, 0.06, Color(0.95, 0.92, 0.86), 0.8)
		_add_decor_cyl(bi, Vector3(lx, 0.36, -5.4), 0.04, 0.06, 0.70, METAL, 0.4, 0.7)
	_add_omni(bi, Vector3(-2.6, 2.4, -5.2), Color(1.0, 0.82, 0.52), 2.5, 9.0)
	_add_omni(bi, Vector3(2.6, 2.4, -5.2), Color(1.0, 0.82, 0.52), 2.5, 9.0)

	# Enclosed Patio Side Walls & Wrought-Iron Railing
	for sx in [-hw, hw]:
		_add_part(self, "Patio Brick Wall", Vector3(sx, 1.25, center_z), Vector3(0.42, 2.5, fd + 0.8), BRICK, 2, 3, 112, 0.025)
		_add_part(self, "Wall Coping", Vector3(sx, 2.56, center_z), Vector3(0.54, 0.12, fd + 0.9), STONE_LIGHT, 4, 3, 80, 0.02)
	_add_part(self, "South Patio Wall", Vector3(0, 0.65, south_z), Vector3(fw + 0.8, 1.3, 0.38), BRICK, 2, 3, 112, 0.025)
	_add_part(self, "South Wall Coping", Vector3(0, 1.36, south_z), Vector3(fw + 0.9, 0.12, 0.50), STONE_LIGHT, 4, 3, 96, 0.02)

	# Chalkboard A-Frame Menu Sign & Host Podium
	var aframe := Node3D.new()
	aframe.position = Vector3(-1.85, 0, -0.4)
	aframe.rotation_degrees.y = 18
	_reserve(-1.85, -0.4, 0.6, 0.6)
	add_child(aframe)
	_add_part(aframe, "Menu Board Front", Vector3(0, 0.56, 0.16), Vector3(0.68, 1.05, 0.05), Color(0.16, 0.18, 0.18), 4, 3, 48, 0.01, 4, 0.02, [], [], false, Vector3(-14, 0, 0))
	_add_part(aframe, "Menu Board Back", Vector3(0, 0.56, -0.16), Vector3(0.68, 1.05, 0.05), WOOD_DARK, 3, 3, 40, 0.01, 4, 0.02, [], [], false, Vector3(14, 0, 0))

	# Patio Mushroom Heaters
	for hx in [-4.8, 4.8]:
		var ht := Node3D.new()
		ht.position = Vector3(hx, 0, 0.2)
		_reserve(hx, 0.2, 0.65, 0.65)
		add_child(ht)
		_add_part(ht, "Heater Tank Base", Vector3(0, 0.42, 0), Vector3.ZERO, METAL_LIGHT, 5, 2, 40, 0.0, 4, 0.02, [0.22, 0.26, 0.82, 14])
		_add_part(ht, "Heater Pole", Vector3(0, 1.38, 0), Vector3.ZERO, METAL_LIGHT, 5, 2, 32, 0.0, 4, 0.02, [0.04, 0.04, 1.15, 10])
		_add_part(ht, "Heater Reflector", Vector3(0, 2.02, 0), Vector3.ZERO, METAL_LIGHT, 5, 5, 48, 0.0, 4, 0.02, [], [HEATER_DOME, 14])

	# Keep bistro doorway clear & frame entrance cleanly with planters!
	_reserve_entry_apron(fz, 2.0, 2.4)
	_spawn_urn_planter(self, Vector3(-2.45, 0, -2.0))
	_spawn_urn_planter(self, Vector3(2.45, 0, -2.0))
	_spawn_trash_bin(self, Vector3(5.6, 0, 5.8), awning_a)
	_spawn_lamp_post(self, Vector3(-5.8, 0, 5.6))
	_spawn_lamp_post(self, Vector3(5.8, 0, -1.2))

	# Density-scaled Bistro Sets
	var spots := [Vector3(-3.8, 0, 2.4), Vector3(0.0, 0, 2.8), Vector3(3.8, 0, 2.4), Vector3(-2.8, 0, 5.8), Vector3(2.8, 0, 5.8)]
	var count := clampi(int(round(3.5 * _density)), 2, spots.size())
	for i in range(count):
		var sp: Vector3 = spots[i] + Vector3(_rng.randf_range(-0.20, 0.20), 0, _rng.randf_range(-0.20, 0.20))
		if _reserve(sp.x, sp.z, 1.30, 0.85, 0.55):
			_spawn_cafe_set(self, sp, awning_a if (i % 2 == 0) else awning_b, true)

	if player_node:
		player_node.position = Vector3(0.0, 0.95, 5.9)
		player_node.rotation.y = 0.0
	_add_boundary_and_horizon(hw, fz - 4.0, south_z, "restaurant_exterior")


# ─── Theme 4: Procedural Backyard Estate (with Pools & Jacuzzis!) ─────────────

func _build_procedural_backyard(player_node: Node3D) -> void:
	var fw := 14.0 * _scale
	var fd := 11.0 * _scale
	var hw := fw * 0.5
	var south_z := -3.0 + fd
	var center_z := -3.0 + fd * 0.5

	var siding := Color(0.76, 0.84, 0.88).lerp(Color(0.88, 0.84, 0.74), _rng.randf())
	_add_part(self, "House Wall L", Vector3(-4.7, 1.65, -3.0), Vector3(4.6, 3.3, 0.30), siding, 7, 1, 80)
	_add_part(self, "House Wall R", Vector3(4.7, 1.65, -3.0), Vector3(4.6, 3.3, 0.30), siding, 7, 1, 80)
	_add_part(self, "House Wing L", Vector3(-hw + (hw - 7.0) * 0.5, 1.65, -3.0), Vector3(maxf(0.4, hw - 7.0), 3.3, 0.30), siding, 7, 1, 72)
	_add_part(self, "House Wing R", Vector3(hw - (hw - 7.0) * 0.5, 1.65, -3.0), Vector3(maxf(0.4, hw - 7.0), 3.3, 0.30), siding, 7, 1, 72)
	_add_part(self, "House Header", Vector3(0, 2.82, -3.0), Vector3(4.8, 0.96, 0.30), siding, 7, 1, 72)
	var eave := PREFAB_ROOF_EAVE.instantiate() as Node3D
	eave.name = "RoofEave"
	eave.position = Vector3(0, 0, -2.18)
	eave.scale = Vector3(maxf(0.5, (fw - 0.56) / 6.0), 1.0, 1.0)
	add_child(eave)
	# Connect RoofEave physically to real house roof architecture with clean non-overlapping clearances
	# (zero Z-fighting with HouseInterior ceiling y=3.20..3.40, FasciaBoard y=3.12..3.32 z=-2.22..-2.14, and GutterTrough y=3.00..3.12 z=-2.18..-2.04)
	_add_decor_box(self, Vector3(0, 3.20, -2.54), Vector3(fw + 0.08, 0.08, 0.62), Color(0.90, 0.89, 0.85), 0.85)
	_add_decor_box(self, Vector3(0, 3.52, -4.60), Vector3(fw + 0.30, 0.22, 4.92), Color(0.28, 0.30, 0.34), 0.92)
	_add_decor_box(self, Vector3(0, 3.96, -5.00), Vector3(fw - 0.10, 0.66, 3.70), Color(0.26, 0.28, 0.32), 0.94)
	_add_part(self, "Glass Door L", Vector3(-2.05, 1.18, -2.93), Vector3(1.15, 2.3, 0.02), GLASS_CLEAN, 0, 1, 96, 0.0, 4, 0.02, [], [], true)
	_add_part(self, "Glass Door R", Vector3(2.05, 1.18, -2.93), Vector3(1.15, 2.3, 0.02), GLASS_CLEAN, 0, 1, 96, 0.0, 4, 0.02, [], [], true)
	_spawn_downspout(self, -6.5, -2.75, 3.2)
	_spawn_downspout(self, 6.5, -2.75, 3.2)
	_spawn_drain_strip(self, Vector3(0, 0.025, south_z - 1.15), 6.0, 4, false)

	var hi := Node3D.new()
	hi.name = "HouseInterior"
	add_child(hi)
	_add_decor_box(hi, Vector3(0, 0.015, -5.0), Vector3(12, 0.03, 4.0), Color(0.56, 0.36, 0.22), 0.45)
	_add_decor_box(hi, Vector3(0, 1.7, -7.0), Vector3(12, 3.4, 0.2), Color(0.92, 0.88, 0.78), 0.9, 0.0, Color.BLACK, 0.0, true)
	_add_decor_box(hi, Vector3(-5.9, 1.7, -5.0), Vector3(0.2, 3.4, 4.0), Color(0.90, 0.86, 0.76), 0.9, 0.0, Color.BLACK, 0.0, true)
	_add_decor_box(hi, Vector3(5.9, 1.7, -5.0), Vector3(0.2, 3.4, 4.0), Color(0.90, 0.86, 0.76), 0.9, 0.0, Color.BLACK, 0.0, true)
	_add_decor_box(hi, Vector3(0, 3.3, -5.0), Vector3(12, 0.2, 4.0), Color(0.96, 0.95, 0.92), 0.9)
	# Filthy Living Room Carpet & Entry Rug that transform from muddy grime to bright teal/sage!
	_add_part(hi, "Living Room Carpet", Vector3(0, 0.04, -4.6), Vector3(4.2, 0.03, 2.5), Color(0.18, 0.56, 0.54), 12, 1, 112)
	_add_part(self, "Patio Entry Rug", Vector3(0, 0.035, -2.4), Vector3(2.2, 0.025, 0.9), Color(0.72, 0.44, 0.24), 12, 1, 64)
	_add_decor_box(hi, Vector3(0, 0.48, -6.2), Vector3(2.8, 0.72, 0.9), Color(0.30, 0.48, 0.56), 0.88)
	_add_omni(hi, Vector3(0, 2.5, -4.8), Color(1.0, 0.84, 0.56), 2.5, 8.5)

	# Modular seamless perimeter walls: corner posts cap all 4 intersections & bays tuck cleanly inside!
	for sx in [-hw, hw]:
		var cp_s := PREFAB_CORNER_POST.instantiate() as Node3D
		cp_s.name = "CornerPost" + ("W" if sx < 0 else "E")
		cp_s.position = Vector3(sx, 0, south_z)
		add_child(cp_s)
		var cp_n := PREFAB_CORNER_POST.instantiate() as Node3D
		cp_n.name = "CornerPostN" + ("W" if sx < 0 else "E")
		cp_n.position = Vector3(sx, 0, -3.0)
		add_child(cp_n)
		var wbay := PREFAB_WALL_BAY.instantiate() as Node3D
		wbay.name = "EstateWallBay" + ("W" if sx < 0 else "E")
		wbay.position = Vector3(sx, 0, center_z)
		wbay.rotation_degrees.y = 90.0 if sx < 0 else -90.0
		wbay.scale = Vector3(maxf(0.5, (fd + 0.30) / 4.0), 1.0, 1.0)
		add_child(wbay)
	var sbay := PREFAB_WALL_BAY.instantiate() as Node3D
	sbay.name = "SouthEstateWallBay"
	sbay.position = Vector3(0, 0, south_z)
	sbay.rotation_degrees.y = 180.0
	sbay.scale = Vector3(maxf(0.5, (fw + 0.24) / 4.0), 1.0, 1.0)
	add_child(sbay)

	# Keep patio doors clear & place pool/spa first so seating sets face the focal point cleanly!
	_reserve_entry_apron(-3.0, 2.4, 2.8)
	var pm := _pool_mode
	if pm == "auto":
		var choices := ["inground", "aboveground", "jacuzzi", "both"]
		pm = choices[_rng.randi_range(0, choices.size() - 1)]

	var focal := Vector3(0, 0, center_z - 0.5)
	if pm == "inground":
		focal = Vector3(0, 0, minf(center_z - 0.5, 3.6))
		_spawn_inground_pool(self, focal)
	elif pm == "aboveground":
		focal = Vector3(0, 0, minf(center_z - 0.5, 3.4))
		_spawn_aboveground_pool(self, focal)
	elif pm == "jacuzzi":
		focal = Vector3(0, 0, minf(center_z - 0.8, 2.8))
		_spawn_jacuzzi(self, focal)
	elif pm == "both":
		focal = Vector3(-1.4, 0, minf(center_z - 0.5, 4.2))
		_spawn_inground_pool(self, focal)
		_spawn_jacuzzi(self, Vector3(minf(hw - 3.2, 6.2), 0, 1.8))

	_spawn_tiled_floor("Estate", center_z, fw, fd, Color(0.80, 0.76, 0.70), 1, 1.8)

	_spawn_urn_planter(self, Vector3(-3.6, 0, -1.6))
	_spawn_urn_planter(self, Vector3(3.6, 0, -1.6))

	# Common-sense associated backyard sets with generous walkway clearance (>= 0.85m!)
	var props_count := clampi(int(round(6.0 * _density * _scale * 0.8)), 3, 12)
	for i in range(props_count):
		match i % 3:
			0:
				var cspot := _find_open_spot(-hw + 2.4, hw - 2.4, -0.2, south_z - 2.4, 1.35, 0.90, 0.90, 18)
				if bool(cspot["ok"]):
					_spawn_cafe_set(self, cspot["pos"], Color(0.86, 0.78, 0.62), true)
			1:
				var bspot := _find_open_spot(-hw + 2.2, hw - 2.6, 0.0, south_z - 2.2, 1.55, 0.75, 0.85, 18)
				if bool(bspot["ok"]):
					var bp: Vector3 = bspot["pos"]
					_spawn_bench_with_bin(self, bp, _yaw_toward(bp, focal), METAL)
			2:
				var pspot := _find_open_spot(-hw + 1.6, hw - 1.6, -0.6, south_z - 1.8, 0.65, 0.65, 0.75, 14)
				if bool(pspot["ok"]):
					_spawn_urn_planter(self, pspot["pos"])

	if player_node:
		var safe_z := maxf(focal.z + 7.2, 10.8) if pm != "none" else 9.2
		player_node.position = Vector3(0.0, 0.95, minf(south_z - 2.2, safe_z))
		player_node.rotation.y = 0.0
	_add_boundary_and_horizon(hw, -6.9, south_z, "backyard")
