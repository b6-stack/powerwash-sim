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
var _vision_button: Button
var _vision_swap_button: Button
var _vision_color_button: Button
var _bot_button: Button
var _bot_queue_label: Label
var _vignette_rect: ColorRect
var _vignette_mat: ShaderMaterial
var _vision_mode: int = 0 # 0: Off, 1: Soft Thermal, 2: Wireframe
var _world_env: WorldEnvironment
var _env_saved: bool = false
var _orig_adj_enabled: bool = false
var _orig_adj_sat: float = 1.0
var _orig_adj_bright: float = 1.0
var _orig_adj_contrast: float = 1.0
var _orig_fog_enabled: bool = false
var _orig_fog_mode: int = 0
var _orig_fog_color: Color = Color.BLACK
var _orig_fog_density: float = 0.01
var _orig_fog_depth_begin: float = 10.0
var _orig_fog_depth_end: float = 100.0
var _orig_fog_aerial: float = 0.0
var _orig_fog_sky_affect: float = 1.0
var _tool_buttons: Array[Button] = []
var _pause_menu: PauseMenu
var _rain_particles: CPUParticles3D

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
		_player.bot_status_changed.connect(_on_bot_status_changed)

	spray_button.button_down.connect(func(): if _player: _player.set_spraying(true))
	spray_button.button_up.connect(func(): if _player: _player.set_spraying(false))
	nozzle_button.pressed.connect(func(): if _player: _player.cycle_nozzle())

	_setup_extra_hud()
	_setup_pause_menu()
	_apply_touch_visibility()
	_apply_atmosphere()
	if has_node("/root/GameState"):
		var gs := get_node("/root/GameState")
		gs.settings_changed.connect(_apply_touch_visibility)
		gs.settings_changed.connect(_apply_atmosphere)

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
			surf.set_vision_mode(_vision_mode)
	_update_total_progress()


func _apply_touch_visibility() -> void:
	var show_touch := DisplayServer.is_touchscreen_available() or OS.has_feature("web") or OS.has_feature("mobile")
	if has_node("/root/GameState"):
		show_touch = get_node("/root/GameState").should_show_touch_controls()
	move_pad.visible = show_touch
	aim_pad.visible = show_touch and _use_dual_stick
	# Keep SprayButton handled exclusively by ScreenTouch on touch devices for smooth multi-touch;
	# all other standard Buttons use native pressed signals via emulate_mouse_from_touch=true.


