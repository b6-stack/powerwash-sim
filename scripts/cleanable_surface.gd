class_name CleanableSurface
extends MeshInstance3D

## A 3D surface that starts covered in dirt and can be washed clean by spraying.
## Works with PlaneMesh, BoxMesh (auto-converted to non-overlapping UV atlas), or ArrayMesh.

signal progress_changed(surface_name: String, ratio: float)
signal completed(surface_name: String)

@export var surface_title: String = "Surface"
@export var mask_resolution: int = 128
@export var clean_color: Color = Color(0.85, 0.87, 0.90)
@export var dirt_color: Color = Color(0.24, 0.20, 0.14)
@export var grime_accent: Color = Color(0.14, 0.17, 0.10)
@export var uv_scale: float = 1.0
const STYLE_TEX_MAP := {
	1: ["res://textures/tile_albedo.png", "res://textures/tile_normal.png"],
	2: ["res://textures/brick_albedo.png", "res://textures/brick_normal.png"],
	3: ["res://textures/wood_albedo.png", "res://textures/wood_normal.png"],
	4: ["res://textures/stone_albedo.png", "res://textures/stone_normal.png"],
	7: ["res://textures/siding_albedo.png", "res://textures/siding_normal.png"],
	10: ["res://textures/shingles_albedo.png", "res://textures/shingles_normal.png"],
	11: ["res://textures/pool_tile_albedo.png", "res://textures/pool_tile_normal.png"],
}

const STYLE_GRIME_PALETTE := {
	# [dirt_color, grime_accent] tailored to each physical material type!
	1: [Color(0.28, 0.24, 0.18), Color(0.15, 0.14, 0.11)], # Tile: earthy tracked mud + dark grout soot
	2: [Color(0.18, 0.16, 0.15), Color(0.14, 0.23, 0.11)], # Brick: charcoal soot + creeping wall moss
	3: [Color(0.26, 0.25, 0.21), Color(0.13, 0.22, 0.11)], # Wood: weathered mildew + green algae
	4: [Color(0.20, 0.19, 0.17), Color(0.16, 0.20, 0.13)], # Stone/Concrete: oil-stained urban grime + lichen
	5: [Color(0.34, 0.18, 0.10), Color(0.16, 0.14, 0.13)], # Metal: rust oxidation + dark oil grime
	6: [Color(0.32, 0.29, 0.22), Color(0.20, 0.18, 0.13)], # Foliage: road dust & dry pollen film
	7: [Color(0.27, 0.25, 0.20), Color(0.16, 0.24, 0.14)], # Siding: rainwater streaks + pale green mildew
	8: [Color(0.14, 0.12, 0.11), Color(0.30, 0.16, 0.09)], # Grate: dark grease sludge + rust crust
	9: [Color(0.22, 0.16, 0.10), Color(0.14, 0.11, 0.07)], # Soil: caked dry mud crust
	10: [Color(0.15, 0.14, 0.13), Color(0.14, 0.24, 0.10)], # Shingles: black roof algae + moss
	11: [Color(0.46, 0.48, 0.44), Color(0.12, 0.30, 0.18)], # PoolTile: chalky calcium scale + pool algae
	12: [Color(0.28, 0.22, 0.15), Color(0.16, 0.13, 0.09)], # Carpet: matted mud & stain patches
}

static var _tex_cache: Dictionary = {}

@export_enum("Plain", "Tile", "Brick", "Wood", "Stone", "Metal", "Foliage", "Siding", "Grate", "Soil", "Shingles", "PoolTile", "Carpet") var surface_style: int = 0
@export var is_glass: bool = false
@export_enum("Auto", "Box", "Cylinder", "BevelBox", "Slats", "Lathe") var mesh_shape: int = 0
@export var box_size: Vector3 = Vector3.ZERO ## Used by Box, BevelBox, and Slats.
@export var bevel_size: float = 0.03 ## Edge chamfer size for BevelBox.
@export var cyl_top_radius: float = 0.25
@export var cyl_bottom_radius: float = 0.25
@export var cyl_height: float = 1.0
@export var cyl_segments: int = 16
@export var slat_count: int = 5
@export var slat_gap: float = 0.025
@export var lathe_profile: PackedVector2Array = PackedVector2Array() ## (radius, y) pairs from bottom to top.
enum BotRole {
	AUTO = 0,
	FLOOR = 1,
	WALL = 2,
	THIN_HORIZ_STRIP = 3,
	PROP_360 = 4,
	TWO_SIDED_LOW_TRIM = 5,
	DECOR_ONLY = 6,
}

@export var completion_threshold: float = 0.94
@export var initial_thickness: float = 0.0 ## Extra grime thickness (0..1) for tougher sludge levels.
@export_range(0.0, 1.0) var grime_toughness: float = 0.0 ## 0 = light dust, >=0.55 = stubborn (needs narrow jet + close range or Soap Foam!).
@export_enum("Auto", "Floor", "Wall", "ThinHorizStrip", "Prop360", "TwoSidedLowTrim", "DecorOnly") var bot_role: int = BotRole.AUTO

const STYLE_TOUGHNESS := {
	0: 0.05, # Plain
	1: 0.12, # Tile (easy wide sweep)
	2: 0.38, # Brick (moderate soot/moss)
	3: 0.32, # Wood (weathered mildew)
	4: 0.35, # Stone/Concrete
	5: 0.68, # Metal (stubborn rust & oil -> narrow jet + close range or Soap Foam!)
	6: 0.08, # Foliage (loose dust -> Bucket drench specialty!)
	7: 0.12, # Siding
	8: 0.80, # Grate (caked grease/rust -> pinpoint/narrow + close or Soap Foam!)
	9: 0.05, # Soil (loose mud -> Bucket drench specialty!)
	10: 0.42, # Shingles (roof algae)
	11: 0.72, # PoolTile (baked calcium scale & algae -> narrow jet + close or Soap Foam!)
	12: 0.35, # Carpet (deep stains -> Soap Foam shines!)
}
@export var category_tags: PackedStringArray = PackedStringArray()

var is_completed: bool = false
var _mask_image: Image
var _mask_texture: ImageTexture
var _shader_mat: ShaderMaterial
var _vision_mat: ShaderMaterial
var _mdt: MeshDataTool
var _tri_count: int = 0
var _dirty_tex: bool = false
var _cleaned_count: int = 0
var _total_pixels: int = 0
var _total_reachable: int = 0
var _reach_baked: bool = false
var _flash_timer: float = 0.0
var _world_span: float = 2.0 ## Approximate meters per full UV tile for consistent world-space spray size.
var _vision_mode: int = 0
var _has_wet_pixels: bool = false
var _evap_accum: float = 0.0
var _wet_coords: Dictionary = {} # PackedInt32 / int key (y*res+x) -> true for ultra-fast O(wet) evaporation!
# Cached per-triangle UV bounding boxes + centroids + normals (built once in _setup_mesh for zero-alloc mobile/bot lookups!)
var _tri_u_min: PackedFloat32Array = PackedFloat32Array()
var _tri_u_max: PackedFloat32Array = PackedFloat32Array()
var _tri_v_min: PackedFloat32Array = PackedFloat32Array()
var _tri_v_max: PackedFloat32Array = PackedFloat32Array()
var _tri_local_ctr: PackedVector3Array = PackedVector3Array()
var _tri_local_n: PackedVector3Array = PackedVector3Array()
var _tri_uv0: PackedVector2Array = PackedVector2Array()
var _tri_uv1: PackedVector2Array = PackedVector2Array()
var _tri_uv2: PackedVector2Array = PackedVector2Array()
var _tri_inv_d: PackedFloat32Array = PackedFloat32Array()
# Cached world-space bounds (invalidated only if transform changes — kills 243/s calls in spray loop!)
var _cached_bounds_xform: Transform3D = Transform3D()
var _cached_bounds_info: Dictionary = {}
var _bounds_cached: bool = false
var _floor_sweep_locked: bool = false
var _floor_sweep_high_z: bool = true
var _wall_sweep_locked: bool = false
var _wall_sweep_vertical: bool = false
var _wall_sweep_from_high: bool = false


func set_vision_mode(mode: int) -> void:
	_vision_mode = mode
	if mode <= 0:
		if _shader_mat:
			material_override = _shader_mat
		return
	if _vision_mat == null:
		_vision_mat = ShaderMaterial.new()
		_vision_mat.shader = preload("res://shaders/cleanable_vision.gdshader")
		_vision_mat.set_shader_parameter("mask_tex", _mask_texture)
		_vision_mat.set_shader_parameter("is_glass", 1.0 if is_glass else 0.0)
	_vision_mat.set_shader_parameter("vision_mode", float(mode))
	_vision_mat.set_shader_parameter("is_completed", 1.0 if is_completed else 0.0)
	if has_node("/root/GameState"):
		var pal: Dictionary = get_node("/root/GameState").get_vision_palette()
		_vision_mat.set_shader_parameter("grime_low", pal["grime_low"])
		_vision_mat.set_shader_parameter("grime_high", pal["grime_high"])
		_vision_mat.set_shader_parameter("wire_col", pal["wire"])
	material_override = _vision_mat


func _ready() -> void:
	add_to_group("cleanable")
	_setup_mesh()
	_setup_mask_and_material()
	_ensure_collision()
	if not is_glass:
		# Defer 1 frame so sibling colliders are in the physics world before occlusion probing!
		call_deferred("_bake_reachability_deferred")


func _process(delta: float) -> void:
	# Realistic damp-to-evaporation decay (only touches wet pixels -> ultra fast on mobile!)
	if _has_wet_pixels:
		_evap_accum += delta
		if _evap_accum >= 0.28:
			var step_dt := _evap_accum
			_evap_accum = 0.0
			_evaporate_wetness(step_dt)

	if _dirty_tex:
		_mask_texture.update(_mask_image)
		_dirty_tex = false
		var ratio := get_clean_ratio()
		progress_changed.emit(surface_title, ratio)
		if ratio >= completion_threshold and not is_completed:
			_complete_surface()

	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta * 2.5)
		_shader_mat.set_shader_parameter("flash_amount", _flash_timer)


func _evaporate_wetness(dt: float) -> void:
	if _mask_image == null or _wet_coords.is_empty():
		_has_wet_pixels = false
		return
	var evap_rate := 0.036 if surface_style == 12 else 0.072 # Carpet dries slower than hard surfaces!
	var drop := evap_rate * dt
	var res := mask_resolution
	var to_remove := []
	var changed := false
	for key in _wet_coords.keys():
		var k := int(key)
		var x := k % res
		var y := k / res
		var px := _mask_image.get_pixel(x, y)
		var nw := maxf(0.0, px.a - drop)
		if nw != px.a:
			_mask_image.set_pixel(x, y, Color(px.r, px.g, px.b, nw))
			changed = true
		if nw <= 0.008:
			to_remove.append(key)
	for key in to_remove:
		_wet_coords.erase(key)
	if _wet_coords.is_empty():
		_has_wet_pixels = false
	if changed:
		_dirty_tex = true


func _setup_mesh() -> void:
	var arr_mesh: ArrayMesh
	if is_glass and box_size != Vector3.ZERO:
		arr_mesh = _build_glass_pane_mesh(box_size)
		mesh = arr_mesh
	elif mesh_shape == 2:
		arr_mesh = _build_cylinder_mesh(cyl_top_radius, cyl_bottom_radius, cyl_height, cyl_segments)
		mesh = arr_mesh
	elif mesh_shape == 3 and box_size != Vector3.ZERO:
		arr_mesh = _build_bevel_box_mesh(box_size, bevel_size)
		mesh = arr_mesh
	elif mesh_shape == 4 and box_size != Vector3.ZERO:
		arr_mesh = _build_slats_mesh(box_size, slat_count, slat_gap)
		mesh = arr_mesh
	elif mesh_shape == 5 and lathe_profile.size() >= 2:
		arr_mesh = _build_lathe_mesh(lathe_profile, cyl_segments)
		mesh = arr_mesh
	elif box_size != Vector3.ZERO:
		arr_mesh = _build_atlas_box_mesh(box_size)
		mesh = arr_mesh
	elif mesh is ArrayMesh:
		arr_mesh = mesh
	elif mesh != null:
		arr_mesh = ArrayMesh.new()
		arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.get_mesh_arrays())
		mesh = arr_mesh

	if arr_mesh != null and arr_mesh.get_surface_count() > 0:
		_mdt = MeshDataTool.new()
		_mdt.create_from_surface(arr_mesh, 0)
		_tri_count = _mdt.get_face_count()
		_cache_triangle_metadata()
		# Ensure giant walls/floors stay crisp without bloated mobile CPU/GPU masks (256 cap = 2.25x faster!)
		var aabb := arr_mesh.get_aabb()
		var max_dim := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
		if max_dim >= 12.0:
			mask_resolution = mini(maxi(mask_resolution, 256), 256)
		elif max_dim >= 5.0:
			mask_resolution = maxi(mask_resolution, 192)
		# Area-scaled completion threshold: eliminates tedious final-pixel hunting on tiny brackets/handles/legs
		# AND keeps perimeter fences, walls, copings & corner post caps forgiving so outer corner faces never stall!
		if not is_glass and completion_threshold >= 0.93:
			var s_a := aabb.size
			var approx_area := 2.0 * (s_a.x * s_a.y + s_a.y * s_a.z + s_a.x * s_a.z)
			if approx_area < 0.18:
				completion_threshold = 0.89
			elif approx_area < 1.35:
				completion_threshold = 0.92
		var tl_ct := surface_title.to_lower()
		if tl_ct.find("post cap") >= 0 or tl_ct.find("corner post") >= 0:
			completion_threshold = minf(completion_threshold, 0.65)
		elif tl_ct.find("downspout") >= 0 or tl_ct.find("roof eave") >= 0:
			completion_threshold = minf(completion_threshold, 0.82)
		elif tl_ct.find("wall coping") >= 0 or tl_ct.find("wall bay") >= 0 or tl_ct.find("south wall") >= 0 or tl_ct.find("courtyard wall") >= 0 or tl_ct.find("patio brick wall") >= 0 or tl_ct.find("south patio wall") >= 0 or tl_ct.find("fence") >= 0 or tl_ct.find("alley end") >= 0 or tl_ct.find("alley brick wall") >= 0 or tl_ct.find("alley coping") >= 0:
			completion_threshold = minf(completion_threshold, 0.78)
		if mesh_shape == 0 and box_size == Vector3.ZERO:
			_world_span = maxf(1.0, max_dim)
		elif is_glass:
			_world_span = maxf(0.8, max_dim)
		else:
			_world_span = maxf(1.0, max_dim * 2.4)


