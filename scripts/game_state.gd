extends Node

## Global game state, persistent options, bankroll, scoring, and job configuration.

const SAVE_PATH := "user://powerwash_save.cfg"
const APP_VERSION := "v0.9.70"

const DEFAULT_PRIORITY_CATEGORIES := ["glass", "furniture", "fixtures", "pools", "trim", "gutters", "walls", "floors"]

const BOT_PRIORITY_PRESETS := {
	"props_first": {
		"label": "Props First",
		"order": ["glass", "furniture", "fixtures", "pools", "trim", "gutters", "walls", "floors"],
	},
	"top_down": {
		"label": "Top-to-Bottom",
		"order": ["gutters", "walls", "glass", "trim", "furniture", "fixtures", "pools", "floors"],
	},
	"glass_highlights": {
		"label": "Glass & Highlights",
		"order": ["glass", "furniture", "fixtures", "trim", "pools", "gutters", "walls", "floors"],
	},
	"big_first": {
		"label": "Big Surfaces First",
		"order": ["floors", "walls", "pools", "furniture", "glass", "trim", "gutters", "fixtures"],
	},
}

const BOT_PROFILE_PATHS := [
	"res://resources/bot_profiles/pro.tres",
	"res://resources/bot_profiles/methodical.tres",
	"res://resources/bot_profiles/speedrunner.tres",
	"res://resources/bot_profiles/detailer.tres",
	"res://resources/bot_profiles/laid_back.tres",
	"res://resources/bot_profiles/groundskeeper.tres",
]

const VISION_PALETTES := [
	{
		"name": "Soft Blue",
		"grime_low": Color(0.36, 0.70, 0.96),
		"grime_high": Color(0.76, 0.92, 1.00),
		"wire": Color(0.34, 0.58, 0.78),
		"fog": Color(0.09, 0.13, 0.20),
		"vig": Color(0.03, 0.08, 0.16),
	},
	{
		"name": "Mint Sage",
		"grime_low": Color(0.36, 0.80, 0.68),
		"grime_high": Color(0.76, 0.96, 0.88),
		"wire": Color(0.28, 0.56, 0.54),
		"fog": Color(0.08, 0.14, 0.14),
		"vig": Color(0.03, 0.11, 0.11),
	},
	{
		"name": "Warm Sand",
		"grime_low": Color(0.88, 0.70, 0.46),
		"grime_high": Color(0.99, 0.92, 0.76),
		"wire": Color(0.46, 0.52, 0.62),
		"fog": Color(0.11, 0.12, 0.15),
		"vig": Color(0.07, 0.07, 0.10),
	},
]

const STORE_ITEMS := [
	{
		"id": "nozzle_pressure",
		"title": "High-Pressure Pump",
		"badge": "NOZZLE",
		"desc": "Boosts washer cleaning power (+25%/lv) and jet reach (+0.5m/lv).",
		"max_level": 3,
		"costs": [250, 500, 900],
		"tiers": ["1.0x Power", "1.25x Power • +0.5m", "1.50x Power • +1.0m", "1.75x Power • +1.5m"],
	},
	{
		"id": "nozzle_swath",
		"title": "Pro Fan Nozzles",
		"badge": "NOZZLE",
		"desc": "Widens effective washer swath (+14%/lv) with softer edge drop-off.",
		"max_level": 3,
		"costs": [300, 600, 1000],
		"tiers": ["1.0x Width", "1.14x Width", "1.28x Width", "1.42x Width"],
	},
	{
		"id": "soap_formula",
		"title": "Turbo Degreaser Soap",
		"badge": "SOAP",
		"desc": "Stronger foam boost, wider coat radius, and slower foam wash-off.",
		"max_level": 3,
		"costs": [200, 450, 800],
		"tiers": ["0.38m • 1.15x Boost", "0.44m • 1.45x Boost", "0.50m • 1.75x Boost", "0.56m • 2.05x Boost"],
	},
	{
		"id": "bucket_pro",
		"title": "Wide Rinse Bucket",
		"badge": "BUCKET",
		"desc": "Faster slosh recharge, wider rinse wave, and less heavy sludge buildup.",
		"max_level": 3,
		"costs": [180, 380, 700],
		"tiers": ["0.72s CD • 1.0x Sludge", "0.58s CD • 0.8x Sludge", "0.45s CD • 0.6x Sludge", "0.34s CD • 0.4x Sludge"],
	},
	{
		"id": "mop_tool",
		"title": "Microfiber Scrub Mop",
		"badge": "TOOL 4",
		"desc": "Lv 1 unlocks Tool 4 (Mop) — scrubs sludge & grime up close with zero slosh mess!",
		"max_level": 3,
		"costs": [350, 550, 850],
		"tiers": ["Locked", "Unlocked • 0.34m Pad", "Pro Pad • 0.44m", "Master Pad • 0.56m"],
	},
	{
		"id": "vision_efficiency",
		"title": "Eco Thermal Lens",
		"badge": "VISION",
		"desc": "Reduces Clean-o-Vision timer acceleration penalty while spotting grime.",
		"max_level": 2,
		"costs": [400, 800],
		"tiers": ["3.0x Time Penalty", "2.2x Time Penalty", "1.6x Time Penalty"],
	},
]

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
signal bot_config_changed
signal money_changed(new_amount: int)
signal upgrades_changed