func _apply_atmosphere() -> void:
	if not has_node("/root/GameState") or get_tree().current_scene == null:
		return
	var gs := get_node("/root/GameState")
	var tod: int = int(gs.time_of_day) # 0: Morning, 1: Noon, 2: Sunset, 3: Night
	var weather: int = int(gs.weather_mode) # 0: Clear, 1: Overcast, 2: Light Rain

	if _world_env == null:
		_world_env = get_tree().current_scene.find_child("WorldEnvironment", true, false) as WorldEnvironment
	var sun := get_tree().current_scene.find_child("Sun", true, false) as DirectionalLight3D
	var fill := get_tree().current_scene.find_child("FillLight", true, false) as DirectionalLight3D

	# Time-of-day presets: [pitch_deg, yaw_deg, sun_col, sun_energy, fill_col, fill_energy, sky_top, sky_hor, amb_col, amb_energy]
	var tod_table := [
		[-26.0, 38.0, Color(1.0, 0.89, 0.74), 1.05, Color(0.68, 0.78, 0.94), 0.35, Color(0.28, 0.56, 0.88), Color(0.95, 0.83, 0.70), Color(0.82, 0.84, 0.90), 0.50],
		[-56.0, 28.0, Color(1.0, 0.98, 0.92), 1.25, Color(0.70, 0.82, 0.98), 0.38, Color(0.24, 0.58, 0.92), Color(0.74, 0.88, 0.98), Color(0.82, 0.86, 0.92), 0.55],
		[-14.0, -45.0, Color(1.0, 0.58, 0.32), 0.95, Color(0.55, 0.50, 0.78), 0.30, Color(0.22, 0.24, 0.52), Color(0.96, 0.56, 0.36), Color(0.78, 0.60, 0.58), 0.45],
		[-40.0, 15.0, Color(0.45, 0.58, 0.88), 0.35, Color(0.24, 0.32, 0.52), 0.22, Color(0.03, 0.05, 0.14), Color(0.09, 0.13, 0.24), Color(0.22, 0.28, 0.44), 0.36],
	]
	var p: Array = tod_table[clampi(tod, 0, 3)]

	var weather_mult := 1.0
	var sky_desat := 0.0
	var want_fog := false
	var fog_col := p[7] as Color
	var fog_density := 0.0
	if weather == 1: # Overcast
		weather_mult = 0.62
		sky_desat = 0.48
		want_fog = true
		fog_col = (p[7] as Color).lerp(Color(0.62, 0.66, 0.70), 0.65)
		fog_density = 0.011
	elif weather == 2: # Light Rain
		weather_mult = 0.52
		sky_desat = 0.62
		want_fog = true
		fog_col = (p[7] as Color).lerp(Color(0.46, 0.52, 0.60), 0.72)
		fog_density = 0.016

	if sun:
		sun.rotation_degrees = Vector3(float(p[0]), float(p[1]), 0.0)
		sun.light_color = (p[2] as Color).lerp(Color(0.75, 0.78, 0.82), sky_desat * 0.5)
		sun.light_energy = float(p[3]) * weather_mult
	if fill:
		fill.light_color = p[4]
		fill.light_energy = float(p[5]) * lerpf(1.0, 0.8, sky_desat)

	if _world_env and _world_env.environment:
		var env := _world_env.environment
		env.ambient_light_color = (p[8] as Color).lerp(Color(0.55, 0.58, 0.64), sky_desat * 0.45)
		env.ambient_light_energy = float(p[9]) * lerpf(1.0, 0.85, sky_desat)
		if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
			var sm := env.sky.sky_material as ProceduralSkyMaterial
			var gray_top := Color(0.42, 0.46, 0.52) if tod != 3 else Color(0.06, 0.08, 0.14)
			var gray_hor := Color(0.60, 0.64, 0.68) if tod != 3 else Color(0.10, 0.13, 0.20)
			sm.sky_top_color = (p[6] as Color).lerp(gray_top, sky_desat)
			sm.sky_horizon_color = (p[7] as Color).lerp(gray_hor, sky_desat)
			sm.ground_horizon_color = sm.sky_horizon_color * 0.72

		_orig_fog_enabled = want_fog
		_orig_fog_mode = Environment.FOG_MODE_EXPONENTIAL
		_orig_fog_color = fog_col
		_orig_fog_density = fog_density
		_orig_fog_sky_affect = 0.55 if want_fog else 1.0
		if _vision_mode == 0:
			env.fog_enabled = want_fog
			env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
			env.fog_light_color = fog_col
			env.fog_density = fog_density
			env.fog_sky_affect = _orig_fog_sky_affect

	_update_rain_particles(weather == 2)


func _update_rain_particles(enabled: bool) -> void:
	if enabled and _rain_particles == null and _player != null:
		_rain_particles = CPUParticles3D.new()
		_rain_particles.name = "WeatherRain"
		_rain_particles.amount = 110
		_rain_particles.lifetime = 0.75
		_rain_particles.preprocess = 0.4
		_rain_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_rain_particles.emission_box_extents = Vector3(7.0, 0.4, 7.0)
		_rain_particles.direction = Vector3(0.06, -1.0, 0.04)
		_rain_particles.spread = 3.0
		_rain_particles.gravity = Vector3.ZERO
		_rain_particles.initial_velocity_min = 12.0
		_rain_particles.initial_velocity_max = 15.0
		_rain_particles.position = Vector3(0.0, 6.5, 0.0)
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.015, 0.34, 0.015)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.76, 0.88, 1.0, 0.42)
		mesh.material = mat
		_rain_particles.mesh = mesh
		_player.add_child(_rain_particles)
	if _rain_particles != null:
		_rain_particles.emitting = enabled
		_rain_particles.visible = enabled
	if show_touch and DisplayServer.is_touchscreen_available():
		spray_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	else:
		spray_button.mouse_filter = Control.MOUSE_FILTER_STOP
	nozzle_button.mouse_filter = Control.MOUSE_FILTER_STOP
	if _fan_button:
		_fan_button.mouse_filter = Control.MOUSE_FILTER_STOP


func _setup_pause_menu() -> void:
	_pause_menu = PAUSE_MENU_SCRIPT.new()
	_pause_menu.name = "PauseMenu"
	_pause_menu.cash_out_requested.connect(_finish_job.bind("JOB COMPLETE"))
	_pause_menu.set_hud(self)
	add_child(_pause_menu)