func _cache_triangle_metadata() -> void:
	_tri_u_min.resize(_tri_count)
	_tri_u_max.resize(_tri_count)
	_tri_v_min.resize(_tri_count)
	_tri_v_max.resize(_tri_count)
	_tri_local_ctr.resize(_tri_count)
	_tri_local_n.resize(_tri_count)
	_tri_uv0.resize(_tri_count)
	_tri_uv1.resize(_tri_count)
	_tri_uv2.resize(_tri_count)
	_tri_inv_d.resize(_tri_count)
	for f in range(_tri_count):
		var i0 := _mdt.get_face_vertex(f, 0)
		var i1 := _mdt.get_face_vertex(f, 1)
		var i2 := _mdt.get_face_vertex(f, 2)
		var u0 := _mdt.get_vertex_uv(i0)
		var u1 := _mdt.get_vertex_uv(i1)
		var u2 := _mdt.get_vertex_uv(i2)
		_tri_uv0[f] = u0
		_tri_uv1[f] = u1
		_tri_uv2[f] = u2
		_tri_u_min[f] = minf(u0.x, minf(u1.x, u2.x)) - 0.008
		_tri_u_max[f] = maxf(u0.x, maxf(u1.x, u2.x)) + 0.008
		_tri_v_min[f] = minf(u0.y, minf(u1.y, u2.y)) - 0.008
		_tri_v_max[f] = maxf(u0.y, maxf(u1.y, u2.y)) + 0.008
		_tri_local_ctr[f] = (_mdt.get_vertex(i0) + _mdt.get_vertex(i1) + _mdt.get_vertex(i2)) / 3.0
		_tri_local_n[f] = _mdt.get_face_normal(f)
		var denom := (u1.y - u2.y) * (u0.x - u2.x) + (u2.x - u1.x) * (u0.y - u2.y)
		_tri_inv_d[f] = (1.0 / denom) if absf(denom) >= 1e-6 else 0.0


func _setup_mask_and_material() -> void:
	# Auto-assign realistic material grime toughness when not explicitly overridden
	if not is_glass and grime_toughness <= 0.001 and STYLE_TOUGHNESS.has(surface_style):
		grime_toughness = float(STYLE_TOUGHNESS[surface_style])
	# R = clean mask (0 dirty, 1 clean), G = thickened sloshed sludge, B = soap foam, A = wetness (0 dry, 1 wet)
	_mask_image = Image.create(mask_resolution, mask_resolution, false, Image.FORMAT_RGBA8)
	var init_g := clampf(initial_thickness, 0.0, 1.0)
	_mask_image.fill(Color(0.0, init_g, 0.0, 0.0))
	_wet_coords.clear()
	_has_wet_pixels = false
	_mask_texture = ImageTexture.create_from_image(_mask_image)
	_total_pixels = mask_resolution * mask_resolution
	_total_reachable = _total_pixels

	var eff_dirt := dirt_color
	var eff_grime := grime_accent
	if not is_glass and STYLE_GRIME_PALETTE.has(surface_style):
		# Apply material-specific grime palette automatically when using standard brown dirt defaults
		var is_default_dirt := (absf(dirt_color.r - 0.24) <= 0.03 and absf(dirt_color.g - 0.20) <= 0.03 and absf(dirt_color.b - 0.14) <= 0.03)
		if is_default_dirt:
			var pal_g: Array = STYLE_GRIME_PALETTE[surface_style]
			eff_dirt = pal_g[0]
			eff_grime = pal_g[1]
	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = preload("res://shaders/cleanable_glass.gdshader") if is_glass else preload("res://shaders/cleanable_surface.gdshader")
	_shader_mat.set_shader_parameter("mask_tex", _mask_texture)
	_shader_mat.set_shader_parameter("clean_color", clean_color)
	_shader_mat.set_shader_parameter("dirt_color", eff_dirt)
	_shader_mat.set_shader_parameter("grime_accent", eff_grime)
	_shader_mat.set_shader_parameter("uv_scale", uv_scale)
	_shader_mat.set_shader_parameter("surface_style", surface_style)
	if not is_glass and STYLE_TEX_MAP.has(surface_style):
		var paths: Array = STYLE_TEX_MAP[surface_style]
		var a_tex: Texture2D = _get_cached_tex(paths[0])
		var n_tex: Texture2D = _get_cached_tex(paths[1])
		if a_tex != null and n_tex != null:
			_shader_mat.set_shader_parameter("detail_tex", a_tex)
			_shader_mat.set_shader_parameter("detail_normal", n_tex)
			_shader_mat.set_shader_parameter("use_detail_tex", 1.0)
	if _vision_mode > 0:
		set_vision_mode(_vision_mode)
	else:
		material_override = _shader_mat


static func _get_cached_tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	if ResourceLoader.exists(path):
		var t := load(path) as Texture2D
		_tex_cache[path] = t
		return t
	return null


func _ensure_collision() -> void:
	for child in get_children():
		if child is StaticBody3D:
			return
	if mesh == null:
		return
	var body := StaticBody3D.new()
	body.name = "CleanableBody"
	var col := CollisionShape3D.new()
	col.shape = mesh.create_trimesh_shape()
	body.add_child(col)
	add_child(body)


func get_clean_ratio() -> float:
	if is_completed:
		return 1.0
	var denom := _total_reachable if _total_reachable > 0 else _total_pixels
	if denom <= 0:
		return 0.0
	return clampf(float(_cleaned_count) / float(denom), 0.0, 1.0)


func _bake_reachability_deferred() -> void:
	if is_inside_tree() and get_tree() != null:
		await get_tree().physics_frame
	if is_inside_tree() and not is_completed and not _reach_baked:
		bake_reachability(true)


static var _cached_bounds_root_id: int = 0
static var _cached_bounds_val: Dictionary = {"valid": false}


func _is_floor_point_buried(space: PhysicsDirectSpaceState3D, wp: Vector3, exclude_rids: Array[RID]) -> bool:
	## Detects floor points buried inside hollow ConcavePolygonShape3D walls & solid prop bases
	## by probing downward from y=3.8m -> y=0.02m (top faces catch hollow trimesh shells!),
	## while stepping cleanly past open overhead eaves/canopies/awnings/gutters.
	var cur_y := 3.80
	for _i in range(3):
		var dq := PhysicsRayQueryParameters3D.create(Vector3(wp.x, wp.y + cur_y, wp.z), Vector3(wp.x, wp.y + 0.02, wp.z))
		dq.collision_mask = 1
		dq.hit_back_faces = true
		dq.hit_from_inside = true
		dq.exclude = exclude_rids
		var h := space.intersect_ray(dq)
		if h.is_empty():
			return false
		var hcol: Object = h["collider"]
		var hpos: Vector3 = h["position"]
		if hcol is Node and (hcol as Node).get_parent() is CleanableSurface:
			var hs := (hcol as Node).get_parent() as CleanableSurface
			var htl := hs.surface_title.to_lower()
			var is_overhang := (
				htl.find("roof") >= 0 or htl.find("eave") >= 0 or htl.find("fascia") >= 0
				or htl.find("soffit") >= 0 or htl.find("canopy") >= 0 or htl.find("awning") >= 0
				or htl.find("gutter") >= 0 or htl.find("header") >= 0 or htl.find("lintel") >= 0
			)
			if is_overhang:
				cur_y = (hpos.y - wp.y) - 0.06
				if cur_y <= 0.05:
					return false
				continue
		return true
	return false


func _get_playable_bounds() -> Dictionary:
	## Extracts the inner walkable X/Z rectangle from BoundaryWalls (main.tscn)
	## or InvisibleBounds (procedural levels) once per level so BOTH players and
	## the Bot exclude outer wall backs and tops above standing eye height (1.62m)!
	if not is_inside_tree() or get_tree() == null:
		return {"valid": false}
	var root_node: Node = get_tree().current_scene
	if root_node == null:
		root_node = get_parent()
		while root_node != null and root_node.get_parent() != null and root_node.get_parent() != get_tree().root:
			root_node = root_node.get_parent()
	if root_node == null:
		return {"valid": false}
	var rid := root_node.get_instance_id()
	if rid == _cached_bounds_root_id and _cached_bounds_val.has("valid"):
		return _cached_bounds_val
	_cached_bounds_root_id = rid
	_cached_bounds_val = {"valid": false}

	var bw := root_node.find_child("BoundaryWalls", true, false)
	if bw == null:
		bw = root_node.find_child("InvisibleBounds", true, false)
	if bw == null:
		return _cached_bounds_val

	var x_vals := []
	var z_vals := []
	for ch in bw.get_children():
		var cs: CollisionShape3D = null
		if ch is CollisionShape3D:
			cs = ch as CollisionShape3D
		elif ch is StaticBody3D:
			for sub in ch.get_children():
				if sub is CollisionShape3D:
					cs = sub as CollisionShape3D
					break
		if cs == null or not (cs.shape is BoxShape3D):
			continue
		var sz := (cs.shape as BoxShape3D).size
		var p := cs.global_position
		if sz.x > sz.z * 2.0:
			# North / South wall
			z_vals.append([p.z, sz.z * 0.5])
		elif sz.z > sz.x * 2.0:
			# West / East wall
			x_vals.append([p.x, sz.x * 0.5])

	if x_vals.size() < 2 or z_vals.size() < 2:
		return _cached_bounds_val

	x_vals.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	z_vals.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var x_min := float(x_vals[0][0]) + float(x_vals[0][1])
	var x_max := float(x_vals[x_vals.size() - 1][0]) - float(x_vals[x_vals.size() - 1][1])
	var z_min := float(z_vals[0][0]) + float(z_vals[0][1])
	var z_max := float(z_vals[z_vals.size() - 1][0]) - float(z_vals[z_vals.size() - 1][1])
	if x_max > x_min + 1.0 and z_max > z_min + 1.0:
		_cached_bounds_val = {"valid": true, "x_min": x_min, "x_max": x_max, "z_min": z_min, "z_max": z_max}
	return _cached_bounds_val


func _is_exterior_facade_wall() -> bool:
	var tl := surface_title.to_lower()
	var par_n := get_parent().name.to_lower() if get_parent() != null else ""
	var is_north_corner_post := (par_n.begins_with("cornerpostn") or (tl.begins_with("corner post") and is_inside_tree() and global_position.z < 0.0))
	var is_north_downspout := (tl.begins_with("downspout") and is_inside_tree() and global_position.z < 0.0)
	return (
		is_north_corner_post
		or is_north_downspout
		or tl.begins_with("house wall")
		or tl.begins_with("house wing")
		or tl.begins_with("house header")
		or tl.begins_with("office column")
		or tl.begins_with("office wing wall")
		or tl.begins_with("office header")
		or tl.begins_with("store wainscot")
		or tl.begins_with("store pier")
		or tl.begins_with("store wing")
		or tl.begins_with("store header")
	)


