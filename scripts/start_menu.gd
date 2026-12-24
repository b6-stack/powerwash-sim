extends Control

## Start Menu for GrimeBlast: Fixed Jobs, Procedural Job Builder, and Options.

const BG_COLOR := Color(0.08, 0.12, 0.18, 1.0)
const CARD_COLOR := Color(0.13, 0.19, 0.27, 0.96)
const ACCENT := Color(0.22, 0.72, 0.96, 1.0)

var _tabs: TabContainer
var _tab_buttons: Array[Button] = []
var _money_label: Label
var _store_grid: GridContainer

# Procedural controls
var _theme_opt: OptionButton
var _size_opt: OptionButton
var _pool_opt: OptionButton
var _density_opt: OptionButton
var _dirt_opt: OptionButton
var _time_opt: OptionButton
var _seed_edit: LineEdit
var _free_play_chk: CheckBox
var _bot_chk: CheckBox
var _bot_profile_lbl: Label
var _bot_profile_box: VBoxContainer
var _bot_profile_opt: OptionButton
var _bot_profile_desc: Label

# Option controls
var _vol_slider: HSlider
var _vol_val: Label
var _sens_slider: HSlider
var _sens_val: Label
var _speed_slider: HSlider
var _speed_val: Label
var _invert_chk: CheckBox
var _touch_opt: OptionButton
var _vision_pal_opt: OptionButton


func _ready() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if has_node("/root/GameState"):
		get_node("/root/GameState").free_play = false
	_build_ui()
	_refresh_stats()
	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		gs.money_changed.connect(func(_v): _refresh_stats(); _rebuild_store_cards())
		gs.upgrades_changed.connect(_rebuild_store_cards)


func _build_ui() -> void:
	# Deep slate gradient backdrop
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = BG_COLOR
	add_child(bg)

	var top_bar := ColorRect.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_bottom = 92.0
	top_bar.color = Color(0.06, 0.09, 0.14, 0.92)
	add_child(top_bar)

	var header := HBoxContainer.new()
	header.set_anchors_preset(Control.PRESET_TOP_WIDE)
	header.offset_left = 36.0
	header.offset_right = -36.0
	header.offset_top = 14.0
	header.offset_bottom = 78.0
	header.add_theme_constant_override("separation", 18)
	add_child(header)

	# Icon badge
	if ResourceLoader.exists("res://icon.png"):
		var icon_rect := TextureRect.new()
		icon_rect.texture = load("res://icon.png")
		icon_rect.custom_minimum_size = Vector2(56, 56)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		header.add_child(icon_rect)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_box)

	var title := Label.new()
	title.text = "GRIMEBLAST"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", ACCENT)
	title_box.add_child(title)

	var ver := "v0.9.0"
	if has_node("/root/GameState"):
		ver = str(get_node("/root/GameState").APP_VERSION)
	var sub := Label.new()
	sub.text = "High-Pressure Cleaning Sim  •  %s  •  Fixed & Procedural Jobs" % ver
	sub.add_theme_font_size_override("font_size", 14)
	sub.add_theme_color_override("font_color", Color(0.76, 0.84, 0.92))
	title_box.add_child(sub)

	_money_label = Label.new()
	_money_label.text = "$0  •  0 Jobs"
	_money_label.add_theme_font_size_override("font_size", 22)
	_money_label.add_theme_color_override("font_color", Color(0.46, 0.92, 0.56))
	_money_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_money_label)

	if not OS.has_feature("web") and not OS.has_feature("ios"):
		var quit_btn := Button.new()
		quit_btn.text = "Quit"
		quit_btn.custom_minimum_size = Vector2(92, 44)
		quit_btn.pressed.connect(func(): get_tree().quit())
		header.add_child(quit_btn)

	# Large thumb-friendly top navigation tabs (super reliable on iPad & Android touchscreens!)
	var nav_row := HBoxContainer.new()
	nav_row.set_anchors_preset(Control.PRESET_TOP_WIDE)
	nav_row.offset_left = 36.0
	nav_row.offset_right = -36.0
	nav_row.offset_top = 104.0
	nav_row.offset_bottom = 158.0
	nav_row.add_theme_constant_override("separation", 12)
	add_child(nav_row)

	var tab_names := ["Fixed Jobs", "Procedural Job", "Store", "Options"]
	for i in range(tab_names.size()):
		var tb := Button.new()
		tb.text = tab_names[i]
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.add_theme_font_size_override("font_size", 20)
		var idx := i
		tb.pressed.connect(func(): _select_tab(idx))
		nav_row.add_child(tb)
		_tab_buttons.append(tb)

	# Main tabbed content panel (hidden native tiny TabBar in favor of large buttons above)
	_tabs = TabContainer.new()
	_tabs.tabs_visible = false
	_tabs.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tabs.offset_left = 36.0
	_tabs.offset_right = -36.0
	_tabs.offset_top = 168.0
	_tabs.offset_bottom = -28.0
	add_child(_tabs)

	_build_fixed_tab()
	_build_procedural_tab()
	_build_store_tab()
	_build_options_tab()
	_select_tab(0)

	# Version watermark along bottom-right edge
	var ver_lbl := Label.new()
	ver_lbl.text = "GrimeBlast %s" % ver
	ver_lbl.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver_lbl.offset_left = -220.0
	ver_lbl.offset_right = -36.0
	ver_lbl.offset_top = -24.0
	ver_lbl.offset_bottom = -4.0
	ver_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver_lbl.add_theme_font_size_override("font_size", 12)
	ver_lbl.add_theme_color_override("font_color", Color(0.56, 0.68, 0.80, 0.82))
	add_child(ver_lbl)