func _setup_extra_hud() -> void:
	# Soft optical-lens vignette behind HUD controls (shown while Clean-o-Vision is active)
	_vignette_rect = ColorRect.new()
	_vignette_rect.name = "VisionVignette"
	_vignette_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette_rect.visible = false
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = preload("res://shaders/vision_vignette.gdshader")
	_vignette_rect.material = _vignette_mat
	add_child(_vignette_rect)
	move_child(_vignette_rect, 0)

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

	# Clean-o-Vision toggle button next to Menu (Off -> Thermal B&W -> Wireframe -> Off)
	_vision_button = Button.new()
	_vision_button.name = "VisionButton"
	_vision_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_vision_button.offset_left = -316.0
	_vision_button.offset_right = -132.0
	_vision_button.offset_top = 2.0
	_vision_button.offset_bottom = 44.0
	_vision_button.focus_mode = Control.FOCUS_NONE
	_vision_button.text = "Vision: Off (V)"
	_vision_button.add_theme_font_size_override("font_size", 14)
	_vision_button.pressed.connect(cycle_vision_mode)
	top_safe.add_child(_vision_button)

	# Quick swap button between Thermal and Wireframe (shown when Clean-o-Vision is active)
	_vision_swap_button = Button.new()
	_vision_swap_button.name = "VisionSwapButton"
	_vision_swap_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_vision_swap_button.offset_left = -316.0
	_vision_swap_button.offset_right = -132.0
	_vision_swap_button.offset_top = 48.0
	_vision_swap_button.offset_bottom = 84.0
	_vision_swap_button.focus_mode = Control.FOCUS_NONE
	_vision_swap_button.text = "⇄ Wireframe (B)"
	_vision_swap_button.add_theme_font_size_override("font_size", 13)
	_vision_swap_button.visible = false
	_vision_swap_button.pressed.connect(swap_vision_style)
	top_safe.add_child(_vision_swap_button)

	# Vision color palette button right below Swap (cycles Soft Blue / Mint Sage / Warm Sand)
	_vision_color_button = Button.new()
	_vision_color_button.name = "VisionColorButton"
	_vision_color_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_vision_color_button.offset_left = -316.0
	_vision_color_button.offset_right = -132.0
	_vision_color_button.offset_top = 88.0
	_vision_color_button.offset_bottom = 122.0
	_vision_color_button.focus_mode = Control.FOCUS_NONE
	_vision_color_button.text = "Color: Soft Blue (C)"
	_vision_color_button.add_theme_font_size_override("font_size", 13)
	_vision_color_button.visible = false
	_vision_color_button.pressed.connect(cycle_vision_palette)
	top_safe.add_child(_vision_color_button)

	# Auto-Clean Bot toggle (visible in Free Play or when Bot Demo was checked on Procedural tab)
	var show_bot := false
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		show_bot = bool(gs.free_play) or bool(gs.bot_mode)
	_bot_button = Button.new()
	_bot_button.name = "BotButton"
	_bot_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_bot_button.offset_left = -456.0
	_bot_button.offset_right = -324.0
	_bot_button.offset_top = 2.0
	_bot_button.offset_bottom = 44.0
	_bot_button.focus_mode = Control.FOCUS_NONE
	_bot_button.add_theme_font_size_override("font_size", 14)
	_bot_button.visible = show_bot
	_bot_button.pressed.connect(toggle_bot)
	top_safe.add_child(_bot_button)
	_update_bot_button()

	# Live Bot target & upcoming queue banner (shown while Auto-Clean Bot is active)
	_bot_queue_label = Label.new()
	_bot_queue_label.name = "BotQueueLabel"
	_bot_queue_label.offset_left = 10.0
	_bot_queue_label.offset_top = 50.0
	_bot_queue_label.offset_right = 680.0
	_bot_queue_label.offset_bottom = 86.0
	_bot_queue_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bot_queue_label.add_theme_font_size_override("font_size", 14)
	_bot_queue_label.add_theme_color_override("font_color", Color(0.62, 0.96, 0.76))
	_bot_queue_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.78))
	_bot_queue_label.add_theme_constant_override("shadow_offset_y", 1)
	_bot_queue_label.visible = false
	top_safe.add_child(_bot_queue_label)

	# Tool selector bar centered along bottom edge (Washer / Bucket / Soap / Mop)
	var tool_bar := HBoxContainer.new()
	tool_bar.name = "ToolBar"
	tool_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	tool_bar.offset_left = -280.0
	tool_bar.offset_right = 280.0
	tool_bar.offset_top = -50.0
	tool_bar.offset_bottom = -6.0
	tool_bar.add_theme_constant_override("separation", 8)
	bottom_safe.add_child(tool_bar)

	var mop_unlocked := false
	if has_node("/root/GameState"):
		mop_unlocked = get_node("/root/GameState").is_mop_unlocked()
	var tool_labels := ["1: Washer", "2: Bucket", "3: Soap", "4: Mop" if mop_unlocked else "4: Mop (Shop)"]
	for i in range(tool_labels.size()):
		var tb := Button.new()
		tb.text = tool_labels[i]
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.focus_mode = Control.FOCUS_NONE
		tb.add_theme_font_size_override("font_size", 14)
		if i == 3 and not mop_unlocked:
			tb.disabled = true
			tb.tooltip_text = "Unlock Microfiber Scrub Mop in the Start Menu Store!"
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

	var time_mult := 1.0
	if _vision_mode > 0:
		time_mult = 3.0
		if has_node("/root/GameState"):
			time_mult = get_node("/root/GameState").get_vision_time_mult()
	_elapsed_sec += delta * time_mult
	_update_timer_display()

	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		if gs.time_limit > 0.0 and _elapsed_sec >= gs.time_limit:
			_finish_job("TIME'S UP!")