func bake_reachability(use_physics_probe: bool = true) -> Dictionary:
	## Marks physically unreachable pixels (buried bottoms, low furniture undersides,
	## tight inner slat gaps, outer backs outside BoundaryWalls/InvisibleBounds,
	## flat tops above standing eye height, and empty UV gutters) as excluded
	## so progress %, Clean-o-Vision, and the Bot ONLY count reachable grime!
	if _reach_baked or is_glass or _mdt == null or _mask_image == null or _tri_count <= 0:
		return {"reachable": _total_reachable, "total": _total_pixels, "excluded": 0, "skipped_faces": 0}
	_reach_baked = true

	var res := mask_resolution
	var total := res * res
	var reach_buf := PackedByteArray()
	reach_buf.resize(total)
	reach_buf.fill(0)

	var space: PhysicsDirectSpaceState3D = null
	if use_physics_probe and is_inside_tree() and get_world_3d() != null:
		space = get_world_3d().direct_space_state

	var pb := _get_playable_bounds()
	var has_pb := bool(pb.get("valid", false))
	var pb_xmin := float(pb.get("x_min", 0.0))
	var pb_xmax := float(pb.get("x_max", 0.0))
	var pb_zmin := float(pb.get("z_min", 0.0))
	var pb_zmax := float(pb.get("z_max", 0.0))
	# North perimeter corner posts (CornerPostNW/NE) sit at the wall intersection z=-3.0 (outside the
	# interior room); clamp pb_zmin to the yard facade line so out-of-bounds faces auto-exclude cleanly
	# just like CornerPostW/E (fixes backyard 99% completion!).
	if has_pb and get_parent() != null and get_parent().name.begins_with("CornerPostN"):
		pb_zmin = maxf(pb_zmin, -2.80)

	var g_basis := global_transform.basis
	var skipped_faces := 0
	var reachable_faces := 0

	# Track a geometric-only pass too in case aggressive probing ever hits too much on a tiny prop
	var geo_buf := PackedByteArray()
	geo_buf.resize(total)
	geo_buf.fill(0)

	for f in range(_tri_count):
		var i0 := _mdt.get_face_vertex(f, 0)
		var i1 := _mdt.get_face_vertex(f, 1)
		var i2 := _mdt.get_face_vertex(f, 2)
		var v0 := _mdt.get_vertex(i0)
		var v1 := _mdt.get_vertex(i1)
		var v2 := _mdt.get_vertex(i2)
		var uv0 := _mdt.get_vertex_uv(i0)
		var uv1 := _mdt.get_vertex_uv(i1)
		var uv2 := _mdt.get_vertex_uv(i2)
		var wc := to_global((v0 + v1 + v2) / 3.0)
		var wn := (g_basis * _mdt.get_face_normal(f)).normalized()

		# Geometric filter: buried floor-touching bottoms, low undersides (<0.36m),
		# downward slat undersides (<1.25m), ultra-low <=6.5cm ground-hugging stone/mat rims,
		# tiny chamfered bevel strips (LOCAL normal so rotated bevel boxes are caught!),
		# and buried 40cm end-caps on long thin perimeter walls (fixed Estate Wall stuck at 49.8%!).
		var ln := _tri_local_n[f]
		var is_tiny_bevel := (mesh_shape == 3 and maxf(absf(ln.x), maxf(absf(ln.y), absf(ln.z))) < 0.92)
		var is_wall_endcap := false
		if mesh != null:
			var ws := mesh.get_aabb().size
			# Long thin perimeter walls AND horizontal copings/fascia/gutters/pool copings
			if maxf(ws.x, ws.z) >= 3.0 and minf(ws.x, ws.z) <= 0.65 and ws.y >= 0.06:
				var end_on_x := ws.x >= ws.z and absf(ln.x) > 0.85
				var end_on_z := ws.z > ws.x and absf(ln.z) > 0.85
				is_wall_endcap = end_on_x or end_on_z
		var is_flush_thin_rim := false
		if mesh != null:
			var r_sz := mesh.get_aabb().size
			is_flush_thin_rim = (absf(wn.y) < 0.35 and r_sz.y <= 0.045 and maxf(r_sz.x, r_sz.z) >= 0.30)
		var is_floor_side_or_bottom := (bot_role == BotRole.FLOOR and wn.y < 0.5)
		var buried_bottom := is_tiny_bevel or is_wall_endcap or is_flush_thin_rim or is_floor_side_or_bottom or (wn.y < -0.65 and wc.y <= 0.16) or (wn.y < -0.78 and wc.y <= 0.36) or (mesh_shape == 4 and wn.y < -0.65 and wc.y <= 1.25) or (absf(wn.y) < 0.35 and wc.y <= 0.065)
		if buried_bottom:
			skipped_faces += 1
			continue

		# Exterior north-building facade walls (House/Office/Store) only face south into the playable area.
		# Their -Z north backs sit behind the facade line where the interior room's InvisibleBounds z_min
		# otherwise fools the half-space/LOS probes into counting the outer back face as reachable!
		if _is_exterior_facade_wall() and wn.z < -0.5:
			skipped_faces += 1
			continue

		# Half-space visibility filter against the playable invisible-wall box at standing eye height:
		# mathematically excludes outer courtyard/house backs & flat tops above eye level (e.g. pillar caps)!
		if has_pb:
			var best_x := pb_xmax if wn.x >= 0.0 else pb_xmin
			var best_z := pb_zmax if wn.z >= 0.0 else pb_zmin
			var best_y := 1.62 if wn.y >= 0.0 else 1.25
			if wn.dot(Vector3(best_x, best_y, best_z) - wc) <= 0.03:
				skipped_faces += 1
				continue

		_rasterize_tri_uv(geo_buf, res, uv0, uv1, uv2)

		# Occlusion probe: catches inner slat gaps (2.5cm), flush wall backs, buried copings/skimmers, AND leg caps!
		# NEVER run the 9cm centroid probe on flat walkable FLOOR slabs — a drain grate or wall edge near a giant
		# PlaneMesh triangle centroid used to wipe out 49% of the floor slab, creating a hard straight seam!
		var occluded := false
		var self_rids: Array[RID] = []
		if space != null and bot_role != BotRole.FLOOR:
			for ch in get_children():
				if ch is CollisionObject3D:
					self_rids.append((ch as CollisionObject3D).get_rid())
			var p_start := wc + wn * 0.012
			var p_end := wc + wn * 0.090
			var q := PhysicsRayQueryParameters3D.create(p_start, p_end)
			q.collision_mask = 1
			q.exclude = self_rids
			q.hit_back_faces = true
			q.hit_from_inside = true
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				occluded = true

		# Standing-eye LOS probe (when playable bounds are known and mesh isn't a huge floor):
		# verifies a real standing human inside BoundaryWalls/InvisibleBounds can actually see the face!
		# Immediately eliminates buried tops/bottoms of cone/bin bases, awning tops, lamp hoods,
		# exterior corner trims, and flush side seams between adjacent parts!
		if not occluded and space != null and has_pb:
			var aabb_s := mesh.get_aabb().size if mesh != null else Vector3.ONE
			var is_huge_floor := (aabb_s.y <= 0.25 and minf(aabb_s.x, aabb_s.z) >= 1.5 and maxf(aabb_s.x, aabb_s.z) >= 2.0)
			if not is_huge_floor:
				var eye_pts: Array[Vector3] = []
				if absf(wn.y) >= 0.72:
					# Mostly horizontal top/bottom (e.g. cone base, bin base, awning top, lounger underside):
					# probe compass directions + diagonals so covered tops/undersides are accurately caught!
					# For high overhead fascia/soffit undersides (wc.y >= 2.2), skip grazing side-only probes
					# that sneak behind gutters along the house wall.
					for dx in [-1.0, 0.0, 1.0]:
						for dz in [-1.0, 0.0, 1.0]:
							if dx == 0.0 and dz == 0.0:
								continue
							if wc.y >= 2.2 and wn.y <= -0.72 and dz == 0.0:
								continue
							var dv := Vector3(dx, 0.0, dz).normalized()
							eye_pts.append(wc + dv * 2.0)
					eye_pts.append(wc + Vector3(0.0, 0.0, 3.8))
				else:
					var side := wn.cross(Vector3.UP)
					side = Vector3.RIGHT if side.length_squared() < 0.01 else side.normalized()
					var hn := Vector3(wn.x, 0.0, wn.z)
					hn = Vector3.FORWARD if hn.length_squared() < 0.01 else hn.normalized()
					eye_pts = [
						wc + hn * 1.4,
						wc + hn * 2.8,
						wc + hn * 4.8,
						wc + hn * 1.8 + side * 1.6,
						wc + hn * 1.8 - side * 1.6,
						wc + hn * 2.6 + side * 3.0,
						wc + hn * 2.6 - side * 3.0,
					]
					if wc.y < 2.2:
						eye_pts.append(wc + hn * 0.65)
				var any_visible := false
				for ep_raw in eye_pts:
					var ep := Vector3(
						clampf(ep_raw.x, pb_xmin + 0.30, pb_xmax - 0.30),
						1.55,
						clampf(ep_raw.z, pb_zmin + 0.30, pb_zmax - 0.30)
					)
					var to_e := ep - wc
					var d_e := to_e.length()
					if d_e < 0.15 or d_e > 8.6:
						continue
					if wc.y >= 2.2 and wn.y <= -0.72 and Vector2(to_e.x, to_e.z).length() < 0.85:
						continue
					if wn.dot(to_e / d_e) <= 0.12:
						continue
					var lq := PhysicsRayQueryParameters3D.create(ep, wc + wn * 0.004)
					lq.collision_mask = 1
					lq.exclude = self_rids
					if space.intersect_ray(lq).is_empty():
						any_visible = true
						break
				if not any_visible:
					occluded = true

		if occluded:
			skipped_faces += 1
			continue

		reachable_faces += 1
		_rasterize_tri_uv(reach_buf, res, uv0, uv1, uv2)
		# Sub-triangle buried-end/corner trim for long boxes/copings/gutters/fascia:
		# catches ends tucked inside perpendicular brick walls, pillars, or perpendicular copings
		# while keeping every genuinely visible pixel along the strip!
		if space != null and has_pb:
			var aabb_t := mesh.get_aabb().size if mesh != null else Vector3.ONE
			var is_floor_t := (aabb_t.y <= 0.25 and minf(aabb_t.x, aabb_t.z) >= 1.5 and maxf(aabb_t.x, aabb_t.z) >= 2.0)
			if not is_floor_t:
				var w0 := to_global(v0)
				var w1 := to_global(v1)
				var w2 := to_global(v2)
				var max_e := maxf(w0.distance_to(w1), maxf(w1.distance_to(w2), w2.distance_to(w0)))
				if max_e >= 0.45:
					_trim_occluded_tri_strips(
						reach_buf, res, w0, w1, w2, uv0, uv1, uv2, wn,
						max_e, space, self_rids, pb_xmin, pb_xmax, pb_zmin, pb_zmax
					)

	var reach_count := 0
	for i in range(total):
		if reach_buf[i] == 1:
			reach_count += 1

	var geo_count := 0
	for i in range(total):
		if geo_buf[i] == 1:
			geo_count += 1

	# If a part is genuinely 100% hidden/occluded from every standing spot (e.g. buried cone/bin base,
	# chest plinth, birdbath base, or exterior corner trim behind boundary walls), auto-complete silently!
	var final_buf := reach_buf
	var final_reach := reach_count
	if bot_role == BotRole.FLOOR and _tri_count <= 4 and space != null and mesh != null:
		# Fine 20x20 downward probe for flat walkable FLOOR slabs: excludes ONLY the exact pixels
		# buried underneath solid Dumpsters/Walls/Transformers/Barrels WITHOUT painting white holes
		# around prop edges or wiping out half of a 2-triangle PlaneMesh!
		var ab_f := mesh.get_aabb()
		var cell_n := 20
		var self_f: Array[RID] = []
		for ch in get_children():
			if ch is CollisionObject3D:
				self_f.append((ch as CollisionObject3D).get_rid())
		var occ_f := 0
		var f_tot := cell_n * cell_n
		for cz in range(cell_n):
			for cx in range(cell_n):
				var lx := lerpf(ab_f.position.x, ab_f.end.x, (float(cx) + 0.5) / float(cell_n))
				var lz := lerpf(ab_f.position.z, ab_f.end.z, (float(cz) + 0.5) / float(cell_n))
				var wp := to_global(Vector3(lx, 0.0, lz))
				if _is_floor_point_buried(space, wp, self_f):
					occ_f += 1
		var vis_frac := clampf(float(f_tot - occ_f) / float(f_tot), 0.25, 1.0)
		_total_reachable = maxi(1, int(round(float(total) * vis_frac)))
		_cleaned_count = 0
		for y in range(res):
			var r_o := y * res
			for x in range(res):
				if _mask_image.get_pixel(x, y).r >= 0.85:
					_cleaned_count += 1
		return {"reachable": _total_reachable, "total": total, "excluded": total - _total_reachable, "skipped_faces": 0}

	if reachable_faces == 0 or final_reach <= 0:
		_mask_image.fill(Color(1.0, 0.0, 0.0, 0.0))
		_total_reachable = 1
		_cleaned_count = 1
		is_completed = true
		_dirty_tex = false
		if _mask_texture != null:
			_mask_texture.update(_mask_image)
		return {"reachable": 0, "total": total, "excluded": total, "skipped_faces": skipped_faces}
	if (not has_pb) and geo_count > 0 and float(reach_count) < float(geo_count) * 0.12:
		final_buf = geo_buf
		final_reach = geo_count

	var excluded := 0
	var new_cleaned := 0
	for y in range(res):
		var row_off := y * res
		for x in range(res):
			var idx := row_off + x
			var px := _mask_image.get_pixel(x, y)
			if final_buf[idx] == 0:
				if px.r < 0.99:
					_mask_image.set_pixel(x, y, Color(1.0, 0.0, 0.0, 0.0))
				excluded += 1
			elif px.r >= 0.85:
				new_cleaned += 1

	_total_reachable = maxi(1, final_reach)
	_cleaned_count = new_cleaned
	_dirty_tex = true
	return {"reachable": _total_reachable, "total": total, "excluded": excluded, "skipped_faces": skipped_faces}