func _select_tab(idx: int) -> void:
	_tabs.current_tab = idx
	for i in range(_tab_buttons.size()):
		_tab_buttons[i].modulate = Color(0.45, 0.88, 1.0) if i == idx else Color(0.92, 0.94, 0.97)


func _build_fixed_tab() -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Fixed Jobs"
	_tabs.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	scroll.add_child(margin)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 20)
	margin.add_child(grid)

	var gs = get_node("/root/GameState")
	for lv in gs.FIXED_LEVELS:
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sb := StyleBoxFlat.new()
		sb.bg_color = CARD_COLOR
		sb.border_color = Color(0.24, 0.36, 0.50, 0.85)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(12)
		sb.content_margin_left = 18
		sb.content_margin_right = 18
		sb.content_margin_top = 16
		sb.content_margin_bottom = 16
		card.add_theme_stylebox_override("panel", sb)

		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 8)
		card.add_child(vb)

		var top_row := HBoxContainer.new()
		vb.add_child(top_row)

		var lv_title := Label.new()
		lv_title.text = lv["title"]
		lv_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lv_title.add_theme_font_size_override("font_size", 22)
		lv_title.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
		top_row.add_child(lv_title)

		var pay := Label.new()
		pay.text = "$%d" % int(lv["base_pay"])
		pay.add_theme_font_size_override("font_size", 22)
		pay.add_theme_color_override("font_color", Color(0.46, 0.92, 0.56))
		top_row.add_child(pay)

		var desc := Label.new()
		desc.text = lv["desc"]
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 14)
		desc.add_theme_color_override("font_color", Color(0.76, 0.83, 0.90))
		vb.add_child(desc)

		var best := int(gs.best_scores.get(lv["id"], 0))
		var meta := Label.new()
		var t_str := "%d:%02d" % [int(lv["time_limit"]) / 60, int(lv["time_limit"]) % 60]
		meta.text = "Difficulty: %s   •   Time Goal: %s   •   Best Score: %d" % [lv["difficulty"], t_str, best]
		meta.add_theme_font_size_override("font_size", 13)
		meta.add_theme_color_override("font_color", Color(0.60, 0.78, 0.94))
		vb.add_child(meta)

		var play_btn := Button.new()
		play_btn.text = "Start Job"
		play_btn.custom_minimum_size = Vector2(0, 46)
		play_btn.add_theme_font_size_override("font_size", 18)
		var lv_id: String = lv["id"]
		play_btn.pressed.connect(func(): gs.start_fixed_level(lv_id))
		vb.add_child(play_btn)

		grid.add_child(card)


