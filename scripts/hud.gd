class_name GameHUD
extends CanvasLayer

## Mobile-friendly HUD for iPhone 12 with safe-area padding, virtual stick, spray button, and progress bar.

@export var player_path: NodePath

@onready var top_safe: Control = $TopSafe
@onready var bottom_safe: Control = $BottomSafe
@onready var progress_bar: ProgressBar = $TopSafe/TopPanel/VBox/ProgressBar
@onready var progress_label: Label = $TopSafe/TopPanel/VBox/ProgressLabel
@onready var toast_label: Label = $TopSafe/ToastLabel
@onready var nozzle_button: Button = $BottomSafe/RightControls/NozzleButton
@onready var spray_button: Button = $BottomSafe/RightControls/SprayButton
@onready var move_pad: Control = $BottomSafe/MovePad
@onready var move_knob: ColorRect = $BottomSafe/MovePad/Knob
@onready var aim_pad: Control = $BottomSafe/AimPad
@onready var aim_knob: ColorRect = $BottomSafe/AimPad/Knob

var _player: PlayerController
var _surfaces: Array[CleanableSurface] = []
var _use_dual_stick: bool = OS.has_feature("web")
var _move_touch_id: int = -1
var _spray_touch_id: int = -1
var _look_touch_id: int = -1
var _look_last_pos: Vector2 = Vector2.ZERO
var _toast_timer: float = 0.0


func _ready() -> void:
	if player_path != NodePath(""):
		_player = get_node(player_path) as PlayerController

	if _player:
		_player.nozzle_changed.connect(_on_nozzle_changed)

	spray_button.button_down.connect(func(): if _player: _player.set_spraying(true))
	spray_button.button_up.connect(func(): if _player: _player.set_spraying(false))
	nozzle_button.pressed.connect(func(): if _player: _player.cycle_nozzle())
	if DisplayServer.is_touchscreen_available():
		spray_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nozzle_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	aim_pad.visible = _use_dual_stick

	for node in get_tree().get_nodes_in_group("cleanable"):
		if node is CleanableSurface:
			var surf := node as CleanableSurface
			_surfaces.append(surf)
			surf.progress_changed.connect(_on_surface_progress)
			surf.completed.connect(_on_surface_completed)

	_apply_safe_area()
	get_viewport().size_changed.connect(_apply_safe_area)
	_update_total_progress()


