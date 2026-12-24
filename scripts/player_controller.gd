class_name PlayerController
extends CharacterBody3D

## First-person multi-tool cleaning controller:
##   1 = Pressure Washer (4 nozzles, H/V fan, zero-parallax volumetric jet + splash/mist)
##   2 = Water Bucket (sloshes water, rinsing top lightly while thickening grime lower!)
##   3 = Soap Foam Cannon (coats grime/sludge in suds so washer blasts it ~2x faster!)

signal nozzle_changed(nozzle_name: String, index: int)
signal fan_orientation_changed(is_vertical: bool)
signal tool_changed(tool_name: String, tool_idx: int)
signal target_changed(surface_name: String, ratio: float, in_range: bool)
signal bot_status_changed(current_name: String, cur_ratio: float, next_list: String)
signal demo_recording_changed(is_recording: bool, sample_count: int, save_path: String)

enum ToolType { WASHER = 0, BUCKET = 1, FOAM = 2, MOP = 3 }

const TOOL_NAMES := ["Pressure Washer", "Water Bucket", "Soap Foam", "Scrub Mop"]

const NOZZLES := [
	{"name": "0° Pinpoint", "world_radius": 0.088, "strength": 0.88, "spread_deg": 0.4, "rays": 1, "range": 10.5, "falloff_exp": 0.65, "min_falloff": 0.48, "tightness": 0.96, "pitch_hz": 1.45, "color": Color(0.95, 0.28, 0.24)},
	{"name": "15° Narrow", "world_radius": 0.148, "strength": 0.80, "spread_deg": 1.8, "rays": 3, "range": 9.2, "falloff_exp": 1.05, "min_falloff": 0.34, "tightness": 0.76, "pitch_hz": 1.18, "color": Color(0.96, 0.78, 0.20)},
	{"name": "25° Medium", "world_radius": 0.230, "strength": 0.68, "spread_deg": 3.4, "rays": 5, "range": 8.0, "falloff_exp": 1.45, "min_falloff": 0.24, "tightness": 0.54, "pitch_hz": 0.96, "color": Color(0.28, 0.84, 0.42)},
	{"name": "40° Wide", "world_radius": 0.480, "strength": 0.48, "spread_deg": 9.6, "rays": 9, "range": 6.4, "falloff_exp": 1.85, "min_falloff": 0.14, "tightness": 0.28, "pitch_hz": 0.76, "color": Color(0.92, 0.95, 0.98)},
]

@export var move_speed: float = 4.2
@export var touch_look_sensitivity: float = 0.0028
@export var aim_stick_speed: float = 2.2
@export var mouse_look_sensitivity: float = 0.0024

@onready var camera: Camera3D = $Camera3D
@onready var wand_pivot: Node3D = $Camera3D/WandPivot
@onready var wand_mesh: MeshInstance3D = $Camera3D/WandPivot/WandMesh
@onready var nozzle_tip: Node3D = $Camera3D/WandPivot/NozzleTip
@onready var spray_particles: CPUParticles3D = $Camera3D/WandPivot/NozzleTip/SprayParticles
@onready var nozzle_ring: MeshInstance3D = $Camera3D/WandPivot/NozzleRing

var _yaw: float = 0.0
var _pitch: float = -0.04
var _move_input: Vector2 = Vector2.ZERO
var _aim_input: Vector2 = Vector2.ZERO
var _is_spraying: bool = false
var _tool_idx: int = ToolType.WASHER
var _nozzle_idx: int = 2
var _fan_vertical: bool = false
var _spray_accum: float = 0.0
var _wand_base_pos: Vector3 = Vector3(0.26, -0.22, -0.45)
var _recoil_t: float = 0.0

var _invert_y: bool = false
var _sens_mult: float = 1.0

# Bucket swing state
var _bucket_node: Node3D
var _bucket_water: MeshInstance3D
var _bucket_cooldown: float = 0.0
var _bucket_swing_t: float = 0.0
var _bucket_particles: CPUParticles3D

# Foam bottle attachment
var _foam_bottle: MeshInstance3D
var _foam_particles: CPUParticles3D

# Scrub Mop attachment (Tool 4, unlocked in Store)
var _mop_node: Node3D
var _mop_scrub_t: float = 0.0

# Auto-Clean Bot state (runs only when GameState.bot_active == true)
var _bot_target: CleanableSurface
var _bot_target_pos: Vector3 = Vector3.ZERO
var _bot_retarget_t: float = 0.0
var _bot_stuck_t: float = 0.0
var _bot_strafe_t: float = 0.0
var _bot_strafe_dir: float = 1.0
var _bot_last_pos: Vector3 = Vector3.ZERO
var _bot_progress_anchor: Vector3 = Vector3.ZERO
var _bot_progress_t: float = 0.0
var _bot_loop_anchor: Vector3 = Vector3.ZERO
var _bot_loop_t: float = 0.0
var _bot_transit_total_t: float = 0.0
var _bot_stall_t: float = 0.0
var _bot_last_ratio: float = 0.0
var _bot_skip: Dictionary = {} # instance_id -> remaining cooldown seconds
var _bot_skip_count: Dictionary = {} # instance_id -> progressive skip counter
var _bot_sweep_t: float = 0.0
var _bot_queue: Array[CleanableSurface] = []
var _bot_orbit_angle: float = 0.0
var _bot_hud_t: float = 0.0
var _bot_aim_pos: Vector3 = Vector3.ZERO
var _bot_aim_inited: bool = false
var _bot_vel: Vector3 = Vector3.ZERO
var _bot_spray_hold_t: float = 0.0
# 360° Navigable Sightline Ring & Coverage Planner (24 angles = 15° steps around each prop!)
const BOT_RING_SLOTS := 24
var _bot_ring: Array[Dictionary] = [] # [{slot, angle, pos, eye, valid, tried}]
var _bot_ring_valid_count: int = 0
var _bot_ring_center: Vector3 = Vector3.ZERO
var _bot_ring_goal_slot: int = -1
var _bot_ring_path: Array[int] = [] # Navigable arc waypoints from current slot to goal slot
var _bot_facing_dirty: bool = true
var _bot_view_stall_t: float = 0.0
var _bot_transit_t: float = 0.0
var _bot_orbit_moving: bool = false
var _bot_wall_norm: Vector3 = Vector3.ZERO
var _bot_foam_t: float = 0.0
var _bot_foam_done: Dictionary = {} # instance_id -> true once pre-foamed
var _bot_probe_sphere: SphereShape3D
var _bot_profile: BotProfile = null
var _bot_rng := RandomNumberGenerator.new()
var _bot_standoff_jitter: float = 0.0
var _bot_dir_flip: float = 1.0
var _bot_active_cluster_id: int = -1
var _bot_admire_t: float = 0.0
var _bot_admire_total: float = 0.0
var _bot_admire_center: Vector3 = Vector3.ZERO
var _bot_admire_label: String = ""
var _bot_admire_count: int = 0
var _bot_blocked_t: float = 0.0
var _wand_pullback_t: float = 0.0
var _wand_blocked: bool = false
var _wand_blocked_surf: CleanableSurface = null
var _wand_probe_sphere: SphereShape3D = null
var _nav_agent: NavigationAgent3D = null
var _nav_bake_attempted: bool = false
var _nav_path: PackedVector3Array = PackedVector3Array()
var _nav_path_idx: int = 0
var _nav_path_goal: Vector3 = Vector3(1e9, 0.0, 1e9)
var _nav_repath_t: float = 0.0
var _nav_escape_t: float = 0.0
var _nav_escape_goal: Vector3 = Vector3.ZERO
var _nav_escape_origin: Vector3 = Vector3.ZERO
var _nav_escape_last_dir: Vector3 = Vector3.ZERO
var _nav_escape_fail_count: int = 0
var _nav_escape_sphere: SphereShape3D = null
var _bot_last_move_dir: Vector3 = Vector3.ZERO

# Rich behavioral demo recorder (user://bot_demo.jsonl, toggled via F9 or Pause Menu)
const DEMO_SAVE_PATH := "user://bot_demo.jsonl"
const STUCK_TELEMETRY_PATH := "user://bot_stuck_telemetry.jsonl"
var _demo_rec: bool = false
var _demo_file: FileAccess = null
var _demo_t: float = 0.0
var _demo_accum: float = 0.0
var _demo_samples: int = 0
var _demo_last_yaw: float = 0.0
var _demo_last_pitch: float = 0.0
var _demo_last_hit_pos: Vector3 = Vector3.ZERO
var _demo_has_last_hit: bool = false
var _demo_last_surf_id: int = 0
var _demo_last_surf_name: String = ""
var _demo_last_surf_ratio: float = 0.0
var _demo_surf_enter_t: float = 0.0
var _demo_spray_start_t: float = 0.0
var _demo_last_vision: int = 0
var _demo_last_hit_surf: CleanableSurface = null
var _demo_last_hit_valid: bool = false
var _demo_last_hit_dict: Dictionary = {}
var _demo_last_surf_completed_id: int = 0

# Dynamic spray VFX nodes
var _jet_mesh_inst: MeshInstance3D
var _jet_mat: ShaderMaterial
var _impact_quad: MeshInstance3D
var _impact_mat: ShaderMaterial
var _splash_particles: CPUParticles3D
var _mist_particles: CPUParticles3D

# Procedural audio (pressure washer hiss, bucket slosh, completion chime)
var _spray_audio: AudioStreamPlayer
var _spray_pb: AudioStreamGeneratorPlayback
var _audio_gain: float = 0.0
var _audio_lp: float = 0.0
var _audio_phase: float = 0.0
var _slosh_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

var _chime_audio: AudioStreamPlayer
var _chime_pb: AudioStreamGeneratorPlayback
var _chime_timer: float = 0.0
var _chime_phase1: float = 0.0
var _chime_phase2: float = 0.0

var _last_target_name: String = ""
var _last_target_ratio: float = -1.0
var _last_in_range: bool = false


func _ready() -> void:
	_rng.randomize()
	_yaw = rotation.y
	if camera:
		_pitch = camera.rotation.x
	if wand_pivot:
		_wand_base_pos = wand_pivot.position
	_apply_settings()
	_setup_nav_agent()
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		gs.settings_changed.connect(_apply_settings)
		if gs.has_signal("bot_config_changed"):
			gs.bot_config_changed.connect(_on_bot_config_changed)
		_bot_profile = gs.get_active_bot_profile()
	if _bot_profile == null:
		_bot_profile = BotProfile.create_default_pro()
	_bot_rng.seed = 9001
	_setup_spray_fx()
	_setup_extra_tools()
	_setup_audio()
	_apply_nozzle_visuals()
	_apply_tool_visuals()


func _setup_nav_agent() -> void:
	# We query NavigationServer3D.map_get_path() directly with exact XZ feet position
	# (avoids NavigationAgent3D vertical capsule-center offset bug & keeps zero extra nodes!).
	_nav_agent = null


func _on_bot_config_changed() -> void:
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		_bot_profile = gs.get_active_bot_profile()
		if str(gs.bot_pinned_target) != "":
			var pin_title: String = str(gs.bot_pinned_target)
			for node in get_tree().get_nodes_in_group("cleanable"):
				if node is CleanableSurface and not (node as CleanableSurface).is_completed and (node as CleanableSurface).surface_title == pin_title:
					_bot_target = null
					_bot_active_cluster_id = _get_object_cluster_id(node as CleanableSurface)
					_bot_queue.insert(0, node as CleanableSurface)
					gs.bot_pinned_target = ""
					return
	_bot_queue.clear()
	_bot_target = null
	_bot_active_cluster_id = -1


func _get_bot_profile() -> BotProfile:
	if _bot_profile == null:
		if has_node("/root/GameState"):
			_bot_profile = get_node("/root/GameState").get_active_bot_profile()
		if _bot_profile == null:
			_bot_profile = BotProfile.create_default_pro()
	return _bot_profile


func _ensure_navmesh_baked() -> void:
	if _nav_bake_attempted or get_tree() == null or get_tree().current_scene == null:
		return
	if LevelNavBaker.is_nav_ready(get_world_3d()):
		_nav_bake_attempted = true
		return
	_nav_bake_attempted = true
	if get_tree().current_scene is Node3D:
		LevelNavBaker.bake_level_navmesh(get_tree().current_scene as Node3D, true)


func _nav_steer_toward(goal_world: Vector3) -> Vector3:
	## Stateful full-path NavMesh follower:
	##   - Caches the computed path and advances strictly waypoint-by-waypoint (0.34m arrival radius),
	##     NEVER skipping corner waypoints (prevents cutting diagonally back into V-pockets!).
	##   - Repaths only when goal shifts > 0.75m, path finishes, or every 0.75s.
	if LevelNavBaker.is_nav_ready(get_world_3d()):
		var goal_flat := Vector2(goal_world.x, goal_world.z)
		var prev_flat := Vector2(_nav_path_goal.x, _nav_path_goal.z)
		var need_repath := _nav_path.is_empty() or _nav_path_idx >= _nav_path.size() or _nav_repath_t <= 0.0 or goal_flat.distance_to(prev_flat) > 0.75
		if need_repath:
			var map_rid := get_world_3d().get_navigation_map()
			var feet := Vector3(global_position.x, maxf(0.0, global_position.y - 0.85), global_position.z)
			var start_s := NavigationServer3D.map_get_closest_point(map_rid, feet)
			var goal_s := NavigationServer3D.map_get_closest_point(map_rid, goal_world)
			_nav_path = NavigationServer3D.map_get_path(map_rid, start_s, goal_s, true)
			_nav_path_idx = 0
			_nav_path_goal = goal_world
			_nav_repath_t = 0.75
		while _nav_path_idx < _nav_path.size():
			var wp := _nav_path[_nav_path_idx]
			var dx := wp.x - global_position.x
			var dz := wp.z - global_position.z
			if dx * dx + dz * dz <= 0.115: # Tight 0.34m corner arrival — follow corners around V-traps!
				_nav_path_idx += 1
				continue
			return Vector3(dx, 0.0, dz).normalized()
		var map_rid_end := get_world_3d().get_navigation_map()
		var goal_s_end := NavigationServer3D.map_get_closest_point(map_rid_end, goal_world)
		var last_p := _nav_path[_nav_path.size() - 1] if not _nav_path.is_empty() else global_position
		# Disconnected NavMesh island (e.g. behind a solid wall): NEVER charge straight into the wall!
		if Vector2(last_p.x - goal_s_end.x, last_p.z - goal_s_end.z).length() > 0.85:
			return Vector3.ZERO
		# Already at the closest reachable NavMesh point to goal_world: stop cleanly without wall-rubbing!
		if Vector2(goal_s_end.x - global_position.x, goal_s_end.z - global_position.z).length() <= 0.35:
			return Vector3.ZERO
		var d_end := Vector3(goal_s_end.x - global_position.x, 0.0, goal_s_end.z - global_position.z)
		return d_end.normalized() if d_end.length_squared() > 0.01 else Vector3.ZERO
	var d := Vector3(goal_world.x - global_position.x, 0.0, goal_world.z - global_position.z)
	return d.normalized() if d.length_squared() > 0.01 else Vector3.ZERO


func _begin_nav_escape() -> void:
	## 8-direction volumetric sphere-cast escape probe (matches real 0.35m player capsule!):
	## catches thin lounger frames, bench corners, cones, pool lips AND walls with ZERO thin-ray blind spots.
	## Tracks & bans the previous failed heading if a corner traps the bot twice in a row.
	var space := get_world_3d().direct_space_state if get_world_3d() != null else null
	if _nav_escape_sphere == null:
		_nav_escape_sphere = SphereShape3D.new()
		_nav_escape_sphere.radius = 0.36
	var feet_y := maxf(0.0, global_position.y - 0.85)
	var o_mid := Vector3(global_position.x, feet_y + 0.44, global_position.z) # sweeps y=0.08..0.80m (catches 0.29m lounger frames & legs!)
	var o_hi := Vector3(global_position.x, feet_y + 1.15, global_position.z)  # sweeps y=0.79..1.51m (walls/tables)
	var prev_failed := _nav_escape_last_dir if _nav_escape_fail_count > 0 else _bot_last_move_dir
	var best_dir := -prev_failed if prev_failed.length_squared() > 0.1 else Vector3.BACK
	var best_score := -1e9
	if space != null:
		for i in range(8):
			var ang := (float(i) / 8.0) * TAU
			var dir := Vector3(cos(ang), 0.0, sin(ang))
			var sq := PhysicsShapeQueryParameters3D.new()
			sq.shape = _nav_escape_sphere
			sq.collision_mask = 3
			sq.exclude = [get_rid()]
			sq.transform = Transform3D(Basis.IDENTITY, o_mid)
			sq.motion = dir * 2.8
			var m1 := space.cast_motion(sq)
			var c1 := float(m1[0]) * 2.8 if m1.size() >= 1 else 2.8
			sq.transform = Transform3D(Basis.IDENTITY, o_hi)
			var m2 := space.cast_motion(sq)
			var c2 := float(m2[0]) * 2.8 if m2.size() >= 1 else 2.8
			var clear_d := minf(c1, c2)
			var away_bonus := 1.4 * maxf(0.0, -dir.dot(prev_failed)) if prev_failed.length_squared() > 0.1 else 0.0
			var fail_pen := 4.0 if (prev_failed.length_squared() > 0.1 and dir.dot(prev_failed) > 0.55) else 0.0
			var score := clear_d + away_bonus - fail_pen
			if score > best_score:
				best_score = score
				best_dir = dir
	_nav_escape_last_dir = best_dir
	_nav_escape_fail_count += 1
	# Hard loop breaker: if escaping fails 3 times in a row on the same target (e.g. tight outer corner post),
	# tag & dump telemetry for testing, then defer the target cleanly instead of looping!
	if _nav_escape_fail_count >= 3 and _bot_target != null and is_instance_valid(_bot_target):
		_bot_defer_target(_bot_target, "escape_loop_3strikes")
		_bot_target = null
		_nav_escape_fail_count = 0
		_nav_escape_t = 0.0
		_bot_stall_t = 0.0
		_bot_blocked_t = 0.0
		set_spraying(false)
		return
	_nav_escape_origin = global_position
	_nav_escape_goal = global_position + best_dir * 2.6
	_nav_escape_t = 1.65
	_nav_path = PackedVector3Array()
	_nav_path_idx = 0
	_nav_repath_t = 0.0


func _apply_settings() -> void:
	if not has_node("/root/GameState"):
		return
	var gs = get_node("/root/GameState")
	move_speed = float(gs.move_speed)
	_sens_mult = float(gs.look_sensitivity)
	_invert_y = bool(gs.invert_y)