func _trim_occluded_tri_strips(
	buf: PackedByteArray, res: int,
	w0: Vector3, w1: Vector3, w2: Vector3,
	uv0: Vector2, uv1: Vector2, uv2: Vector2,
	wn: Vector3, max_e: float,
	space: PhysicsDirectSpaceState3D, self_rids: Array[RID],
	pb_xmin: float, pb_xmax: float, pb_zmin: float, pb_zmax: float
) -> void:
	var umin_x := clampi(int(floor(minf(uv0.x, minf(uv1.x, uv2.x)) * res)), 0, res - 1)
	var umax_x := clampi(int(ceil(maxf(uv0.x, maxf(uv1.x, uv2.x)) * res)), 0, res - 1)
	var umin_y := clampi(int(floor(minf(uv0.y, minf(uv1.y, uv2.y)) * res)), 0, res - 1)
	var umax_y := clampi(int(ceil(maxf(uv0.y, maxf(uv1.y, uv2.y)) * res)), 0, res - 1)
	var du := umax_x - umin_x + 1
	var dv := umax_y - umin_y + 1
	var d0 := uv1 - uv0
	var d1 := uv2 - uv0
	var denom := d0.x * d1.y - d1.x * d0.y
	if absf(denom) < 1e-8 or (du <= 1 and dv <= 1):
		return
	# Pick the UV axis that spans the greater WORLD distance (critical for stretched box UV tiles
	# where a 28m x 0.08m coping maps to du=80 x dv=102 pixels!).
	var inv_d := 1.0 / denom
	var dw_du := (w1 - w0) * (d1.y * inv_d) + (w2 - w0) * (-d0.y * inv_d)
	var dw_dv := (w1 - w0) * (-d1.x * inv_d) + (w2 - w0) * (d0.x * inv_d)
	var split_x := (dw_du.length() * float(du) >= dw_dv.length() * float(dv))
	var span := du if split_x else dv
	var n_seg := mini(span, clampi(int(ceil(max_e / 0.18)), 4, 64))
	var hn := Vector3(wn.x, 0.0, wn.z)
	hn = Vector3.FORWARD if hn.length_squared() < 0.01 else hn.normalized()
	var side := wn.cross(Vector3.UP)
	side = Vector3.RIGHT if side.length_squared() < 0.01 else side.normalized()
	var b_min := umin_y if split_x else umin_x
	var b_max := umax_y if split_x else umax_x
	for k in range(n_seg):
		var a0 := (umin_x if split_x else umin_y) + int(floor(float(k * span) / float(n_seg)))
		var a1 := (umin_x if split_x else umin_y) + int(floor(float((k + 1) * span) / float(n_seg)))
		if a1 <= a0:
			a1 = a0 + 1
		var mid_a := (float(a0) + float(a1)) * 0.5
		var found := false
		var wp := Vector3.ZERO
		for s_i in range(3):
			var mid_b := float(b_min) + float(b_max - b_min) * (0.5 if s_i == 0 else (0.22 if s_i == 1 else 0.78))
			var uv := Vector2(mid_a / float(res), mid_b / float(res)) if split_x else Vector2(mid_b / float(res), mid_a / float(res))
			var dp := uv - uv0
			var bv := (dp.x * d1.y - d1.x * dp.y) / denom
			var bw := (d0.x * dp.y - dp.x * d0.y) / denom
			var bu := 1.0 - bv - bw
			if bu >= -0.02 and bv >= -0.02 and bw >= -0.02:
				wp = w0 * bu + w1 * bv + w2 * bw
				found = true
				break
		if not found:
			continue
		var vis := false
		var eps: Array[Vector3]
		if absf(wn.y) >= 0.72:
			if wp.y >= 2.2 and wn.y <= -0.72:
				eps = [
					wp + Vector3(0.0, 0.0, 2.2),
					wp + Vector3(0.0, 0.0, 3.8),
					wp + Vector3(1.5, 0.0, 2.2),
					wp + Vector3(-1.5, 0.0, 2.2),
				]
			else:
				eps = [
					wp + Vector3(0.0, 0.0, 2.2),
					wp + Vector3(0.0, 0.0, -2.2),
					wp + Vector3(2.2, 0.0, 0.0),
					wp + Vector3(-2.2, 0.0, 0.0),
				]
		else:
			eps = [
				wp + hn * 2.2,
				wp + hn * 3.8,
				wp + hn * 1.8 + side * 1.4,
				wp + hn * 1.8 - side * 1.4,
			]
		for ep_raw in eps:
			var ep := Vector3(
				clampf(ep_raw.x, pb_xmin + 0.30, pb_xmax - 0.30),
				1.55,
				clampf(ep_raw.z, pb_zmin + 0.30, pb_zmax - 0.30)
			)
			var to_e := ep - wp
			var d_e := to_e.length()
			if d_e < 0.15 or d_e > 8.6:
				continue
			if wp.y >= 2.2 and wn.y <= -0.72 and Vector2(to_e.x, to_e.z).length() < 0.85:
				continue
			if wn.dot(to_e / d_e) <= 0.12:
				continue
			var lq := PhysicsRayQueryParameters3D.create(ep, wp + wn * 0.004)
			lq.collision_mask = 1
			lq.exclude = self_rids
			if space.intersect_ray(lq).is_empty():
				vis = true
				break
		if not vis:
			var px0 := a0 if split_x else umin_x
			var px1 := mini(a1, umax_x + 1) if split_x else (umax_x + 1)
			var py0 := umin_y if split_x else a0
			var py1 := (umax_y + 1) if split_x else mini(a1, umax_y + 1)
			for py in range(py0, py1):
				var row := py * res
				for px in range(px0, px1):
					var uv := Vector2((float(px) + 0.5) / float(res), (float(py) + 0.5) / float(res))
					var dp := uv - uv0
					var bv := (dp.x * d1.y - d1.x * dp.y) / denom
					var bw := (d0.x * dp.y - dp.x * d0.y) / denom
					var bu := 1.0 - bv - bw
					if bu >= -0.02 and bv >= -0.02 and bw >= -0.02:
						buf[row + px] = 0


static func _rasterize_tri_uv(buf: PackedByteArray, res: int, uv0: Vector2, uv1: Vector2, uv2: Vector2) -> void:
	var p0 := uv0 * float(res)
	var p1 := uv1 * float(res)
	var p2 := uv2 * float(res)
	var min_x := clampi(int(floorf(minf(p0.x, minf(p1.x, p2.x)))) - 1, 0, res - 1)
	var max_x := clampi(int(ceilf(maxf(p0.x, maxf(p1.x, p2.x)))) + 1, 0, res - 1)
	var min_y := clampi(int(floorf(minf(p0.y, minf(p1.y, p2.y)))) - 1, 0, res - 1)
	var max_y := clampi(int(ceilf(maxf(p0.y, maxf(p1.y, p2.y)))) + 1, 0, res - 1)
	var denom := (p1.y - p2.y) * (p0.x - p2.x) + (p2.x - p1.x) * (p0.y - p2.y)
	if absf(denom) < 1e-5:
		return
	var inv_d := 1.0 / denom
	for y in range(min_y, max_y + 1):
		var py := float(y) + 0.5
		var row_off := y * res
		for x in range(min_x, max_x + 1):
			var px := float(x) + 0.5
			var a := ((p1.y - p2.y) * (px - p2.x) + (p2.x - p1.x) * (py - p2.y)) * inv_d
			var b := ((p2.y - p0.y) * (px - p2.x) + (p0.x - p2.x) * (py - p2.y)) * inv_d
			var c := 1.0 - a - b
			if a >= -0.008 and b >= -0.008 and c >= -0.008:
				buf[row_off + x] = 1


func get_world_bounds_info() -> Dictionary:
	## Cached world-space center, horizontal radius, and size (recomputed only if transform changes!).
	if mesh == null or not is_inside_tree():
		return {"center": global_position if is_inside_tree() else position, "radius": 1.0, "size": Vector3.ONE}
	var cur_xf := global_transform
	if _bounds_cached and cur_xf == _cached_bounds_xform:
		return _cached_bounds_info
	var aabb := mesh.get_aabb()
	var center := to_global(aabb.get_center())
	var s := aabb.size
	var h_rad := Vector2(s.x, s.z).length() * 0.5
	_cached_bounds_xform = cur_xf
	_cached_bounds_info = {"center": center, "radius": h_rad, "size": s}
	_bounds_cached = true
	return _cached_bounds_info


func is_slat_or_detailed() -> bool:
	return mesh_shape == 4 or mesh_shape == 5 or _tri_count >= 48


func is_world_point_dirty(world_pos: Vector3, world_normal: Vector3, check_radius_m: float = 0.25) -> bool:
	## Fast probe used by the Pro Bot for trigger discipline:
	## returns true ONLY if real grime (r < 0.85) remains within check_radius_m of this hit!
	if is_completed or _mdt == null or _mask_image == null or not is_inside_tree():
		return false
	var local_pos := to_local(world_pos)
	var local_norm := (global_transform.basis.inverse() * world_normal).normalized()
	var m := _world_point_to_uv_and_metrics(local_pos, local_norm)
	var uv: Vector2 = m["uv"]
	if uv.x < 0.0:
		return false
	var res := mask_resolution
	var cx := clampi(int(floorf(uv.x * float(res))), 0, res - 1)
	var cy := clampi(int(floorf(uv.y * float(res))), 0, res - 1)
	var rx := maxi(1, int(ceilf((check_radius_m / maxf(0.05, float(m["m_per_u"]))) * float(res))))
	var ry := maxi(1, int(ceilf((check_radius_m / maxf(0.05, float(m["m_per_v"]))) * float(res))))
	var sx := maxi(1, rx / 2)
	var sy := maxi(1, ry / 2)
	for dy in [-ry, -sy, 0, sy, ry]:
		var py := clampi(cy + dy, 0, res - 1)
		for dx in [-rx, -sx, 0, sx, rx]:
			var px := clampi(cx + dx, 0, res - 1)
			if _mask_image.get_pixel(px, py).r < 0.85:
				return true
	return false


func get_dirty_face_samples(max_samples: int = 48) -> Array[Dictionary]:
	## Scans the actual _mask_image grid (NEVER misses dirty strips!) and returns normal-balanced
	## {pos, normal} samples of remaining dirty reachable faces for the 360° planner!
	var out: Array[Dictionary] = []
	if is_completed or _mdt == null or _mask_image == null or _tri_count <= 0 or not is_inside_tree():
		return out
	var res := mask_resolution
	var g_basis := global_transform.basis
	var bucket_counts := [0, 0, 0, 0, 0, 0]
	var max_per_bucket := maxi(4, max_samples / 6)
	var step := maxi(1, res / 24)
	var raw := _mask_image.get_data()
	var row_stride := res * 4
	for gy in range(0, res, step):
		var v := (float(gy) + 0.5) / float(res)
		var r_off := gy * row_stride
		for gx in range(0, res, step):
			if raw[r_off + gx * 4] >= 217:
				continue
			var u := (float(gx) + 0.5) / float(res)
			for f in range(_tri_count):
				if u < _tri_u_min[f] or u > _tri_u_max[f] or v < _tri_v_min[f] or v > _tri_v_max[f]:
					continue
				var world_n := (g_basis * _tri_local_n[f]).normalized()
				var bi := 0
				if absf(world_n.z) >= absf(world_n.x) and absf(world_n.z) >= absf(world_n.y):
					bi = 0 if world_n.z >= 0.0 else 1
				elif absf(world_n.x) >= absf(world_n.y):
					bi = 2 if world_n.x >= 0.0 else 3
				else:
					bi = 4 if world_n.y >= 0.0 else 5
				if bucket_counts[bi] >= max_per_bucket:
					break
				var wp := to_global(_tri_local_ctr[f])
				out.append({"pos": wp, "normal": world_n})
				bucket_counts[bi] += 1
				break
	return out