func _build_procedural_tab() -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Procedural Job"
	_tabs.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 20)
	scroll.add_child(margin)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	margin.add_child(vb)

	var intro := Label.new()
	intro.text = "Configure a custom procedurally generated site with randomized layouts, palettes, prop density, dirt thickness, and time bonuses."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.add_theme_font_size_override("font_size", 16)
	intro.add_theme_color_override("font_color", Color(0.80, 0.88, 0.95))
	vb.add_child(intro)

	var form := GridContainer.new()
	form.columns = 2
	form.add_theme_constant_override("h_separation", 24)
	form.add_theme_constant_override("v_separation", 10)
	vb.add_child(form)

	form.add_child(_mk_label("Site Theme:"))
	_theme_opt = OptionButton.new()
	_theme_opt.custom_minimum_size = Vector2(300, 42)
	for t in ["Random Theme", "Office Courtyard", "City Alley (Cones)", "Restaurant Exterior", "Backyard Estate"]:
		_theme_opt.add_item(t)
	form.add_child(_theme_opt)

	form.add_child(_mk_label("Level Size:"))
	_size_opt = OptionButton.new()
	_size_opt.custom_minimum_size = Vector2(300, 42)
	for sz in ["Regular (1.5x)", "Large (2.0x)", "Huge (2.6x — Estate!)"]:
		_size_opt.add_item(sz)
	_size_opt.selected = 0
	form.add_child(_size_opt)

	form.add_child(_mk_label("Pool / Jacuzzi:"))
	_pool_opt = OptionButton.new()
	_pool_opt.custom_minimum_size = Vector2(300, 42)
	for pm in ["Auto (Random)", "In-Ground Pool", "Above-Ground Pool", "Cedar Jacuzzi / Spa", "Pool + Jacuzzi", "None"]:
		_pool_opt.add_item(pm)
	form.add_child(_pool_opt)

	form.add_child(_mk_label("Asset Density:"))
	_density_opt = OptionButton.new()
	_density_opt.custom_minimum_size = Vector2(300, 42)
	for d in ["Light (0.6x)", "Standard (1.0x)", "Packed (1.45x)"]:
		_density_opt.add_item(d)
	_density_opt.selected = 1
	form.add_child(_density_opt)

	form.add_child(_mk_label("Grime Thickness:"))
	_dirt_opt = OptionButton.new()
	_dirt_opt.custom_minimum_size = Vector2(300, 42)
	for g in ["Dusty (Easy)", "Heavy Grime", "Thick Sludge (Use Soap!)"]:
		_dirt_opt.add_item(g)
	_dirt_opt.selected = 1
	form.add_child(_dirt_opt)

	form.add_child(_mk_label("Time Limit:"))
	_time_opt = OptionButton.new()
	_time_opt.custom_minimum_size = Vector2(300, 42)
	for tm in ["Auto (Realistic)", "Relaxed (Untimed)", "15:00 (Speed)", "25:00 (Standard)", "35:00 (Huge Site)"]:
		_time_opt.add_item(tm)
	_time_opt.selected = 0
	form.add_child(_time_opt)

	form.add_child(_mk_label("Seed (optional):"))
	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 8)
	_seed_edit = LineEdit.new()
	_seed_edit.placeholder_text = "e.g. 482193 (blank = random)"
	_seed_edit.text = str(randi_range(100000, 999999))
	_seed_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_seed_edit.max_length = 9
	_seed_edit.custom_minimum_size = Vector2(210, 42)
	_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_edit.text_changed.connect(func(new_text: String):
		var clean := ""
		for i in range(new_text.length()):
			var ch := new_text[i]
			if ch >= "0" and ch <= "9":
				clean += ch
		if clean != new_text:
			var caret := _seed_edit.caret_column
			_seed_edit.text = clean
			_seed_edit.caret_column = clampi(caret - (new_text.length() - clean.length()), 0, clean.length())
	)
	seed_row.add_child(_seed_edit)
	var roll_btn := Button.new()
	roll_btn.text = "Random"
	roll_btn.custom_minimum_size = Vector2(88, 42)
	roll_btn.pressed.connect(func(): _seed_edit.text = str(randi_range(100000, 999999)))
	seed_row.add_child(roll_btn)
	form.add_child(seed_row)

	form.add_child(_mk_label("Free Play:"))
	_free_play_chk = CheckBox.new()
	_free_play_chk.text = "Unlock ALL max upgrades & Mop (Live options in-game, no cash)"
	_free_play_chk.button_pressed = false
	_free_play_chk.add_theme_font_size_override("font_size", 15)
	form.add_child(_free_play_chk)

	form.add_child(_mk_label("Auto-Clean Bot:"))
	_bot_chk = CheckBox.new()
	_bot_chk.text = "Let the bot play for you (toggle ON/OFF anytime with T)"
	_bot_chk.button_pressed = false
	_bot_chk.add_theme_font_size_override("font_size", 15)
	form.add_child(_bot_chk)

	# Revealed cleanly only when Auto-Clean Bot is checked
	var gs_bp = get_node("/root/GameState")
	var profs: Array[BotProfile] = gs_bp.get_bot_profiles()
	_bot_profile_lbl = _mk_label("Bot Personality:")
	_bot_profile_lbl.visible = false
	form.add_child(_bot_profile_lbl)

	_bot_profile_box = VBoxContainer.new()
	_bot_profile_box.add_theme_constant_override("separation", 4)
	_bot_profile_box.visible = false
	_bot_profile_opt = OptionButton.new()
	_bot_profile_opt.custom_minimum_size = Vector2(300, 42)
	var sel_idx := 0
	for pi in range(profs.size()):
		_bot_profile_opt.add_item(profs[pi].display_name)
		if profs[pi].id == gs_bp.bot_profile_id:
			sel_idx = pi
	_bot_profile_opt.selected = sel_idx
	_bot_profile_box.add_child(_bot_profile_opt)

	_bot_profile_desc = Label.new()
	_bot_profile_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bot_profile_desc.custom_minimum_size = Vector2(360, 0)
	_bot_profile_desc.add_theme_font_size_override("font_size", 13)
	_bot_profile_desc.add_theme_color_override("font_color", Color(0.68, 0.82, 0.94))
	_bot_profile_box.add_child(_bot_profile_desc)
	form.add_child(_bot_profile_box)

	var _update_profile_desc := func(idx: int):
		if idx >= 0 and idx < profs.size():
			var p: BotProfile = profs[idx]
			var adm_txt := ("Admire: %.1fs" % p.admire_object_sec) if p.admire_object_sec >= 0.05 else "No admire pause"
			_bot_profile_desc.text = "%s  (%s)" % [p.description, adm_txt]
	_update_profile_desc.call(sel_idx)
	_bot_profile_opt.item_selected.connect(func(idx: int):
		if idx >= 0 and idx < profs.size():
			gs_bp.set_bot_profile(profs[idx].id, true)
			_update_profile_desc.call(idx)
	)
	_bot_chk.toggled.connect(func(on: bool):
		_bot_profile_lbl.visible = on
		_bot_profile_box.visible = on
	)

	var gen_btn := Button.new()
	gen_btn.text = "Generate & Start Job"
	gen_btn.custom_minimum_size = Vector2(320, 56)
	gen_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	gen_btn.add_theme_font_size_override("font_size", 22)
	gen_btn.pressed.connect(_on_generate_pressed)
	vb.add_child(gen_btn)

	var hint := Label.new()
	hint.text = "Controls: WASD Move  •  Mouse/Touch Look  •  Click/Space Spray  •  1/2/3/4 Tools  •  V Clean-o-Vision  •  B Swap  •  C Color  •  T Bot (Free Play/Demo)  •  Q/E Nozzle  •  R Fan  •  Esc Pause"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.62, 0.74, 0.86))
	vb.add_child(hint)