func _setup_spray_fx() -> void:
	if spray_particles:
		spray_particles.emitting = false
		spray_particles.visible = false

	_jet_mat = ShaderMaterial.new()
	_jet_mat.shader = preload("res://shaders/water_jet.gdshader")
	_jet_mesh_inst = MeshInstance3D.new()
	_jet_mesh_inst.name = "SprayFanJet"
	_jet_mesh_inst.material_override = _jet_mat
	_jet_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_jet_mesh_inst.visible = false
	if nozzle_tip:
		nozzle_tip.add_child(_jet_mesh_inst)

	_impact_mat = ShaderMaterial.new()
	_impact_mat.shader = preload("res://shaders/water_impact.gdshader")
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	_impact_quad = MeshInstance3D.new()
	_impact_quad.name = "SprayImpactFX"
	_impact_quad.mesh = quad
	_impact_quad.material_override = _impact_mat
	_impact_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_impact_quad.top_level = true
	_impact_quad.visible = false
	add_child(_impact_quad)

	var drop_mesh := SphereMesh.new()
	drop_mesh.radius = 0.013
	drop_mesh.height = 0.042
	drop_mesh.radial_segments = 5
	drop_mesh.rings = 3
	var drop_mat := StandardMaterial3D.new()
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_mat.albedo_color = Color(0.88, 0.96, 1.0, 0.72)

	_splash_particles = CPUParticles3D.new()
	_splash_particles.name = "ImpactSplash"
	_splash_particles.top_level = true
	_splash_particles.emitting = false
	_splash_particles.amount = 48
	_splash_particles.lifetime = 0.22
	_splash_particles.mesh = drop_mesh
	_splash_particles.material_override = drop_mat
	_splash_particles.direction = Vector3(0, 0, 1)
	_splash_particles.spread = 76.0
	_splash_particles.initial_velocity_min = 2.6
	_splash_particles.initial_velocity_max = 5.4
	_splash_particles.gravity = Vector3(0, -9.8, 0)
	_splash_particles.scale_amount_min = 0.5
	_splash_particles.scale_amount_max = 1.15
	add_child(_splash_particles)

	var mist_tex := GradientTexture2D.new()
	mist_tex.width = 64
	mist_tex.height = 64
	mist_tex.fill = GradientTexture2D.FILL_RADIAL
	mist_tex.fill_from = Vector2(0.5, 0.5)
	mist_tex.fill_to = Vector2(1.0, 0.5)
	var tex_grad := Gradient.new()
	tex_grad.colors = PackedColorArray([Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.0)])
	mist_tex.gradient = tex_grad

	var mist_mesh := QuadMesh.new()
	mist_mesh.size = Vector2(0.46, 0.46)
	var mist_mat := StandardMaterial3D.new()
	mist_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mist_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mist_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mist_mat.vertex_color_use_as_albedo = true
	mist_mat.albedo_texture = mist_tex
	mist_mat.albedo_color = Color(0.92, 0.97, 1.0, 0.34)
	var mist_ramp := Gradient.new()
	mist_ramp.colors = PackedColorArray([Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.0)])

	_mist_particles = CPUParticles3D.new()
	_mist_particles.name = "ImpactMist"
	_mist_particles.top_level = true
	_mist_particles.emitting = false
	_mist_particles.amount = 18
	_mist_particles.lifetime = 0.42
	_mist_particles.mesh = mist_mesh
	_mist_particles.material_override = mist_mat
	_mist_particles.color_ramp = mist_ramp
	_mist_particles.direction = Vector3(0, 0.35, 1)
	_mist_particles.spread = 65.0
	_mist_particles.initial_velocity_min = 0.4
	_mist_particles.initial_velocity_max = 1.2
	_mist_particles.gravity = Vector3(0, 0.6, 0)
	_mist_particles.scale_amount_min = 0.6
	_mist_particles.scale_amount_max = 1.8
	add_child(_mist_particles)


func _setup_extra_tools() -> void:
	if camera == null:
		return

	# 1. Held 3D Water Bucket (Tool 2: sloshes dirty water downward!)
	_bucket_node = Node3D.new()
	_bucket_node.name = "WaterBucket"
	_bucket_node.position = Vector3(0.32, -0.34, -0.58)
	camera.add_child(_bucket_node)

	var body_mesh := CylinderMesh.new()
	body_mesh.top_radius = 0.145
	body_mesh.bottom_radius = 0.11
	body_mesh.height = 0.25
	body_mesh.radial_segments = 16
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.18, 0.48, 0.82)
	body_mat.roughness = 0.38
	var b_inst := MeshInstance3D.new()
	b_inst.mesh = body_mesh
	b_inst.material_override = body_mat
	_bucket_node.add_child(b_inst)

	var rim_mesh := TorusMesh.new()
	rim_mesh.inner_radius = 0.132
	rim_mesh.outer_radius = 0.156
	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.14, 0.36, 0.64)
	rim_mat.roughness = 0.4
	var r_inst := MeshInstance3D.new()
	r_inst.mesh = rim_mesh
	r_inst.material_override = rim_mat
	r_inst.position = Vector3(0, 0.125, 0)
	_bucket_node.add_child(r_inst)

	var water_mesh := CylinderMesh.new()
	water_mesh.top_radius = 0.132
	water_mesh.bottom_radius = 0.132
	water_mesh.height = 0.02
	var water_mat := StandardMaterial3D.new()
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_mat.albedo_color = Color(0.45, 0.78, 0.96, 0.78)
	water_mat.roughness = 0.08
	_bucket_water = MeshInstance3D.new()
	_bucket_water.mesh = water_mesh
	_bucket_water.material_override = water_mat
	_bucket_water.position = Vector3(0, 0.085, 0)
	_bucket_node.add_child(_bucket_water)

	# Bucket slosh burst particles
	var slosh_mesh := SphereMesh.new()
	slosh_mesh.radius = 0.036
	slosh_mesh.height = 0.07
	slosh_mesh.radial_segments = 6
	slosh_mesh.rings = 4
	var slosh_mat := StandardMaterial3D.new()
	slosh_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	slosh_mat.albedo_color = Color(0.62, 0.85, 0.96, 0.72)
	slosh_mat.roughness = 0.12

	_bucket_particles = CPUParticles3D.new()
	_bucket_particles.name = "BucketSloshBurst"
	_bucket_particles.position = Vector3(0, 0.12, -0.14)
	_bucket_particles.one_shot = true
	_bucket_particles.explosiveness = 0.92
	_bucket_particles.emitting = false
	_bucket_particles.amount = 55
	_bucket_particles.lifetime = 0.55
	_bucket_particles.mesh = slosh_mesh
	_bucket_particles.material_override = slosh_mat
	_bucket_particles.direction = Vector3(0, 0.28, -1)
	_bucket_particles.spread = 28.0
	_bucket_particles.initial_velocity_min = 6.5
	_bucket_particles.initial_velocity_max = 10.5
	_bucket_particles.gravity = Vector3(0, -11.5, 0)
	_bucket_particles.scale_amount_min = 0.55
	_bucket_particles.scale_amount_max = 1.45
	_bucket_node.add_child(_bucket_particles)

	# 2. Soap Foam Cannon Bottle attached below Wand (Tool 3)
	if wand_pivot:
		var bottle_mesh := CylinderMesh.new()
		bottle_mesh.top_radius = 0.055
		bottle_mesh.bottom_radius = 0.068
		bottle_mesh.height = 0.22
		var bottle_mat := StandardMaterial3D.new()
		bottle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bottle_mat.albedo_color = Color(0.95, 0.97, 1.0, 0.86)
		bottle_mat.roughness = 0.25
		_foam_bottle = MeshInstance3D.new()
		_foam_bottle.name = "FoamBottle"
		_foam_bottle.mesh = bottle_mesh
		_foam_bottle.material_override = bottle_mat
		_foam_bottle.position = Vector3(0, -0.13, -0.26)
		wand_pivot.add_child(_foam_bottle)

	if nozzle_tip:
		var f_mesh := SphereMesh.new()
		f_mesh.radius = 0.032
		f_mesh.height = 0.064
		f_mesh.radial_segments = 6
		f_mesh.rings = 4
		var f_mat := StandardMaterial3D.new()
		f_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		f_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		f_mat.albedo_color = Color(0.96, 0.99, 1.0, 0.85)
		_foam_particles = CPUParticles3D.new()
		_foam_particles.name = "FoamStream"
		_foam_particles.emitting = false
		_foam_particles.amount = 65
		_foam_particles.lifetime = 0.42
		_foam_particles.mesh = f_mesh
		_foam_particles.material_override = f_mat
		_foam_particles.direction = Vector3(0, 0, -1)
		_foam_particles.spread = 6.5
		_foam_particles.initial_velocity_min = 9.5
		_foam_particles.initial_velocity_max = 13.0
		_foam_particles.gravity = Vector3(0, -4.5, 0)
		_foam_particles.scale_amount_min = 0.6
		_foam_particles.scale_amount_max = 1.65
		nozzle_tip.add_child(_foam_particles)

	# 3. Held 3D Microfiber Scrub Mop (Tool 4 — unlocked in Store)
	_mop_node = Node3D.new()
	_mop_node.name = "ScrubMop"
	_mop_node.position = Vector3(0.28, -0.26, -0.58)
	_mop_node.visible = false
	camera.add_child(_mop_node)

	var handle_mesh := CylinderMesh.new()
	handle_mesh.top_radius = 0.016
	handle_mesh.bottom_radius = 0.018
	handle_mesh.height = 0.95
	var handle_mat := StandardMaterial3D.new()
	handle_mat.albedo_color = Color(0.76, 0.56, 0.34)
	handle_mat.roughness = 0.65
	var h_inst := MeshInstance3D.new()
	h_inst.mesh = handle_mesh
	h_inst.material_override = handle_mat
	h_inst.rotation_degrees = Vector3(72, 0, 0)
	h_inst.position = Vector3(0, 0.08, -0.18)
	_mop_node.add_child(h_inst)

	var head_mesh := BoxMesh.new()
	head_mesh.size = Vector3(0.42, 0.075, 0.16)
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.20, 0.66, 0.90)
	head_mat.roughness = 0.92
	var m_inst := MeshInstance3D.new()
	m_inst.mesh = head_mesh
	m_inst.material_override = head_mat
	m_inst.position = Vector3(0, -0.06, -0.62)
	_mop_node.add_child(m_inst)

	var cuff_mesh := BoxMesh.new()
	cuff_mesh.size = Vector3(0.14, 0.06, 0.09)
	var cuff_mat := StandardMaterial3D.new()
	cuff_mat.albedo_color = Color(0.16, 0.24, 0.34)
	cuff_mat.roughness = 0.42
	var c_inst := MeshInstance3D.new()
	c_inst.mesh = cuff_mesh
	c_inst.material_override = cuff_mat
	c_inst.position = Vector3(0, -0.01, -0.60)
	_mop_node.add_child(c_inst)


func _setup_audio() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.12
	_spray_audio = AudioStreamPlayer.new()
	_spray_audio.name = "SprayAudio"
	_spray_audio.stream = gen
	_spray_audio.volume_db = -8.0
	add_child(_spray_audio)
	_spray_audio.play()
	_spray_pb = _spray_audio.get_stream_playback() as AudioStreamGeneratorPlayback

	var cgen := AudioStreamGenerator.new()
	cgen.mix_rate = 22050.0
	cgen.buffer_length = 0.45
	_chime_audio = AudioStreamPlayer.new()
	_chime_audio.name = "ChimeAudio"
	_chime_audio.stream = cgen
	_chime_audio.volume_db = -10.0
	add_child(_chime_audio)
	_chime_audio.play()
	_chime_pb = _chime_audio.get_stream_playback() as AudioStreamGeneratorPlayback


func play_clean_chime() -> void:
	_chime_timer = 0.42
	_chime_phase1 = 0.0
	_chime_phase2 = 0.0


func set_move_input(vec: Vector2) -> void:
	_move_input = vec.limit_length(1.0)


func set_aim_input(vec: Vector2) -> void:
	_aim_input = vec.limit_length(1.0)


func select_tool(idx: int) -> void:
	if idx == ToolType.MOP and has_node("/root/GameState") and not get_node("/root/GameState").is_mop_unlocked():
		return
	var prev_tool := _tool_idx
	_tool_idx = clampi(idx, 0, TOOL_NAMES.size() - 1)
	if _demo_rec and prev_tool != _tool_idx:
		_demo_log_event("tool_change", {
			"from": prev_tool, "to": _tool_idx,
			"surf_kind": _demo_classify_surface(_demo_last_hit_surf),
			"surf_ratio": snappedf(_demo_last_surf_ratio, 0.001),
		})
	_is_spraying = false
	_apply_tool_visuals()


func cycle_tool() -> void:
	var max_t := TOOL_NAMES.size()
	if has_node("/root/GameState") and not get_node("/root/GameState").is_mop_unlocked():
		max_t = 3
	select_tool((_tool_idx + 1) % max_t)


func _apply_tool_visuals() -> void:
	if wand_pivot:
		wand_pivot.visible = (_tool_idx == ToolType.WASHER or _tool_idx == ToolType.FOAM)
	if _bucket_node:
		_bucket_node.visible = (_tool_idx == ToolType.BUCKET)
	if _mop_node:
		_mop_node.visible = (_tool_idx == ToolType.MOP)
	if _foam_bottle:
		_foam_bottle.visible = (_tool_idx == ToolType.FOAM)
	if _jet_mesh_inst and _tool_idx != ToolType.WASHER:
		_jet_mesh_inst.visible = false
	if _foam_particles and _tool_idx != ToolType.FOAM:
		_foam_particles.emitting = false
	if _splash_particles and _tool_idx != ToolType.WASHER:
		_splash_particles.emitting = false
	if _mist_particles and _tool_idx != ToolType.WASHER:
		_mist_particles.emitting = false
	tool_changed.emit(TOOL_NAMES[_tool_idx], _tool_idx)


func set_spraying(active: bool) -> void:
	if _tool_idx == ToolType.BUCKET:
		if active:
			if _demo_rec:
				_demo_log_event("bucket_slosh", {"surf_kind": _demo_classify_surface(_demo_last_hit_surf), "surf_ratio": snappedf(_demo_last_surf_ratio, 0.001)})
			_throw_bucket_slosh()
		_is_spraying = false
		return
	if _demo_rec and active != _is_spraying:
		if active:
			_demo_spray_start_t = _demo_t
			_demo_log_event("spray_start", {"surf_kind": _demo_classify_surface(_demo_last_hit_surf), "surf_ratio": snappedf(_demo_last_surf_ratio, 0.001)})
		else:
			_demo_log_event("spray_stop", {"hold_s": snappedf(_demo_t - _demo_spray_start_t, 0.01), "surf_kind": _demo_classify_surface(_demo_last_hit_surf), "surf_ratio": snappedf(_demo_last_surf_ratio, 0.001)})

	_is_spraying = active
	if active:
		# Fire immediately on frame 0 so even quick taps while standing still always register!
		_spray_accum = 0.0
		if _tool_idx == ToolType.WASHER:
			_perform_spray_casts()
		elif _tool_idx == ToolType.FOAM:
			_perform_foam_casts()
		elif _tool_idx == ToolType.MOP:
			_perform_mop_casts()
	else:
		if _jet_mesh_inst:
			_jet_mesh_inst.visible = false
		if _foam_particles:
			_foam_particles.emitting = false
		if _splash_particles:
			_splash_particles.emitting = false
		if _mist_particles:
			_mist_particles.emitting = false


func _throw_bucket_slosh() -> void:
	if _bucket_cooldown > 0.0 or camera == null or get_world_3d() == null:
		return
	var b_cd := 0.72
	var b_rad := 0.105
	var b_sludge := 1.0
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		b_cd = gs.get_bucket_cooldown()
		b_rad = gs.get_bucket_radius_uv()
		b_sludge = gs.get_bucket_sludge_mult()
	_bucket_cooldown = b_cd
	_bucket_swing_t = 1.0
	_slosh_timer = 0.42
	if _bucket_particles:
		_bucket_particles.restart()
		_bucket_particles.emitting = true

	# Cast a wide cone of slosh splashes straight ahead
	var space := get_world_3d().direct_space_state
	var origin := camera.global_position
	var cam_basis := camera.global_transform.basis
	var offsets := [
		Vector2(0.0, 0.0),
		Vector2(-0.08, 0.02),
		Vector2(0.08, 0.02),
		Vector2(-0.04, -0.05),
		Vector2(0.04, -0.05),
	]
	for off in offsets:
		var dir := (cam_basis * Vector3(off.x, off.y, -1.0)).normalized()
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 6.2)
		query.collision_mask = 1
		query.exclude = [get_rid()]
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var col: Object = hit["collider"]
		if col is Node:
			var parent := (col as Node).get_parent()
			if parent is CleanableSurface:
				(parent as CleanableSurface).apply_bucket_slosh(hit["position"], hit["normal"], b_rad, b_sludge)


func cycle_nozzle(step: int = 1) -> void:
	var prev_n := _nozzle_idx
	_nozzle_idx = posmod(_nozzle_idx + step, NOZZLES.size())
	if _demo_rec and prev_n != _nozzle_idx:
		_demo_log_event("nozzle_change", {"from": prev_n, "to": _nozzle_idx, "surf_kind": _demo_classify_surface(_demo_last_hit_surf), "surf_ratio": snappedf(_demo_last_surf_ratio, 0.001)})
	_apply_nozzle_visuals()


func toggle_fan_orientation() -> void:
	_fan_vertical = not _fan_vertical
	if _demo_rec:
		_demo_log_event("fan_flip", {"surf_kind": _demo_classify_surface(_demo_last_hit_surf)})
	_jet_dirty = true
	fan_orientation_changed.emit(_fan_vertical)
	_rebuild_jet_mesh(maxf(1.2, _last_hit_dist()))


func _apply_nozzle_visuals() -> void:
	var n: Dictionary = NOZZLES[_nozzle_idx]
	_jet_dirty = true
	nozzle_changed.emit(n["name"], _nozzle_idx)
	if nozzle_ring and nozzle_ring.material_override is StandardMaterial3D:
		(nozzle_ring.material_override as StandardMaterial3D).albedo_color = n["color"]
	if _jet_mat:
		_jet_mat.set_shader_parameter("nozzle_tightness", float(n["tightness"]))
	_rebuild_jet_mesh(maxf(1.2, _last_hit_dist()))


func _last_hit_dist() -> float:
	if camera == null or nozzle_tip == null:
		return 3.0
	return float(NOZZLES[_nozzle_idx]["range"]) * 0.6


var _jet_last_dist: float = -1.0
var _jet_dirty: bool = true

