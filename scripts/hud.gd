class_name GameHUD
extends CanvasLayer

## Landscape/mobile HUD for GrimeBlast with safe-area padding, virtual sticks,
## tool bar (Washer / Bucket / Soap), timer, bankroll/pay readout, target info,
## pause menu, and end-of-job results screen.

const PAUSE_MENU_SCRIPT := preload("res://scripts/pause_menu.gd")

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

var _target_label: Label
var _fan_button: Button
var _timer_label: Label
var _menu_button: Button
var _tool_buttons: Array[Button] = []
var _pause_menu: PauseMenu

var _current_nozzle_name: String = "25° Medium"
var _is_fan_vertical: bool = false
var _current_tool: int = 0
var _elapsed_sec: float = 0.0
var _job_finished: bool = false


func _ready() -> void:
	if player_path != NodePath(""):
		_player = get_node(player_path) as PlayerController

	if _player:
		_player.nozzle_changed.connect(_on_nozzle_changed)
		_player.fan_orientation_changed.connect(_on_fan_changed)
		_player.target_changed.connect(_on_target_changed)
		_player.tool_changed.connect(_on_tool_changed)

	spray_button.button_down.connect(func(): if _player: _player.set_spraying(true))
	spray_button.button_up.connect(func(): if _player: _player.set_spraying(false))
	nozzle_button.pressed.connect(func(): if _player: _player.cycle_nozzle())

	_setup_extra_hud()
	_setup_pause_menu()
	_apply_touch_visibility()
	if has_node("/root/GameState"):
		get_node("/root/GameState").settings_changed.connect(_apply_touch_visibility)

	refresh_surfaces()
	_apply_safe_area()
	get_viewport().size_changed.connect(_apply_safe_area)


func refresh_surfaces() -> void:
	for s in _surfaces:
		if is_instance_valid(s):
			if s.progress_changed.is_connected(_on_surface_progress):
				s.progress_changed.disconnect(_on_surface_progress)
			if s.completed.is_connected(_on_surface_completed):
				s.completed.disconnect(_on_surface_completed)
	_surfaces.clear()
	for node in get_tree().get_nodes_in_group("cleanable"):
		if node is CleanableSurface:
			var surf := node as CleanableSurface
			_surfaces.append(surf)
			surf.progress_changed.connect(_on_surface_progress)
			surf.completed.connect(_on_surface_completed)
	_update_total_progress()


func _apply_touch_visibility() -> void:
	var show_touch := DisplayServer.is_touchscreen_available() or OS.has_feature("web") or OS.has_feature("mobile")
	if has_node("/root/GameState"):
		show_touch = get_node("/root/GameState").should_show_touch_controls()
	move_pad.visible = show_touch
	aim_pad.visible = show_touch and _use_dual_stick
	if show_touch and DisplayServer.is_touchscreen_available():
		spray_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nozzle_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if _fan_button:
			_fan_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	else:
		spray_button.mouse_filter = Control.MOUSE_FILTER_STOP
		nozzle_button.mouse_filter = Control.MOUSE_FILTER_STOP
		if _fan_button:
			_fan_button.mouse_filter = Control.MOUSE_FILTER_STOP


func _setup_pause_menu() -> void:
	_pause_menu = PAUSE_MENU_SCRIPT.new()
	_pause_menu.name = "PauseMenu"
	_pause_menu.cash_out_requested.connect(_finish_job.bind("JOB COMPLETE"))
	add_child(_pause_menu)