# Persistent player progression
var money: int = 0
var jobs_completed: int = 0
var best_scores: Dictionary = {}
var upgrade_levels: Dictionary = {}

# Options
var volume: float = 0.85
var look_sensitivity: float = 1.0
var move_speed: float = 4.2
var invert_y: bool = false
var touch_controls_mode: int = 0 # 0: Auto, 1: Always On, 2: Off
var vision_palette: int = 0 # 0: Soft Blue, 1: Mint Sage, 2: Warm Sand
var show_target_hud: bool = true # Option to toggle crosshair target % readout (auto-hidden when Bot is active)
var time_of_day: int = 1 # 0: Morning, 1: Noon, 2: Sunset, 3: Night
var weather_mode: int = 0 # 0: Clear, 1: Overcast, 2: Light Rain

# Active job configuration
var mode: String = "fixed" # "fixed" | "procedural"
var free_play: bool = false # Temporary all-max-upgrades sandbox mode (no cash payout)
var free_play_max_upgrades: bool = true # Toggleable live inside Pause Menu during Free Play
var bot_mode: bool = false # Started with Auto-Clean Bot enabled (disables career cash payout)
var bot_active: bool = false # Live ON/OFF toggle for the autonomous cleaning bot
var bot_speed: float = 1.0 # 1.0x / 1.5x / 2.2x multiplier for Bot move/turn speed
var bot_profile_id: String = "pro"
var bot_priority_order: PackedStringArray = PackedStringArray(DEFAULT_PRIORITY_CATEGORIES)
var bot_skipped_categories: PackedStringArray = PackedStringArray()
var bot_pinned_target: String = "" # Optional surface_title override ("Pin Next")
var _bot_profiles_cache: Array[BotProfile] = []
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


func set_option_vision_palette(idx: int) -> void:
	vision_palette = posmod(idx, VISION_PALETTES.size())
	settings_changed.emit()
	save_data()


func set_option_show_target_hud(val: bool) -> void:
	show_target_hud = val
	settings_changed.emit()
	save_data()


func set_option_time_of_day(idx: int) -> void:
	time_of_day = clampi(idx, 0, 3)
	settings_changed.emit()
	save_data()


func set_option_weather_mode(idx: int) -> void:
	weather_mode = clampi(idx, 0, 2)
	settings_changed.emit()
	save_data()


func get_vision_palette() -> Dictionary:
	return VISION_PALETTES[clampi(vision_palette, 0, VISION_PALETTES.size() - 1)]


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
			free_play = false
			free_play_max_upgrades = true
			bot_mode = false
			bot_active = false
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


func start_procedural_level(theme: String, density: float, dirt_level: float, limit_sec: float, seed_val: int, scale_mult: float = 1.5, pool_mode: String = "auto", is_free_play: bool = false, enable_bot: bool = false) -> void:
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
	free_play = is_free_play
	free_play_max_upgrades = is_free_play
	bot_mode = enable_bot
	bot_active = enable_bot
	current_level_id = "proc_%s_%d" % [theme, seed_val]
	proc_theme = theme
	proc_seed = seed_val
	proc_density = density
	proc_dirt_level = dirt_level
	proc_scale = clampf(scale_mult, 1.0, 2.2)
	proc_pool_mode = pool_mode
	# limit_sec == -1.0 means Auto-Realistic time calculated from theme, scale, density & dirt!
	if is_free_play:
		time_limit = 0.0
	elif limit_sec < 0.0:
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
	current_title = "Procedural %s #%d%s" % [theme_labels.get(theme, theme), seed_val % 1000, " (Free Play)" if is_free_play else (" (Bot Demo)" if enable_bot else "")]
	base_pay = 0 if (is_free_play or enable_bot) else int(round(300.0 * density * (0.7 + 0.3 * proc_scale) * (0.75 + 0.25 * dirt_level) * (1.2 if limit_sec > 0.0 else 1.0)))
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
	free_play = false
	free_play_max_upgrades = true
	bot_mode = false
	bot_active = false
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
	if free_play or bot_mode:
		return
	var cash := int(reward.get("total_cash", 0))
	var score := int(reward.get("score", 0))
	money += cash
	jobs_completed += 1
	var prev_best := int(best_scores.get(current_level_id, 0))
	if score > prev_best:
		best_scores[current_level_id] = score
	money_changed.emit(money)
	save_data()