func _rebuild_jet_mesh(length: float) -> void:
	if _jet_mesh_inst == null:
		return
	var n: Dictionary = NOZZLES[_nozzle_idx]
	var spread_rad := deg_to_rad(float(n["spread_deg"]))
	var half_end_w := maxf(0.032, tan(spread_rad))
	var half_start_w := 0.006
	var half_end_thick := maxf(0.018, half_end_w * 0.24)
	var half_start_thick := 0.004

	# Rebuild the unit-length mesh only when nozzle or H/V orientation changes (avoids Metal buffer flicker!)
	if _jet_dirty or _jet_mesh_inst.mesh == null:
		_jet_dirty = false
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

		var sheets := [
			[Vector3.RIGHT, half_start_w, half_end_w],
			[Vector3.UP, half_start_thick, half_end_thick],
		]
		if _fan_vertical:
			sheets = [
				[Vector3.UP, half_start_w, half_end_w],
				[Vector3.RIGHT, half_start_thick, half_end_thick],
			]

		for sh in sheets:
			var axis: Vector3 = sh[0]
			var sw: float = sh[1]
			var ew: float = sh[2]
			var p0 := -axis * sw
			var p1 := axis * sw
			var p2 := Vector3(0, 0, -1.0) + axis * ew
			var p3 := Vector3(0, 0, -1.0) - axis * ew

			st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(p0)
			st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(p1)
			st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(p2)

			st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(p0)
			st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(p2)
			st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(p3)

		_jet_mesh_inst.mesh = st.commit()

	var clamped_len := clampf(length, 0.2, 16.0)
	_jet_mesh_inst.scale = Vector3(clamped_len, clamped_len, clamped_len)
	_jet_last_dist = clamped_len


func rotate_look_touch(relative: Vector2) -> void:
	_rotate_look(relative * touch_look_sensitivity * _sens_mult)


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_rotate_look((event as InputEventMouseMotion).relative * mouse_look_sensitivity * _sens_mult)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and mb.pressed:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			set_spraying(mb.pressed)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _tool_idx == ToolType.WASHER:
				cycle_nozzle(-1)
			else:
				select_tool(ToolType.WASHER)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _tool_idx == ToolType.WASHER:
				cycle_nozzle(1)
			else:
				select_tool(ToolType.WASHER)
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if ke.keycode == KEY_SPACE:
			set_spraying(ke.pressed)
		elif ke.pressed and not ke.echo:
			if ke.keycode == KEY_Q:
				cycle_nozzle(-1)
			elif ke.keycode == KEY_E:
				cycle_nozzle(1)
			elif ke.keycode == KEY_R:
				toggle_fan_orientation()
			elif ke.keycode == KEY_1:
				select_tool(ToolType.WASHER)
			elif ke.keycode == KEY_2:
				select_tool(ToolType.BUCKET)
			elif ke.keycode == KEY_3:
				select_tool(ToolType.FOAM)
			elif ke.keycode == KEY_4:
				select_tool(ToolType.MOP)
			elif ke.keycode == KEY_TAB:
				cycle_tool()
			elif ke.keycode == KEY_F9:
				toggle_demo_recording()


func _try_step_up(delta: float) -> void:
	## Smoothly steps over doorway thresholds, welcome mats, rugs, and low curbs up to 0.15m.
	var horiz := Vector3(velocity.x, 0.0, velocity.z)
	if horiz.length_squared() < 0.001:
		return
	var step_motion := horiz * delta
	if not test_move(global_transform, step_motion):
		return
	const STEP_HEIGHT := 0.15
	var up_xform := global_transform
	var up_col := KinematicCollision3D.new()
	if test_move(up_xform, Vector3(0.0, STEP_HEIGHT, 0.0), up_col):
		return
	up_xform.origin.y += STEP_HEIGHT
	# Use a slightly larger probe horizontally so we clear the lip cleanly.
	var probe := horiz.normalized() * maxf(step_motion.length(), 0.08)
	if test_move(up_xform, probe):
		return
	up_xform.origin += step_motion
	var down_col := KinematicCollision3D.new()
	if test_move(up_xform, Vector3(0.0, -STEP_HEIGHT - 0.02, 0.0), down_col):
		if down_col.get_normal().y >= 0.7:
			global_position.y += STEP_HEIGHT + down_col.get_travel().y + 0.005


func _rotate_look(delta_rad: Vector2) -> void:
	_yaw -= delta_rad.x
	var dy := -delta_rad.y if _invert_y else delta_rad.y
	_pitch = clampf(_pitch - dy, -1.25, 1.15)
	rotation.y = _yaw
	if camera:
		camera.rotation.x = _pitch


func _process(delta: float) -> void:
	if _bucket_cooldown > 0.0:
		_bucket_cooldown = maxf(0.0, _bucket_cooldown - delta)
	if _bucket_swing_t > 0.0:
		_bucket_swing_t = maxf(0.0, _bucket_swing_t - delta * 2.2)
	if _bucket_node and _bucket_node.visible:
		var swing_arc := sin(_bucket_swing_t * PI)
		_bucket_node.rotation.x = -swing_arc * 1.15
		_bucket_node.position = Vector3(0.32, -0.34 + swing_arc * 0.14, -0.58 - swing_arc * 0.16)
	if _bucket_water:
		var max_cd := 0.72
		if has_node("/root/GameState"):
			max_cd = maxf(0.1, get_node("/root/GameState").get_bucket_cooldown())
		var fill := clampf(1.0 - _bucket_cooldown / max_cd, 0.15, 1.0)
		_bucket_water.position.y = lerpf(-0.08, 0.085, fill)
		_bucket_water.visible = fill > 0.2
	if _mop_node and _mop_node.visible:
		if _is_spraying and _tool_idx == ToolType.MOP:
			_mop_scrub_t += delta * 11.0
			_mop_node.position = Vector3(0.24 + sin(_mop_scrub_t) * 0.18, -0.24 + absf(cos(_mop_scrub_t)) * 0.04, -0.62 - cos(_mop_scrub_t) * 0.08)
			_mop_node.rotation.y = sin(_mop_scrub_t) * 0.22
		else:
			_mop_scrub_t = 0.0
			_mop_node.position = _mop_node.position.lerp(Vector3(0.28, -0.26, -0.58), minf(1.0, delta * 10.0))
			_mop_node.rotation.y = lerpf(_mop_node.rotation.y, 0.0, minf(1.0, delta * 10.0))
	_update_audio(delta)
	if _demo_rec:
		_demo_tick(delta)


func _exit_tree() -> void:
	if _demo_rec:
		stop_demo_recording()


func _update_audio(delta: float) -> void:
	if _spray_pb != null:
		var target_gain := 0.22 if (_is_spraying and _tool_idx == ToolType.WASHER) else (0.14 if (_is_spraying and _tool_idx == ToolType.FOAM) else 0.0)
		_audio_gain = move_toward(_audio_gain, target_gain, delta * 3.0)
		var avail := _spray_pb.get_frames_available()
		var n_pitch := float(NOZZLES[_nozzle_idx]["pitch_hz"]) if _tool_idx == ToolType.WASHER else 0.55
		var alpha := clampf(0.18 * n_pitch, 0.07, 0.65)
		for _i in range(avail):
			var sample := 0.0
			if _audio_gain > 0.001:
				var white := _rng.randf_range(-1.0, 1.0)
				_audio_lp += alpha * (white - _audio_lp)
				var hiss := (white * 0.45 + _audio_lp * 0.55) * 0.72
				_audio_phase = fmod(_audio_phase + 92.0 / 22050.0, 1.0)
				var hum := sin(_audio_phase * TAU) * 0.14
				sample += (hiss + hum) * _audio_gain
			if _slosh_timer > 0.0:
				_slosh_timer = maxf(0.0, _slosh_timer - 1.0 / 22050.0)
				var env := sin(clampf(_slosh_timer / 0.42, 0.0, 1.0) * PI)
				var wn := _rng.randf_range(-1.0, 1.0)
				_audio_lp += 0.06 * (wn - _audio_lp)
				sample += _audio_lp * env * 0.95
			sample = clampf(sample, -0.85, 0.85)
			_spray_pb.push_frame(Vector2(sample, sample))

	if _chime_pb != null:
		var cavail := _chime_pb.get_frames_available()
		for _i in range(cavail):
			if _chime_timer <= 0.0:
				_chime_pb.push_frame(Vector2.ZERO)
				continue
			_chime_timer = maxf(0.0, _chime_timer - 1.0 / 22050.0)
			var env := pow(_chime_timer / 0.42, 1.6)
			_chime_phase1 = fmod(_chime_phase1 + 1046.5 / 22050.0, 1.0)
			_chime_phase2 = fmod(_chime_phase2 + 1318.5 / 22050.0, 1.0)
			var cs := (sin(_chime_phase1 * TAU) * 0.55 + sin(_chime_phase2 * TAU) * 0.45) * env * 0.35
			_chime_pb.push_frame(Vector2(cs, cs))


func _physics_process(delta: float) -> void:
	var kb_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		kb_dir.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		kb_dir.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		kb_dir.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		kb_dir.x += 1.0

	var bot_on := false
	if has_node("/root/GameState"):
		bot_on = bool(get_node("/root/GameState").bot_active)
	if bot_on:
		_step_bot(delta)
		return

	var input_vec := _move_input if _move_input.length_squared() > 0.01 else kb_dir.limit_length(1.0)
	var forward := -global_transform.basis.z
	var right := global_transform.basis.x
	forward.y = 0.0
	right.y = 0.0
	forward = forward.normalized()
	right = right.normalized()

	var move_dir := (right * input_vec.x - forward * input_vec.y)
	velocity.x = move_dir.x * move_speed
	velocity.z = move_dir.z * move_speed
	if not is_on_floor():
		velocity.y -= 15.0 * delta
	else:
		velocity.y = 0.0
		_try_step_up(delta)

	move_and_slide()

	if _aim_input.length_squared() > 0.0025:
		_rotate_look(_aim_input * aim_stick_speed * _sens_mult * delta)

	_update_aim_and_fx(delta)

	if _is_spraying:
		_spray_accum += delta
		if _spray_accum >= 0.036:
			_spray_accum = 0.0
			if _tool_idx == ToolType.WASHER:
				_perform_spray_casts()
			elif _tool_idx == ToolType.FOAM:
				_perform_foam_casts()
			elif _tool_idx == ToolType.MOP:
				_perform_mop_casts()


func _update_aim_and_fx(delta: float) -> void:
	if camera == null or wand_pivot == null or nozzle_tip == null:
		return

	var space := get_world_3d().direct_space_state
	var n: Dictionary = NOZZLES[_nozzle_idx]
	var range_bonus := 0.0
	if has_node("/root/GameState"):
		range_bonus = get_node("/root/GameState").get_washer_range_bonus()
	var max_range := (float(n["range"]) + range_bonus) if _tool_idx == ToolType.WASHER else (6.2 if _tool_idx == ToolType.BUCKET else (7.2 if _tool_idx == ToolType.FOAM else 3.6))
	var spread_rad := deg_to_rad(float(n["spread_deg"]))

	var origin := camera.global_position
	var cam_fwd := -camera.global_transform.basis.z
	var query := PhysicsRayQueryParameters3D.create(origin, origin + cam_fwd * max_range)
	query.collision_mask = 1
	query.hit_from_inside = true
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)

	var aim_point := origin + cam_fwd * max_range
	var has_hit := not hit.is_empty()
	var clean_surf: CleanableSurface = null
	if has_hit:
		aim_point = hit["position"]
		var col: Object = hit["collider"]
		if col is Node:
			var p := (col as Node).get_parent()
			if p is CleanableSurface:
				clean_surf = p as CleanableSurface
	_demo_last_hit_valid = has_hit
	_demo_last_hit_dict = hit
	_demo_last_hit_surf = clean_surf

	var t_name := clean_surf.surface_title if clean_surf != null else ""
	var t_ratio := clean_surf.get_clean_ratio() if clean_surf != null else 0.0
	if t_name != _last_target_name or absf(t_ratio - _last_target_ratio) > 0.01 or (clean_surf != null) != _last_in_range:
		_last_target_name = t_name
		_last_target_ratio = t_ratio
		_last_in_range = clean_surf != null
		target_changed.emit(t_name, t_ratio, _last_in_range)

	# Wand recoil + zero-parallax aim convergence + anti-clipping lance pullback
	var target_recoil := 1.0 if (_is_spraying and _tool_idx != ToolType.BUCKET) else 0.0
	_recoil_t = move_toward(_recoil_t, target_recoil, delta * 9.0)
	var vib := Vector3.ZERO
	if _is_spraying and _tool_idx == ToolType.WASHER:
		vib = Vector3(_rng.randf_range(-0.0028, 0.0028), _rng.randf_range(-0.0028, 0.0028), _rng.randf_range(-0.0020, 0.0020))
	var nom_wand_pos := _wand_base_pos + Vector3(0.0, -0.008 * _recoil_t, 0.032 * _recoil_t) + vib
	wand_pivot.position = nom_wand_pos
	if wand_pivot.global_position.distance_squared_to(aim_point) > 0.04:
		wand_pivot.look_at(aim_point, camera.global_transform.basis.y)

	# Mesh/collider clearance check from camera eye (rig base) -> nominal nozzle tip.
	# Prevents the offset lance from clipping inside solid geometry or shooting out its back!
	var nom_tip_pos := nozzle_tip.global_position
	var clearance := _check_wand_clearance(space, origin, nom_tip_pos)
	_wand_blocked = bool(clearance["blocked"])
	_wand_blocked_surf = clearance["surface"] as CleanableSurface
	var target_pull: float = float(clearance["pullback"])
	_wand_pullback_t = move_toward(_wand_pullback_t, target_pull, delta * (9.0 if target_pull > _wand_pullback_t else 4.5))
	if _wand_pullback_t > 0.001:
		wand_pivot.position = nom_wand_pos + Vector3(0.0, 0.0, _wand_pullback_t)

	var tip_pos := nozzle_tip.global_position
	var fx_pos := aim_point
	var fx_norm: Vector3 = hit["normal"] if has_hit else -cam_fwd
	var fx_hit := has_hit
	var hide_stream_inside := false
	# Start stream occlusion trace from the camera base (unobstructed) when the wand is clipped/blocked,
	# and clamp stream length to the first surface encountered so water never passes through meshes!
	var ray_start := origin if _wand_blocked else tip_pos
	var to_aim := aim_point - ray_start
	var max_seg := clampf(to_aim.length(), 0.08, max_range)
	if max_seg > 0.10 and to_aim.length_squared() > 0.001:
		var n_dir := to_aim.normalized()
		var n_query := PhysicsRayQueryParameters3D.create(ray_start, ray_start + n_dir * max_seg)
		n_query.collision_mask = 1
		n_query.hit_from_inside = true
		n_query.exclude = [get_rid()]
		var n_hit := space.intersect_ray(n_query)
		if not n_hit.is_empty():
			var n_dist := ray_start.distance_to(n_hit["position"])
			if n_dist < max_seg - 0.02:
				fx_pos = n_hit["position"]
				fx_norm = n_hit["normal"]
				fx_hit = true
				if _wand_blocked and origin.distance_to(fx_pos) < origin.distance_to(nom_tip_pos) - 0.04:
					hide_stream_inside = true
	var jet_dist := clampf(tip_pos.distance_to(fx_pos), 0.12, max_range)
	if _wand_blocked and bool(clearance["tip_inside"]):
		hide_stream_inside = true
	if _jet_mesh_inst:
		var show_jet := _is_spraying and _tool_idx == ToolType.WASHER and not hide_stream_inside
		_jet_mesh_inst.visible = show_jet
		if show_jet:
			_rebuild_jet_mesh(jet_dist)

	if _foam_particles:
		_foam_particles.emitting = _is_spraying and _tool_idx == ToolType.FOAM and not hide_stream_inside

	if fx_hit and (clean_surf != null or _is_spraying):
		var hn: Vector3 = fx_norm
		var hit_dist := origin.distance_to(fx_pos)
		var fan_span := maxf(0.10, tan(spread_rad) * hit_dist * 2.15) if _tool_idx == ToolType.WASHER else (0.64 if _tool_idx == ToolType.BUCKET else (0.32 if _tool_idx == ToolType.FOAM else 0.48))
		var fan_thick := maxf(0.075, fan_span * 0.24) if _tool_idx == ToolType.WASHER else (fan_span * 0.42 if _tool_idx == ToolType.MOP else fan_span * 0.85)
		var right_axis := camera.global_transform.basis.y if (_fan_vertical and _tool_idx == ToolType.WASHER) else camera.global_transform.basis.x
		var up_axis := hn.cross(right_axis)
		if up_axis.length_squared() < 0.001:
			up_axis = hn.cross(Vector3.UP)
			if up_axis.length_squared() < 0.001:
				up_axis = hn.cross(Vector3.RIGHT)
		up_axis = up_axis.normalized()
		right_axis = up_axis.cross(hn).normalized()

		if _impact_quad:
			_impact_quad.visible = true
			_impact_quad.global_transform = Transform3D(Basis(right_axis, up_axis, hn), fx_pos + hn * 0.018)
			if _is_spraying and _tool_idx == ToolType.WASHER:
				_impact_quad.scale = Vector3(fan_span * 1.15, maxf(0.20, fan_thick * 2.1), 1.0)
				_impact_mat.set_shader_parameter("is_preview", 0.0)
				_impact_mat.set_shader_parameter("opacity", 0.78)
			else:
				_impact_quad.scale = Vector3(fan_span, maxf(0.14, fan_thick), 1.0)
				_impact_mat.set_shader_parameter("is_preview", 1.0)
				_impact_mat.set_shader_parameter("opacity", 0.62)
				var pcol: Color = n["color"] if _tool_idx == ToolType.WASHER else (Color(0.35, 0.72, 1.0) if _tool_idx == ToolType.BUCKET else (Color(0.95, 0.98, 1.0) if _tool_idx == ToolType.FOAM else Color(0.32, 0.92, 0.82)))
				_impact_mat.set_shader_parameter("splash_color", pcol)

		if _splash_particles:
			_splash_particles.global_transform = Transform3D(Basis(right_axis, up_axis, hn), fx_pos + hn * 0.03)
			_splash_particles.emitting = _is_spraying and _tool_idx == ToolType.WASHER
		if _mist_particles:
			_mist_particles.global_transform = Transform3D(Basis(right_axis, up_axis, hn), fx_pos + hn * 0.06)
			_mist_particles.emitting = _is_spraying and _tool_idx == ToolType.WASHER
	else:
		if _impact_quad:
			_impact_quad.visible = false
		if _splash_particles:
			_splash_particles.emitting = false
		if _mist_particles:
			_mist_particles.emitting = false