func _setup_extra_hud() -> void:
	# Dynamic target readout centered just below the crosshair
	_target_label = Label.new()
	_target_label.name = "TargetLabel"
	_target_label.set_anchors_preset(Control.PRESET_CENTER)
	_target_label.offset_left = -210.0
	_target_label.offset_right = 210.0
	_target_label.offset_top = 18.0
	_target_label.offset_bottom = 44.0
	_target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_target_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_target_label.add_theme_font_size_override("font_size", 16)
	_target_label.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0, 0.92))
	_target_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	_target_label.add_theme_constant_override("shadow_offset_y", 1)
	_target_label.visible = false
	add_child(_target_label)

	# Timer + Bankroll badge at top-left
	_timer_label = Label.new()
	_timer_label.name = "TimerLabel"
	_timer_label.offset_left = 10.0
	_timer_label.offset_top = 6.0
	_timer_label.offset_right = 290.0
	_timer_label.offset_bottom = 52.0
	_timer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer_label.add_theme_font_size_override("font_size", 18)
	_timer_label.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	_timer_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.75))
	_timer_label.add_theme_constant_override("shadow_offset_y", 1)
	top_safe.add_child(_timer_label)

	# Pause/Menu button at top-right
	_menu_button = Button.new()
	_menu_button.name = "MenuButton"
	_menu_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_menu_button.offset_left = -124.0
	_menu_button.offset_right = 0.0
	_menu_button.offset_top = 2.0
	_menu_button.offset_bottom = 44.0
	_menu_button.focus_mode = Control.FOCUS_NONE
	_menu_button.text = "Menu (Esc)"
	_menu_button.add_theme_font_size_override("font_size", 15)
	_menu_button.pressed.connect(func():
		if _pause_menu:
			_pause_menu.set_paused(true, _get_clean_ratio() >= 0.10)
	)
	top_safe.add_child(_menu_button)

	# Tool selector bar centered along bottom edge (Washer / Bucket / Soap)
	var tool_bar := HBoxContainer.new()
	tool_bar.name = "ToolBar"
	tool_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	tool_bar.offset_left = -220.0
	tool_bar.offset_right = 220.0
	tool_bar.offset_top = -50.0
	tool_bar.offset_bottom = -6.0
	tool_bar.add_theme_constant_override("separation", 8)
	bottom_safe.add_child(tool_bar)

	var tool_labels := ["1: Washer", "2: Bucket", "3: Soap"]
	for i in range(tool_labels.size()):
		var tb := Button.new()
		tb.text = tool_labels[i]
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.focus_mode = Control.FOCUS_NONE
		tb.add_theme_font_size_override("font_size", 15)
		var idx := i
		tb.pressed.connect(func(): if _player: _player.select_tool(idx))
		tool_bar.add_child(tb)
		_tool_buttons.append(tb)

	# Fan orientation toggle button tucked above NozzleButton
	var right_controls := nozzle_button.get_parent() as VBoxContainer
	if right_controls:
		_fan_button = Button.new()
		_fan_button.name = "FanButton"
		_fan_button.custom_minimum_size = Vector2(204, 38)
		_fan_button.focus_mode = Control.FOCUS_NONE
		_fan_button.add_theme_font_size_override("font_size", 15)
		_fan_button.text = "Fan: Horizontal (R)"
		_fan_button.pressed.connect(func(): if _player: _player.toggle_fan_orientation())
		right_controls.add_child(_fan_button)
		right_controls.move_child(_fan_button, 0)

	_update_tool_buttons()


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

	var pad_left := maxf(24.0, safe.position.x * scale_x + 14.0)
	var pad_right := maxf(24.0, (screen_size.x - safe.end.x) * scale_x + 14.0)
	var pad_top := maxf(16.0, safe.position.y * scale_y + 12.0)
	var pad_bottom := maxf(20.0, (screen_size.y - safe.end.y) * scale_y + 14.0)

	top_safe.offset_left = pad_left
	top_safe.offset_right = -pad_right
	top_safe.offset_top = pad_top
	top_safe.offset_bottom = pad_top + 110.0

	bottom_safe.offset_left = pad_left
	bottom_safe.offset_right = -pad_right
	bottom_safe.offset_bottom = -pad_bottom
	bottom_safe.offset_top = -pad_bottom - 245.0


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			toast_label.visible = false

	if _job_finished or get_tree().paused:
		return

	_elapsed_sec += delta
	_update_timer_display()

	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		if gs.time_limit > 0.0 and _elapsed_sec >= gs.time_limit:
			_finish_job("TIME'S UP!")


func _update_timer_display() -> void:
	if _timer_label == null:
		return
	var limit := 0.0
	var pay := 250
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		limit = float(gs.time_limit)
		pay = int(round(float(gs.base_pay) * _get_clean_ratio()))
	if limit > 0.0:
		var rem := maxf(0.0, limit - _elapsed_sec)
		_timer_label.text = "%d:%02d  •  $%d" % [int(rem) / 60, int(rem) % 60, pay]
		_timer_label.add_theme_color_override("font_color", Color(1.0, 0.72, 0.25) if rem <= 30.0 else Color(0.95, 0.98, 1.0))
	else:
		_timer_label.text = "%d:%02d  •  $%d" % [int(_elapsed_sec) / 60, int(_elapsed_sec) % 60, pay]
		_timer_label.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))


func _finish_job(title_txt: String) -> void:
	if _job_finished:
		return
	_job_finished = true
	var ratio := _get_clean_ratio()
	var reward := {"base_pay": 0, "completion_bonus": 0, "time_bonus": 0, "total_cash": 0, "score": 0, "stars": 0}
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		reward = gs.calculate_reward(ratio, _elapsed_sec, gs.time_limit, _surfaces.size())
		gs.record_job_result(reward)
	if _pause_menu:
		_pause_menu.show_results(title_txt, ratio, _elapsed_sec, reward)