func _build_store_tab() -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Store"
	_tabs.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	scroll.add_child(margin)

	var wrap := VBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_theme_constant_override("separation", 16)
	margin.add_child(wrap)

	var intro := Label.new()
	intro.text = "Spend job earnings on nozzle upgrades, stronger soap agents, faster buckets, the unlockable Scrub Mop (Tool 4), and Eco Thermal Lens for Clean-o-Vision."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.add_theme_font_size_override("font_size", 15)
	intro.add_theme_color_override("font_color", Color(0.80, 0.88, 0.95))
	wrap.add_child(intro)

	_store_grid = GridContainer.new()
	_store_grid.columns = 2
	_store_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_store_grid.add_theme_constant_override("h_separation", 20)
	_store_grid.add_theme_constant_override("v_separation", 18)
	wrap.add_child(_store_grid)
	_rebuild_store_cards()


func _rebuild_store_cards() -> void:
	if _store_grid == null or not has_node("/root/GameState"):
		return
	for c in _store_grid.get_children():
		c.queue_free()

	var gs = get_node("/root/GameState")
	for item in gs.STORE_ITEMS:
		var item_id: String = item["id"]
		var lv: int = gs.get_upgrade_level(item_id)
		var max_lv: int = int(item["max_level"])
		var cost: int = gs.get_upgrade_cost(item_id)
		var tiers: Array = item["tiers"]

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sb := StyleBoxFlat.new()
		sb.bg_color = CARD_COLOR
		sb.border_color = Color(0.32, 0.82, 0.56, 0.9) if lv >= max_lv else Color(0.24, 0.36, 0.50, 0.85)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(12)
		sb.content_margin_left = 18
		sb.content_margin_right = 18
		sb.content_margin_top = 14
		sb.content_margin_bottom = 14
		card.add_theme_stylebox_override("panel", sb)

		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 8)
		card.add_child(vb)

		var top_row := HBoxContainer.new()
		top_row.add_theme_constant_override("separation", 10)
		vb.add_child(top_row)

		var badge := Label.new()
		badge.text = "[%s]" % str(item["badge"])
		badge.add_theme_font_size_override("font_size", 13)
		badge.add_theme_color_override("font_color", ACCENT)
		top_row.add_child(badge)

		var t_lbl := Label.new()
		t_lbl.text = str(item["title"])
		t_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t_lbl.add_theme_font_size_override("font_size", 20)
		t_lbl.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
		top_row.add_child(t_lbl)

		var pips := "■".repeat(lv) + "□".repeat(max_lv - lv)
		var lv_lbl := Label.new()
		lv_lbl.text = "%s  Lv %d/%d" % [pips, lv, max_lv]
		lv_lbl.add_theme_font_size_override("font_size", 14)
		lv_lbl.add_theme_color_override("font_color", Color(0.46, 0.92, 0.56) if lv >= max_lv else Color(0.98, 0.82, 0.36))
		top_row.add_child(lv_lbl)

		var desc := Label.new()
		desc.text = str(item["desc"])
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 13)
		desc.add_theme_color_override("font_color", Color(0.76, 0.83, 0.90))
		vb.add_child(desc)

		var cur_txt := str(tiers[mini(lv, tiers.size() - 1)])
		var tier_info := Label.new()
		if cost < 0:
			tier_info.text = "Current: %s  (MAXED)" % cur_txt
		else:
			var next_txt := str(tiers[mini(lv + 1, tiers.size() - 1)])
			tier_info.text = "Current: %s   →   Next: %s" % [cur_txt, next_txt]
		tier_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tier_info.add_theme_font_size_override("font_size", 13)
		tier_info.add_theme_color_override("font_color", Color(0.64, 0.82, 0.98))
		vb.add_child(tier_info)

		var buy_btn := Button.new()
		buy_btn.custom_minimum_size = Vector2(0, 44)
		buy_btn.add_theme_font_size_override("font_size", 17)
		if cost < 0:
			buy_btn.text = "MAXED OUT"
			buy_btn.disabled = true
		elif gs.money < cost:
			buy_btn.text = "Need $%d  (Buy $%d)" % [cost - gs.money, cost]
			buy_btn.disabled = true
		else:
			buy_btn.text = "Upgrade  —  $%d" % cost
			var buy_id := item_id
			buy_btn.pressed.connect(func(): gs.buy_upgrade(buy_id))
		vb.add_child(buy_btn)

		_store_grid.add_child(card)