func _perform_spray_casts() -> void:
	if camera == null or get_world_3d() == null:
		return
	var space := get_world_3d().direct_space_state
	var n: Dictionary = NOZZLES[_nozzle_idx]
	var ray_count: int = n["rays"]
	var spread_rad := deg_to_rad(float(n["spread_deg"]))
	var max_range: float = n["range"]
	var base_radius: float = n["world_radius"]
	var base_strength: float = n["strength"]
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		max_range += gs.get_washer_range_bonus()
		base_radius *= gs.get_washer_radius_mult()
		base_strength *= gs.get_washer_strength_mult()
	var falloff_exp: float = n["falloff_exp"]
	var min_falloff: float = n["min_falloff"]

	var origin := camera.global_position
	var cam_basis := camera.global_transform.basis

	for i in range(ray_count):
		var t_fan := 0.0 if ray_count <= 1 else lerpf(-1.0, 1.0, float(i) / float(ray_count - 1))
		var offset := t_fan * spread_rad
		var local_dir := Vector3(0.0, sin(offset), -cos(offset)) if _fan_vertical else Vector3(sin(offset), 0.0, -cos(offset))
		var dir := (cam_basis * local_dir).normalized()
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * max_range)
		query.collision_mask = 1
		query.hit_from_inside = true
		query.exclude = [get_rid()]
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue

		var dist := origin.distance_to(hit["position"])
		var dist_frac := clampf(dist / max_range, 0.0, 1.0)
		# Stronger pressure falloff on wider nozzles; gentle drop-off on pinpoint jet
		var dist_falloff := maxf(min_falloff, pow(1.0 - dist_frac, falloff_exp))
		# Outer fan rays are softer than the center jet core
		var edge_falloff := 1.0 - absf(t_fan) * 0.42
		var eff_strength := base_strength * dist_falloff * edge_falloff
		# Slight angle spread with distance, capped tightly so distant ground sprays don't balloon
		var eff_radius := base_radius * lerpf(0.85, 1.18, dist_frac)

		var collider: Object = hit["collider"]
		if collider is Node:
			var parent := (collider as Node).get_parent()
			if parent is CleanableSurface:
				var surf := parent as CleanableSurface
				var apply_str := eff_strength
				var apply_rad := eff_radius
				# Wide 40° nozzle bonus on large flat ground, walls, roofs, siding & carpets
				# (skipped on stubborn rust/scale/grate grime so narrow high-pressure jets & Soap Foam matter!)
				if _nozzle_idx == 3 and surf.grime_toughness < 0.55:
					var sb_sz: Vector3 = surf.get_world_bounds_info()["size"]
					var is_broad_flat := _bot_is_floor_surface(surf, sb_sz) or _bot_is_wall_surface(surf, sb_sz) or maxf(sb_sz.x, sb_sz.z) >= 2.0
					if is_broad_flat:
						apply_str = clampf(maxf(apply_str * 1.85, 0.30 * edge_falloff), 0.0, 1.0)
						apply_rad *= 1.45
				var nozzle_p := 1.0 if _nozzle_idx == 0 else (0.82 if _nozzle_idx == 1 else (0.52 if _nozzle_idx == 2 else 0.22))
				surf.apply_spray_world(hit["position"], hit["normal"], apply_rad, apply_str, nozzle_p, dist)
				if surf.bot_role == CleanableSurface.BotRole.FLOOR:
					_bleed_to_neighbor_floors(surf, hit["position"], apply_rad, apply_str, 0)


func _perform_foam_casts() -> void:
	if camera == null or get_world_3d() == null:
		return
	var foam_rad := 0.38
	if has_node("/root/GameState"):
		foam_rad = get_node("/root/GameState").get_soap_radius()
	var space := get_world_3d().direct_space_state
	var origin := camera.global_position
	var cam_basis := camera.global_transform.basis
	for offset in [-0.032, 0.0, 0.032]:
		var dir := (cam_basis * Vector3(offset, 0.0, -1.0)).normalized()
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 7.2)
		query.collision_mask = 1
		query.hit_from_inside = true
		query.exclude = [get_rid()]
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var col: Object = hit["collider"]
		if col is Node:
			var parent := (col as Node).get_parent()
			if parent is CleanableSurface:
				var fs := parent as CleanableSurface
				fs.apply_soap_foam_world(hit["position"], hit["normal"], foam_rad)
				if fs.bot_role == CleanableSurface.BotRole.FLOOR:
					_bleed_to_neighbor_floors(fs, hit["position"], foam_rad, 0.0, 1)


func _perform_mop_casts() -> void:
	if camera == null or get_world_3d() == null:
		return
	var mop_rad := 0.34
	var mop_str := 0.55
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		mop_rad = gs.get_mop_radius()
		mop_str = gs.get_mop_strength()
	var space := get_world_3d().direct_space_state
	var origin := camera.global_position
	var cam_basis := camera.global_transform.basis
	var dir := (cam_basis * Vector3(0.0, 0.0, -1.0)).normalized()
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 3.6)
	query.collision_mask = 1
	query.hit_from_inside = true
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return
	var col: Object = hit["collider"]
	if col is Node:
		var parent := (col as Node).get_parent()
		if parent is CleanableSurface:
			var ms := parent as CleanableSurface
			ms.apply_mop_world(hit["position"], hit["normal"], mop_rad, mop_str)
			if ms.bot_role == CleanableSurface.BotRole.FLOOR:
				_bleed_to_neighbor_floors(ms, hit["position"], mop_rad, mop_str, 2)


func _bleed_to_neighbor_floors(hit_surf: CleanableSurface, world_pos: Vector3, world_rad: float, strength: float, mode: int) -> void:
	if get_tree() == null:
		return
	for node in get_tree().get_nodes_in_group("cleanable"):
		if node != hit_surf and node is CleanableSurface:
			var other := node as CleanableSurface
			if other.bot_role == CleanableSurface.BotRole.FLOOR and not other.is_completed:
				other.apply_floor_bleed_world(world_pos, world_rad, strength, mode)


