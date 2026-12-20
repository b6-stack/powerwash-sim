class_name PlayerController
extends CharacterBody3D

## First-person pressure washer controller supporting iPhone touch + desktop mouse/keyboard.

signal nozzle_changed(nozzle_name: String, index: int)

const NOZZLES := [
	{"name": "0° Pinpoint", "radius_uv": 0.022, "strength": 0.95, "spread_deg": 0.0, "rays": 1, "range": 9.0, "color": Color(0.95, 0.28, 0.24)},
	{"name": "15° Narrow", "radius_uv": 0.036, "strength": 0.65, "spread_deg": 2.5, "rays": 3, "range": 7.5, "color": Color(0.96, 0.78, 0.20)},
	{"name": "25° Medium", "radius_uv": 0.052, "strength": 0.45, "spread_deg": 5.0, "rays": 5, "range": 6.5, "color": Color(0.28, 0.84, 0.42)},
	{"name": "40° Wide", "radius_uv": 0.075, "strength": 0.30, "spread_deg": 8.5, "rays": 7, "range": 5.5, "color": Color(0.92, 0.95, 0.98)},
]

@export var move_speed: float = 4.2
@export var touch_look_sensitivity: float = 0.0045
@export var mouse_look_sensitivity: float = 0.0025

@onready var camera: Camera3D = $Camera3D
@onready var spray_particles: CPUParticles3D = $Camera3D/WandPivot/NozzleTip/SprayParticles
@onready var nozzle_ring: MeshInstance3D = $Camera3D/WandPivot/NozzleRing

var _yaw: float = 0.0
var _pitch: float = -0.1
var _move_input: Vector2 = Vector2.ZERO
var _is_spraying: bool = false
var _nozzle_idx: int = 2
var _look_touch_id: int = -1
var _spray_accum: float = 0.0


func _ready() -> void:
	_apply_nozzle_visuals()


func set_move_input(vec: Vector2) -> void:
	_move_input = vec.limit_length(1.0)


func set_spraying(active: bool) -> void:
	_is_spraying = active
	if spray_particles:
		spray_particles.emitting = active


func cycle_nozzle() -> void:
	_nozzle_idx = (_nozzle_idx + 1) % NOZZLES.size()
	_apply_nozzle_visuals()


func _apply_nozzle_visuals() -> void:
	var n: Dictionary = NOZZLES[_nozzle_idx]
	nozzle_changed.emit(n["name"], _nozzle_idx)
	if spray_particles:
		spray_particles.spread = maxf(2.0, float(n["spread_deg"]) * 1.4)
	if nozzle_ring and nozzle_ring.material_override is StandardMaterial3D:
		(nozzle_ring.material_override as StandardMaterial3D).albedo_color = n["color"]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and _look_touch_id == -1:
			_look_touch_id = st.index
		elif not st.pressed and st.index == _look_touch_id:
			_look_touch_id = -1
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _look_touch_id:
			_rotate_look(sd.relative * touch_look_sensitivity)
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_rotate_look((event as InputEventMouseMotion).relative * mouse_look_sensitivity)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and mb.pressed:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			set_spraying(mb.pressed)
	elif event is InputEventKey and event.pressed:
		var ke := event as InputEventKey
		if ke.keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif ke.keycode == KEY_Q:
			cycle_nozzle()


func _rotate_look(delta_rad: Vector2) -> void:
	_yaw -= delta_rad.x
	_pitch = clampf(_pitch - delta_rad.y, -1.25, 1.15)
	rotation.y = _yaw
	if camera:
		camera.rotation.x = _pitch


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

	move_and_slide()

	if _is_spraying:
		_spray_accum += delta
		if _spray_accum >= 0.03:
			_spray_accum = 0.0
			_perform_spray_casts()


func _perform_spray_casts() -> void:
	if camera == null:
		return
	var space := get_world_3d().direct_space_state
	var n: Dictionary = NOZZLES[_nozzle_idx]
	var ray_count: int = n["rays"]
	var spread_rad := deg_to_rad(float(n["spread_deg"]))
	var max_range: float = n["range"]
	var radius_uv: float = n["radius_uv"]
	var strength: float = n["strength"]

	var origin := camera.global_position
	var cam_basis := camera.global_transform.basis

	for i in range(ray_count):
		var offset_x := 0.0
		if ray_count > 1:
			offset_x = lerpf(-spread_rad, spread_rad, float(i) / float(ray_count - 1))
		var dir := (cam_basis * Vector3(sin(offset_x), 0.0, -cos(offset_x))).normalized()
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * max_range)
		query.exclude = [get_rid()]
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue

		var collider: Object = hit["collider"]
		if collider is Node:
			var parent := (collider as Node).get_parent()
			if parent is CleanableSurface:
				(parent as CleanableSurface).apply_spray(hit["position"], hit["normal"], radius_uv, strength)