func _build_options_tab() -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Options"
	_tabs.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	scroll.add_child(margin)

	var gs = get_node("/root/GameState")
	var form := GridContainer.new()
	form.columns = 3
	form.add_theme_constant_override("h_separation", 20)
	form.add_theme_constant_override("v_separation", 20)
	margin.add_child(form)

	form.add_child(_mk_label("Master Volume:"))
	_vol_slider = HSlider.new()
	_vol_slider.min_value = 0.0; _vol_slider.max_value = 1.0; _vol_slider.step = 0.05
	_vol_slider.value = gs.volume
	_vol_slider.custom_minimum_size = Vector2(340, 32)
	_vol_val = _mk_label("%d%%" % int(round(gs.volume * 100.0)))
	_vol_slider.value_changed.connect(func(v):
		gs.set_option_volume(v)
		_vol_val.text = "%d%%" % int(round(v * 100.0))
	)
	form.add_child(_vol_slider)
	form.add_child(_vol_val)

	form.add_child(_mk_label("Look Sensitivity:"))
	_sens_slider = HSlider.new()
	_sens_slider.min_value = 0.35; _sens_slider.max_value = 2.5; _sens_slider.step = 0.05
	_sens_slider.value = gs.look_sensitivity
	_sens_slider.custom_minimum_size = Vector2(340, 32)
	_sens_val = _mk_label("%.2fx" % gs.look_sensitivity)
	_sens_slider.value_changed.connect(func(v):
		gs.set_option_look_sensitivity(v)
		_sens_val.text = "%.2fx" % v
	)
	form.add_child(_sens_slider)
	form.add_child(_sens_val)

	form.add_child(_mk_label("Move Speed:"))
	_speed_slider = HSlider.new()
	_speed_slider.min_value = 2.4; _speed_slider.max_value = 7.2; _speed_slider.step = 0.2
	_speed_slider.value = gs.move_speed
	_speed_slider.custom_minimum_size = Vector2(340, 32)
	_speed_val = _mk_label("%.1f m/s" % gs.move_speed)
	_speed_slider.value_changed.connect(func(v):
		gs.set_option_move_speed(v)
		_speed_val.text = "%.1f m/s" % v
	)
	form.add_child(_speed_slider)
	form.add_child(_speed_val)

	form.add_child(_mk_label("Invert Look Y:"))
	_invert_chk = CheckBox.new()
	_invert_chk.button_pressed = gs.invert_y
	_invert_chk.text = "Inverted"
	_invert_chk.toggled.connect(func(on): gs.set_option_invert_y(on))
	form.add_child(_invert_chk)
	form.add_child(_mk_label(""))

	form.add_child(_mk_label("Touch Controls:"))
	_touch_opt = OptionButton.new()
	_touch_opt.custom_minimum_size = Vector2(220, 40)
	for m in ["Auto (Mobile / Web)", "Always Show", "Hide"]:
		_touch_opt.add_item(m)
	_touch_opt.selected = gs.touch_controls_mode
	_touch_opt.item_selected.connect(func(i): gs.set_option_touch_mode(i))
	form.add_child(_touch_opt)
	form.add_child(_mk_label(""))

	form.add_child(_mk_label("Clean-o-Vision Color:"))
	_vision_pal_opt = OptionButton.new()
	_vision_pal_opt.custom_minimum_size = Vector2(220, 40)
	for p in gs.VISION_PALETTES:
		_vision_pal_opt.add_item(str(p["name"]))
	_vision_pal_opt.selected = gs.vision_palette
	_vision_pal_opt.item_selected.connect(func(i): gs.set_option_vision_palette(i))
	form.add_child(_vision_pal_opt)
	form.add_child(_mk_label(""))

	form.add_child(_mk_label("Target % Readout:"))
	var tgt_chk := CheckBox.new()
	tgt_chk.button_pressed = bool(gs.show_target_hud)
	tgt_chk.text = "Show object % below crosshair (auto-off during Bot)"
	tgt_chk.toggled.connect(func(on): gs.set_option_show_target_hud(on))
	form.add_child(tgt_chk)
	form.add_child(_mk_label(""))

	form.add_child(_mk_label("Time of Day:"))
	var tod_opt := OptionButton.new()
	tod_opt.custom_minimum_size = Vector2(220, 40)
	for t in ["Morning", "Noon", "Sunset", "Night"]:
		tod_opt.add_item(t)
	tod_opt.selected = int(gs.time_of_day)
	tod_opt.item_selected.connect(func(i): gs.set_option_time_of_day(i))
	form.add_child(tod_opt)
	form.add_child(_mk_label(""))

	form.add_child(_mk_label("Weather:"))
	var w_opt := OptionButton.new()
	w_opt.custom_minimum_size = Vector2(220, 40)
	for w in ["Clear", "Overcast", "Light Rain"]:
		w_opt.add_item(w)
	w_opt.selected = int(gs.weather_mode)
	w_opt.item_selected.connect(func(i): gs.set_option_weather_mode(i))
	form.add_child(w_opt)
	form.add_child(_mk_label(""))