func _step_bot(delta: float) -> void:
	## Object-focused orbiting demo bot: builds a prioritized list of dirty objects,
	## focuses on one at a time, smoothly circles around it to clean front/sides/back,
	## and reports its live queue to the HUD! Never locks or clips the host cursor.
	var speed_mult := 1.0
	if has_node("/root/GameState"):
		speed_mult = float(get_node("/root/GameState").bot_speed)

	var to_erase := []
	for k in _bot_skip.keys():
		_bot_skip[k] = float(_bot_skip[k]) - delta
		if float(_bot_skip[k]) <= 0.0:
			to_erase.append(k)
	for k in to_erase:
		_bot_skip.erase(k)

	_bot_retarget_t -= delta
	_bot_sweep_t += delta
	_bot_hud_t -= delta
	_nav_repath_t = maxf(0.0, _nav_repath_t - delta)

	# Admire freshly completed object cluster (never between legs/parts of the same object!)
	if _bot_admire_t > 0.0:
		_bot_admire_t = maxf(0.0, _bot_admire_t - delta)
		set_spraying(false)
		_bot_spray_hold_t = 0.0
		_bot_vel = _bot_vel.lerp(Vector3.ZERO, 1.0 - exp(-8.0 * delta))
		velocity.x = _bot_vel.x
		velocity.z = _bot_vel.z
		move_and_slide()
		var eye_a := camera.global_position if camera else global_position + Vector3(0.0, 0.6, 0.0)
		var phase := 1.0 - (_bot_admire_t / maxf(0.05, _bot_admire_total))
		var glance_off := Vector3(sin(phase * TAU) * 0.28, sin(phase * PI) * 0.09, 0.0)
		var look_a := (_bot_admire_center + glance_off) - eye_a
		if look_a.length_squared() > 0.02:
			var h_a := Vector2(look_a.x, look_a.z).length()
			var ty := atan2(-look_a.x, -look_a.z)
			var tp := clampf(atan2(look_a.y, maxf(0.05, h_a)), -1.15, 0.95)
			var rb := 1.0 - exp(-5.0 * delta)
			_yaw = lerp_angle(_yaw, ty, rb)
			_pitch = lerpf(_pitch, tp, rb)
			rotation.y = _yaw
			if camera:
				camera.rotation.x = _pitch
		_update_aim_and_fx(delta)
		if _bot_hud_t <= 0.0:
			_bot_hud_t = 0.20
			bot_status_changed.emit("Admiring %s (%.1fs)" % [_bot_admire_label, _bot_admire_t], 1.0, "")
		return

	var prev_target := _bot_target
	var need_new := (_bot_target == null or not is_instance_valid(_bot_target) or _bot_target.is_completed)
	if need_new or _bot_retarget_t <= 0.0:
		if need_new:
			_ensure_navmesh_baked()
			# Instant cutoff on completion — zero wasted dead spray frames!
			_bot_spray_hold_t = 0.0
			_bot_foam_t = 0.0
			_bot_blocked_t = 0.0
			set_spraying(false)
			# If an ENTIRE object cluster just finished (not just leg 1 -> leg 2!), take an admiring glance!
			# For tiled FLOOR slabs, ONLY admire once the LAST floor slab finishes (zero pauses between ground tiles!).
			if prev_target != null and is_instance_valid(prev_target) and prev_target.is_completed:
				var prof_adm := _get_bot_profile()
				var done_cid := _get_object_cluster_id(prev_target)
				var is_done_floor := (prev_target.bot_role == CleanableSurface.BotRole.FLOOR)
				var allow_admire := (not _has_remaining_floor_surfaces()) if is_done_floor else (not _has_remaining_cluster_parts(done_cid))
				if prof_adm.admire_object_sec >= 0.05 and allow_admire:
					_bot_admire_total = prof_adm.admire_object_sec
					_bot_admire_t = prof_adm.admire_object_sec
					_bot_admire_center = prev_target.get_world_bounds_info()["center"]
					_bot_admire_label = "Floor" if is_done_floor else _get_object_cluster_label(prev_target)
					_bot_admire_count += 1
					_bot_target = null
					_bot_active_cluster_id = -1
					bot_status_changed.emit("Admiring %s (%.1fs)" % [_bot_admire_label, _bot_admire_t], 1.0, "")
					_update_aim_and_fx(delta)
					return
			if _bot_queue.is_empty():
				_rebuild_bot_queue()
			_bot_target = _pop_next_bot_target()
			if _bot_target == null:
				_rebuild_bot_queue()
				_bot_target = _pop_next_bot_target()
			var prof := _get_bot_profile()
			_bot_standoff_jitter = _bot_rng.randf_range(-prof.standoff_jitter_m, prof.standoff_jitter_m)
			_bot_dir_flip = -1.0 if (_bot_rng.randf() < prof.direction_flip_chance) else 1.0
			_bot_stall_t = 0.0
			_bot_transit_total_t = 0.0
			_bot_loop_t = 0.0
			_bot_loop_anchor = global_position
			_nav_escape_fail_count = 0
			_bot_view_stall_t = 0.0
			_bot_orbit_moving = false
			_bot_ring.clear()
			_bot_ring_path.clear()
			_bot_ring_goal_slot = -1
			_bot_ring_valid_count = 0
			_bot_last_ratio = _bot_target.get_clean_ratio() if _bot_target != null else 0.0
			if _bot_target != null:
				var nb := _bot_target.get_world_bounds_info()
				var nsz: Vector3 = nb["size"]
				var n_is_floor: bool = _bot_is_floor_surface(_bot_target, nsz)
				var n_is_wall: bool = _bot_is_wall_surface(_bot_target, nsz)
				if not n_is_floor and not n_is_wall and float(nb["radius"]) <= 4.5:
					_build_bot_ring_map(_bot_target)
					_plan_next_ring_view(_bot_target)
				# Fan orientation tuned directly from player demo (user://bot_demo.jsonl, 128s / 1841 samples):
				#   Walls (85%), Slats/Shrubs/Props/Posts (100%) -> VERTICAL fan for blazing-fast lateral sweeps!
				#   Floors (79%), Glass (61%), flat ground grates/skimmers/stones -> HORIZONTAL fan!
				var is_flat_low_item: bool = (nsz.y <= 0.10 and maxf(nsz.x, nsz.z) >= 0.30)
				var is_thin_horiz_strip: bool = (nsz.y <= 0.35 and maxf(nsz.x, nsz.z) >= 1.5)
				var want_v: bool = (not n_is_floor) and (not _bot_target.is_glass) and (not is_flat_low_item) and (not is_thin_horiz_strip)
				if _fan_vertical != want_v:
					_fan_vertical = want_v
					_apply_nozzle_visuals()
					fan_orientation_changed.emit(_fan_vertical)
				# Optional Soap Foam pre-pass tuned by BotProfile.foam_preference
				var tid := _bot_target.get_instance_id()
				var prof_f := _get_bot_profile()
				var wants_foam := prof_f.foam_preference > 0.05 and (
					_bot_target.initial_thickness >= lerpf(0.65, 0.15, prof_f.foam_preference)
					or _bot_target.grime_toughness >= 0.55
					or (_bot_target.is_glass and _bot_target.get_clean_ratio() < 0.25 + 0.35 * prof_f.foam_preference)
				)
				if not _bot_foam_done.has(tid) and wants_foam:
					_bot_foam_done[tid] = true
					_bot_foam_t = prof_f.foam_duration_sec
				if n_is_floor or n_is_wall:
					_bot_wall_norm = Vector3.ZERO
					if n_is_floor:
						# Personality-driven logical floor sweep start (never random or flipping mid-floor!):
						#   Methodical (TOP_DOWN) & Detailer (STRICT_PRIORITY): far edge -> work back toward exit!
						#   Pro / Laid-Back / Speedrunner: nearest edge -> no wasted cross-yard hike!
						var prof_fl := _get_bot_profile()
						if prof_fl.order_mode == BotProfile.OrderMode.TOP_DOWN or prof_fl.order_mode == BotProfile.OrderMode.STRICT_PRIORITY:
							_bot_target._floor_sweep_high_z = false
						else:
							_bot_target._floor_sweep_high_z = (_bot_target.to_local(global_position).z >= 0.0)
						_bot_target._floor_sweep_locked = true
					if n_is_wall:
						var prof_w := _get_bot_profile()
						var w_sz: Vector3 = nb["size"]
						var w_ax := _bot_target.global_transform.basis.x if w_sz.x >= w_sz.z else _bot_target.global_transform.basis.z
						w_ax.y = 0.0
						w_ax = w_ax.normalized() if w_ax.length_squared() > 0.01 else Vector3.RIGHT
						_bot_target._wall_sweep_from_high = ((global_position - _bot_target.global_position).dot(w_ax) >= 0.0)
						if _bot_target.bot_role == CleanableSurface.BotRole.THIN_HORIZ_STRIP or w_sz.y <= 0.35:
							_bot_target._wall_sweep_vertical = false
						elif prof_w.wall_sweep_style == BotProfile.WallSweepStyle.VERTICAL_COLUMNS:
							_bot_target._wall_sweep_vertical = true
						elif prof_w.wall_sweep_style == BotProfile.WallSweepStyle.WINDOW_WIPER:
							_bot_target._wall_sweep_vertical = false
						else:
							_bot_target._wall_sweep_vertical = (_bot_rng.randf() < 0.5)
						_bot_target._wall_sweep_locked = true
						var sw := _bot_target.get_dirty_face_samples(6)
						if not sw.is_empty():
							var wn: Vector3 = sw[0]["normal"]
							wn.y = 0.0
							if wn.length_squared() > 0.01:
								_bot_wall_norm = wn.normalized()
						if _bot_wall_norm.length_squared() < 0.01 and _bot_target._is_exterior_facade_wall():
							_bot_wall_norm = Vector3(0.0, 0.0, 1.0)
		if _bot_target != null:
			var eye_q := camera.global_position if camera else global_position
			var view_res := _bot_target.get_dirty_point_from_view(eye_q, true, get_rid())
			_bot_facing_dirty = bool(view_res["facing"])
			_bot_target_pos = view_res["pos"]
			if not _bot_aim_inited:
				_bot_aim_pos = _bot_target_pos
				_bot_aim_inited = true
			_bot_retarget_t = 0.16
		else:
			bot_status_changed.emit("All Clean!", 1.0, "")
			set_spraying(false)
			_bot_spray_hold_t = 0.0
			_bot_vel = _bot_vel.lerp(Vector3.ZERO, 1.0 - exp(-4.0 * delta))
			velocity.x = _bot_vel.x
			velocity.z = _bot_vel.z
			move_and_slide()
			return

	var cur_ratio := _bot_target.get_clean_ratio()
	var binfo := _bot_target.get_world_bounds_info()
	var obj_center: Vector3 = binfo["center"]
	var obj_rad: float = float(binfo["radius"])
	var obj_sz: Vector3 = binfo["size"]
	var is_flat_floor: bool = _bot_is_floor_surface(_bot_target, obj_sz)
	var is_wall_mode: bool = _bot_is_wall_surface(_bot_target, obj_sz)
	var is_huge_surface: bool = is_flat_floor or is_wall_mode or obj_rad > 4.5 or maxf(obj_sz.x, obj_sz.z) >= 4.0 or (_bot_ring_valid_count == 0)

	if _bot_hud_t <= 0.0:
		_bot_hud_t = 0.25
		var next_names := []
		for q in _bot_queue:
			if is_instance_valid(q) and not q.is_completed and q != _bot_target:
				next_names.append(q.surface_title)
				if next_names.size() >= 3:
					break
		var view_tag := ""
		if _nav_escape_t > 0.0:
			view_tag = " [routing around obstacle]"
		elif not is_huge_surface and _bot_ring_valid_count > 0:
			var deg := _bot_ring_goal_slot * 15 if _bot_ring_goal_slot >= 0 else 0
			view_tag = " [%d/%d views • %d°]" % [_bot_ring_valid_count, BOT_RING_SLOTS, deg]
		bot_status_changed.emit(_bot_target.surface_title + view_tag, cur_ratio, ", ".join(next_names))

	# Progress tracking & 360° viewpoint replanning (tight threshold near 80%+ so finishing last 0.4% never looks stalled!)
	var prog_eps := 0.0004 if cur_ratio >= 0.80 else 0.0025
	if cur_ratio > _bot_last_ratio + prog_eps:
		_bot_last_ratio = cur_ratio
		_bot_stall_t = 0.0
		_bot_transit_total_t = 0.0
		_bot_loop_t = 0.0
		_bot_loop_anchor = global_position
		_nav_escape_fail_count = 0
		_bot_view_stall_t = 0.0
	else:
		_bot_stall_t += delta
		_bot_transit_total_t += delta
		_bot_loop_t += delta
		if _bot_loop_t >= 4.5:
			var loop_net := Vector2(global_position.x - _bot_loop_anchor.x, global_position.z - _bot_loop_anchor.z).length()
			_bot_loop_anchor = global_position
			_bot_loop_t = 0.0
			if loop_net < 1.8 and not _is_spraying and _bot_transit_total_t >= 5.0:
				_bot_defer_target(_bot_target, "oscillation_loop")
				_bot_target = null
				_bot_stall_t = 0.0
				_bot_transit_total_t = 0.0
				_nav_escape_fail_count = 0
				set_spraying(false)
				return
		if not _bot_orbit_moving:
			_bot_view_stall_t += delta

	if not is_huge_surface:
		var goal_dist := INF
		if _bot_ring_goal_slot >= 0 and _bot_ring_goal_slot < _bot_ring.size():
			var gp_chk: Vector3 = _bot_ring[_bot_ring_goal_slot]["pos"]
			goal_dist = Vector2(gp_chk.x - global_position.x, gp_chk.z - global_position.z).length()
		var arrived_goal := (goal_dist <= 1.55)
		if _bot_orbit_moving:
			_bot_transit_t += delta
			var transit_limit := 9.5 if obj_rad >= 2.0 else 5.0
			if _bot_transit_t >= transit_limit:
				# Took too long to navigate here -> abort this transit without suppressing its neighbors!
				_bot_ring_path.clear()
				_bot_orbit_moving = false
				_bot_transit_t = 0.0
				if not arrived_goal:
					if _bot_ring_goal_slot >= 0 and _bot_ring_goal_slot < _bot_ring.size():
						_bot_ring[_bot_ring_goal_slot]["tried"] = true
					_bot_view_stall_t = 0.0
					if not _plan_next_ring_view(_bot_target):
						_bot_defer_target(_bot_target, "transit_timeout")
						_bot_target = null
						_bot_stall_t = 0.0
						set_spraying(false)
						return
		var need_replan := ((not _bot_facing_dirty and not _bot_orbit_moving) or (not _bot_orbit_moving and _bot_view_stall_t >= 4.2))
		if need_replan:
			if _bot_ring_goal_slot >= 0 and _bot_ring_goal_slot < _bot_ring.size():
				if arrived_goal:
					# Actually visited & exhausted this viewpoint -> suppress ±15° neighbors so Bot swings to a fresh side!
					for off in [-1, 0, 1]:
						var si := posmod(_bot_ring_goal_slot + off, _bot_ring.size())
						_bot_ring[si]["tried"] = true
				else:
					# Never reached it yet -> only skip the single blocked slot, keep its neighbors navigable!
					_bot_ring[_bot_ring_goal_slot]["tried"] = true
			_bot_view_stall_t = 0.0
			_bot_transit_t = 0.0
			_bot_spray_hold_t = 0.0
			set_spraying(false)
			if not _plan_next_ring_view(_bot_target):
				# No remaining dirty faces are visible right now — progressive defer so rest of level cleans first!
				_bot_defer_target(_bot_target, "no_valid_ring_view")
				_bot_target = null
				_bot_stall_t = 0.0
				return
			if _bot_stall_t >= 5.5:
				toggle_fan_orientation()
	elif _bot_stall_t >= 12.0 or _bot_transit_total_t >= 14.0 or (_bot_stall_t >= 3.2 and (not _is_spraying) and _nav_escape_t <= 0.0 and _bot_vel.length() < 0.25):
		var r_to := "oscillation_timeout" if _bot_transit_total_t >= 14.0 else ("staring_timeout" if _bot_stall_t < 12.0 else "stall_timeout")
		_bot_defer_target(_bot_target, r_to)
		_bot_target = null
		_bot_stall_t = 0.0
		_bot_transit_total_t = 0.0
		_nav_escape_fail_count = 0
		set_spraying(false)
		return

	# Optional quick Soap Foam pre-pass on thick sludge / big dirty surfaces, then high-pressure Washer!
	if _bot_foam_t > 0.0:
		_bot_foam_t = maxf(0.0, _bot_foam_t - delta)
		if _tool_idx != ToolType.FOAM:
			select_tool(ToolType.FOAM)
	elif _tool_idx != ToolType.WASHER:
		select_tool(ToolType.WASHER)
	var eye := camera.global_position if camera else (global_position + Vector3(0, 1.55, 0))
	var dist_to_tgt := eye.distance_to(_bot_target_pos)
	# Demo-calibrated nozzle policy (player used 40° Wide 94.8% of the time across walls/floors/glass/props!):
	#   Keep 40° Wide as the primary sweeping nozzle everywhere inside its 5.0m range;
	#   drop to 15° Narrow / 0° Pinpoint ONLY for stubborn final specks (>=90%) or stalls!
	var is_detailed := _bot_target.is_slat_or_detailed()
	var is_glass_t := _bot_target.is_glass
	var prof_n := _get_bot_profile()
	var is_thin_wall_trim := is_wall_mode and obj_sz.y <= 0.30
	var is_thin_cyl_leg := (_bot_target.mesh_shape == 2 and maxf(_bot_target.cyl_top_radius, _bot_target.cyl_bottom_radius) <= 0.06)
	var is_stubborn := (_bot_target.grime_toughness >= 0.55)
	var pin_thr := maxf(prof_n.nozzle_pinpoint_ratio, 0.96 if is_thin_wall_trim else prof_n.nozzle_pinpoint_ratio)
	var nar_thr := prof_n.nozzle_narrow_ratio + (0.04 if is_huge_surface else 0.0)
	var desired_nozzle := 3 # 40° Wide primary workhorse (matches player demo!)
	if is_flat_floor and maxf(obj_sz.x, obj_sz.z) >= 2.5 and not is_stubborn:
		# Big flat floors MUST stay on 40° Wide (never randomly drop to 0° pinpoint on stalls or long walks!).
		# Only tighten slightly to 25°/15° for stubborn final specks above 96%.
		desired_nozzle = 1 if cur_ratio >= 0.98 else (2 if cur_ratio >= 0.96 else 3)
	elif is_stubborn:
		# Stubborn grime (rusty Metal, calcium PoolTile, greasy Grates) needs 15° Narrow or 0° Pinpoint!
		desired_nozzle = 0 if (_bot_target.grime_toughness >= 0.72 or cur_ratio >= 0.72 or _bot_view_stall_t >= 1.5) else 1
	elif is_thin_cyl_leg:
		# Skinny 4-6cm legs/poles (chairs, loungers, racks) need a focused 15° Narrow (or 0° finisher) jet!
		desired_nozzle = 0 if (cur_ratio >= 0.72 or _bot_view_stall_t >= 1.8) else 1
	elif (_bot_view_stall_t >= 2.0 or cur_ratio >= pin_thr) and obj_rad >= 0.14 and not is_detailed and not is_glass_t:
		desired_nozzle = 0 # 0° Pinpoint for stubborn final specks on solid parts
	elif (_bot_view_stall_t >= 1.3 or cur_ratio >= nar_thr) or dist_to_tgt > 5.0:
		desired_nozzle = 1 # 15° Narrow for long range or tight final cleanup on multi-part props
	elif dist_to_tgt > 4.2 and not is_huge_surface:
		desired_nozzle = 2 # 25° Medium
	if _nozzle_idx != desired_nozzle:
		_nozzle_idx = desired_nozzle
		_apply_nozzle_visuals()

	# Continuous silky row-sweep tracking onto the ordered lawn-mower dirty point
	var aim_dist := _bot_aim_pos.distance_to(_bot_target_pos)
	var aim_rate := 10.0 if aim_dist > 0.6 else 5.8
	var aim_blend := 1.0 - exp(-aim_rate * speed_mult * delta)
	_bot_aim_pos = _bot_aim_pos.lerp(_bot_target_pos, aim_blend)

	var aim_pt := _bot_aim_pos
	var to_tgt := aim_pt - eye
	var dist := to_tgt.length()
	var horiz := Vector2(to_tgt.x, to_tgt.z).length()
	var target_yaw := atan2(-to_tgt.x, -to_tgt.z)
	var target_pitch := clampf(atan2(to_tgt.y, maxf(0.05, horiz)), -1.28, 1.08)

	var rot_blend := 1.0 - exp(-8.5 * speed_mult * delta)
	_yaw = lerp_angle(_yaw, target_yaw, rot_blend)
	_pitch = lerpf(_pitch, target_pitch, rot_blend)
	rotation.y = _yaw
	if camera:
		camera.rotation.x = _pitch

	# Fluid 360° navigable arc steering around 3D props; smooth row-tracking for floors & giant walls!
	var move_vec := Vector3.ZERO
	var flat_center := Vector3(obj_center.x - global_position.x, 0.0, obj_center.z - global_position.z)
	var center_dist := flat_center.length()

	var stand_bias := _get_bot_profile().standoff_offset_m + _bot_standoff_jitter
	var space_mv := get_world_3d().direct_space_state if get_world_3d() != null else null
	if _nav_escape_t > 0.0:
		_nav_escape_t = maxf(0.0, _nav_escape_t - delta)
		var to_esc := Vector3(_nav_escape_goal.x - global_position.x, 0.0, _nav_escape_goal.z - global_position.z)
		var esc_dist := Vector2(global_position.x - _nav_escape_origin.x, global_position.z - _nav_escape_origin.z).length()
		if esc_dist >= 1.45 or to_esc.length() <= 0.35:
			_nav_escape_t = 0.0
			_nav_repath_t = 0.0
			# Do NOT reset _nav_escape_fail_count here! Only reset on real cleaning progress or new target
			# so a 1.5m V-pocket bounce loop hits 3 strikes cleanly instead of oscillating forever!
		else:
			move_vec = to_esc.normalized() * 0.96
	elif _bot_strafe_t > 0.0:
		_bot_strafe_t -= delta
		var fdir := flat_center.normalized() if center_dist > 0.05 else Vector3.FORWARD
		var sdir := Vector3(-fdir.z, 0.0, fdir.x) * (_bot_strafe_dir * _bot_dir_flip)
		var cand_str := (sdir * 0.9 - fdir * 0.15).normalized()
		# Do not ram sideways into walls or neighboring props during a strafe detour
		if space_mv != null:
			var sq_st := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, -0.50, 0), global_position + Vector3(0, -0.50, 0) + cand_str * 0.85)
			sq_st.collision_mask = 3
			sq_st.exclude = [get_rid()]
			if not space_mv.intersect_ray(sq_st).is_empty():
				_bot_strafe_dir = -_bot_strafe_dir
				sdir = -sdir
				cand_str = sdir.normalized()
		move_vec = cand_str
	elif not is_huge_surface and not _bot_ring_path.is_empty():
		var wp_slot: int = _bot_ring_path[0]
		var wp_pos: Vector3 = _bot_ring[wp_slot]["pos"]
		var to_wp := Vector3(wp_pos.x - global_position.x, 0.0, wp_pos.z - global_position.z)
		var wp_dist := to_wp.length()
		var arrive_r := 0.95 if _bot_ring_path.size() == 1 else 1.25
		if wp_dist <= arrive_r:
			_bot_ring_path.pop_front()
			if _bot_ring_path.is_empty():
				_bot_orbit_moving = false
				_bot_transit_t = 0.0
		else:
			_bot_orbit_moving = true
			move_vec = _nav_steer_toward(wp_pos) * clampf(wp_dist * 0.9, 0.45, 0.96)
	elif not is_huge_surface and _bot_ring_goal_slot >= 0 and _bot_ring_goal_slot < _bot_ring.size():
		var gp: Vector3 = _bot_ring[_bot_ring_goal_slot]["pos"]
		var tg := Vector3(gp.x - global_position.x, 0.0, gp.z - global_position.z)
		if tg.length() > 1.15 and _bot_orbit_moving:
			move_vec = _nav_steer_toward(gp) * 0.72
		else:
			_bot_orbit_moving = false
			_bot_transit_t = 0.0
	elif is_wall_mode:
		# Demo-tuned WALL mode: pick the first NavMesh-walkable standoff so high gutters/copings NEVER
		# target a spot inside a pool or carved prop, and stay patient during legitimate cross-yard walks!
		var wall_n := _bot_wall_norm
		if wall_n.length_squared() < 0.01:
			var from_c := Vector3(global_position.x - obj_center.x, 0.0, global_position.z - obj_center.z)
			wall_n = from_c.normalized() if from_c.length_squared() > 0.01 else Vector3.BACK
		var pref_stand := clampf((2.25 if obj_center.y >= 2.2 else (2.45 if desired_nozzle == 3 else (2.35 if desired_nozzle == 2 else 2.65))) + stand_bias, 1.6, 3.1)
		var goal_xz := Vector3(_bot_target_pos.x + wall_n.x * pref_stand, 0.0, _bot_target_pos.z + wall_n.z * pref_stand)
		if LevelNavBaker.is_nav_ready(get_world_3d()):
			var w_map := get_world_3d().get_navigation_map()
			for try_d in [pref_stand, 2.0, 1.55, 2.75, 1.15]:
				var cand_xz := Vector3(_bot_target_pos.x + wall_n.x * try_d, 0.0, _bot_target_pos.z + wall_n.z * try_d)
				var snapped := NavigationServer3D.map_get_closest_point(w_map, cand_xz)
				if Vector2(snapped.x - cand_xz.x, snapped.z - cand_xz.z).length() <= 0.45:
					goal_xz = cand_xz
					break
		var to_wall_spot := Vector3(goal_xz.x - global_position.x, 0.0, goal_xz.z - global_position.z)
		if to_wall_spot.length() > 0.30:
			move_vec = _nav_steer_toward(goal_xz) * clampf(to_wall_spot.length() * 0.95, 0.45, 1.0)
		# Keep stall timer patient ONLY while actively walking across a large yard (never while stopped!)
		if to_wall_spot.length() > 4.5 and move_vec.length_squared() > 0.20 and _bot_vel.length() > 1.0:
			_bot_stall_t = minf(_bot_stall_t, 2.0)
	elif is_flat_floor:
		# Lawn-mower FLOOR / CARPET mode: use TRUE _bot_target_pos (never lagging _bot_aim_pos!)
		# and route cleanly AROUND props with NavMesh at effective close pressure range!
		var ideal_floor := clampf(2.35 + stand_bias, 1.75, 3.0)
		var true_to := Vector3(_bot_target_pos.x - global_position.x, 0.0, _bot_target_pos.z - global_position.z)
		var true_horiz := true_to.length()
		if true_horiz > 0.01:
			var fwd_dir := true_to / true_horiz
			if true_horiz > ideal_floor + 0.35 or true_horiz < ideal_floor - 0.55:
				var goal_xz := Vector3(_bot_target_pos.x, 0.0, _bot_target_pos.z) - fwd_dir * ideal_floor
				var to_goal := Vector3(goal_xz.x - global_position.x, 0.0, goal_xz.z - global_position.z)
				if to_goal.length() > 0.28:
					move_vec = _nav_steer_toward(goal_xz) * clampf(to_goal.length() * 0.95, 0.48, 1.0)
			# Keep stall timer patient ONLY while actively moving across the yard (never freeze it while stopped!)
			if true_horiz > 5.2 and move_vec.length_squared() > 0.20 and _bot_vel.length() > 1.0:
				_bot_stall_t = minf(_bot_stall_t, 2.0)
	else:
		var flat_to := Vector3(to_tgt.x, 0.0, to_tgt.z)
		if flat_to.length_squared() > 0.01:
			var fwd_dir := flat_to.normalized()
			var ideal_dist := clampf((2.6 if obj_center.y >= 2.3 else (2.4 if desired_nozzle == 3 else (2.9 if desired_nozzle == 2 else 3.2))) + stand_bias, 1.6, 4.2)
			if horiz > ideal_dist + 0.55:
				var prop_goal := Vector3(_bot_target_pos.x, 0.0, _bot_target_pos.z) - fwd_dir * ideal_dist
				move_vec = _nav_steer_toward(prop_goal) * 0.95
			elif horiz < ideal_dist - 0.75 and horiz > 0.25:
				# Check rear clearance BEFORE backing up so the bot never pins itself against pools/walls/loungers!
				var back_clear := true
				if space_mv != null:
					var bk_y := maxf(0.0, global_position.y - 0.85) + 0.22
					var rq_b := PhysicsRayQueryParameters3D.create(Vector3(global_position.x, bk_y, global_position.z), Vector3(global_position.x, bk_y, global_position.z) - fwd_dir * 0.95)
					rq_b.collision_mask = 3
					rq_b.exclude = [get_rid()]
					back_clear = space_mv.intersect_ray(rq_b).is_empty()
				if back_clear:
					move_vec = -fwd_dir * 0.65

	var pace_mult := _get_bot_profile().pace_multiplier
	# Smooth dual-height shin + waist deflection: catches 0.29m lounger frames & chair legs BEFORE touching them!
	if move_vec.length_squared() > 0.15 and space_mv != null and _nav_escape_t <= 0.0:
		var md := Vector3(move_vec.x, 0.0, move_vec.z).normalized()
		var base_y := maxf(0.0, global_position.y - 0.85)
		var f_hit := space_mv.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(global_position.x, base_y + 0.22, global_position.z), Vector3(global_position.x, base_y + 0.22, global_position.z) + md * 0.85, 3, [get_rid()]))
		if f_hit.is_empty():
			f_hit = space_mv.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(global_position.x, base_y + 0.55, global_position.z), Vector3(global_position.x, base_y + 0.55, global_position.z) + md * 0.80, 3, [get_rid()]))
		if not f_hit.is_empty():
			var fn: Vector3 = f_hit["normal"]
			fn.y = 0.0
			if fn.length_squared() > 0.01:
				fn = fn.normalized()
				var side_l := Vector3(-md.z, 0.0, md.x)
				var side_r := -side_l
				var go_l := side_l if side_l.dot(fn) >= 0.0 else side_r
				move_vec = (md * 0.20 + go_l * 0.98).normalized() * move_vec.length()
	var target_v := move_vec * (move_speed * 0.88 * speed_mult * pace_mult)
	var vel_blend := 1.0 - exp(-(7.8 if _nav_escape_t > 0.0 else 4.2) * delta)
	_bot_vel = _bot_vel.lerp(target_v, vel_blend)
	velocity.x = _bot_vel.x
	velocity.z = _bot_vel.z
	if not is_on_floor():
		velocity.y -= 15.0 * delta
	else:
		velocity.y = 0.0
	move_and_slide()

	if move_vec.length_squared() > 0.08:
		_bot_last_move_dir = Vector3(move_vec.x, 0.0, move_vec.z).normalized()
		# Check if pushing into ANY prop/wall/low-lounger collider (flat ground has cn.y >= 0.95;
		# low 0.29m lounger frames hit the curved capsule bottom with cn.y ~ 0.45..0.78!)
		var head_on_wall := false
		for ci in range(get_slide_collision_count()):
			var col := get_slide_collision(ci)
			var cn := col.get_normal()
			var h_cn := Vector3(-cn.x, 0.0, -cn.z)
			if cn.y < 0.82 and h_cn.length_squared() > 0.04 and _bot_last_move_dir.dot(h_cn.normalized()) > 0.35:
				head_on_wall = true
				break
		# Windowed net-displacement stuck detector (catches sliding/jittering against walls & loungers!)
		# Give active nav escapes time to clear before re-triggering (prevents 1.2s ping-pong 3-strikes in open air!),
		# and never interrupt an actively cleaning floor sweep unless colliding head-on with an obstacle.
		var actively_cleaning_floor := (is_flat_floor and (not head_on_wall) and _is_spraying and _bot_stall_t < 1.0)
		if actively_cleaning_floor:
			_bot_progress_anchor = global_position
			_bot_progress_t = 0.0
			_bot_stuck_t = 0.0
		else:
			_bot_progress_t += delta * (2.0 if head_on_wall else 1.0)
			var prog_win := 1.20 if (_nav_escape_t > 0.0 and not head_on_wall) else 0.60
			if _bot_progress_t >= prog_win:
				var net_xz := Vector2(global_position.x - _bot_progress_anchor.x, global_position.z - _bot_progress_anchor.z).length()
				_bot_progress_anchor = global_position
				_bot_progress_t = 0.0
				if net_xz < 0.35:
					if (not is_flat_floor) and (not _bot_orbit_moving) and _bot_facing_dirty and horiz <= 4.2:
						_bot_strafe_t = 0.0
					else:
						if not is_huge_surface and _bot_orbit_moving:
							_bot_ring_path.clear()
							_bot_orbit_moving = false
							_bot_transit_t = 0.0
						_begin_nav_escape()
			elif _nav_escape_t <= 0.0 and global_position.distance_squared_to(_bot_last_pos) < 0.00025:
				_bot_stuck_t += delta
				if _bot_stuck_t > 0.55:
					if (not is_flat_floor) and (not _bot_orbit_moving) and _bot_facing_dirty and horiz <= 4.2:
						_bot_stuck_t = 0.0
						_bot_strafe_t = 0.0
					else:
						if not is_huge_surface and _bot_orbit_moving:
							_bot_ring_path.clear()
							_bot_orbit_moving = false
							_bot_transit_t = 0.0
						_begin_nav_escape()
						_bot_stuck_t = 0.0
			else:
				_bot_stuck_t = 0.0
	else:
		_bot_progress_anchor = global_position
		_bot_progress_t = 0.0
		_bot_stuck_t = 0.0
	_bot_last_pos = global_position

	_update_aim_and_fx(delta)

	# Strict anti-clipping & no-shooting-through-objects guard:
	# 1. Verify camera -> target_pos ray does NOT hit an unrelated foreground mesh.
	# 2. Verify wand/nozzle mesh is NOT embedded inside an unrelated object.
	var max_r: float = float(NOZZLES[_nozzle_idx]["range"]) + (float(get_node("/root/GameState").get_washer_range_bonus()) if has_node("/root/GameState") else 0.0)
	var cam_fwd := -camera.global_transform.basis.z if camera else -global_transform.basis.z
	var aim_dot := cam_fwd.dot(to_tgt.normalized()) if dist > 0.05 else 1.0
	var active_cid := _get_object_cluster_id(_bot_target) if (_bot_target != null and is_instance_valid(_bot_target)) else -1
	var wand_blocked_foreign := false
	if _wand_blocked:
		wand_blocked_foreign = (_wand_blocked_surf == null) or (_get_object_cluster_id(_wand_blocked_surf) != active_cid)
	var los_clear := true
	if _bot_target != null and is_instance_valid(_bot_target) and get_world_3d() != null and dist > 0.15:
		var l_space := get_world_3d().direct_space_state
		var l_q := PhysicsRayQueryParameters3D.create(eye, _bot_target_pos)
		l_q.collision_mask = 1
		l_q.hit_from_inside = true
		l_q.exclude = [get_rid()]
		var l_hit := l_space.intersect_ray(l_q)
		if not l_hit.is_empty():
			var h_dist := eye.distance_to(l_hit["position"])
			if h_dist < eye.distance_to(_bot_target_pos) - 0.18:
				var lcol: Object = l_hit["collider"]
				var lsurf: CleanableSurface = ((lcol as Node).get_parent() as CleanableSurface) if (lcol is Node and (lcol as Node).get_parent() is CleanableSurface) else null
				if lsurf == null or _get_object_cluster_id(lsurf) != active_cid:
					los_clear = false
	var stream_obstructed := wand_blocked_foreign or (not los_clear)
	if is_wall_mode and (not _bot_facing_dirty):
		# If a wall has NO visible dirty faces left from inside the playable arena, do NOT burn
		# repeated _begin_nav_escape() loops staring at an unreachable side/back — defer cleanly!
		_bot_blocked_t += delta
		_bot_spray_hold_t = 0.0
		if _bot_blocked_t > 0.65:
			_bot_blocked_t = 0.0
			_bot_defer_target(_bot_target, "wall_no_facing_dirty")
			_bot_target = null
			_bot_stall_t = 0.0
			set_spraying(false)
			return
	elif stream_obstructed and (wand_blocked_foreign or dist <= max_r + 0.8):
		# Only treat LOS occlusion as a spray block when actually IN spray range (or wand physically clipping)!
		# Never hijack a long cross-yard NavMesh transit just because a distant chair crosses the 15m sightline!
		_bot_blocked_t += delta
		_bot_spray_hold_t = 0.0
		if _bot_target != null:
			if is_huge_surface:
				# NEVER stand staring at an occluded floor/wall pixel behind a cone/barricade for 12s!
				if _bot_blocked_t > 0.65 and _nav_escape_t <= 0.0:
					_bot_retarget_t = 0.0
					if _bot_blocked_t > 1.85:
						_bot_blocked_t = 0.0
						_bot_defer_target(_bot_target, "blocked_huge_surface")
						_bot_target = null
						_bot_stall_t = 0.0
						set_spraying(false)
						return
					_begin_nav_escape()
			elif _bot_blocked_t > 0.30 and not _bot_orbit_moving:
				_bot_blocked_t = 0.0
				_plan_next_ring_view(_bot_target)
	else:
		_bot_blocked_t = 0.0

	var true_dist := eye.distance_to(_bot_target_pos)
	# Effective high-pressure range gate: walk in close instead of arcing weak mist from 5m+ away!
	var eff_r: float = minf(max_r * 0.80, 3.7) if _nozzle_idx == 3 else (max_r * 0.88)
	var locked_on: bool = (_bot_facing_dirty and not stream_obstructed and not _bot_orbit_moving and aim_dot >= 0.90 and dist <= eff_r and true_dist <= eff_r + 0.25 and _bot_target != null and not _bot_target.is_completed)
	if locked_on:
		_bot_spray_hold_t = 0.70
	else:
		_bot_spray_hold_t = maxf(0.0, _bot_spray_hold_t - delta)
	var should_spray: bool = (not stream_obstructed and not _bot_orbit_moving and aim_dot >= 0.82 and dist <= eff_r + 0.25 and true_dist <= eff_r + 0.40 and _bot_spray_hold_t > 0.0)
	if should_spray != _is_spraying:
		set_spraying(should_spray)
	if _is_spraying:
		_spray_accum += delta * speed_mult
		if _spray_accum >= 0.036:
			_spray_accum = 0.0
			if _tool_idx == ToolType.FOAM:
				_perform_foam_casts()
			else:
				_perform_spray_casts()