func get_upgrade_level(id: String) -> int:
	if free_play and free_play_max_upgrades:
		for item in STORE_ITEMS:
			if item["id"] == id:
				return int(item["max_level"])
	return int(upgrade_levels.get(id, 0))


func get_upgrade_cost(id: String) -> int:
	for item in STORE_ITEMS:
		if item["id"] == id:
			var lv := get_upgrade_level(id)
			var costs: Array = item["costs"]
			if lv >= int(item["max_level"]) or lv >= costs.size():
				return -1
			return int(costs[lv])
	return -1


func buy_upgrade(id: String) -> bool:
	var cost := get_upgrade_cost(id)
	if cost < 0 or money < cost:
		return false
	money -= cost
	upgrade_levels[id] = get_upgrade_level(id) + 1
	money_changed.emit(money)
	upgrades_changed.emit()
	save_data()
	return true


func get_washer_strength_mult() -> float:
	return 1.0 + 0.25 * float(get_upgrade_level("nozzle_pressure"))


func get_washer_range_bonus() -> float:
	return 0.5 * float(get_upgrade_level("nozzle_pressure"))


func get_washer_radius_mult() -> float:
	return 1.0 + 0.14 * float(get_upgrade_level("nozzle_swath"))


func get_soap_radius() -> float:
	return 0.38 + 0.06 * float(get_upgrade_level("soap_formula"))


func get_soap_boost_mult() -> float:
	return 1.15 + 0.30 * float(get_upgrade_level("soap_formula"))


func get_soap_fade_rate() -> float:
	return maxf(0.28, 0.65 - 0.11 * float(get_upgrade_level("soap_formula")))


func get_bucket_cooldown() -> float:
	var lv := get_upgrade_level("bucket_pro")
	var vals := [0.72, 0.58, 0.45, 0.34]
	return vals[clampi(lv, 0, vals.size() - 1)]


func get_bucket_radius_uv() -> float:
	return 0.105 + 0.02 * float(get_upgrade_level("bucket_pro"))


func get_bucket_sludge_mult() -> float:
	return maxf(0.35, 1.0 - 0.20 * float(get_upgrade_level("bucket_pro")))


func is_mop_unlocked() -> bool:
	return get_upgrade_level("mop_tool") >= 1


func get_mop_radius() -> float:
	var lv := get_upgrade_level("mop_tool")
	var vals := [0.28, 0.34, 0.44, 0.56]
	return vals[clampi(lv, 0, vals.size() - 1)]


func get_mop_strength() -> float:
	var lv := get_upgrade_level("mop_tool")
	return 0.55 + 0.20 * float(maxi(0, lv - 1))


func get_vision_time_mult() -> float:
	var lv := get_upgrade_level("vision_efficiency")
	var vals := [3.0, 2.2, 1.6]
	return vals[clampi(lv, 0, vals.size() - 1)]


func get_bot_profiles() -> Array[BotProfile]:
	if _bot_profiles_cache.is_empty():
		for path in BOT_PROFILE_PATHS:
			if ResourceLoader.exists(path):
				var res = load(path)
				if res is BotProfile:
					_bot_profiles_cache.append(res as BotProfile)
		if _bot_profiles_cache.is_empty():
			_bot_profiles_cache.append(BotProfile.create_default_pro())
	return _bot_profiles_cache


func get_active_bot_profile() -> BotProfile:
	for p in get_bot_profiles():
		if p.id == bot_profile_id:
			return p
	var all_p := get_bot_profiles()
	return all_p[0] if not all_p.is_empty() else BotProfile.create_default_pro()