func get_dirty_point_from_view(prefer_pos: Vector3, check_los: bool = false, ignore_rid: RID = RID()) -> Dictionary:
	## Scans the actual dirty mask pixels and maps them to world positions:
	## - Returns {"found": bool, "facing": bool, "pos": Vector3}
	## - On horizontal floors/carpets, orders cleanly in world Z/X lawn-mower bands!
	## - On vertical walls/props, orders top-to-bottom in Y bands, alternating L->R / R->L!
	## - When check_los=true, skips dirty corners blocked by legs/walls/overhangs so the Bot NEVER
	##   wastes time spraying an occluder in front of its target!
	## - Tells the Bot explicitly when `facing == false` so it walks to the dirty OTHER side!
	if is_completed or _mdt == null or _mask_image == null or _tri_count <= 0 or not is_inside_tree():
		return {"found": false, "facing": false, "pos": global_position if is_inside_tree() else position}

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state if (check_los and get_world_3d() != null) else null
	var exclude_rids: Array[RID] = []
	if space != null:
		if ignore_rid.is_valid():
			exclude_rids.append(ignore_rid)
		for ch in get_children():
			if ch is CollisionObject3D:
				exclude_rids.append((ch as CollisionObject3D).get_rid())

	var res := mask_resolution
	var g_basis := global_transform.basis
	var binfo := get_world_bounds_info()
	var sz: Vector3 = binfo["size"]
	var is_flat_horiz := (sz.y <= 0.25 and maxf(sz.x, sz.z) >= 1.0)
	var is_long_wall := (not is_flat_horiz) and (bot_role == BotRole.WALL or bot_role == BotRole.THIN_HORIZ_STRIP or maxf(sz.x, sz.z) >= 2.4)
	# Fixed horizontal axis along a fence/wall (NEVER rotates when the bot crosses the midpoint!)
	var wall_right := g_basis.x if sz.x >= sz.z else g_basis.z
	wall_right.y = 0.0
	wall_right = wall_right.normalized() if wall_right.length_squared() > 0.01 else Vector3.RIGHT
	if is_long_wall and not _wall_sweep_locked:
		_wall_sweep_locked = true
		_wall_sweep_from_high = ((prefer_pos - global_position).dot(wall_right) >= 0.0)

	var to_obj := (global_position - prefer_pos)
	var cam_fwd := Vector3(to_obj.x, 0.0, to_obj.z)
	cam_fwd = cam_fwd.normalized() if cam_fwd.length_squared() > 0.01 else Vector3.FORWARD
	var right_ax := cam_fwd.cross(Vector3.UP).normalized()

	var facing_cands: Array = []
	var facing_found := false
	var facing_pt := Vector3.ZERO
	var facing_key := Vector2(INF, INF)
	var back_found := false
	var back_pt := Vector3.ZERO
	var back_dist := INF

	# Sample a crisp UV grid across every triangle so flat giant floors AND long bench/lounger slats sweep cleanly!
	var is_long_prop := (maxf(sz.x, maxf(sz.y, sz.z)) >= 1.3 or mesh_shape == 4)
	var grid_n := 10 if (sz.x > 6.0 or sz.z > 6.0 or is_flat_horiz) else (6 if is_long_prop else 4)
	var tri_step := 1 if (_tri_count <= 140 or mesh_shape == 4) else maxi(1, _tri_count / 64)

	var raw_main := _mask_image.get_data()
	var stride_main := res * 4

	# Dedicated exact serpentine lawn-mower sweep for large flat horizontal floors (PlaneMesh / wide slabs):
	# Scans true parallel world-aligned rows (~0.95m spacing, alternating -X->+X / +X->-X) and checks LOS
	# sequentially WITHOUT skipping rows or randomly jumping via the sparse triangle fallback!
	if is_flat_horiz and maxf(sz.x, sz.z) >= 4.0 and _tri_count <= 8:
		var row_step_px := maxi(1, int(round(1.05 / maxf(0.5, sz.z) * float(res))))
		var col_step_px := maxi(1, int(round(0.85 / maxf(0.5, sz.x) * float(res))))
		# Lock the lawn-mower direction ONCE per floor so crossing the centerline never flips N<->S mid-job!
		if not _floor_sweep_locked:
			_floor_sweep_locked = true
			var local_pref := to_local(prefer_pos)
			_floor_sweep_high_z = (local_pref.z >= 0.0)
		var rows_f: Array = range(res - 1, -1, -row_step_px) if _floor_sweep_high_z else range(0, res, row_step_px)
		var row_idx := 0
		var ray_checks := 0
		var first_unseen := Vector3.ZERO
		var has_first_unseen := false
		for gy_raw in rows_f:
			var gy_f: int = int(gy_raw)
			var v_f := (float(gy_f) + 0.5) / float(res)
			var r_off: int = gy_f * stride_main
			var rev := (row_idx % 2 == 1)
			row_idx += 1
			var cols: Array = range(res - 1, -1, -col_step_px) if rev else range(0, res, col_step_px)
			for gx_raw in cols:
				var gx_f: int = int(gx_raw)
				if raw_main[r_off + gx_f * 4] >= 217:
					continue
				var u_f := (float(gx_f) + 0.5) / float(res)
				var wp_f := Vector3.ZERO
				var wn_f := Vector3.UP
				var hit_f := false
				for f_i in range(_tri_count):
					if u_f < _tri_u_min[f_i] or u_f > _tri_u_max[f_i] or v_f < _tri_v_min[f_i] or v_f > _tri_v_max[f_i]:
						continue
					var inv_df := _tri_inv_d[f_i]
					if inv_df == 0.0:
						continue
					var fuv0 := _tri_uv0[f_i]
					var fuv1 := _tri_uv1[f_i]
					var fuv2 := _tri_uv2[f_i]
					var af := ((fuv1.y - fuv2.y) * (u_f - fuv2.x) + (fuv2.x - fuv1.x) * (v_f - fuv2.y)) * inv_df
					var bf := ((fuv2.y - fuv0.y) * (u_f - fuv2.x) + (fuv0.x - fuv2.x) * (v_f - fuv2.y)) * inv_df
					var cf := 1.0 - af - bf
					if af >= -0.02 and bf >= -0.02 and cf >= -0.02:
						af = clampf(af, 0.0, 1.0)
						bf = clampf(bf, 0.0, 1.0)
						cf = maxf(0.0, 1.0 - af - bf)
						var ws := maxf(0.001, af + bf + cf)
						var fi0 := _mdt.get_face_vertex(f_i, 0)
						var fi1 := _mdt.get_face_vertex(f_i, 1)
						var fi2 := _mdt.get_face_vertex(f_i, 2)
						wp_f = to_global((_mdt.get_vertex(fi0) * af + _mdt.get_vertex(fi1) * bf + _mdt.get_vertex(fi2) * cf) / ws)
						wn_f = (g_basis * _tri_local_n[f_i]).normalized()
						hit_f = true
						break
				if not hit_f:
					continue
				if space != null and _is_floor_point_buried(space, wp_f, exclude_rids):
					# Skip floor pixels physically buried inside hollow perimeter walls, house walls, or prop bases!
					continue
				if not has_first_unseen:
					first_unseen = wp_f
					has_first_unseen = true
				if space != null:
					var lqf := PhysicsRayQueryParameters3D.create(prefer_pos, wp_f + wn_f * 0.025)
					lqf.collision_mask = 1
					lqf.exclude = exclude_rids
					if space.intersect_ray(lqf).is_empty():
						return {"found": true, "facing": true, "pos": wp_f}
					ray_checks += 1
					if ray_checks >= 160:
						return {"found": true, "facing": false, "pos": first_unseen}
				else:
					return {"found": true, "facing": true, "pos": wp_f}
		if has_first_unseen:
			return {"found": true, "facing": false, "pos": first_unseen}

	for f in range(0, _tri_count, tri_step):
		var i0 := _mdt.get_face_vertex(f, 0)
		var i1 := _mdt.get_face_vertex(f, 1)
		var i2 := _mdt.get_face_vertex(f, 2)
		var v0 := _mdt.get_vertex(i0)
		var v1 := _mdt.get_vertex(i1)
		var v2 := _mdt.get_vertex(i2)
		var uv0 := _mdt.get_vertex_uv(i0)
		var uv1 := _mdt.get_vertex_uv(i1)
		var uv2 := _mdt.get_vertex_uv(i2)
		var world_n := (g_basis * _mdt.get_face_normal(f)).normalized()

		# Use real barycentric subdivision inside large triangles AND long/slat props so floors and slats sweep in true straight rows!
		var samples: Array = []
		if grid_n >= 5:
			for si in range(grid_n):
				for sj in range(grid_n - si):
					var u := (float(si) + 0.33) / float(grid_n)
					var v := (float(sj) + 0.33) / float(grid_n)
					var w := 1.0 - u - v
					if w >= 0.0:
						samples.append(Vector3(u, v, w))
		else:
			samples = [Vector3(0.333, 0.333, 0.334), Vector3(0.7, 0.15, 0.15), Vector3(0.15, 0.7, 0.15), Vector3(0.15, 0.15, 0.7)]

		for bc in samples:
			var uv_p: Vector2 = uv0 * bc.x + uv1 * bc.y + uv2 * bc.z
			var px := clampi(int(uv_p.x * float(res)), 0, res - 1)
			var py := clampi(int(uv_p.y * float(res)), 0, res - 1)
			if raw_main[py * stride_main + px * 4] < 217:
				var wp := to_global(v0 * bc.x + v1 * bc.y + v2 * bc.z)
				if get_parent() != null and get_parent().name.begins_with("CornerPostN") and wp.z < -2.92:
					continue
				if is_flat_horiz and space != null and _is_floor_point_buried(space, wp, exclude_rids):
					continue
				# For ultra-thin cylinders/legs (r < 0.12m), pull aim point toward the shaft center axis
				# so rays strike squarely on the leg instead of skimming off a 2cm rim into air!
				# For thin chair/table legs, keep wp slightly centered (0.35) so rays hit cleanly without losing which side is dirty
				if mesh_shape == 2 and maxf(cyl_top_radius, cyl_bottom_radius) < 0.12:
					var axis_local := Vector3(0.0, (v0 * bc.x + v1 * bc.y + v2 * bc.z).y, 0.0)
					wp = wp.lerp(to_global(axis_local), 0.35)
				var to_cam := prefer_pos - wp
				var d := to_cam.length()
				var dot_f := world_n.dot(to_cam.normalized()) if d > 0.05 else 1.0
				# On thin chair/table legs, ignore tiny 2cm top/bottom end-caps tucked against seats!
				if mesh_shape == 2 and maxf(cyl_top_radius, cyl_bottom_radius) < 0.12 and absf(world_n.y) > 0.65:
					continue
				if dot_f > 0.12:
					var row_band := 0.0
					var horiz_key := 0.0
					if is_flat_horiz:
						# Floor/carpet lawn-mower order: clean world-Z strips, alternating -X/+X!
						row_band = floorf(wp.z / 0.85)
						horiz_key = wp.x
						if posmod(int(absf(row_band)), 2) == 1:
							horiz_key = -horiz_key
					elif is_long_wall:
						# Fence/wall end-to-end sweep (locked once per wall — starts at nearest end, marches to far end!):
						var along := (wp - global_position).dot(wall_right)
						if _wall_sweep_from_high:
							along = -along
						if _wall_sweep_vertical:
							# Vertical columns: clean top->bottom, step 0.75m along fence, bottom->top!
							row_band = floorf(along / 0.75)
							horiz_key = -wp.y if (posmod(int(absf(row_band)), 2) == 0) else wp.y
						else:
							# Window-wiper: horizontal top-to-bottom bands alternating near->far / far->near!
							row_band = -floorf(wp.y / 0.65)
							horiz_key = along if (posmod(int(absf(row_band)), 2) == 0) else -along
					else:
						# 3D prop order: top-to-bottom in 0.45m bands, alternating L->R / R->L!
						row_band = -floorf(wp.y / 0.45)
						horiz_key = (wp - global_position).dot(right_ax)
						if posmod(int(absf(row_band)), 2) == 1:
							horiz_key = -horiz_key
					var ck := Vector2(row_band, horiz_key)
					if space != null:
						facing_cands.append([ck, wp, world_n])
					elif (not facing_found) or ck.x < facing_key.x - 0.01 or (absf(ck.x - facing_key.x) <= 0.01 and ck.y < facing_key.y):
						facing_key = ck
						facing_pt = wp
						facing_found = true
				else:
					if d < back_dist:
						back_dist = d
						back_pt = wp
						back_found = true

	if space != null and not facing_cands.is_empty():
		facing_cands.sort_custom(func(a, b):
			var ka: Vector2 = a[0]
			var kb: Vector2 = b[0]
			if absf(ka.x - kb.x) > 0.01:
				return ka.x < kb.x
			return ka.y < kb.y
		)
		var max_chk := mini(facing_cands.size(), 28)
		var step_c := 1 if facing_cands.size() <= 28 else maxi(1, facing_cands.size() / 28)
		var checked := 0
		for ci in range(0, facing_cands.size(), step_c):
			var c_wp: Vector3 = facing_cands[ci][1]
			var c_wn: Vector3 = facing_cands[ci][2]
			var lq := PhysicsRayQueryParameters3D.create(prefer_pos, c_wp + c_wn * 0.018)
			lq.collision_mask = 1
			lq.exclude = exclude_rids
			if space.intersect_ray(lq).is_empty():
				return {"found": true, "facing": true, "pos": c_wp}
			checked += 1
			if checked >= max_chk:
				break
		if not back_found:
			back_pt = facing_cands[0][1]
			back_found = true

	if facing_found:
		return {"found": true, "facing": true, "pos": facing_pt}

	# Fine mask fallback (final 1-10%): exact cached UV point-in-triangle + barycentric world position!
	# Uses direct PackedByteArray reads (5-10x faster than Image.get_pixel!) and never stops early on back faces.
	var step := maxi(1, res / 32)
	var raw_fb := _mask_image.get_data()
	var stride_fb := res * 4
	for gy in range(0, res, step):
		var v := (float(gy) + 0.5) / float(res)
		var row_fb := gy * stride_fb
		for gx in range(0, res, step):
			if raw_fb[row_fb + gx * 4] >= 217:
				continue
			var u := (float(gx) + 0.5) / float(res)
			var found_tri := -1
			var hit_wp := global_position
			var hit_n := Vector3.UP
			for f in range(_tri_count):
				if u < _tri_u_min[f] or u > _tri_u_max[f] or v < _tri_v_min[f] or v > _tri_v_max[f]:
					continue
				var inv_d := _tri_inv_d[f]
				if inv_d == 0.0:
					continue
				var uv0 := _tri_uv0[f]
				var uv1 := _tri_uv1[f]
				var uv2 := _tri_uv2[f]
				var a := ((uv1.y - uv2.y) * (u - uv2.x) + (uv2.x - uv1.x) * (v - uv2.y)) * inv_d
				var b := ((uv2.y - uv0.y) * (u - uv2.x) + (uv0.x - uv2.x) * (v - uv2.y)) * inv_d
				var c := 1.0 - a - b
				if a >= -0.04 and b >= -0.04 and c >= -0.04:
					a = clampf(a, 0.0, 1.0)
					b = clampf(b, 0.0, 1.0)
					c = maxf(0.0, 1.0 - a - b)
					var wsum := maxf(0.001, a + b + c)
					var i0 := _mdt.get_face_vertex(f, 0)
					var i1 := _mdt.get_face_vertex(f, 1)
					var i2 := _mdt.get_face_vertex(f, 2)
					var local_p := (_mdt.get_vertex(i0) * a + _mdt.get_vertex(i1) * b + _mdt.get_vertex(i2) * c) / wsum
					hit_wp = to_global(local_p)
					hit_n = (g_basis * _tri_local_n[f]).normalized()
					found_tri = f
					break
			if found_tri < 0:
				continue
			if mesh_shape == 2 and maxf(cyl_top_radius, cyl_bottom_radius) < 0.12 and absf(hit_n.y) > 0.65:
				continue
			if get_parent() != null and get_parent().name.begins_with("CornerPostN") and hit_wp.z < -2.92:
				continue
			if is_flat_horiz and space != null and _is_floor_point_buried(space, hit_wp, exclude_rids):
				continue
			var to_c := prefer_pos - hit_wp
			var d_c := to_c.length()
			var is_face := hit_n.dot(to_c.normalized()) > 0.10 if d_c > 0.05 else true
			if is_face:
				if space != null:
					var lq2 := PhysicsRayQueryParameters3D.create(prefer_pos, hit_wp + hit_n * 0.018)
					lq2.collision_mask = 1
					lq2.exclude = exclude_rids
					if space.intersect_ray(lq2).is_empty():
						return {"found": true, "facing": true, "pos": hit_wp}
				else:
					return {"found": true, "facing": true, "pos": hit_wp}
			if (not back_found) or d_c < back_dist:
				back_dist = d_c
				back_pt = hit_wp
				back_found = true

	if back_found:
		return {"found": true, "facing": false, "pos": back_pt}
	return {"found": false, "facing": false, "pos": global_position}