func _build_bot_ring_map(surf: CleanableSurface) -> void:
	## Builds a lightweight 24-angle (every 15° around 360°) elliptical navigable sightline ring
	## using the object's actual world-space X/Z extents so thin wide props near walls (like a bench
	## back or potting table) ALWAYS find walkable viewpoints behind them inside the yard walls!
	_bot_ring.clear()
	_bot_ring_valid_count = 0
	if surf == null or not is_instance_valid(surf) or get_world_3d() == null:
		return
	var binfo := surf.get_world_bounds_info()
	var ctr: Vector3 = binfo["center"]
	var rad: float = float(binfo["radius"])
	var sz: Vector3 = binfo["size"]
	_bot_ring_center = ctr

	var space := get_world_3d().direct_space_state
	var is_low_or_thin: bool = (rad < 0.25 or ctr.y < 0.68)
	# Transform basis columns to compute true directional half-extent along each 360° angle
	var bx := surf.global_transform.basis.x * (sz.x * 0.5)
	var bz := surf.global_transform.basis.z * (sz.z * 0.5)
	var hx_world := absf(bx.x) + absf(bz.x)
	var hz_world := absf(bx.z) + absf(bz.z)
	var probe_eye_h := 1.55
	var self_rids := [get_rid()]
	for ch in surf.get_children():
		if ch is CollisionObject3D:
			self_rids.append((ch as CollisionObject3D).get_rid())

	if _bot_probe_sphere == null:
		_bot_probe_sphere = SphereShape3D.new()
		_bot_probe_sphere.radius = 0.44 # Match/exceed real 0.35m capsule so ring slots avoid pinch gaps!

	# Pool Ladder water-side avoidance: stay on the solid deck side instead of walking over pool water!
	var is_pool_ladder: bool = surf.surface_title.to_lower().find("pool ladder") >= 0
	var ladder_deck_dir := Vector3.RIGHT
	if is_pool_ladder and surf.get_parent() is Node3D:
		var pd: Vector3 = surf.global_position - (surf.get_parent() as Node3D).global_position
		pd.y = 0.0
		if pd.length_squared() > 0.04:
			ladder_deck_dir = pd.normalized()

	var ring_root: Node = get_tree().current_scene if (get_tree() != null and get_tree().current_scene != null) else null
	if ring_root == null and surf != null:
		ring_root = surf.get_parent()
		while ring_root != null and ring_root.get_parent() != null and get_tree() != null and ring_root.get_parent() != get_tree().root:
			ring_root = ring_root.get_parent()
	var playable_ring := LevelNavBaker._get_playable_rect(ring_root) if ring_root != null else Rect2()
	var has_ring_bounds := (playable_ring.size.x > 1.0 and playable_ring.size.y > 1.0)
	var nav_ready_ring := LevelNavBaker.is_nav_ready(get_world_3d())
	var nav_map_ring := get_world_3d().get_navigation_map() if nav_ready_ring else RID()
	var feet_snapped_ring := NavigationServer3D.map_get_closest_point(nav_map_ring, Vector3(global_position.x, maxf(0.0, global_position.y - 0.85), global_position.z)) if nav_ready_ring else Vector3.ZERO
	for s in range(BOT_RING_SLOTS):
		var ang := (float(s) / float(BOT_RING_SLOTS)) * TAU
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		if is_pool_ladder and dir.dot(ladder_deck_dir) < -0.15:
			_bot_ring.append({"slot": s, "angle": ang, "pos": ctr + dir * 2.0, "eye": ctr + dir * 2.0 + Vector3(0, probe_eye_h, 0), "valid": false, "tried": true})
			continue
		# Directional surface distance from object center along `dir` (tight effective range — no 6m cross-pool arcing!)
		var surf_ext := absf(dir.x) * hx_world + absf(dir.z) * hz_world
		var r_mid := clampf(surf_ext + 1.15, 1.25, 2.25)
		var r_far := clampf(surf_ext + (1.45 if is_low_or_thin else 1.65), 1.55, 2.85)
		var r_tight := clampf(surf_ext + 0.88, 0.92, 1.95)
		var r_wide := clampf(surf_ext + 2.15, 2.2, 3.35)
		var try_radii := [r_mid, r_far, r_tight, r_wide]
		var valid := false
		var chosen_pos := Vector3(ctr.x + dir.x * r_mid, global_position.y, ctr.z + dir.z * r_mid)
		var chosen_eye := chosen_pos + Vector3(0, probe_eye_h, 0)
		var fallback_pos := chosen_pos
		var fallback_eye := chosen_eye
		var has_elev_fallback := false

		for try_r in try_radii:
			var cand := Vector3(ctr.x + dir.x * try_r, global_position.y, ctr.z + dir.z * try_r)
			# 1. Grounded floor check
			var gq := PhysicsRayQueryParameters3D.create(cand + Vector3(0, 1.4, 0), cand + Vector3(0, -1.6, 0))
			gq.collision_mask = 1
			gq.exclude = [get_rid()]
			var gh := space.intersect_ray(gq)
			if gh.is_empty():
				continue
			var fy: float = (gh["position"] as Vector3).y
			var stand_pos := Vector3(cand.x, fy, cand.z)
			if has_ring_bounds and not playable_ring.grow(-0.30).has_point(Vector2(stand_pos.x, stand_pos.z)):
				continue

			# 2. Player body clearance check (layers 1 | 2 catches walls, InvisibleBounds & props!)
			var sq := PhysicsShapeQueryParameters3D.new()
			sq.shape = _bot_probe_sphere
			sq.transform = Transform3D(Basis.IDENTITY, stand_pos + Vector3(0, 0.95, 0))
			sq.collision_mask = 3
			sq.exclude = [get_rid()]
			if not space.intersect_shape(sq, 1).is_empty():
				continue

			# 3. Line-of-sight check from eye to the near facing edge of the object
			# (handles wall-mounted trims AND low shelves tucked underneath worktops!)
			var c_eye := stand_pos + Vector3(0, probe_eye_h, 0)
			var dir_to_eye := (c_eye - ctr).normalized()
			var near_off := clampf(surf_ext * 0.88, 0.14, maxf(0.14, surf_ext + 0.08))
			var los_tgt := ctr + dir_to_eye * near_off
			var lq := PhysicsRayQueryParameters3D.create(c_eye, los_tgt)
			lq.collision_mask = 1
			lq.exclude = self_rids
			var lh := space.intersect_ray(lq)
			if not lh.is_empty():
				continue

			# 4. Connected NavMesh reachability check: NEVER place a ring slot on a disconnected island
			# behind a solid wall (e.g. behind House Wing R / Office Wing Wall / Store Wing)!
			if nav_ready_ring:
				var g_snap := NavigationServer3D.map_get_closest_point(nav_map_ring, stand_pos)
				var p_chk := NavigationServer3D.map_get_path(nav_map_ring, feet_snapped_ring, g_snap, true)
				if p_chk.is_empty():
					continue
				var last_wp := p_chk[p_chk.size() - 1]
				if Vector2(last_wp.x - stand_pos.x, last_wp.z - stand_pos.z).length() > 0.90:
					continue

			# Prefer true ground-level standing spots (y <= 0.35m); avoid climbing garden soil/shrubs unless no ground spot works!
			if stand_pos.y > 0.35:
				if not has_elev_fallback:
					has_elev_fallback = true
					fallback_pos = stand_pos
					fallback_eye = c_eye
				continue

			valid = true
			chosen_pos = stand_pos
			chosen_eye = c_eye
			break

		if not valid and has_elev_fallback:
			valid = true
			chosen_pos = fallback_pos
			chosen_eye = fallback_eye

		_bot_ring.append({"slot": s, "angle": ang, "pos": chosen_pos, "eye": chosen_eye, "valid": valid, "tried": false, "is_anchor": false})
		if valid:
			_bot_ring_valid_count += 1

	# Upgrade matching ring slots with authored CleanablePrefab ApproachAnchors (effective prefab cleaning angles!)
	var pf_owner: CleanablePrefab = null
	var p_walk: Node = surf.get_parent()
	while p_walk != null:
		if p_walk is CleanablePrefab:
			pf_owner = p_walk as CleanablePrefab
			break
		p_walk = p_walk.get_parent()
	if pf_owner != null:
		for anc in pf_owner.get_approach_anchors():
			var a_pos: Vector3 = anc["pos"]
			if Vector2(a_pos.x - ctr.x, a_pos.z - ctr.z).length() > 3.6:
				continue
			var gq_a := PhysicsRayQueryParameters3D.create(a_pos + Vector3(0, 1.4, 0), a_pos + Vector3(0, -1.6, 0))
			gq_a.collision_mask = 1
			gq_a.exclude = [get_rid()]
			var gh_a := space.intersect_ray(gq_a)
			if gh_a.is_empty():
				continue
			var stand_a := Vector3(a_pos.x, (gh_a["position"] as Vector3).y, a_pos.z)
			if has_ring_bounds and not playable_ring.grow(-0.30).has_point(Vector2(stand_a.x, stand_a.z)):
				continue
			var sq_a := PhysicsShapeQueryParameters3D.new()
			sq_a.shape = _bot_probe_sphere
			sq_a.transform = Transform3D(Basis.IDENTITY, stand_a + Vector3(0, 0.95, 0))
			sq_a.collision_mask = 3
			sq_a.exclude = [get_rid()]
			if not space.intersect_shape(sq_a, 1).is_empty():
				continue
			if nav_ready_ring:
				var gs_a := NavigationServer3D.map_get_closest_point(nav_map_ring, stand_a)
				var p_a := NavigationServer3D.map_get_path(nav_map_ring, feet_snapped_ring, gs_a, true)
				if p_a.is_empty():
					continue
				var lw_a := p_a[p_a.size() - 1]
				if Vector2(lw_a.x - stand_a.x, lw_a.z - stand_a.z).length() > 0.90:
					continue
			var eye_a := stand_a + Vector3(0, probe_eye_h, 0)
			var lq_a := PhysicsRayQueryParameters3D.create(eye_a, ctr)
			lq_a.collision_mask = 1
			lq_a.exclude = self_rids
			if not space.intersect_ray(lq_a).is_empty():
				continue
			var ang_a := atan2(stand_a.z - ctr.z, stand_a.x - ctr.x)
			var s_idx := posmod(int(round((ang_a / TAU) * float(BOT_RING_SLOTS))), BOT_RING_SLOTS)
			var was_valid := bool(_bot_ring[s_idx]["valid"])
			_bot_ring[s_idx]["pos"] = stand_a
			_bot_ring[s_idx]["eye"] = eye_a
			_bot_ring[s_idx]["valid"] = true
			_bot_ring[s_idx]["is_anchor"] = true
			if not was_valid:
				_bot_ring_valid_count += 1


