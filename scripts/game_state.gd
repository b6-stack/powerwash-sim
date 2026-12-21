extends Node

## Global game state, persistent options, bankroll, scoring, and job configuration.

const SAVE_PATH := "user://powerwash_save.cfg"

const FIXED_LEVELS := [
	{
		"id": "backyard",
		"title": "Backyard Patio & House",
		"theme": "backyard",
		"desc": "Handcrafted enclosed yard with house, grimy glass doors, warm interior, gutters, drains & gardens.",
		"base_pay": 250,
		"time_limit": 1200,
		"difficulty": "Easy",
		"scene": "res://scenes/main.tscn",
	},
	{
		"id": "pool_estate",
		"title": "Poolside Estate & Spa",
		"theme": "backyard",
		"desc": "Double-size estate yard with in-ground mosaic pool, cedar jacuzzi, loungers, gutters, drains & glass house.",
		"base_pay": 620,
		"time_limit": 2100,
		"difficulty": "Hard",
		"scene": "res://scenes/procedural_level.tscn",
		"seed": 4421,
		"scale": 2.0,
		"pool_mode": "both",
	},
	{
		"id": "office_courtyard",
		"title": "Office Courtyard Plaza",
		"theme": "office_courtyard",
		"desc": "Large glass-facade office lobby, granite fountain, bike rack, bollards, cafe seating & plaza drains.",
		"base_pay": 680,
		"time_limit": 2280,
		"difficulty": "Medium",
		"scene": "res://scenes/procedural_level.tscn",
		"seed": 1042,
		"scale": 1.8,
		"pool_mode": "none",
	},
	{
		"id": "city_alley",
		"title": "City Service Alley",
		"theme": "city_alley",
		"desc": "Extended enclosed brick alley with cones, barricades, rolling dumpster, AC units, pipes, barrels & pallets.",
		"base_pay": 480,
		"time_limit": 1560,
		"difficulty": "Medium",
		"scene": "res://scenes/procedural_level.tscn",
		"seed": 2088,
		"scale": 1.8,
		"pool_mode": "none",
	},
	{
		"id": "restaurant_exterior",
		"title": "Bistro Restaurant Patio",
		"theme": "restaurant_exterior",
		"desc": "Expanded striped-awning storefront, grimy windows, heaters, menu board, olive planters & bistro sets.",
		"base_pay": 560,
		"time_limit": 1800,
		"difficulty": "Hard",
		"scene": "res://scenes/procedural_level.tscn",
		"seed": 3177,
		"scale": 1.8,
		"pool_mode": "none",
	},
]

signal settings_changed
signal money_changed(new_amount: int)

# Persistent player progression
var money: int = 0
var jobs_completed: int = 0
var best_scores: Dictionary = {}

# Options
var volume: float = 0.85
var look_sensitivity: float = 1.0
var move_speed: float = 4.2
var invert_y: bool = false
var touch_controls_mode: int = 0 # 0: Auto, 1: Always On, 2: Off

# Active job configuration
var mode: String = "fixed" # "fixed" | "procedural"
var current_level_id: String = "backyard"
var current_title: String = "Backyard Patio & House"
var proc_theme: String = "office_courtyard"
var proc_seed: int = 1042
var proc_density: float = 1.0
var proc_dirt_level: float = 1.0
var proc_scale: float = 1.6
var proc_pool_mode: String = "auto"
var time_limit: float = 0.0 # 0 = untimed
var base_pay: int = 250

var _loading_layer: CanvasLayer
var _loading_title: Label
var _loading_bar: ProgressBar
var _loading_active: bool = false
var _loading_t: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_data()
	apply_audio_volume()
	_setup_loading_overlay()


func _setup_loading_overlay() -> void:
	_loading_layer = CanvasLayer.new()
	_loading_layer.name = "LoadingOverlay"
	_loading_layer.layer = 100
	_loading_layer.visible = false
	add_child(_loading_layer)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.06, 0.09, 0.14, 0.98)
	_loading_layer.add_child(bg)

	var card := VBoxContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.offset_left = -260.0
	card.offset_right = 260.0
	card.offset_top = -70.0
	card.offset_bottom = 70.0
	card.add_theme_constant_override("separation", 16)
	_loading_layer.add_child(card)

	var brand := Label.new()
	brand.text = "GRIMEBLAST"
	brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	brand.add_theme_font_size_override("font_size", 36)
	brand.add_theme_color_override("font_color", Color(0.24, 0.76, 0.98))
	card.add_child(brand)

	_loading_title = Label.new()
	_loading_title.text = "Loading..."
	_loading_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_title.add_theme_font_size_override("font_size", 20)
	_loading_title.add_theme_color_override("font_color", Color(0.90, 0.95, 1.0))
	card.add_child(_loading_title)

	_loading_bar = ProgressBar.new()
	_loading_bar.custom_minimum_size = Vector2(0, 22)
	_loading_bar.max_value = 100.0
	_loading_bar.show_percentage = false
	card.add_child(_loading_bar)