func get_dirty_world_point(prefer_pos: Vector3) -> Vector3:
	return get_dirty_point_from_view(prefer_pos)["pos"]


func apply_floor_bleed_world(world_pos: Vector3, world_radius: float, strength: float, mode: int = 0) -> bool:
	## Seamless cross-seam brush bleed onto adjacent flat floor slabs (mode: 0=spray, 1=foam, 2=mop).
	## Eliminates razor-sharp straight edges where a spray circle crosses between two floor sectors!
	if is_completed or _mdt == null or mesh == null or bot_role != BotRole.FLOOR or _tri_count > 4:
		return false
	var lp := to_local(world_pos)
	if absf(lp.y) > 0.12:
		return false
	var eff_r := world_radius * 1.18
	var ab := mesh.get_aabb()
	var sx := maxf(0.05, ab.size.x)
	var sz := maxf(0.05, ab.size.z)
	if lp.x < ab.position.x - eff_r or lp.x > ab.end.x + eff_r:
		return false
	if lp.z < ab.position.z - eff_r or lp.z > ab.end.z + eff_r:
		return false
	var u := (lp.x - ab.position.x) / sx
	var v := (lp.z - ab.position.z) / sz
	var ru := clampf(eff_r / sx, 0.0005, 0.24)
	var rv := clampf(eff_r / sz, 0.0005, 0.24)
	if mode == 1:
		_paint_foam_ellipse(Vector2(u, v), ru, rv)
	elif mode == 2:
		_paint_ellipse(Vector2(u, v), ru, rv, strength, true)
	else:
		_paint_ellipse(Vector2(u, v), ru, rv, strength, false)
	return true


func apply_spray_world(world_pos: Vector3, world_normal: Vector3, world_radius: float, strength: float, nozzle_pressure: float = 1.0, dist_m: float = 2.0) -> void:
	## Exact per-face Jacobian world-space brush: a 0.2m spray is truly 0.2m x 0.2m circular
	## on a 27m floor, a 24m x 2.7m wall, a tall pillar, or a chair leg — zero stretching!
	## On stubborn grime (grime_toughness >= 0.55), requires narrow high-pressure nozzle + close proximity
	## unless softened first with Soap Foam!
	if is_completed or _mdt == null:
		return
	var local_pos := to_local(world_pos)
	var local_norm := (global_transform.basis.inverse() * world_normal).normalized()
	var m := _world_point_to_uv_and_metrics(local_pos, local_norm)
	var uv: Vector2 = m["uv"]
	if uv.x < 0.0:
		return
	var max_cyl_r := maxf(cyl_top_radius, cyl_bottom_radius)
	var max_ru := 0.65 if (mesh_shape == 2 and max_cyl_r < 0.065) else (0.55 if (mesh_shape == 2 and max_cyl_r < 0.12) else 0.22)
	var ru := clampf(world_radius / maxf(0.05, float(m["m_per_u"])), 0.0005, max_ru)
	var rv := clampf(world_radius / maxf(0.05, float(m["m_per_v"])), 0.0005, 0.22)
	_paint_ellipse(uv, ru, rv, strength, false, nozzle_pressure, dist_m)


func apply_spray(world_pos: Vector3, world_normal: Vector3, radius_uv: float, strength: float) -> void:
	if is_completed or _mdt == null:
		return

	var local_pos := to_local(world_pos)
	var local_norm := (global_transform.basis.inverse() * world_normal).normalized()
	var m := _world_point_to_uv_and_metrics(local_pos, local_norm)
	var uv: Vector2 = m["uv"]
	if uv.x < 0.0:
		return

	_paint_ellipse(uv, radius_uv, radius_uv, strength)


func apply_bucket_slosh(world_pos: Vector3, world_normal: Vector3, radius_uv: float, sludge_mult: float = 1.0) -> void:
	## Sloshes water onto the surface: partially rinses the upper impact area,
	## while carrying dirt downward along gravity and thickening it as heavy sludge below!
	if is_completed or _mdt == null:
		return

	var local_pos := to_local(world_pos)
	var local_norm := (global_transform.basis.inverse() * world_normal).normalized()
	var res := _world_point_to_uv_and_metrics(local_pos, local_norm)
	var uv: Vector2 = res["uv"]
	if uv.x < 0.0:
		return
	var down_uv: Vector2 = res["down_uv"]
	_paint_slosh(uv, down_uv, radius_uv, sludge_mult)


func apply_mop_world(world_pos: Vector3, world_normal: Vector3, world_radius: float, strength: float) -> void:
	## Microfiber mop scrub: wipes heavy sludge & grime directly with zero water-slosh mess!
	if is_completed or _mdt == null:
		return
	var local_pos := to_local(world_pos)
	var local_norm := (global_transform.basis.inverse() * world_normal).normalized()
	var m := _world_point_to_uv_and_metrics(local_pos, local_norm)
	var uv: Vector2 = m["uv"]
	if uv.x < 0.0:
		return
	var ru := clampf(world_radius / maxf(0.05, float(m["m_per_u"])), 0.001, 0.16)
	var rv := clampf(world_radius / maxf(0.05, float(m["m_per_v"])), 0.001, 0.16)
	_paint_ellipse(uv, ru, rv, strength, true)


func apply_soap_foam_world(world_pos: Vector3, world_normal: Vector3, world_radius: float) -> void:
	## Exact per-face world-space soap foam coat (consistent width on walls and ground!).
	if is_completed or _mdt == null:
		return
	var local_pos := to_local(world_pos)
	var local_norm := (global_transform.basis.inverse() * world_normal).normalized()
	var m := _world_point_to_uv_and_metrics(local_pos, local_norm)
	var uv: Vector2 = m["uv"]
	if uv.x < 0.0:
		return
	var ru := clampf(world_radius / maxf(0.05, float(m["m_per_u"])), 0.001, 0.16)
	var rv := clampf(world_radius / maxf(0.05, float(m["m_per_v"])), 0.001, 0.16)
	_paint_foam_ellipse(uv, ru, rv)


func apply_soap_foam(world_pos: Vector3, world_normal: Vector3, radius_uv: float) -> void:
	## Coats dirt/sludge with soapy foam so the pressure washer blasts it off ~2x faster.
	if is_completed or _mdt == null:
		return
	var local_pos := to_local(world_pos)
	var local_norm := (global_transform.basis.inverse() * world_normal).normalized()
	var m := _world_point_to_uv_and_metrics(local_pos, local_norm)
	var uv: Vector2 = m["uv"]
	if uv.x < 0.0:
		return
	_paint_foam_ellipse(uv, radius_uv, radius_uv)


func _world_point_to_uv_and_metrics(local_pos: Vector3, local_norm: Vector3) -> Dictionary:
	var best_dist := INF
	var best_uv := Vector2(-1.0, -1.0)
	var best_down := Vector2(0.0, 1.0)
	var best_mpu := _world_span
	var best_mpv := _world_span

	# Fallback closest triangle (regardless of normal) so bevel seams & grazing hits NEVER miss!
	var fb_dist := INF
	var fb_uv := Vector2(-1.0, -1.0)
	var fb_down := Vector2(0.0, 1.0)
	var fb_mpu := _world_span
	var fb_mpv := _world_span

	var g_basis := global_transform.basis
	var local_gravity := (g_basis.inverse() * Vector3.DOWN).normalized()

	for f in range(_tri_count):
		var fn := _mdt.get_face_normal(f)
		var norm_match := fn.dot(local_norm) >= 0.20

		var i0 := _mdt.get_face_vertex(f, 0)
		var i1 := _mdt.get_face_vertex(f, 1)
		var i2 := _mdt.get_face_vertex(f, 2)
		var v0 := _mdt.get_vertex(i0)
		var v1 := _mdt.get_vertex(i1)
		var v2 := _mdt.get_vertex(i2)

		var b := _barycentric(local_pos, v0, v1, v2)
		if b.x >= -0.08 and b.y >= -0.08 and b.z >= -0.08:
			var proj := v0 * b.x + v1 * b.y + v2 * b.z
			var d := local_pos.distance_squared_to(proj)
			var is_better_primary := norm_match and d < best_dist
			var is_better_fb := d < fb_dist
			if is_better_primary or is_better_fb:
				var uv0 := _mdt.get_vertex_uv(i0)
				var uv1 := _mdt.get_vertex_uv(i1)
				var uv2 := _mdt.get_vertex_uv(i2)
				var uv_hit := uv0 * b.x + uv1 * b.y + uv2 * b.z
				var e1 := v1 - v0
				var e2 := v2 - v0
				var we1 := g_basis * e1
				var we2 := g_basis * e2
				var duv1 := uv1 - uv0
				var duv2 := uv2 - uv0

				var mpu := _world_span
				var mpv := _world_span
				var det_uv := duv1.x * duv2.y - duv2.x * duv1.y
				if absf(det_uv) > 1e-8:
					var dp_du := (we1 * duv2.y - we2 * duv1.y) / det_uv
					var dp_dv := (we2 * duv1.x - we1 * duv2.x) / det_uv
					mpu = maxf(0.05, dp_du.length())
					mpv = maxf(0.05, dp_dv.length())

				var down_dir := Vector2(0.0, 1.0)
				var g_tan := local_gravity - fn * local_gravity.dot(fn)
				if g_tan.length_squared() > 0.01:
					g_tan = g_tan.normalized()
					var d00 := e1.dot(e1)
					var d01 := e1.dot(e2)
					var d11 := e2.dot(e2)
					var denom := d00 * d11 - d01 * d01
					if absf(denom) > 1e-6:
						var s := (d11 * g_tan.dot(e1) - d01 * g_tan.dot(e2)) / denom
						var t := (d00 * g_tan.dot(e2) - d01 * g_tan.dot(e1)) / denom
						var g_uv := duv1 * s + duv2 * t
						if g_uv.length_squared() > 1e-6:
							down_dir = g_uv.normalized()

				if is_better_primary:
					best_dist = d
					best_uv = uv_hit
					best_down = down_dir
					best_mpu = mpu
					best_mpv = mpv
				if is_better_fb:
					fb_dist = d
					fb_uv = uv_hit
					fb_down = down_dir
					fb_mpu = mpu
					fb_mpv = mpv

	if best_uv.x >= 0.0:
		return {"uv": best_uv, "down_uv": best_down, "m_per_u": best_mpu, "m_per_v": best_mpv}
	return {"uv": fb_uv, "down_uv": fb_down, "m_per_u": fb_mpu, "m_per_v": fb_mpv}


func _world_point_to_uv(local_pos: Vector3, local_norm: Vector3) -> Vector2:
	var best_dist := INF
	var best_uv := Vector2(-1.0, -1.0)

	for f in range(_tri_count):
		var fn := _mdt.get_face_normal(f)
		if fn.dot(local_norm) < 0.25:
			continue

		var i0 := _mdt.get_face_vertex(f, 0)
		var i1 := _mdt.get_face_vertex(f, 1)
		var i2 := _mdt.get_face_vertex(f, 2)

		var v0 := _mdt.get_vertex(i0)
		var v1 := _mdt.get_vertex(i1)
		var v2 := _mdt.get_vertex(i2)

		var b := _barycentric(local_pos, v0, v1, v2)
		if b.x >= -0.05 and b.y >= -0.05 and b.z >= -0.05:
			var proj := v0 * b.x + v1 * b.y + v2 * b.z
			var d := local_pos.distance_squared_to(proj)
			if d < best_dist:
				best_dist = d
				var uv0 := _mdt.get_vertex_uv(i0)
				var uv1 := _mdt.get_vertex_uv(i1)
				var uv2 := _mdt.get_vertex_uv(i2)
				best_uv = uv0 * b.x + uv1 * b.y + uv2 * b.z

	return best_uv