func cycle_vision_mode() -> void:
	set_vision_mode((_vision_mode + 1) % 3)


func swap_vision_style() -> void:
	if _vision_mode == 1:
		set_vision_mode(2)
	elif _vision_mode == 2:
		set_vision_mode(1)
	else:
		set_vision_mode(1)


func cycle_vision_palette() -> void:
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		gs.set_option_vision_palette(int(gs.vision_palette) + 1)
	set_vision_mode(_vision_mode)


func toggle_bot() -> void:
	if not has_node("/root/GameState"):
		return
	var gs = get_node("/root/GameState")
	if not (bool(gs.free_play) or bool(gs.bot_mode)):
		return
	gs.bot_active = not bool(gs.bot_active)
	if not gs.bot_active and _player:
		_player.set_spraying(false)
	_update_bot_button()


func _update_bot_button() -> void:
	if _bot_button == null or not has_node("/root/GameState"):
		return
	var gs = get_node("/root/GameState")
	var on := bool(gs.bot_active)
	_bot_button.text = "Bot: ON (T)" if on else "Bot: Off (T)"
	_bot_button.modulate = Color(0.55, 0.96, 0.68) if on else Color(1.0, 1.0, 1.0)
	if _bot_queue_label and not on:
		_bot_queue_label.visible = false
	if on and _target_label:
		_target_label.visible = false


func _on_bot_status_changed(current_name: String, cur_ratio: float, next_list: String) -> void:
	if _bot_queue_label == null:
		return
	if next_list != "":
		_bot_queue_label.text = "BOT: %s (%.0f%%)   •   Next: %s" % [current_name, cur_ratio * 100.0, next_list]
	else:
		_bot_queue_label.text = "BOT: %s (%.0f%%)" % [current_name, cur_ratio * 100.0]
	_bot_queue_label.visible = true


func refresh_tool_bar() -> void:
	var mop_unlocked := false
	if has_node("/root/GameState"):
		mop_unlocked = get_node("/root/GameState").is_mop_unlocked()
	if _tool_buttons.size() >= 4:
		_tool_buttons[3].text = "4: Mop" if mop_unlocked else "4: Mop (Shop)"
		_tool_buttons[3].disabled = not mop_unlocked
	if not mop_unlocked and _player and _current_tool == 3:
		_player.select_tool(0)


func set_time_limit_live(limit_sec: float) -> void:
	if has_node("/root/GameState"):
		get_node("/root/GameState").time_limit = maxf(0.0, limit_sec)
	_update_timer_display()


func reset_timer_live() -> void:
	_elapsed_sec = 0.0
	_update_timer_display()


func get_vision_mode() -> int:
	return _vision_mode