func _apply_safe_area() -> void:
	var screen_size := Vector2(DisplayServer.window_get_size())
	if screen_size.x <= 0.0 or screen_size.y <= 0.0:
		return
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if safe.size.x <= 0.0 or safe.size.y <= 0.0:
		return
	var vp_size := get_viewport().get_visible_rect().size
	var scale_x := vp_size.x / screen_size.x
	var scale_y := vp_size.y / screen_size.y

	var pad_left := maxf(28.0, safe.position.x * scale_x + 16.0)
	var pad_right := maxf(28.0, (screen_size.x - safe.end.x) * scale_x + 16.0)
	var pad_top := maxf(24.0, safe.position.y * scale_y + 16.0)
	var pad_bottom := maxf(28.0, (screen_size.y - safe.end.y) * scale_y + 16.0)

	top_safe.offset_left = pad_left
	top_safe.offset_right = -pad_right
	top_safe.offset_top = pad_top
	top_safe.offset_bottom = pad_top + 150.0

	bottom_safe.offset_left = pad_left
	bottom_safe.offset_right = -pad_right
	bottom_safe.offset_bottom = -pad_bottom
	bottom_safe.offset_top = -pad_bottom - 280.0


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			toast_label.visible = false


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _move_touch_id == -1 and move_pad.get_global_rect().has_point(st.position):
				_move_touch_id = st.index
				_update_move_stick(st.position)
				get_viewport().set_input_as_handled()
			elif _spray_touch_id == -1 and spray_button.get_global_rect().has_point(st.position):
				_spray_touch_id = st.index
				if _player:
					_player.set_spraying(true)
				spray_button.modulate = Color(0.55, 0.90, 1.0)
				get_viewport().set_input_as_handled()
			elif nozzle_button.get_global_rect().has_point(st.position):
				if _player:
					_player.cycle_nozzle()
				get_viewport().set_input_as_handled()
			elif _use_dual_stick:
				if _look_touch_id == -1 and aim_pad.get_global_rect().has_point(st.position):
					_look_touch_id = st.index
					_update_aim_stick(st.position)
					get_viewport().set_input_as_handled()
			elif _look_touch_id == -1:
				_look_touch_id = st.index
				_look_last_pos = st.position
				get_viewport().set_input_as_handled()
		else:
			if st.index == _move_touch_id:
				_move_touch_id = -1
				_reset_move_stick()
				get_viewport().set_input_as_handled()
			elif st.index == _spray_touch_id:
				_spray_touch_id = -1
				if _player:
					_player.set_spraying(false)
				spray_button.modulate = Color(1.0, 1.0, 1.0)
				get_viewport().set_input_as_handled()
			elif st.index == _look_touch_id:
				_look_touch_id = -1
				if _use_dual_stick:
					_reset_aim_stick()
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _move_touch_id:
			_update_move_stick(sd.position)
			get_viewport().set_input_as_handled()
		elif sd.index == _look_touch_id:
			if _use_dual_stick:
				_update_aim_stick(sd.position)
			else:
				var raw_delta := sd.position - _look_last_pos
				_look_last_pos = sd.position
				# Ignore sudden Safari touch-ID coordinate jumps.
				if raw_delta.length() <= 100.0 and raw_delta.length_squared() > 0.25:
					if _player:
						_player.rotate_look_touch(raw_delta.limit_length(35.0))
			get_viewport().set_input_as_handled()


func _update_move_stick(touch_pos: Vector2) -> void:
	var rect := move_pad.get_global_rect()
	var center := rect.get_center()
	var radius := rect.size.x * 0.42
	var delta := touch_pos - center
	var clamped := delta.limit_length(radius)
	move_knob.position = (move_pad.size * 0.5) + clamped - (move_knob.size * 0.5)
	if _player:
		_player.set_move_input(clamped / maxf(1.0, radius))


func _reset_move_stick() -> void:
	move_knob.position = (move_pad.size * 0.5) - (move_knob.size * 0.5)
	if _player:
		_player.set_move_input(Vector2.ZERO)


func _update_aim_stick(touch_pos: Vector2) -> void:
	var rect := aim_pad.get_global_rect()
	var center := rect.get_center()
	var radius := rect.size.x * 0.42
	var delta := touch_pos - center
	var clamped := delta.limit_length(radius)
	aim_knob.position = (aim_pad.size * 0.5) + clamped - (aim_knob.size * 0.5)
	if _player:
		_player.set_aim_input(clamped / maxf(1.0, radius))


func _reset_aim_stick() -> void:
	aim_knob.position = (aim_pad.size * 0.5) - (aim_knob.size * 0.5)
	if _player:
		_player.set_aim_input(Vector2.ZERO)


func _on_nozzle_changed(nozzle_name: String, _index: int) -> void:
	nozzle_button.text = "Nozzle\n" + nozzle_name


func _on_surface_progress(_surface_name: String, _ratio: float) -> void:
	_update_total_progress()


func _on_surface_completed(surface_name: String) -> void:
	toast_label.text = "CLEANED: " + surface_name + "!"
	toast_label.visible = true
	_toast_timer = 2.2
	_update_total_progress()


func _update_total_progress() -> void:
	if _surfaces.is_empty():
		return
	var total := 0.0
	var done_count := 0
	for s in _surfaces:
		total += s.get_clean_ratio()
		if s.is_completed:
			done_count += 1
	var pct := (total / float(_surfaces.size())) * 100.0
	progress_bar.value = pct
	if done_count == _surfaces.size():
		progress_label.text = "100% — ALL SPARKLING CLEAN!"
	else:
		progress_label.text = "%.0f%% Clean (%d / %d parts)" % [pct, done_count, _surfaces.size()]