func _mk_label(txt: String) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 18)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _on_generate_pressed() -> void:
	var themes := ["random", "office_courtyard", "city_alley", "restaurant_exterior", "backyard"]
	var scales := [1.5, 2.0, 2.6]
	var pools := ["auto", "inground", "aboveground", "jacuzzi", "both", "none"]
	var densities := [0.6, 1.0, 1.45]
	var dirts := [0.6, 1.0, 1.45]
	var times := [-1.0, 0.0, 900.0, 1500.0, 2100.0]

	var seed_txt := _seed_edit.text.strip_edges()
	var seed_val := seed_txt.to_int() if seed_txt.is_valid_int() and seed_txt.to_int() > 0 else randi_range(100000, 999999)
	_seed_edit.text = str(seed_val)
	var gs = get_node("/root/GameState")
	if _bot_chk and _bot_chk.button_pressed and _bot_profile_opt:
		var profs: Array[BotProfile] = gs.get_bot_profiles()
		var pi := _bot_profile_opt.selected
		if pi >= 0 and pi < profs.size():
			gs.set_bot_profile(profs[pi].id, true)
	gs.start_procedural_level(
		themes[_theme_opt.selected],
		densities[_density_opt.selected],
		dirts[_dirt_opt.selected],
		times[_time_opt.selected],
		seed_val,
		scales[_size_opt.selected],
		pools[_pool_opt.selected],
		_free_play_chk.button_pressed if _free_play_chk else false,
		_bot_chk.button_pressed if _bot_chk else false
	)


func _refresh_stats() -> void:
	if _money_label and has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		_money_label.text = "$%d   •   %d Jobs" % [gs.money, gs.jobs_completed]