func _plan_next_ring_view(surf: CleanableSurface) -> bool:
	## Greedy 360° viewpoint coverage planner: picks the nearest unobstructed angle
	## that sees the MOST remaining dirty faces, then builds a smooth navigable arc path around obstacles!
	if _bot_ring.is_empty() or _bot_ring_valid_count <= 0:
		return false
	var samples := surf.get_dirty_face_samples(40)
	if samples.is_empty():
		return false

	# Find which ring slot is currently closest to the Bot
	var cur_ang := atan2(global_position.z - _bot_ring_center.z, global_position.x - _bot_ring_center.x)
	var cur_slot := posmod(int(round((cur_ang / TAU) * float(BOT_RING_SLOTS))), BOT_RING_SLOTS)

	var best_slot := -1
	var best_score := -1.0
	for i in range(_bot_ring.size()):
		var node: Dictionary = _bot_ring[i]
		if not bool(node["valid"]) or bool(node["tried"]):
			continue
		var v_eye: Vector3 = node["eye"]
		var v_pos: Vector3 = node["pos"]
		var vis_score := 0.0
		for sm in samples:
			var fp: Vector3 = sm["pos"]
			var fn: Vector3 = sm["normal"]
			var to_e := v_eye - fp
			var dist_e := to_e.length()
			if dist_e > 0.05:
				var d := fn.dot(to_e / dist_e)
				if d > 0.14:
					# Strongly prefer close, dead-on perpendicular views over distant/glancing angles!
					var dist_w := clampf(1.0 - maxf(0.0, dist_e - 2.5) * 0.28, 0.18, 1.0)
					vis_score += pow(clampf(d, 0.0, 1.0), 1.6) * dist_w
		if vis_score <= 0.01:
			continue
		# Gently avoid viewpoints sitting up on top of chairs/tables when floor views exist
		var elev_pen := 1.0 if v_pos.y <= 0.35 else 1.45
		var anchor_bonus := 1.35 if bool(node.get("is_anchor", false)) else 1.0
		var raw_diff := absi(i - cur_slot)
		var ring_hops := mini(raw_diff, BOT_RING_SLOTS - raw_diff)
		var score := (vis_score * anchor_bonus) / (elev_pen * (1.0 + 0.09 * float(ring_hops)))
		if score > best_score:
			best_score = score
			best_slot = i

	if best_slot < 0:
		return false

	_bot_ring_goal_slot = best_slot
	_bot_ring_path = _build_ring_arc_path(cur_slot, best_slot)
	_bot_orbit_moving = not _bot_ring_path.is_empty()
	return true


func _build_ring_arc_path(from_slot: int, to_slot: int) -> Array[int]:
	## Finds the shortest unobstructed CW or CCW arc along valid 360° ring slots (curves smoothly around walls!).
	var cw: Array[int] = []
	var cw_ok := true
	var cur := from_slot
	for _step in range(BOT_RING_SLOTS):
		if cur == to_slot:
			break
		cur = (cur + 1) % BOT_RING_SLOTS
		if not bool(_bot_ring[cur]["valid"]):
			cw_ok = false
			break
		cw.append(cur)

	var ccw: Array[int] = []
	var ccw_ok := true
	cur = from_slot
	for _step in range(BOT_RING_SLOTS):
		if cur == to_slot:
			break
		cur = posmod(cur - 1, BOT_RING_SLOTS)
		if not bool(_bot_ring[cur]["valid"]):
			ccw_ok = false
			break
		ccw.append(cur)

	if cw_ok and ccw_ok:
		return cw if cw.size() <= ccw.size() else ccw
	if cw_ok:
		return cw
	if ccw_ok:
		return ccw
	# If both arcs have a tiny obstacle gap, go directly to the valid goal node
	return [to_slot]


func _bot_defer_target(surf: CleanableSurface, reason: String = "deferred") -> void:
	if surf == null or not is_instance_valid(surf):
		return
	var id := surf.get_instance_id()
	var cnt := int(_bot_skip_count.get(id, 0)) + 1
	_bot_skip_count[id] = cnt
	_bot_skip[id] = 90.0 if cnt == 1 else (240.0 if cnt == 2 else 900.0)
	_tag_and_dump_stuck_telemetry(surf, reason, cnt)


func _tag_and_dump_stuck_telemetry(surf: CleanableSurface, reason: String, defer_count: int) -> void:
	## Tags any deferred/looping object for testing and appends a JSONL snapshot to user://bot_stuck_telemetry.jsonl
	## so problematic props, corners, and nav loops can be reproduced deterministically.
	if not surf.is_in_group("bot_stuck_tagged"):
		surf.add_to_group("bot_stuck_tagged")
	surf.set_meta("bot_stuck_reason", reason)
	surf.set_meta("bot_stuck_count", defer_count)

	var pf_id := ""
	var p: Node = surf.get_parent()
	while p != null:
		if p is CleanablePrefab:
			pf_id = (p as CleanablePrefab).prefab_id
			break
		p = p.get_parent()

	var bi := surf.get_world_bounds_info()
	var obj_pos: Vector3 = bi["center"]
	var obj_sz: Vector3 = bi["size"]
	var gs = get_node_or_null("/root/GameState")
	var rec := {
		"ts": Time.get_datetime_string_from_system(true),
		"version": str(gs.APP_VERSION) if gs else "",
		"theme": str(gs.proc_theme) if gs else "",
		"seed": int(gs.proc_seed) if gs else 0,
		"scale": float(gs.proc_scale) if gs else 1.0,
		"pool_mode": str(gs.proc_pool_mode) if gs else "",
		"profile": _get_bot_profile().id,
		"reason": reason,
		"defer_count": defer_count,
		"surface_title": surf.surface_title,
		"prefab_id": pf_id,
		"bot_role": surf.bot_role,
		"clean_ratio": snappedf(surf.get_clean_ratio(), 0.001),
		"completion_threshold": snappedf(surf.completion_threshold, 0.01),
		"obj_pos": [snappedf(obj_pos.x, 0.01), snappedf(obj_pos.y, 0.01), snappedf(obj_pos.z, 0.01)],
		"obj_size": [snappedf(obj_sz.x, 0.01), snappedf(obj_sz.y, 0.01), snappedf(obj_sz.z, 0.01)],
		"bot_pos": [snappedf(global_position.x, 0.01), snappedf(global_position.y, 0.01), snappedf(global_position.z, 0.01)],
		"bot_target_pos": [snappedf(_bot_target_pos.x, 0.01), snappedf(_bot_target_pos.y, 0.01), snappedf(_bot_target_pos.z, 0.01)],
		"bot_yaw_deg": snappedf(rad_to_deg(_yaw), 0.1),
		"nozzle_idx": _nozzle_idx,
		"fan_vertical": _fan_vertical,
		"ring_valid_count": _bot_ring_valid_count,
		"ring_goal_slot": _bot_ring_goal_slot,
		"wand_blocked": _wand_blocked,
		"nav_escape_fail_count": _nav_escape_fail_count,
		"nav_escape_last_dir": [snappedf(_nav_escape_last_dir.x, 0.01), snappedf(_nav_escape_last_dir.y, 0.01), snappedf(_nav_escape_last_dir.z, 0.01)],
	}
	var line := JSON.stringify(rec)
	print("[BOT STUCK] %s | %s (%.1f%%) prefab=%s pos=%s bot=%s defer#%d" % [
		reason, surf.surface_title, surf.get_clean_ratio() * 100.0, pf_id if pf_id != "" else "inline",
		str(rec["obj_pos"]), str(rec["bot_pos"]), defer_count
	])
	var f := FileAccess.open(STUCK_TELEMETRY_PATH, FileAccess.READ_WRITE if FileAccess.file_exists(STUCK_TELEMETRY_PATH) else FileAccess.WRITE)
	if f != null:
		f.seek_end()
		f.store_line(line)
		f.close()


func _bot_is_floor_surface(s: CleanableSurface, sz: Vector3) -> bool:
	if s.bot_role == CleanableSurface.BotRole.FLOOR:
		return true
	if s.bot_role != CleanableSurface.BotRole.AUTO:
		return false
	var tl := s.surface_title.to_lower()
	# Narrow ledges/copings/gutters/jacuzzi rims are NOT ground floors!
	if tl.find("coping") >= 0 or tl.find("rim") >= 0 or tl.find("gutter") >= 0 or tl.find("sill") >= 0 or tl.find("ledge") >= 0 or tl.find("track") >= 0:
		return false
	return (sz.y <= 0.25 and minf(sz.x, sz.z) > 0.85 and maxf(sz.x, sz.z) >= 2.0) or tl.find("floor") >= 0 or tl.find("carpet") >= 0 or tl.find("patio") >= 0 or tl.find("sidewalk") >= 0 or tl.find("tiles") >= 0


func _bot_is_wall_surface(s: CleanableSurface, sz: Vector3) -> bool:
	if s.bot_role == CleanableSurface.BotRole.WALL or s.bot_role == CleanableSurface.BotRole.THIN_HORIZ_STRIP:
		return true
	if s.bot_role != CleanableSurface.BotRole.AUTO:
		return false
	var tl := s.surface_title.to_lower()
	var pn := s.get_parent().name.to_lower() if s.get_parent() != null else ""
	# Columns, freestanding pillars, pool copings & jacuzzi rims are multi-sided 3D props (use 360° ring!), NOT 1-sided flat walls!
	if tl.find("column") >= 0 or tl.find("pool coping") >= 0 or tl.find("spa rim") >= 0 or (tl.find("pillar") >= 0 and tl.find("cap") < 0):
		return false
	var named_wall := (pn.find("wall") >= 0 or tl.find("wall") >= 0 or tl.find("siding") >= 0 or tl.find("foundation") >= 0 or tl.find("coping") >= 0 or tl.find("fascia") >= 0 or tl.find("soffit") >= 0 or tl.find("roof") >= 0 or tl.find("gutter") >= 0 or tl.find("lintel") >= 0)
	var thin_wide_vert := (maxf(sz.x, sz.z) >= 2.4 and minf(sz.x, sz.z) <= 0.65 and sz.y >= 1.2)
	return named_wall or thin_wide_vert


func _infer_category_tag(s: CleanableSurface) -> String:
	if not s.category_tags.is_empty():
		return s.category_tags[0].to_lower()
	if s.is_glass:
		return "glass"
	var tl := s.surface_title.to_lower()
	if tl.find("gutter") >= 0 or tl.find("downspout") >= 0 or tl.find("fascia") >= 0 or tl.find("soffit") >= 0 or tl.find("bracket") >= 0:
		return "gutters"
	if tl.find("pool") >= 0 or tl.find("spa") >= 0 or tl.find("jacuzzi") >= 0 or tl.find("skimmer") >= 0:
		return "pools"
	if tl.find("coping") >= 0 or tl.find("sill") >= 0 or tl.find("trim") >= 0 or tl.find("lintel") >= 0 or tl.find("cap") >= 0:
		return "trim"
	if tl.find("floor") >= 0 or tl.find("patio") >= 0 or tl.find("deck") >= 0 or tl.find("carpet") >= 0 or tl.find("rug") >= 0 or tl.find("tiles") >= 0 or tl.find("sidewalk") >= 0:
		return "floors"
	if tl.find("wall") >= 0 or tl.find("siding") >= 0 or tl.find("roof") >= 0 or tl.find("foundation") >= 0:
		return "walls"
	if tl.find("chair") >= 0 or tl.find("bench") >= 0 or tl.find("table") >= 0 or tl.find("lounger") >= 0 or tl.find("sofa") >= 0:
		return "furniture"
	return "fixtures"


func _get_priority_rank(s: CleanableSurface) -> int:
	if not has_node("/root/GameState"):
		return 5
	var gs = get_node("/root/GameState")
	var cat := _infer_category_tag(s)
	var idx: int = gs.bot_priority_order.find(cat)
	return idx if idx >= 0 else gs.bot_priority_order.size()


func _is_category_skipped(s: CleanableSurface) -> bool:
	if not has_node("/root/GameState"):
		return false
	var gs = get_node("/root/GameState")
	return gs.bot_skipped_categories.has(_infer_category_tag(s))


func _check_wand_clearance(space: PhysicsDirectSpaceState3D, eye_origin: Vector3, tip_world: Vector3) -> Dictionary:
	## Checks both the camera->nozzle-tip shaft ray (hit_from_inside=true) AND a small sphere at the tip
	## so the lance retracts cleanly instead of clipping inside walls/props or firing through meshes.
	var to_tip := tip_world - eye_origin
	var tip_dist := to_tip.length()
	var blocked := false
	var tip_inside := false
	var pullback := 0.0
	var hit_surf: CleanableSurface = null
	if tip_dist > 0.05:
		var rq := PhysicsRayQueryParameters3D.create(eye_origin, tip_world)
		rq.collision_mask = 1
		rq.hit_from_inside = true
		rq.exclude = [get_rid()]
		var rhit := space.intersect_ray(rq)
		if not rhit.is_empty():
			var hd := eye_origin.distance_to(rhit["position"])
			if hd < tip_dist - 0.03:
				blocked = true
				pullback = clampf((tip_dist - hd) + 0.08, 0.0, 0.44)
				var rcol: Object = rhit["collider"]
				if rcol is Node and (rcol as Node).get_parent() is CleanableSurface:
					hit_surf = (rcol as Node).get_parent() as CleanableSurface
	if _wand_probe_sphere == null:
		_wand_probe_sphere = SphereShape3D.new()
		_wand_probe_sphere.radius = 0.055
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = _wand_probe_sphere
	sq.transform = Transform3D(Basis.IDENTITY, tip_world)
	sq.collision_mask = 1
	sq.exclude = [get_rid()]
	var overlaps := space.intersect_shape(sq, 1)
	if not overlaps.is_empty():
		blocked = true
		tip_inside = true
		pullback = maxf(pullback, 0.28)
		if hit_surf == null:
			var scol: Object = overlaps[0]["collider"]
			if scol is Node and (scol as Node).get_parent() is CleanableSurface:
				hit_surf = (scol as Node).get_parent() as CleanableSurface
	return {"blocked": blocked, "tip_inside": tip_inside, "pullback": pullback, "surface": hit_surf}


func _has_remaining_floor_surfaces() -> bool:
	if get_tree() == null:
		return false
	for node in get_tree().get_nodes_in_group("cleanable"):
		if not (node is CleanableSurface):
			continue
		var s := node as CleanableSurface
		if s.bot_role == CleanableSurface.BotRole.FLOOR and not s.is_completed and not _bot_skip.has(s.get_instance_id()):
			if not _is_category_skipped(s):
				return true
	return false


func _has_remaining_cluster_parts(cid: int) -> bool:
	if cid == -1 or get_tree() == null:
		return false
	for node in get_tree().get_nodes_in_group("cleanable"):
		if not (node is CleanableSurface):
			continue
		var s := node as CleanableSurface
		if s.is_completed or _bot_skip.has(s.get_instance_id()) or s.bot_role == CleanableSurface.BotRole.DECOR_ONLY:
			continue
		if _is_category_skipped(s):
			continue
		if _get_object_cluster_id(s) == cid:
			return true
	return false


func _get_object_cluster_label(s: CleanableSurface) -> String:
	var n: Node = s
	var scene_root := get_tree().current_scene if get_tree() != null else null
	while n != null and n != scene_root:
		if n is CleanablePrefab:
			return (n as CleanablePrefab).prefab_id.replace("_", " ").capitalize()
		n = n.get_parent()
	return s.surface_title


func _get_object_cluster_id(s: CleanableSurface) -> int:
	## Walks up to the owning CleanablePrefab (or prop container node) so ALL sub-parts of one object
	## (e.g. AC brackets -> fan grille -> body) stay grouped atomically with zero ping-ponging!
	var n: Node = s
	var scene_root := get_tree().current_scene if get_tree() != null else null
	while n != null and n != scene_root:
		if n is CleanablePrefab:
			return n.get_instance_id()
		n = n.get_parent()
	var p := s.get_parent()
	if p != null and p != scene_root and p.name != "LevelGenerator" and p.name != "GeneratedLevel":
		return p.get_instance_id()
	return s.get_instance_id()


func _is_hot_zone_surface(s: CleanableSurface) -> bool:
	var n: Node = s.get_parent()
	while n != null:
		if n is CleanablePrefab:
			return (n as CleanablePrefab).is_hot_zone_part(s)
		n = n.get_parent()
	var tl := s.surface_title.to_lower()
	return tl.find("bracket") >= 0 or tl.find("grille") >= 0 or tl.find("handle") >= 0 or tl.find("slat") >= 0 or tl.find("strut") >= 0