func _process(delta: float) -> void:
	if _loading_active and _loading_bar:
		_loading_t += delta
		_loading_bar.value = minf(96.0, 20.0 + _loading_t * 140.0)


func _transition_to_scene(scene_path: String, label_txt: String) -> void:
	if _loading_active:
		return
	_loading_active = true
	_loading_t = 0.0
	if _loading_title:
		_loading_title.text = label_txt
	if _loading_bar:
		_loading_bar.value = 18.0
	if _loading_layer:
		_loading_layer.visible = true
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# Ensure the loading screen actually paints before heavy scene construction blocks the frame
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().change_scene_to_file(scene_path)
	await get_tree().process_frame
	await get_tree().process_frame
	if _loading_bar:
		_loading_bar.value = 100.0
	if _loading_layer:
		_loading_layer.visible = false
	_loading_active = false


func apply_audio_volume() -> void:
	var bus := AudioServer.get_bus_index("Master")
	if bus >= 0:
		var db := linear_to_db(maxf(0.0001, volume))
		AudioServer.set_bus_volume_db(bus, db)
		AudioServer.set_bus_mute(bus, volume <= 0.001)


func set_option_volume(v: float) -> void:
	volume = clampf(v, 0.0, 1.0)
	apply_audio_volume()
	settings_changed.emit()
	save_data()


func set_option_look_sensitivity(v: float) -> void:
	look_sensitivity = clampf(v, 0.35, 2.5)
	settings_changed.emit()
	save_data()


func set_option_move_speed(v: float) -> void:
	move_speed = clampf(v, 2.4, 7.2)
	settings_changed.emit()
	save_data()


func set_option_invert_y(val: bool) -> void:
	invert_y = val
	settings_changed.emit()
	save_data()


func set_option_touch_mode(m: int) -> void:
	touch_controls_mode = clampi(m, 0, 2)
	settings_changed.emit()
	save_data()


func should_show_touch_controls() -> bool:
	if touch_controls_mode == 1:
		return true
	if touch_controls_mode == 2:
		return false
	return DisplayServer.is_touchscreen_available() or OS.has_feature("web") or OS.has_feature("mobile")


func start_fixed_level(level_id: String) -> void:
	for lv in FIXED_LEVELS:
		if lv["id"] == level_id:
			mode = "fixed"
			current_level_id = lv["id"]
			current_title = lv["title"]
			proc_theme = lv["theme"]
			proc_seed = int(lv.get("seed", 0))
			proc_density = 1.0
			proc_dirt_level = 1.0
			proc_scale = float(lv.get("scale", 1.5))
			proc_pool_mode = str(lv.get("pool_mode", "auto"))
			time_limit = float(lv["time_limit"])
			base_pay = int(lv["base_pay"])
			_transition_to_scene(lv["scene"], "Loading %s..." % current_title)
			return