func set_bot_profile(profile_id: String, apply_default_order: bool = true) -> void:
	bot_profile_id = profile_id
	if apply_default_order:
		var prof := get_active_bot_profile()
		if not prof.default_priority_order.is_empty():
			bot_priority_order = prof.default_priority_order.duplicate()
	save_data()
	bot_config_changed.emit()


func apply_priority_preset(preset_id: String) -> void:
	if not BOT_PRIORITY_PRESETS.has(preset_id):
		return
	bot_priority_order = PackedStringArray(BOT_PRIORITY_PRESETS[preset_id]["order"])
	save_data()
	bot_config_changed.emit()


func move_priority_category(idx: int, delta: int) -> void:
	var n := bot_priority_order.size()
	var target := clampi(idx + delta, 0, n - 1)
	if idx < 0 or idx >= n or target == idx:
		return
	var arr: Array[String] = []
	for s in bot_priority_order:
		arr.append(s)
	var item := arr[idx]
	arr.remove_at(idx)
	arr.insert(target, item)
	bot_priority_order = PackedStringArray(arr)
	save_data()
	bot_config_changed.emit()


func toggle_skip_category(cat: String) -> void:
	var arr: Array[String] = []
	var found := false
	for s in bot_skipped_categories:
		if s == cat:
			found = true
		else:
			arr.append(s)
	if not found:
		arr.append(cat)
	bot_skipped_categories = PackedStringArray(arr)
	save_data()
	bot_config_changed.emit()


func pin_bot_target(surface_title: String) -> void:
	bot_pinned_target = surface_title
	bot_config_changed.emit()


func save_data() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "money", money)
	cfg.set_value("progress", "jobs_completed", jobs_completed)
	cfg.set_value("progress", "best_scores", best_scores)
	cfg.set_value("upgrades", "levels", upgrade_levels)
	cfg.set_value("options", "volume", volume)
	cfg.set_value("options", "look_sensitivity", look_sensitivity)
	cfg.set_value("options", "move_speed", move_speed)
	cfg.set_value("options", "invert_y", invert_y)
	cfg.set_value("options", "touch_controls_mode", touch_controls_mode)
	cfg.set_value("options", "vision_palette", vision_palette)
	cfg.set_value("options", "show_target_hud", show_target_hud)
	cfg.set_value("options", "time_of_day", time_of_day)
	cfg.set_value("options", "weather_mode", weather_mode)
	cfg.set_value("bot", "profile_id", bot_profile_id)
	cfg.set_value("bot", "priority_order", bot_priority_order)
	cfg.set_value("bot", "skipped_categories", bot_skipped_categories)
	cfg.save(SAVE_PATH)


func load_data() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	money = int(cfg.get_value("progress", "money", 0))
	jobs_completed = int(cfg.get_value("progress", "jobs_completed", 0))
	var bs = cfg.get_value("progress", "best_scores", {})
	best_scores = bs if bs is Dictionary else {}
	var ul = cfg.get_value("upgrades", "levels", {})
	upgrade_levels = ul if ul is Dictionary else {}
	volume = float(cfg.get_value("options", "volume", 0.85))
	look_sensitivity = float(cfg.get_value("options", "look_sensitivity", 1.0))
	move_speed = float(cfg.get_value("options", "move_speed", 4.2))
	invert_y = bool(cfg.get_value("options", "invert_y", false))
	touch_controls_mode = int(cfg.get_value("options", "touch_controls_mode", 0))
	vision_palette = clampi(int(cfg.get_value("options", "vision_palette", 0)), 0, VISION_PALETTES.size() - 1)
	show_target_hud = bool(cfg.get_value("options", "show_target_hud", true))
	time_of_day = clampi(int(cfg.get_value("options", "time_of_day", 1)), 0, 3)
	weather_mode = clampi(int(cfg.get_value("options", "weather_mode", 0)), 0, 2)
	bot_profile_id = str(cfg.get_value("bot", "profile_id", "pro"))
	var po = cfg.get_value("bot", "priority_order", DEFAULT_PRIORITY_CATEGORIES)
	if po is PackedStringArray and po.size() > 0:
		bot_priority_order = po
	elif po is Array and po.size() > 0:
		bot_priority_order = PackedStringArray(po)
	var sc = cfg.get_value("bot", "skipped_categories", PackedStringArray())
	if sc is PackedStringArray:
		bot_skipped_categories = sc
	elif sc is Array:
		bot_skipped_categories = PackedStringArray(sc)