func _rebuild_bot_queue() -> void:
	## Atomic object-first planner:
	##   1. Honors GameState.bot_pinned_target, bot_priority_order, bot_skipped_categories.
	##   2. Keeps EVERY sibling part of one object/prefab glued together as one cluster
	##      (hot zones / brackets / grilles FIRST, then body/sides) -> ZERO ping-ponging!
	##   3. Orders object clusters by BotProfile.order_mode + subtle tie-break variance.
	_bot_queue.clear()
	var prof := _get_bot_profile()
	var pinned_items: Array[CleanableSurface] = []
	var pin_name := str(get_node("/root/GameState").bot_pinned_target) if has_node("/root/GameState") else ""
	var items: Array[CleanableSurface] = []

	for node in get_tree().get_nodes_in_group("cleanable"):
		if not (node is CleanableSurface):
			continue
		var s := node as CleanableSurface
		if s.is_completed or _bot_skip.has(s.get_instance_id()) or s.bot_role == CleanableSurface.BotRole.DECOR_ONLY:
			continue
		if pin_name != "" and s.surface_title == pin_name:
			pinned_items.append(s)
			continue
		if _is_category_skipped(s):
			continue
		items.append(s)

	# Group ALL dirty surfaces into atomic object clusters; cluster rank = min priority rank among its parts!
	# (Note: for mixed pool+deck clusters like InGroundPool, rank by the non-floor parts when any exist so
	#  open yard floors run cleanly first without dragging pool copings/ladders ahead of walls!)
	var clusters_by_id: Dictionary = {}
	for s in items:
		var cid := _get_object_cluster_id(s)
		var rank := _get_priority_rank(s)
		var is_flr := (_infer_category_tag(s) == "floors")
		var ctr: Vector3 = s.get_world_bounds_info()["center"]
		var rad: float = float(s.get_world_bounds_info()["radius"])
		if not clusters_by_id.has(cid):
			clusters_by_id[cid] = {
				"cid": cid,
				"rank": rank,
				"non_floor_rank": 999 if is_flr else rank,
				"has_non_floor": not is_flr,
				"sum": ctr,
				"count": 1,
				"max_y": ctr.y,
				"max_rad": rad,
				"parts": [s],
			}
		else:
			var entry: Dictionary = clusters_by_id[cid]
			entry["rank"] = mini(int(entry["rank"]), rank)
			if not is_flr:
				entry["has_non_floor"] = true
				entry["non_floor_rank"] = mini(int(entry["non_floor_rank"]), rank)
			entry["sum"] = (entry["sum"] as Vector3) + ctr
			entry["count"] = int(entry["count"]) + 1
			entry["max_y"] = maxf(float(entry["max_y"]), ctr.y)
			entry["max_rad"] = maxf(float(entry["max_rad"]), rad)
			(entry["parts"] as Array).append(s)

	var buckets: Dictionary = {}
	for cid in clusters_by_id.keys():
		var e: Dictionary = clusters_by_id[cid]
		e["center"] = (e["sum"] as Vector3) / float(e["count"])
		# Inside each atomic object: Hot Zones / brackets / grilles / handles FIRST, then body top-to-bottom!
		(e["parts"] as Array).sort_custom(func(a: CleanableSurface, b: CleanableSurface):
			var ha := _is_hot_zone_surface(a)
			var hb := _is_hot_zone_surface(b)
			if ha != hb:
				return ha
			return (a.get_world_bounds_info()["center"] as Vector3).y > (b.get_world_bounds_info()["center"] as Vector3).y
		)
		var rk := int(e["non_floor_rank"]) if bool(e["has_non_floor"]) else int(e["rank"])
		if not buckets.has(rk):
			buckets[rk] = []
		(buckets[rk] as Array).append(e)

	var rank_keys := buckets.keys()
	rank_keys.sort()

	for s in pinned_items:
		_bot_queue.append(s)
	if not pinned_items.is_empty() and has_node("/root/GameState"):
		get_node("/root/GameState").bot_pinned_target = ""

	var cursor := global_position
	for rk in rank_keys:
		var pool: Array = buckets[rk]
		match prof.order_mode:
			BotProfile.OrderMode.TOP_DOWN:
				pool.sort_custom(func(a: Dictionary, b: Dictionary):
					return float(a["max_y"]) > float(b["max_y"])
				)
				for cl in pool:
					for s in (cl["parts"] as Array):
						_bot_queue.append(s as CleanableSurface)
			BotProfile.OrderMode.BIGGEST_FIRST:
				pool.sort_custom(func(a: Dictionary, b: Dictionary):
					return float(a["max_rad"]) > float(b["max_rad"])
				)
				for cl in pool:
					for s in (cl["parts"] as Array):
						_bot_queue.append(s as CleanableSurface)
			_:
				while not pool.is_empty():
					var best_i := 0
					var best_score := INF
					for i in range(pool.size()):
						var cl: Dictionary = pool[i]
						var d := cursor.distance_to(cl["center"] as Vector3)
						var jitter := 1.0 + _bot_rng.randf_range(0.0, prof.tie_break_randomness * 0.45)
						var score := d * jitter
						if score < best_score:
							best_score = score
							best_i = i
					var picked_cl: Dictionary = pool[best_i]
					pool.remove_at(best_i)
					cursor = picked_cl["center"]
					for s in (picked_cl["parts"] as Array):
						_bot_queue.append(s as CleanableSurface)

	if _bot_queue.is_empty() and not _bot_skip.is_empty():
		_bot_skip.clear()
		_bot_active_cluster_id = -1
		_rebuild_bot_queue()


func _find_unfinished_higher_priority(cand_rank: int) -> CleanableSurface:
	## Upper-level priority checker: before moving down to a lower priority tier (e.g. Groundskeeper
	## leaving floors/walls for pools/furniture), verify ALL higher-priority surfaces are truly complete.
	## Re-engages any unfinished higher-priority surface (even if temporarily deferred, up to 2 retries)
	## so incomplete walls/floors are finished instead of abandoned!
	if get_tree() == null or cand_rank <= 0:
		return null
	var best_retry: CleanableSurface = null
	var best_retry_rank := cand_rank
	var best_retry_d := INF
	for node in get_tree().get_nodes_in_group("cleanable"):
		if not (node is CleanableSurface):
			continue
		var s := node as CleanableSurface
		if s.is_completed or s.bot_role == CleanableSurface.BotRole.DECOR_ONLY or _is_category_skipped(s):
			continue
		var rk := _get_priority_rank(s)
		if rk >= cand_rank:
			continue
		var sid := s.get_instance_id()
		if _bot_skip.has(sid) and int(_bot_skip_count.get(sid, 0)) <= 2:
			var d := global_position.distance_squared_to(s.get_world_bounds_info()["center"])
			if rk < best_retry_rank or (rk == best_retry_rank and d < best_retry_d):
				best_retry = s
				best_retry_rank = rk
				best_retry_d = d
	if best_retry != null:
		_bot_skip.erase(best_retry.get_instance_id())
		return best_retry
	return null


func _pop_next_bot_target() -> CleanableSurface:
	## Finish-the-object rule: when finish_prop_strictness >= 0.70 (Pro, Methodical, Detailer, Laid-Back),
	## finish ALL reachable sibling parts of the active object cluster (e.g. AC struts -> grille -> body)
	## before moving to ANY other object — zero ping-ponging!
	var prof := _get_bot_profile()
	if _bot_active_cluster_id != -1 and prof.finish_prop_strictness >= 0.70:
		for i in range(_bot_queue.size()):
			var s: CleanableSurface = _bot_queue[i]
			if not is_instance_valid(s) or s.is_completed or _bot_skip.has(s.get_instance_id()):
				continue
			if _get_object_cluster_id(s) == _bot_active_cluster_id:
				_bot_queue.remove_at(i)
				return s

	# Otherwise pick next object cleanly (strict order when strictness >= 0.85, short lookahead for Speedrunner)
	while not _bot_queue.is_empty():
		var head: CleanableSurface = _bot_queue[0]
		if not is_instance_valid(head) or head.is_completed or _bot_skip.has(head.get_instance_id()):
			_bot_queue.remove_at(0)
			continue
		if prof.finish_prop_strictness >= 0.70:
			var hi_retry := _find_unfinished_higher_priority(_get_priority_rank(head))
			if hi_retry != null:
				_bot_queue.erase(hi_retry)
				_bot_active_cluster_id = _get_object_cluster_id(hi_retry)
				return hi_retry
			_bot_queue.remove_at(0)
			_bot_active_cluster_id = _get_object_cluster_id(head)
			return head
		break

	var i := 0
	var best_i := -1
	var best_d := INF
	var checked := 0
	while i < _bot_queue.size() and checked < 12:
		var s: CleanableSurface = _bot_queue[i]
		if not is_instance_valid(s) or s.is_completed or _bot_skip.has(s.get_instance_id()):
			_bot_queue.remove_at(i)
			continue
		var d := global_position.distance_squared_to(s.get_world_bounds_info()["center"])
		if best_i < 0 or d < best_d * 0.55:
			best_d = d
			best_i = i
		i += 1
		checked += 1
	if best_i < 0:
		_bot_active_cluster_id = -1
		return null
	var picked: CleanableSurface = _bot_queue[best_i]
	var hi_retry_2 := _find_unfinished_higher_priority(_get_priority_rank(picked))
	if hi_retry_2 != null:
		_bot_queue.erase(hi_retry_2)
		_bot_active_cluster_id = _get_object_cluster_id(hi_retry_2)
		return hi_retry_2
	_bot_queue.remove_at(best_i)
	_bot_active_cluster_id = _get_object_cluster_id(picked)
	return picked


# --- Rich Behavioral Demo Recorder (for cloning player habits into the Auto-Clean Bot) ---

func is_recording_demo() -> bool:
	return _demo_rec


func get_demo_sample_count() -> int:
	return _demo_samples


func toggle_demo_recording() -> bool:
	if _demo_rec:
		stop_demo_recording()
		return false
	return start_demo_recording()


func start_demo_recording() -> bool:
	if _demo_rec:
		return true
	_demo_file = FileAccess.open(DEMO_SAVE_PATH, FileAccess.WRITE)
	if _demo_file == null:
		push_warning("DemoRecorder: failed to open %s" % DEMO_SAVE_PATH)
		return false
	_demo_rec = true
	_demo_t = 0.0
	_demo_accum = 0.0
	_demo_samples = 0
	_demo_last_yaw = _yaw
	_demo_last_pitch = _pitch
	_demo_has_last_hit = false
	_demo_last_surf_id = 0
	_demo_last_surf_name = ""
	_demo_last_surf_ratio = 0.0
	_demo_surf_enter_t = 0.0
	_demo_spray_start_t = 0.0
	_demo_last_surf_completed_id = 0
	var meta := {
		"type": "meta",
		"event": "start",
		"ts": Time.get_datetime_string_from_system(false, true),
		"platform": OS.get_name(),
		"move_speed": move_speed,
		"look_sens": _sens_mult,
		"invert_y": _invert_y,
		"path_abs": ProjectSettings.globalize_path(DEMO_SAVE_PATH),
	}
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		meta["version"] = str(gs.APP_VERSION)
		meta["free_play"] = bool(gs.free_play)
		meta["free_play_max"] = bool(gs.free_play_max_upgrades)
		meta["upgrades"] = gs.upgrade_levels.duplicate()
		meta["proc_theme"] = str(gs.proc_theme)
		meta["proc_seed"] = int(gs.proc_seed)
		meta["proc_scale"] = float(gs.proc_scale)
		meta["proc_density"] = float(gs.proc_density)
		meta["proc_dirt"] = float(gs.proc_dirt_level)
		meta["vision_mode"] = _demo_get_vision_mode()
		_demo_last_vision = int(meta["vision_mode"])
	_demo_write(meta)
	print("[DemoRecorder] STARTED -> %s" % ProjectSettings.globalize_path(DEMO_SAVE_PATH))
	demo_recording_changed.emit(true, 0, ProjectSettings.globalize_path(DEMO_SAVE_PATH))
	return true


func stop_demo_recording() -> void:
	if not _demo_rec:
		return
	var abs_p := ProjectSettings.globalize_path(DEMO_SAVE_PATH)
	_demo_write({
		"type": "meta",
		"event": "stop",
		"t": snappedf(_demo_t, 0.001),
		"samples": _demo_samples,
		"path_abs": abs_p,
	})
	if _demo_file != null:
		_demo_file.flush()
		_demo_file.close()
		_demo_file = null
	_demo_rec = false
	print("[DemoRecorder] STOPPED (%d samples, %.1fs) -> %s" % [_demo_samples, _demo_t, abs_p])
	demo_recording_changed.emit(false, _demo_samples, abs_p)


func _demo_write(d: Dictionary) -> void:
	if _demo_file != null:
		_demo_file.store_line(JSON.stringify(d))


func _demo_classify_surface(s: CleanableSurface) -> String:
	if s == null or not is_instance_valid(s):
		return "none"
	if s.is_glass:
		return "glass"
	var sz: Vector3 = s.get_world_bounds_info()["size"]
	if _bot_is_floor_surface(s, sz):
		return "floor"
	if s.mesh_shape == 4:
		return "slat"
	if _bot_is_wall_surface(s, sz):
		return "wall"
	if sz.y >= maxf(sz.x, sz.z) * 1.6 and minf(sz.x, sz.z) <= 0.45 and sz.y >= 0.35:
		return "thin_post"
	if s.mesh_shape == 5:
		return "lathe"
	if maxf(sz.x, sz.z) >= 2.0:
		return "broad_flat"
	return "small_prop"


func _demo_log_event(ev_name: String, extra: Dictionary = {}) -> void:
	if not _demo_rec:
		return
	var d := {
		"type": "event",
		"event": ev_name,
		"t": snappedf(_demo_t, 0.001),
		"tool": _tool_idx,
		"nozzle": _nozzle_idx,
		"fan_v": _fan_vertical,
		"spray": _is_spraying,
	}
	for k in extra.keys():
		d[k] = extra[k]
	_demo_write(d)


func _demo_get_vision_mode() -> int:
	if _demo_last_hit_surf != null and is_instance_valid(_demo_last_hit_surf):
		return int(_demo_last_hit_surf._vision_mode)
	var nodes := get_tree().get_nodes_in_group("cleanable") if get_tree() != null else []
	if not nodes.is_empty() and nodes[0] is CleanableSurface:
		return int((nodes[0] as CleanableSurface)._vision_mode)
	return 0


func _demo_tick(delta: float) -> void:
	_demo_t += delta
	_demo_accum += delta
	var cur_vis := _demo_get_vision_mode()
	if cur_vis != _demo_last_vision:
		_demo_last_vision = cur_vis
		_demo_log_event("vision_toggle", {
			"mode": cur_vis,
			"surf_name": _demo_last_surf_name,
			"surf_ratio": snappedf(_demo_last_surf_ratio, 0.001),
		})
	if _demo_accum < 0.066: # ~15 Hz high-resolution behavioral capture
		return
	var dt := _demo_accum
	_demo_accum = 0.0

	var yaw_rate := wrapf(_yaw - _demo_last_yaw, -PI, PI) / maxf(0.001, dt)
	var pitch_rate := (_pitch - _demo_last_pitch) / maxf(0.001, dt)
	_demo_last_yaw = _yaw
	_demo_last_pitch = _pitch

	var surf := _demo_last_hit_surf if (_demo_last_hit_surf != null and is_instance_valid(_demo_last_hit_surf)) else null
	var eye := camera.global_position if camera else (global_position + Vector3(0, 1.55, 0))
	var surf_id := surf.get_instance_id() if surf != null else 0
	var surf_name := surf.surface_title if surf != null else ""
	var surf_kind := _demo_classify_surface(surf)
	var surf_ratio := surf.get_clean_ratio() if surf != null else 0.0
	var clean_delta := 0.0

	if surf_id != _demo_last_surf_id:
		if _demo_last_surf_id != 0:
			_demo_log_event("surface_switch", {
				"from_name": _demo_last_surf_name,
				"from_ratio": snappedf(_demo_last_surf_ratio, 0.001),
				"dwell_s": snappedf(_demo_t - _demo_surf_enter_t, 0.01),
				"to_name": surf_name,
				"to_kind": surf_kind,
				"to_ratio": snappedf(surf_ratio, 0.001),
			})
		_demo_last_surf_id = surf_id
		_demo_last_surf_name = surf_name
		_demo_last_surf_ratio = surf_ratio
		_demo_surf_enter_t = _demo_t
		_demo_has_last_hit = false
	else:
		clean_delta = surf_ratio - _demo_last_surf_ratio
		_demo_last_surf_ratio = surf_ratio

	if surf != null and surf.is_completed and _demo_last_surf_completed_id != surf_id:
		_demo_last_surf_completed_id = surf_id
		_demo_log_event("surface_complete", {
			"surf_name": surf_name,
			"surf_kind": surf_kind,
			"dwell_s": snappedf(_demo_t - _demo_surf_enter_t, 0.01),
		})

	var hit_dist := -1.0
	var view_dot := 0.0
	var is_dirty := false
	var aim_speed := 0.0
	var sweep_lat := 0.0
	var sweep_vert := 0.0
	var orbit_deg := 0.0
	var hpos_arr := []
	var hnorm_arr := []
	var s_sz_arr := []
	var aim_rel_arr := []
	if _demo_last_hit_valid and _demo_last_hit_dict.has("position"):
		var hp: Vector3 = _demo_last_hit_dict["position"]
		var hn: Vector3 = _demo_last_hit_dict["normal"]
		hit_dist = eye.distance_to(hp)
		var to_e := (eye - hp).normalized()
		view_dot = hn.dot(to_e)
		hpos_arr = [snappedf(hp.x, 0.005), snappedf(hp.y, 0.005), snappedf(hp.z, 0.005)]
		hnorm_arr = [snappedf(hn.x, 0.01), snappedf(hn.y, 0.01), snappedf(hn.z, 0.01)]
		if _demo_has_last_hit:
			var dp := hp - _demo_last_hit_pos
			aim_speed = dp.length() / maxf(0.001, dt)
			sweep_vert = dp.y / maxf(0.001, dt)
			sweep_lat = Vector2(dp.x, dp.z).length() / maxf(0.001, dt)
		_demo_last_hit_pos = hp
		_demo_has_last_hit = true
		if surf != null:
			is_dirty = surf.is_world_point_dirty(hp, hn, 0.25)
			var bi := surf.get_world_bounds_info()
			var sc: Vector3 = bi["center"]
			var ss: Vector3 = bi["size"]
			s_sz_arr = [snappedf(ss.x, 0.01), snappedf(ss.y, 0.01), snappedf(ss.z, 0.01)]
			aim_rel_arr = [snappedf(hp.x - sc.x, 0.005), snappedf(hp.y - sc.y, 0.005), snappedf(hp.z - sc.z, 0.005)]
			orbit_deg = snappedf(rad_to_deg(atan2(global_position.z - sc.z, global_position.x - sc.x)), 0.5)
	else:
		_demo_has_last_hit = false

	_demo_write({
		"type": "sample",
		"t": snappedf(_demo_t, 0.001),
		"dt": snappedf(dt, 0.001),
		"pos": [snappedf(global_position.x, 0.005), snappedf(global_position.y, 0.005), snappedf(global_position.z, 0.005)],
		"vel": [snappedf(velocity.x, 0.01), snappedf(velocity.y, 0.01), snappedf(velocity.z, 0.01)],
		"spd_h": snappedf(Vector2(velocity.x, velocity.z).length(), 0.01),
		"yaw": snappedf(_yaw, 0.002),
		"pitch": snappedf(_pitch, 0.002),
		"yaw_rate": snappedf(yaw_rate, 0.01),
		"pitch_rate": snappedf(pitch_rate, 0.01),
		"move_in": [snappedf(_move_input.x, 0.01), snappedf(_move_input.y, 0.01)],
		"tool": _tool_idx,
		"nozzle": _nozzle_idx,
		"fan_v": _fan_vertical,
		"spray": _is_spraying,
		"vision": cur_vis,
		"surf": surf_name,
		"kind": surf_kind,
		"shape": surf.mesh_shape if surf != null else -1,
		"style": surf.surface_style if surf != null else -1,
		"thick": snappedf(surf.initial_thickness, 0.01) if surf != null else 0.0,
		"thresh": snappedf(surf.completion_threshold, 0.01) if surf != null else 0.0,
		"ratio": snappedf(surf_ratio, 0.0005),
		"dratio": snappedf(clean_delta, 0.0005),
		"dirty": is_dirty,
		"dist": snappedf(hit_dist, 0.01),
		"dot": snappedf(view_dot, 0.01),
		"aim_spd": snappedf(aim_speed, 0.01),
		"sw_lat": snappedf(sweep_lat, 0.01),
		"sw_vert": snappedf(sweep_vert, 0.01),
		"orbit_deg": orbit_deg,
		"hpos": hpos_arr,
		"hnorm": hnorm_arr,
		"s_sz": s_sz_arr,
		"aim_rel": aim_rel_arr,
	})
	_demo_samples += 1
	if _demo_samples % 30 == 0 and _demo_file != null:
		_demo_file.flush()