func set_vision_mode(mode: int) -> void:
	_vision_mode = clampi(mode, 0, 2)
	for s in _surfaces:
		if is_instance_valid(s):
			s.set_vision_mode(_vision_mode)

	var pal_name := "Soft Blue"
	var fog_col := Color(0.09, 0.13, 0.20)
	var vig_col := Color(0.03, 0.08, 0.16)
	var accent_col := Color(0.48, 0.80, 1.0)
	if has_node("/root/GameState"):
		var pal: Dictionary = get_node("/root/GameState").get_vision_palette()
		pal_name = str(pal["name"])
		fog_col = pal["fog"]
		vig_col = pal["vig"]
		accent_col = pal["grime_high"]

	# Also desaturate & dim non-cleanable scene geometry (water, sky, backdrop) via WorldEnvironment
	if _world_env == null and get_tree().current_scene != null:
		_world_env = get_tree().current_scene.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if _world_env != null and _world_env.environment != null:
		var env := _world_env.environment
		if not _env_saved:
			_env_saved = true
			_orig_adj_enabled = env.adjustment_enabled
			_orig_adj_sat = env.adjustment_saturation
			_orig_adj_bright = env.adjustment_brightness
			_orig_adj_contrast = env.adjustment_contrast
			_orig_fog_enabled = env.fog_enabled
			_orig_fog_mode = env.fog_mode
			_orig_fog_color = env.fog_light_color
			_orig_fog_density = env.fog_density
			_orig_fog_depth_begin = env.fog_depth_begin
			_orig_fog_depth_end = env.fog_depth_end
			_orig_fog_aerial = env.fog_aerial_perspective
			_orig_fog_sky_affect = env.fog_sky_affect
		if _vision_mode > 0:
			env.adjustment_enabled = true
			env.adjustment_saturation = 0.85
			env.adjustment_brightness = 0.90
			env.adjustment_contrast = 1.10
			env.fog_enabled = true
			env.fog_mode = Environment.FOG_MODE_DEPTH
			env.fog_light_color = fog_col
			env.fog_depth_begin = 6.0
			env.fog_depth_end = 11.5
			env.fog_aerial_perspective = 0.0
			env.fog_sky_affect = 1.0
		else:
			env.adjustment_enabled = _orig_adj_enabled
			env.adjustment_saturation = _orig_adj_sat
			env.adjustment_brightness = _orig_adj_bright
			env.adjustment_contrast = _orig_adj_contrast
			env.fog_enabled = _orig_fog_enabled
			env.fog_mode = _orig_fog_mode
			env.fog_light_color = _orig_fog_color
			env.fog_density = _orig_fog_density
			env.fog_depth_begin = _orig_fog_depth_begin
			env.fog_depth_end = _orig_fog_depth_end
			env.fog_aerial_perspective = _orig_fog_aerial
			env.fog_sky_affect = _orig_fog_sky_affect

	if _vignette_rect:
		_vignette_rect.visible = (_vision_mode > 0)
		if _vignette_mat:
			_vignette_mat.set_shader_parameter("tint_color", vig_col)
			_vignette_mat.set_shader_parameter("intensity", 0.58 if _vision_mode == 1 else 0.52)

	if _vision_button:
		if _vision_mode == 0:
			_vision_button.text = "Vision: Off (V)"
			_vision_button.modulate = Color(1.0, 1.0, 1.0)
		elif _vision_mode == 1:
			_vision_button.text = "Vision: Thermal"
			_vision_button.modulate = accent_col
		else:
			_vision_button.text = "Vision: Wireframe"
			_vision_button.modulate = accent_col
	if _vision_swap_button:
		_vision_swap_button.visible = (_vision_mode > 0)
		_vision_swap_button.text = "⇄ Wireframe (B)" if _vision_mode == 1 else "⇄ Thermal (B)"
	if _vision_color_button:
		_vision_color_button.visible = (_vision_mode > 0)
		_vision_color_button.text = "Color: %s (C)" % pal_name
		_vision_color_button.modulate = accent_col
	_update_timer_display()


func _update_timer_display() -> void:
	if _timer_label == null:
		return
	var limit := 0.0
	var pay := 250
	var v_mult := 3.0
	var is_fp := false
	var is_bot := false
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		limit = float(gs.time_limit)
		is_fp = bool(gs.free_play)
		is_bot = bool(gs.bot_mode)
		pay = int(round(float(gs.base_pay) * _get_clean_ratio()))
		v_mult = gs.get_vision_time_mult()
	var badge := ("  [%.1fx]" % v_mult) if _vision_mode > 0 else ""
	var pay_txt := "FREE PLAY" if is_fp else ("BOT DEMO" if is_bot else ("$%d" % pay))
	if limit > 0.0:
		var rem := maxf(0.0, limit - _elapsed_sec)
		_timer_label.text = "%d:%02d  •  %s%s" % [int(rem) / 60, int(rem) % 60, pay_txt, badge]
		if _vision_mode > 0:
			_timer_label.add_theme_color_override("font_color", Color(0.68, 0.88, 1.0))
		else:
			_timer_label.add_theme_color_override("font_color", Color(1.0, 0.72, 0.25) if rem <= 30.0 else Color(0.95, 0.98, 1.0))
	else:
		_timer_label.text = "%d:%02d  •  %s%s" % [int(_elapsed_sec) / 60, int(_elapsed_sec) % 60, pay_txt, badge]
		_timer_label.add_theme_color_override("font_color", Color(0.68, 0.88, 1.0) if _vision_mode > 0 else (Color(0.55, 0.92, 0.80) if is_fp else Color(0.95, 0.98, 1.0)))