func start_procedural_level(theme: String, density: float, dirt_level: float, limit_sec: float, seed_val: int, scale_mult: float = 1.5, pool_mode: String = "auto") -> void:
	var themes := ["office_courtyard", "city_alley", "restaurant_exterior", "backyard"]
	if theme == "random" or theme == "":
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		theme = themes[rng.randi_range(0, themes.size() - 1)]

	if seed_val == 0:
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		seed_val = rng.randi_range(100, 999999)

	mode = "procedural"
	current_level_id = "proc_%s_%d" % [theme, seed_val]
	proc_theme = theme
	proc_seed = seed_val
	proc_density = density
	proc_dirt_level = dirt_level
	proc_scale = clampf(scale_mult, 1.0, 2.2)
	proc_pool_mode = pool_mode
	# limit_sec == -1.0 means Auto-Realistic time calculated from theme, scale, density & dirt!
	if limit_sec < 0.0:
		var base_at_18 := 38.0
		match theme:
			"city_alley":
				base_at_18 = 26.0
			"restaurant_exterior":
				base_at_18 = 30.0
			"backyard":
				base_at_18 = 32.0
			_:
				base_at_18 = 38.0
		var scale_f := 0.40 + 0.60 * pow(proc_scale / 1.8, 2.0)
		var est_min := base_at_18 * scale_f * (0.75 + 0.25 * density) * (0.85 + 0.15 * dirt_level)
		time_limit = maxf(600.0, round(est_min / 2.0) * 120.0)
	else:
		time_limit = limit_sec
	var theme_labels := {
		"office_courtyard": "Office Courtyard",
		"city_alley": "City Alley",
		"restaurant_exterior": "Restaurant Patio",
		"backyard": "Backyard Estate",
	}
	current_title = "Procedural %s #%d" % [theme_labels.get(theme, theme), seed_val % 1000]
	base_pay = int(round(300.0 * density * (0.7 + 0.3 * proc_scale) * (0.75 + 0.25 * dirt_level) * (1.2 if limit_sec > 0.0 else 1.0)))
	_transition_to_scene("res://scenes/procedural_level.tscn", "Generating %s..." % current_title)


func restart_current_level() -> void:
	var cur := get_tree().current_scene
	if cur != null and cur.scene_file_path != "":
		_transition_to_scene(cur.scene_file_path, "Restarting %s..." % current_title)
	else:
		get_tree().paused = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().reload_current_scene()


func return_to_menu() -> void:
	_transition_to_scene("res://scenes/start_menu.tscn", "Returning to Menu...")


func calculate_reward(clean_ratio: float, elapsed_sec: float, limit_sec: float, part_count: int) -> Dictionary:
	var clamped_ratio := clampf(clean_ratio, 0.0, 1.0)
	var earned_base := int(round(float(base_pay) * clamped_ratio))
	var completion_bonus := 0
	var time_bonus := 0
	var stars := 0

	if clamped_ratio >= 0.99:
		completion_bonus = int(round(float(base_pay) * 0.35))
		stars = 2
		if limit_sec > 0.0 and elapsed_sec <= limit_sec:
			var remain_frac := clampf((limit_sec - elapsed_sec) / limit_sec, 0.0, 1.0)
			time_bonus = int(round(float(base_pay) * 0.45 * remain_frac))
			if remain_frac >= 0.15:
				stars = 3
		elif limit_sec <= 0.0:
			stars = 3 if elapsed_sec <= 240.0 else 2
	elif clamped_ratio >= 0.65:
		stars = 1

	var total_cash := earned_base + completion_bonus + time_bonus
	var score := int(round(clamped_ratio * 1000.0 + float(part_count) * 4.0 + float(time_bonus) * 3.0))
	return {
		"base_pay": earned_base,
		"completion_bonus": completion_bonus,
		"time_bonus": time_bonus,
		"total_cash": total_cash,
		"score": score,
		"stars": stars,
	}


func record_job_result(reward: Dictionary) -> void:
	var cash := int(reward.get("total_cash", 0))
	var score := int(reward.get("score", 0))
	money += cash
	jobs_completed += 1
	var prev_best := int(best_scores.get(current_level_id, 0))
	if score > prev_best:
		best_scores[current_level_id] = score
	money_changed.emit(money)
	save_data()


func save_data() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "money", money)
	cfg.set_value("progress", "jobs_completed", jobs_completed)
	cfg.set_value("progress", "best_scores", best_scores)
	cfg.set_value("options", "volume", volume)
	cfg.set_value("options", "look_sensitivity", look_sensitivity)
	cfg.set_value("options", "move_speed", move_speed)
	cfg.set_value("options", "invert_y", invert_y)
	cfg.set_value("options", "touch_controls_mode", touch_controls_mode)
	cfg.save(SAVE_PATH)


func load_data() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	money = int(cfg.get_value("progress", "money", 0))
	jobs_completed = int(cfg.get_value("progress", "jobs_completed", 0))
	var bs = cfg.get_value("progress", "best_scores", {})
	best_scores = bs if bs is Dictionary else {}
	volume = float(cfg.get_value("options", "volume", 0.85))
	look_sensitivity = float(cfg.get_value("options", "look_sensitivity", 1.0))
	move_speed = float(cfg.get_value("options", "move_speed", 4.2))
	invert_y = bool(cfg.get_value("options", "invert_y", false))
	touch_controls_mode = int(cfg.get_value("options", "touch_controls_mode", 0))