func _input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _move_touch_id == -1 and move_pad.visible and move_pad.get_global_rect().has_point(st.position):
				_move_touch_id = st.index
				_update_move_stick(st.position)
				get_viewport().set_input_as_handled()
			elif _spray_touch_id == -1 and spray_button.get_global_rect().has_point(st.position):
				_spray_touch_id = st.index
				if _player:
					_player.set_spraying(true)
				spray_button.modulate = Color(0.55, 0.90, 1.0)
				get_viewport().set_input_as_handled()
			elif _fan_button and _fan_button.visible and _fan_button.get_global_rect().has_point(st.position):
				if _player:
					_player.toggle_fan_orientation()
				get_viewport().set_input_as_handled()
			elif nozzle_button.visible and nozzle_button.get_global_rect().has_point(st.position):
				if _player:
					_player.cycle_nozzle()
				get_viewport().set_input_as_handled()
			elif _menu_button and _menu_button.get_global_rect().has_point(st.position):
				if _pause_menu:
					_pause_menu.set_paused(true, _get_clean_ratio() >= 0.10)
				get_viewport().set_input_as_handled()
			elif _use_dual_stick and aim_pad.visible:
				if _look_touch_id == -1 and aim_pad.get_global_rect().has_point(st.position):
					_look_touch_id = st.index
					_update_aim_stick(st.position)
					get_viewport().set_input_as_handled()
			elif _look_touch_id == -1:
				var hit_tool := false
				for i in range(_tool_buttons.size()):
					if _tool_buttons[i].get_global_rect().has_point(st.position):
						if _player:
							_player.select_tool(i)
						hit_tool = true
						break
				if not hit_tool:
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


func _on_tool_changed(_name: String, idx: int) -> void:
	_current_tool = idx
	var is_washer := (idx == 0)
	nozzle_button.visible = is_washer
	if _fan_button:
		_fan_button.visible = is_washer
	spray_button.text = "HOLD TO SPRAY" if is_washer else ("SLOSH BUCKET" if idx == 1 else "HOLD FOR FOAM")
	_update_tool_buttons()


func _update_tool_buttons() -> void:
	for i in range(_tool_buttons.size()):
		_tool_buttons[i].modulate = Color(0.55, 0.90, 1.0) if i == _current_tool else Color(1.0, 1.0, 1.0)


func _on_nozzle_changed(nozzle_name: String, _index: int) -> void:
	_current_nozzle_name = nozzle_name
	var orient := "V" if _is_fan_vertical else "H"
	nozzle_button.text = "Nozzle [%s]\n%s" % [orient, nozzle_name]


func _on_fan_changed(is_vertical: bool) -> void:
	_is_fan_vertical = is_vertical
	if _fan_button:
		_fan_button.text = "Fan: Vertical (R)" if is_vertical else "Fan: Horizontal (R)"
	var orient := "V" if _is_fan_vertical else "H"
	nozzle_button.text = "Nozzle [%s]\n%s" % [orient, _current_nozzle_name]


func _on_target_changed(surface_name: String, ratio: float, in_range: bool) -> void:
	if _target_label == null:
		return
	if in_range and surface_name != "":
		_target_label.visible = true
		_target_label.text = "%s — %.0f%%" % [surface_name, ratio * 100.0]
	else:
		_target_label.visible = false
	var ch := get_node_or_null("Crosshair") as ColorRect
	if ch:
		ch.color = Color(0.75, 0.96, 1.0, 0.95) if in_range else Color(1.0, 1.0, 1.0, 0.45)


func _on_surface_progress(_surface_name: String, _ratio: float) -> void:
	_update_total_progress()


func _on_surface_completed(surface_name: String) -> void:
	toast_label.text = "CLEANED: " + surface_name + "!"
	toast_label.visible = true
	_toast_timer = 2.2
	if _player:
		_player.play_clean_chime()
	_update_total_progress()


func _get_clean_ratio() -> float:
	if _surfaces.is_empty():
		return 0.0
	var total := 0.0
	for s in _surfaces:
		total += s.get_clean_ratio()
	return total / float(_surfaces.size())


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
		_finish_job("SPARKLING CLEAN!")
	else:
		progress_label.text = "%.0f%% Clean (%d / %d parts)" % [pct, done_count, _surfaces.size()]