func _finish_job(title_txt: String) -> void:
	if _job_finished:
		return
	set_vision_mode(0)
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
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.keycode == KEY_V:
			cycle_vision_mode()
			get_viewport().set_input_as_handled()
			return
		elif ke.keycode == KEY_B and _vision_mode > 0:
			swap_vision_style()
			get_viewport().set_input_as_handled()
			return
		elif ke.keycode == KEY_C and _vision_mode > 0:
			cycle_vision_palette()
			get_viewport().set_input_as_handled()
			return
		elif ke.keycode == KEY_T:
			toggle_bot()
			get_viewport().set_input_as_handled()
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
			elif _is_ui_button_at(st.position):
				# Let standard Godot Buttons receive the emulated mouse tap without starting camera look
				return
			elif _use_dual_stick and aim_pad.visible:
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
				if raw_delta.length() <= 100.0 and raw_delta.length_squared() > 0.25:
					if _player:
						_player.rotate_look_touch(raw_delta.limit_length(35.0))
			get_viewport().set_input_as_handled()


func _is_ui_button_at(pos: Vector2) -> bool:
	if _fan_button and _fan_button.visible and _fan_button.get_global_rect().has_point(pos):
		return true
	if nozzle_button and nozzle_button.visible and nozzle_button.get_global_rect().has_point(pos):
		return true
	if _menu_button and _menu_button.visible and _menu_button.get_global_rect().has_point(pos):
		return true
	if _vision_button and _vision_button.visible and _vision_button.get_global_rect().has_point(pos):
		return true
	if _vision_swap_button and _vision_swap_button.visible and _vision_swap_button.get_global_rect().has_point(pos):
		return true
	if _vision_color_button and _vision_color_button.visible and _vision_color_button.get_global_rect().has_point(pos):
		return true
	if _bot_button and _bot_button.visible and _bot_button.get_global_rect().has_point(pos):
		return true
	for tb in _tool_buttons:
		if tb.visible and tb.get_global_rect().has_point(pos):
			return true
	return false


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
	spray_button.text = "HOLD TO SPRAY" if is_washer else ("SLOSH BUCKET" if idx == 1 else ("HOLD FOR FOAM" if idx == 2 else "HOLD TO SCRUB"))
	_update_tool_buttons()


func _update_tool_buttons() -> void:
	for i in range(_tool_buttons.size()):
		_tool_buttons[i].modulate = Color(0.55, 0.90, 1.0) if i == _current_tool else Color(1.0, 1.0, 1.0)


func _on_nozzle_changed(nozzle_name: String, _index: int) -> void:
	_current_nozzle_name = nozzle_name
	var orient := "Vertical" if _is_fan_vertical else "Horizontal"
	nozzle_button.text = "Nozzle [%s]\n%s" % [orient, nozzle_name]


func _on_fan_changed(is_vertical: bool) -> void:
	_is_fan_vertical = is_vertical
	if _fan_button:
		_fan_button.text = "Fan: Vertical (R)" if is_vertical else "Fan: Horizontal (R)"
	var orient := "Vertical" if _is_fan_vertical else "Horizontal"
	nozzle_button.text = "Nozzle [%s]\n%s" % [orient, _current_nozzle_name]


func _on_target_changed(surface_name: String, ratio: float, in_range: bool) -> void:
	if _target_label == null:
		return
	var hide_target := false
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		hide_target = (not bool(gs.show_target_hud)) or bool(gs.bot_active)
	if not hide_target and in_range and surface_name != "":
		_target_label.visible = true
		if _vision_mode > 0:
			var rem_pct := maxf(0.0, (1.0 - ratio) * 100.0)
			_target_label.text = "%s — %.0f%% LEFT" % [surface_name, rem_pct]
			_target_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35) if rem_pct > 0.5 else Color(0.55, 0.95, 0.65))
		else:
			_target_label.text = "%s — %.0f%%" % [surface_name, ratio * 100.0]
			_target_label.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0, 0.92))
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