static func _barycentric(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var v0 := b - a
	var v1 := c - a
	var v2 := p - a
	var d00 := v0.dot(v0)
	var d01 := v0.dot(v1)
	var d11 := v1.dot(v1)
	var d20 := v2.dot(v0)
	var d21 := v2.dot(v1)
	var denom := d00 * d11 - d01 * d01
	if absf(denom) < 1e-6:
		return Vector3(-1.0, -1.0, -1.0)
	var v := (d11 * d20 - d01 * d21) / denom
	var w := (d00 * d21 - d01 * d20) / denom
	var u := 1.0 - v - w
	return Vector3(u, v, w)


func _paint_ellipse(uv: Vector2, rx_uv: float, ry_uv: float, strength: float, is_mop: bool = false, nozzle_pressure: float = 1.0, dist_m: float = 2.0) -> void:
	var cx := int(floorf(uv.x * float(mask_resolution)))
	var cy := int(floorf(uv.y * float(mask_resolution)))
	var rx_px := maxf(0.85, rx_uv * float(mask_resolution))
	var ry_px := maxf(0.85, ry_uv * float(mask_resolution))
	var ix := int(ceilf(rx_px))
	var iy := int(ceilf(ry_px))

	var min_x := maxi(0, cx - ix)
	var max_x := mini(mask_resolution - 1, cx + ix)
	var min_y := maxi(0, cy - iy)
	var max_y := mini(mask_resolution - 1, cy + iy)

	var soap_boost_mult := 1.15
	var soap_fade_mult := 0.65
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		soap_boost_mult = gs.get_soap_boost_mult()
		soap_fade_mult = gs.get_soap_fade_rate()

	var changed := false
	for y in range(min_y, max_y + 1):
		var dy := float(y - cy) / ry_px
		for x in range(min_x, max_x + 1):
			var dx := float(x - cx) / rx_px
			var d_sq := dx * dx + dy * dy
			if d_sq > 1.0:
				continue

			var falloff := maxf(0.28, 1.0 - sqrt(d_sq))
			var px := _mask_image.get_pixel(x, y)
			var cur := px.r
			var sludge := px.g
			var foam := px.b
			var wet := px.a
			# Always soak pixels touched by water/mop even if already clean (does NOT count as grime!)
			var new_wet := maxf(wet, clampf(0.65 + falloff * 0.45, 0.0, 1.0))
			if new_wet > wet + 0.02:
				_wet_coords[y * mask_resolution + x] = true
				_has_wet_pixels = true
			if cur >= 0.99 and sludge <= 0.01 and foam <= 0.01:
				if new_wet != wet:
					_mask_image.set_pixel(x, y, Color(cur, sludge, foam, new_wet))
					changed = true
				continue

			var foam_boost := 1.0 + foam * (soap_boost_mult * (1.35 if is_mop else 1.0))
			# Stubborn grime pressure & proximity gate (Metal rust, PoolTile scale, Grate grease):
			# Wide/distant streams barely scratch stubborn grime unless softened first with Soap Foam!
			var tough_mult := 1.0
			if not is_mop and grime_toughness >= 0.55 and foam < 0.15:
				var req_p := grime_toughness * 0.85
				if nozzle_pressure < req_p:
					tough_mult *= clampf(0.14 + 0.55 * (nozzle_pressure / maxf(0.05, req_p)), 0.14, 0.70)
				if dist_m > 2.4:
					tough_mult *= clampf(1.0 - (dist_m - 2.4) * 0.34, 0.18, 1.0)
			elif foam >= 0.15 and grime_toughness >= 0.35:
				# Soap Foam softens stubborn grime so any nozzle blasts it right off!
				foam_boost *= 1.45
			var eff_strength := strength * foam_boost * tough_mult
			var new_sludge := sludge
			var new_clean := cur
			var new_foam := maxf(0.0, foam - falloff * (0.42 if is_mop else soap_fade_mult))

			if sludge > 0.02:
				var sludge_rate := 2.45 if is_mop else 1.85
				var clean_sludge_rate := 0.95 if is_mop else 0.68
				new_sludge = maxf(0.0, sludge - falloff * eff_strength * sludge_rate)
				new_clean = clampf(cur + falloff * eff_strength * clean_sludge_rate, 0.0, 1.0)
			else:
				new_clean = clampf(cur + falloff * eff_strength, 0.0, 1.0)

			if new_clean != cur or new_sludge != sludge or new_foam != foam or new_wet != wet:
				if cur < 0.85 and new_clean >= 0.85:
					_cleaned_count += 1
				_mask_image.set_pixel(x, y, Color(new_clean, new_sludge, new_foam, new_wet))
				changed = true

	if changed:
		_dirty_tex = true


func _is_bucket_specialty() -> bool:
	var tl := surface_title.to_lower()
	return (
		surface_style == 6 or surface_style == 9
		or tl.find("planter") >= 0 or tl.find("pot") >= 0 or tl.find("shrub") >= 0
		or tl.find("soil") >= 0 or tl.find("bush") >= 0 or tl.find("hedge") >= 0
	)


func _paint_slosh(uv: Vector2, down_uv: Vector2, radius_uv: float, sludge_mult: float = 1.0) -> void:
	var side_uv := Vector2(-down_uv.y, down_uv.x)
	var cx := int(uv.x * float(mask_resolution))
	var cy := int(uv.y * float(mask_resolution))
	var is_planter_rinse := _is_bucket_specialty()
	var r_px := maxi(2, int(ceilf(radius_uv * (1.35 if is_planter_rinse else 1.0) * float(mask_resolution))))
	var reach_px := int(ceilf(float(r_px) * 2.1))

	var min_x := maxi(0, cx - reach_px)
	var max_x := mini(mask_resolution - 1, cx + reach_px)
	var min_y := maxi(0, cy - reach_px)
	var max_y := mini(mask_resolution - 1, cy + reach_px)

	var moved_dirt := 0.0
	var changed := false
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var delta := Vector2(float(x - cx), float(y - cy))
			var along := delta.dot(down_uv) / float(r_px) # negative = above splash, positive = below
			var across := absf(delta.dot(side_uv)) / float(r_px)
			if across > 1.05 or along < -1.05 or along > 2.05:
				continue

			var px := _mask_image.get_pixel(x, y)
			var cur := px.r
			var sludge := px.g
			var foam := px.b

			# Bucket specialty on Planters, Pots, Soil & Foliage: deep flushing drench with ZERO sludge mess!
			if is_planter_rinse:
				var d_rad := sqrt(across * across + along * along * 0.45)
				if d_rad > 1.15:
					continue
				var flush := clampf((1.15 - d_rad) * 0.92, 0.0, 0.95)
				var nc_p := clampf(cur + flush, 0.0, 1.0)
				var ns_p := maxf(0.0, sludge - flush)
				if cur < 0.85 and nc_p >= 0.85:
					_cleaned_count += 1
				_mask_image.set_pixel(x, y, Color(nc_p, ns_p, maxf(0.0, foam - 0.2), 1.0))
				_wet_coords[y * mask_resolution + x] = true
				_has_wet_pixels = true
				changed = true
				continue

			# Streaky drip modulation
			var drip := 0.72 + 0.28 * sin(float(x) * 0.85 + float(y) * 0.25)
			if along < 0.15:
				# Upper splash rinses grime downward slightly (leaves streaky damp marks)
				var w := (1.0 - across) * (1.0 - absf(along + 0.45) / 0.75) * drip
				if w <= 0.0:
					continue
				var rinse := clampf(w * 0.48, 0.0, 0.52)
				var new_clean := clampf(cur + rinse, 0.0, 1.0)
				var new_sludge := maxf(0.0, sludge - rinse * 0.4)
				moved_dirt += maxf(0.0, new_clean - cur)
				if cur < 0.85 and new_clean >= 0.85:
					_cleaned_count += 1
				_mask_image.set_pixel(x, y, Color(new_clean, new_sludge, maxf(0.0, foam - 0.3), 1.0))
				_wet_coords[y * mask_resolution + x] = true
				_has_wet_pixels = true
				changed = true
			else:
				# Lower run-off pools grime and thickens it into darker heavy sludge!
				var band_t := (along - 0.15) / 1.90
				var width_allow := lerpf(1.05, 0.65, band_t)
				if across > width_allow:
					continue
				var pool_w := (1.0 - across / width_allow) * sin(clampf(band_t, 0.0, 1.0) * PI) * drip
				if pool_w <= 0.02:
					continue
				var new_clean := clampf(cur - pool_w * 0.68 * sludge_mult, 0.0, 1.0)
				var new_sludge := clampf(sludge + pool_w * 0.88 * sludge_mult, 0.0, 1.0)
				if cur >= 0.85 and new_clean < 0.85:
					_cleaned_count = maxi(0, _cleaned_count - 1)
				_mask_image.set_pixel(x, y, Color(new_clean, new_sludge, maxf(0.0, foam - 0.25), 1.0))
				_wet_coords[y * mask_resolution + x] = true
				_has_wet_pixels = true
				changed = true

	if changed:
		_dirty_tex = true


func _paint_foam_ellipse(uv: Vector2, rx_uv: float, ry_uv: float) -> void:
	var cx := int(floorf(uv.x * float(mask_resolution)))
	var cy := int(floorf(uv.y * float(mask_resolution)))
	var rx_px := maxf(1.0, rx_uv * float(mask_resolution))
	var ry_px := maxf(1.0, ry_uv * float(mask_resolution))
	var ix := int(ceilf(rx_px))
	var iy := int(ceilf(ry_px))

	var min_x := maxi(0, cx - ix)
	var max_x := mini(mask_resolution - 1, cx + ix)
	var min_y := maxi(0, cy - iy)
	var max_y := mini(mask_resolution - 1, cy + iy)

	var changed := false
	for y in range(min_y, max_y + 1):
		var dy := float(y - cy) / ry_px
		for x in range(min_x, max_x + 1):
			var dx := float(x - cx) / rx_px
			var d_sq := dx * dx + dy * dy
			if d_sq > 1.0:
				continue
			var falloff := maxf(0.35, 1.0 - sqrt(d_sq))
			var px := _mask_image.get_pixel(x, y)
			if px.r >= 0.98:
				continue
			var new_foam := clampf(px.b + falloff * 0.92, 0.0, 1.0)
			var new_wet := maxf(px.a, 0.45)
			if new_foam > px.b or new_wet > px.a:
				_mask_image.set_pixel(x, y, Color(px.r, px.g, new_foam, new_wet))
				_wet_coords[y * mask_resolution + x] = true
				_has_wet_pixels = true
				changed = true

	if changed:
		_dirty_tex = true


func _complete_surface() -> void:
	is_completed = true
	# Preserve wetness visually so freshly completed surfaces glisten wet and dry off naturally!
	var res := mask_resolution
	for y in range(res):
		for x in range(res):
			var w := _mask_image.get_pixel(x, y).a
			_mask_image.set_pixel(x, y, Color(1.0, 0.0, 0.0, w))
	_mask_texture.update(_mask_image)
	_dirty_tex = false
	_cleaned_count = _total_reachable if _total_reachable > 0 else _total_pixels
	_flash_timer = 1.0
	if _vision_mat:
		_vision_mat.set_shader_parameter("is_completed", 1.0)
	progress_changed.emit(surface_title, 1.0)
	completed.emit(surface_title)


static func _build_atlas_box_mesh(size: Vector3) -> ArrayMesh:
	## Builds a box whose 6 faces occupy a 3x2 UV atlas so spraying one face never cleans another.
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var faces := [
		# [normal, right, up, center, tile_x, tile_y]
		[Vector3(0, 0, 1), Vector3(hx, 0, 0), Vector3(0, hy, 0), Vector3(0, 0, hz), 0, 0],
		[Vector3(0, 0, -1), Vector3(-hx, 0, 0), Vector3(0, hy, 0), Vector3(0, 0, -hz), 1, 0],
		[Vector3(1, 0, 0), Vector3(0, 0, -hz), Vector3(0, hy, 0), Vector3(hx, 0, 0), 2, 0],
		[Vector3(-1, 0, 0), Vector3(0, 0, hz), Vector3(0, hy, 0), Vector3(-hx, 0, 0), 0, 1],
		[Vector3(0, 1, 0), Vector3(hx, 0, 0), Vector3(0, 0, -hz), Vector3(0, hy, 0), 1, 1],
		[Vector3(0, -1, 0), Vector3(hx, 0, 0), Vector3(0, 0, hz), Vector3(0, -hy, 0), 2, 1],
	]

	var tw := 1.0 / 3.0
	var th := 0.5
	var pad := 0.002

	for f in faces:
		var n: Vector3 = f[0]
		var r: Vector3 = f[1]
		var u: Vector3 = f[2]
		var c: Vector3 = f[3]
		var tx: float = float(f[4]) * tw
		var ty: float = float(f[5]) * th

		var p0 := c - r - u
		var p1 := c + r - u
		var p2 := c + r + u
		var p3 := c - r + u

		var uv0 := Vector2(tx + pad, ty + th - pad)
		var uv1 := Vector2(tx + tw - pad, ty + th - pad)
		var uv2 := Vector2(tx + tw - pad, ty + pad)
		var uv3 := Vector2(tx + pad, ty + pad)

		# Godot 4 uses clockwise front-face winding when viewed from outside (+n).
		st.set_normal(n); st.set_uv(uv0); st.add_vertex(p0)
		st.set_normal(n); st.set_uv(uv2); st.add_vertex(p2)
		st.set_normal(n); st.set_uv(uv1); st.add_vertex(p1)

		st.set_normal(n); st.set_uv(uv0); st.add_vertex(p0)
		st.set_normal(n); st.set_uv(uv3); st.add_vertex(p3)
		st.set_normal(n); st.set_uv(uv2); st.add_vertex(p2)

	return st.commit()


static func _build_glass_pane_mesh(size: Vector3) -> ArrayMesh:
	## Single-sided +Z pane covering the full UV mask so spraying from outside reaches 100%.
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_emit_quad_cw(
		st,
		Vector3(-hx, -hy, 0.0),
		Vector3(hx, -hy, 0.0),
		Vector3(hx, hy, 0.0),
		Vector3(-hx, hy, 0.0),
		Vector2(0.002, 0.998),
		Vector2(0.998, 0.998),
		Vector2(0.998, 0.002),
		Vector2(0.002, 0.002),
		Vector3(0.0, 0.0, 1.0)
	)
	return st.commit()


static func _emit_quad_cw(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, uv0: Vector2, uv1: Vector2, uv2: Vector2, uv3: Vector2, n: Vector3) -> void:
	st.set_normal(n); st.set_uv(uv0); st.add_vertex(p0)
	st.set_normal(n); st.set_uv(uv2); st.add_vertex(p2)
	st.set_normal(n); st.set_uv(uv1); st.add_vertex(p1)

	st.set_normal(n); st.set_uv(uv0); st.add_vertex(p0)
	st.set_normal(n); st.set_uv(uv3); st.add_vertex(p3)
	st.set_normal(n); st.set_uv(uv2); st.add_vertex(p2)


static func _build_cylinder_mesh(r_top: float, r_bot: float, height: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hy := height * 0.5
	var n_segs := maxi(6, segs)

	for i in range(n_segs):
		var a0 := (float(i) / float(n_segs)) * TAU
		var a1 := (float(i + 1) / float(n_segs)) * TAU
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)

		var b0 := Vector3(c0 * r_bot, -hy, s0 * r_bot)
		var b1 := Vector3(c1 * r_bot, -hy, s1 * r_bot)
		var u0 := Vector3(c0 * r_top, hy, s0 * r_top)
		var u1 := Vector3(c1 * r_top, hy, s1 * r_top)

		var slope_y := (r_bot - r_top) / maxf(0.001, height)
		var n0 := Vector3(c0, slope_y, s0).normalized()
		var n1 := Vector3(c1, slope_y, s1).normalized()

		var tu0 := lerpf(0.01, 0.99, float(i) / float(n_segs))
		var tu1 := lerpf(0.01, 0.99, float(i + 1) / float(n_segs))

		st.set_normal(n0); st.set_uv(Vector2(tu0, 0.64)); st.add_vertex(b0)
		st.set_normal(n1); st.set_uv(Vector2(tu1, 0.64)); st.add_vertex(b1)
		st.set_normal(n1); st.set_uv(Vector2(tu1, 0.01)); st.add_vertex(u1)

		st.set_normal(n0); st.set_uv(Vector2(tu0, 0.64)); st.add_vertex(b0)
		st.set_normal(n1); st.set_uv(Vector2(tu1, 0.01)); st.add_vertex(u1)
		st.set_normal(n0); st.set_uv(Vector2(tu0, 0.01)); st.add_vertex(u0)

		if r_top > 0.001:
			var tc := Vector2(0.25, 0.82)
			var tp0 := tc + Vector2(c0, s0) * 0.16
			var tp1 := tc + Vector2(c1, s1) * 0.16
			st.set_normal(Vector3.UP); st.set_uv(tc); st.add_vertex(Vector3(0, hy, 0))
			st.set_normal(Vector3.UP); st.set_uv(tp0); st.add_vertex(u0)
			st.set_normal(Vector3.UP); st.set_uv(tp1); st.add_vertex(u1)

		if r_bot > 0.001:
			var bc := Vector2(0.75, 0.82)
			var bp0 := bc + Vector2(c0, s0) * 0.16
			var bp1 := bc + Vector2(c1, s1) * 0.16
			st.set_normal(Vector3.DOWN); st.set_uv(bc); st.add_vertex(Vector3(0, -hy, 0))
			st.set_normal(Vector3.DOWN); st.set_uv(bp1); st.add_vertex(b1)
			st.set_normal(Vector3.DOWN); st.set_uv(bp0); st.add_vertex(b0)

	return st.commit()


static func _build_lathe_mesh(profile: PackedVector2Array, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_segs := maxi(8, segs)
	var rings := profile.size()

	for r in range(rings - 1):
		var r0 := profile[r].x
		var y0 := profile[r].y
		var r1 := profile[r + 1].x
		var y1 := profile[r + 1].y
		var v0 := lerpf(0.98, 0.02, float(r) / float(rings - 1))
		var v1 := lerpf(0.98, 0.02, float(r + 1) / float(rings - 1))

		var dr := r1 - r0
		var dy := y1 - y0
		var seg_len := sqrt(dr * dr + dy * dy)
		var nr := dy / maxf(0.0001, seg_len)
		var ny := -dr / maxf(0.0001, seg_len)

		for i in range(n_segs):
			var a0 := (float(i) / float(n_segs)) * TAU
			var a1 := (float(i + 1) / float(n_segs)) * TAU
			var c0 := cos(a0); var s0 := sin(a0)
			var c1 := cos(a1); var s1 := sin(a1)

			var p00 := Vector3(c0 * r0, y0, s0 * r0)
			var p10 := Vector3(c1 * r0, y0, s1 * r0)
			var p01 := Vector3(c0 * r1, y1, s0 * r1)
			var p11 := Vector3(c1 * r1, y1, s1 * r1)

			var n0 := Vector3(c0 * nr, ny, s0 * nr).normalized()
			var n1 := Vector3(c1 * nr, ny, s1 * nr).normalized()

			var u0 := lerpf(0.01, 0.99, float(i) / float(n_segs))
			var u1 := lerpf(0.01, 0.99, float(i + 1) / float(n_segs))

			if r0 > 0.001 or r1 > 0.001:
				if r0 <= 0.001:
					st.set_normal(n0); st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
					st.set_normal(n1); st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)
					st.set_normal(n0); st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)
				elif r1 <= 0.001:
					st.set_normal(n0); st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
					st.set_normal(n1); st.set_uv(Vector2(u1, v0)); st.add_vertex(p10)
					st.set_normal(n0); st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)
				else:
					st.set_normal(n0); st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
					st.set_normal(n1); st.set_uv(Vector2(u1, v0)); st.add_vertex(p10)
					st.set_normal(n1); st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)

					st.set_normal(n0); st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
					st.set_normal(n1); st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)
					st.set_normal(n0); st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)

	return st.commit()


static func _build_bevel_box_mesh(size: Vector3, bevel: float) -> ArrayMesh:
	var b := minf(bevel, minf(size.x, minf(size.y, size.z)) * 0.28)
	if b <= 0.001:
		return _build_atlas_box_mesh(size)

	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var ix := hx - b
	var iy := hy - b
	var iz := hz - b

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 6 main inset faces in 3x2 atlas
	var faces := [
		[Vector3(0, 0, 1), Vector3(ix, 0, 0), Vector3(0, iy, 0), Vector3(0, 0, hz), 0, 0],
		[Vector3(0, 0, -1), Vector3(-ix, 0, 0), Vector3(0, iy, 0), Vector3(0, 0, -hz), 1, 0],
		[Vector3(1, 0, 0), Vector3(0, 0, -iz), Vector3(0, iy, 0), Vector3(hx, 0, 0), 2, 0],
		[Vector3(-1, 0, 0), Vector3(0, 0, iz), Vector3(0, iy, 0), Vector3(-hx, 0, 0), 0, 1],
		[Vector3(0, 1, 0), Vector3(ix, 0, 0), Vector3(0, 0, -iz), Vector3(0, hy, 0), 1, 1],
		[Vector3(0, -1, 0), Vector3(ix, 0, 0), Vector3(0, 0, iz), Vector3(0, -hy, 0), 2, 1],
	]

	var tw := 1.0 / 3.0
	var th := 0.42 # Leave v=[0.84..1.0] dedicated to bevel strips so bevels NEVER overlap the -Z main face!
	var pad := 0.014

	for f in faces:
		var n: Vector3 = f[0]
		var r: Vector3 = f[1]
		var u: Vector3 = f[2]
		var c: Vector3 = f[3]
		var tx: float = float(f[4]) * tw
		var ty: float = float(f[5]) * th
		_emit_quad_cw(st, c - r - u, c + r - u, c + r + u, c - r + u,
			Vector2(tx + pad, ty + th - pad), Vector2(tx + tw - pad, ty + th - pad),
			Vector2(tx + tw - pad, ty + pad), Vector2(tx + pad, ty + pad), n)

	# 12 chamfered edge strips + 8 corner triangles mapped to dedicated bottom strip (v=[0.86..0.98])
	var buv0 := Vector2(0.02, 0.98)
	var buv1 := Vector2(0.98, 0.98)
	var buv2 := Vector2(0.98, 0.86)
	var buv3 := Vector2(0.02, 0.86)

	# Top 4 edges
	_emit_quad_cw(st, Vector3(-ix, iy, hz), Vector3(ix, iy, hz), Vector3(ix, hy, iz), Vector3(-ix, hy, iz), buv0, buv1, buv2, buv3, Vector3(0, 1, 1).normalized())
	_emit_quad_cw(st, Vector3(ix, iy, -hz), Vector3(-ix, iy, -hz), Vector3(-ix, hy, -iz), Vector3(ix, hy, -iz), buv0, buv1, buv2, buv3, Vector3(0, 1, -1).normalized())
	_emit_quad_cw(st, Vector3(hx, iy, iz), Vector3(hx, iy, -iz), Vector3(ix, hy, -iz), Vector3(ix, hy, iz), buv0, buv1, buv2, buv3, Vector3(1, 1, 0).normalized())
	_emit_quad_cw(st, Vector3(-hx, iy, -iz), Vector3(-hx, iy, iz), Vector3(-ix, hy, iz), Vector3(-ix, hy, -iz), buv0, buv1, buv2, buv3, Vector3(-1, 1, 0).normalized())

	# Bottom 4 edges
	_emit_quad_cw(st, Vector3(-ix, -hy, iz), Vector3(ix, -hy, iz), Vector3(ix, -iy, hz), Vector3(-ix, -iy, hz), buv0, buv1, buv2, buv3, Vector3(0, -1, 1).normalized())
	_emit_quad_cw(st, Vector3(ix, -hy, -iz), Vector3(-ix, -hy, -iz), Vector3(-ix, -iy, -hz), Vector3(ix, -iy, -hz), buv0, buv1, buv2, buv3, Vector3(0, -1, -1).normalized())
	_emit_quad_cw(st, Vector3(ix, -hy, iz), Vector3(ix, -hy, -iz), Vector3(hx, -iy, -iz), Vector3(hx, -iy, iz), buv0, buv1, buv2, buv3, Vector3(1, -1, 0).normalized())
	_emit_quad_cw(st, Vector3(-ix, -hy, -iz), Vector3(-ix, -hy, iz), Vector3(-hx, -iy, iz), Vector3(-hx, -iy, -iz), buv0, buv1, buv2, buv3, Vector3(-1, -1, 0).normalized())

	# Vertical 4 edges
	_emit_quad_cw(st, Vector3(ix, -iy, hz), Vector3(hx, -iy, iz), Vector3(hx, iy, iz), Vector3(ix, iy, hz), buv0, buv1, buv2, buv3, Vector3(1, 0, 1).normalized())
	_emit_quad_cw(st, Vector3(hx, -iy, -iz), Vector3(ix, -iy, -hz), Vector3(ix, iy, -hz), Vector3(hx, iy, -iz), buv0, buv1, buv2, buv3, Vector3(1, 0, -1).normalized())
	_emit_quad_cw(st, Vector3(-ix, -iy, -hz), Vector3(-hx, -iy, -iz), Vector3(-hx, iy, -iz), Vector3(-ix, iy, -hz), buv0, buv1, buv2, buv3, Vector3(-1, 0, -1).normalized())
	_emit_quad_cw(st, Vector3(-hx, -iy, iz), Vector3(-ix, -iy, hz), Vector3(-ix, iy, hz), Vector3(-hx, iy, iz), buv0, buv1, buv2, buv3, Vector3(-1, 0, 1).normalized())

	# 8 corner triangles
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var cn := Vector3(sx, sy, sz).normalized()
				var vx := Vector3(sx * hx, sy * iy, sz * iz)
				var vy := Vector3(sx * ix, sy * hy, sz * iz)
				var vz := Vector3(sx * ix, sy * iy, sz * hz)
				if sx * sy * sz > 0.0:
					st.set_normal(cn); st.set_uv(buv0); st.add_vertex(vx)
					st.set_normal(cn); st.set_uv(buv2); st.add_vertex(vz)
					st.set_normal(cn); st.set_uv(buv1); st.add_vertex(vy)
				else:
					st.set_normal(cn); st.set_uv(buv0); st.add_vertex(vx)
					st.set_normal(cn); st.set_uv(buv1); st.add_vertex(vy)
					st.set_normal(cn); st.set_uv(buv2); st.add_vertex(vz)

	return st.commit()


static func _build_slats_mesh(size: Vector3, count: int, gap: float) -> ArrayMesh:
	var n_slats := maxi(2, count)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var split_z := size.z >= size.y
	var total_span := size.z if split_z else size.y
	var slat_span := (total_span - gap * float(n_slats - 1)) / float(n_slats)
	slat_span = maxf(0.02, slat_span)

	var band_h := 1.0 / float(n_slats)
	var tw := 1.0 / 6.0

	for s in range(n_slats):
		var offset := -total_span * 0.5 + slat_span * 0.5 + float(s) * (slat_span + gap)
		var c_off := Vector3(0, 0, offset) if split_z else Vector3(0, offset, 0)
		var hx := size.x * 0.5
		var hy := (size.y * 0.5) if split_z else (slat_span * 0.5)
		var hz := (slat_span * 0.5) if split_z else (size.z * 0.5)

		var faces := [
			[Vector3(0, 0, 1), Vector3(hx, 0, 0), Vector3(0, hy, 0), c_off + Vector3(0, 0, hz), 0],
			[Vector3(0, 0, -1), Vector3(-hx, 0, 0), Vector3(0, hy, 0), c_off + Vector3(0, 0, -hz), 1],
			[Vector3(1, 0, 0), Vector3(0, 0, -hz), Vector3(0, hy, 0), c_off + Vector3(hx, 0, 0), 2],
			[Vector3(-1, 0, 0), Vector3(0, 0, hz), Vector3(0, hy, 0), c_off + Vector3(-hx, 0, 0), 3],
			[Vector3(0, 1, 0), Vector3(hx, 0, 0), Vector3(0, 0, -hz), c_off + Vector3(0, hy, 0), 4],
			[Vector3(0, -1, 0), Vector3(hx, 0, 0), Vector3(0, 0, hz), c_off + Vector3(0, -hy, 0), 5],
		]
		var ty := float(s) * band_h
		var pad := 0.002
		for f in faces:
			var n: Vector3 = f[0]
			var r: Vector3 = f[1]
			var u: Vector3 = f[2]
			var c: Vector3 = f[3]
			var tx: float = float(f[4]) * tw
			_emit_quad_cw(st, c - r - u, c + r - u, c + r + u, c - r + u,
				Vector2(tx + pad, ty + band_h - pad), Vector2(tx + tw - pad, ty + band_h - pad),
				Vector2(tx + tw - pad, ty + pad), Vector2(tx + pad, ty + pad), n)

	return st.commit()
