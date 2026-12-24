class_name PauseMenu
extends CanvasLayer

## In-game Pause Menu (Resume, Restart, Live Options, Cash Out, Main Menu, Quit)
## and End-of-Job Results Overlay (Stars, Time, Money, Score).

signal cash_out_requested

var _pause_panel: Control
var _options_box: Control
var _bot_box: Control
var _bot_prio_list: VBoxContainer
var _bot_desc_lbl: Label
var _bot_pin_opt: OptionButton
var _freeplay_box: Control
var _freeplay_btn: Button
var _main_box: Control
var _results_panel: Control
var _results_body: Label
var _results_title: Label
var _cash_out_btn: Button
var _is_paused: bool = false
var _results_shown: bool = false
var _hud: Node


func set_hud(hud_node: Node) -> void:
	_hud = hud_node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 20
	_build_ui()


func _unhandled_input(event: InputEvent) -> void:
	if _results_shown:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		toggle_pause()
		get_viewport().set_input_as_handled()


func toggle_pause() -> void:
	if _results_shown:
		return
	set_paused(not _is_paused)


func set_paused(paused: bool, can_cash_out: bool = false) -> void:
	_is_paused = paused
	get_tree().paused = paused
	_pause_panel.visible = paused
	if paused:
		_main_box.visible = true
		_options_box.visible = false
		if _bot_box:
			_bot_box.visible = false
		if _freeplay_box:
			_freeplay_box.visible = false
		if _freeplay_btn and has_node("/root/GameState"):
			_freeplay_btn.visible = bool(get_node("/root/GameState").free_play)
		_cash_out_btn.visible = can_cash_out
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func show_results(title_txt: String, clean_ratio: float, elapsed_sec: float, reward: Dictionary) -> void:
	_results_shown = true
	_is_paused = true
	_pause_panel.visible = false
	_results_panel.visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var stars_count := int(reward.get("stars", 0))
	var stars_str := "★".repeat(stars_count) + "☆".repeat(3 - stars_count)
	var mins := int(elapsed_sec) / 60
	var secs := int(elapsed_sec) % 60
	var gs = get_node("/root/GameState")

	_results_title.text = "%s   %s" % [title_txt, stars_str]
	_results_body.text = (
		"Clean Progress: %.0f%%\n" % (clean_ratio * 100.0)
		+ "Time Used: %d:%02d\n" % [mins, secs]
		+ "Base Pay: $%d\n" % int(reward["base_pay"])
		+ "Completion Bonus: $%d\n" % int(reward["completion_bonus"])
		+ "Time Bonus: $%d\n\n" % int(reward["time_bonus"])
		+ "TOTAL EARNED: +$%d   (Score: %d)\n" % [int(reward["total_cash"]), int(reward["score"])]
		+ "Bankroll: $%d" % gs.money
	)


func _build_ui() -> void:
	# Pause Overlay
	_pause_panel = Control.new()
	_pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_panel.visible = false
	add_child(_pause_panel)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.05, 0.09, 0.72)
	_pause_panel.add_child(dim)

	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.offset_left = -245.0; card.offset_right = 245.0
	card.offset_top = -255.0; card.offset_bottom = 255.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.16, 0.24, 0.98)
	sb.border_color = Color(0.24, 0.68, 0.94, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 24; sb.content_margin_right = 24
	sb.content_margin_top = 20; sb.content_margin_bottom = 20
	card.add_theme_stylebox_override("panel", sb)
	_pause_panel.add_child(card)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 12)
	card.add_child(stack)

	var heading := Label.new()
	heading.text = "PAUSED"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 28)
	heading.add_theme_color_override("font_color", Color(0.28, 0.78, 0.98))
	stack.add_child(heading)

	# Main pause buttons
	_main_box = VBoxContainer.new()
	_main_box.add_theme_constant_override("separation", 10)
	stack.add_child(_main_box)

	var gs = get_node("/root/GameState")
	_add_btn(_main_box, "Resume", func(): set_paused(false))
	_freeplay_btn = _add_btn(_main_box, "Free Play Controls", func():
		_main_box.visible = false
		_freeplay_box.visible = true
	)
	_freeplay_btn.modulate = Color(0.55, 0.94, 0.80)
	_freeplay_btn.visible = bool(gs.free_play)
	_cash_out_btn = _add_btn(_main_box, "Finish & Cash Out", func(): cash_out_requested.emit())
	_cash_out_btn.visible = false
	_add_btn(_main_box, "Options", func():
		_main_box.visible = false
		_options_box.visible = true
	)
	var bot_cfg_btn := _add_btn(_main_box, "Bot Personality & Priorities", func():
		_main_box.visible = false
		_refresh_bot_priority_ui()
		_bot_box.visible = true
	)
	bot_cfg_btn.modulate = Color(0.62, 0.88, 1.0)
	var rec_btn_ref: Array = [null]
	var rec_btn := _add_btn(_main_box, "Record Bot Demo (F9)", func():
		var player_n := get_tree().current_scene.find_child("Player", true, false) if get_tree().current_scene else null
		if player_n != null and player_n.has_method("toggle_demo_recording"):
			var active: bool = bool(player_n.call("toggle_demo_recording"))
			var cnt: int = int(player_n.call("get_demo_sample_count"))
			(rec_btn_ref[0] as Button).text = ("STOP Demo Recording (%d pts)" % cnt) if active else ("Record Bot Demo (F9) — Saved %d pts" % cnt)
	)
	rec_btn_ref[0] = rec_btn
	rec_btn.modulate = Color(1.0, 0.72, 0.58)
	_add_btn(_main_box, "Restart Job", func(): gs.restart_current_level())
	_add_btn(_main_box, "Main Menu", func(): gs.return_to_menu())
	if not OS.has_feature("web") and not OS.has_feature("ios"):
		_add_btn(_main_box, "Quit Game", func(): get_tree().quit())

	# Inline Options inside Pause Menu
	_options_box = VBoxContainer.new()
	_options_box.visible = false
	_options_box.add_theme_constant_override("separation", 10)
	stack.add_child(_options_box)

	_add_slider(_options_box, "Volume", 0.0, 1.0, gs.volume, func(v): gs.set_option_volume(v))
	_add_slider(_options_box, "Look Speed", 0.35, 2.5, gs.look_sensitivity, func(v): gs.set_option_look_sensitivity(v))
	_add_slider(_options_box, "Move Speed", 2.4, 7.2, gs.move_speed, func(v): gs.set_option_move_speed(v))
	var inv := CheckBox.new()
	inv.text = "Invert Look Y"
	inv.button_pressed = gs.invert_y
	inv.toggled.connect(func(on): gs.set_option_invert_y(on))
	_options_box.add_child(inv)
	var tgt := CheckBox.new()
	tgt.text = "Show Target % Readout (auto-off in Bot)"
	tgt.button_pressed = bool(gs.show_target_hud)
	tgt.toggled.connect(func(on): gs.set_option_show_target_hud(on))
	_options_box.add_child(tgt)

	var tod_row := HBoxContainer.new()
	tod_row.add_theme_constant_override("separation", 10)
	var tod_lbl := Label.new()
	tod_lbl.text = "Time of Day"
	tod_lbl.custom_minimum_size = Vector2(120, 0)
	tod_row.add_child(tod_lbl)
	var tod_opt := OptionButton.new()
	tod_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t in ["Morning", "Noon", "Sunset", "Night"]:
		tod_opt.add_item(t)
	tod_opt.selected = int(gs.time_of_day)
	tod_opt.item_selected.connect(func(i): gs.set_option_time_of_day(i))
	tod_row.add_child(tod_opt)
	_options_box.add_child(tod_row)

	var w_row := HBoxContainer.new()
	w_row.add_theme_constant_override("separation", 10)
	var w_lbl := Label.new()
	w_lbl.text = "Weather"
	w_lbl.custom_minimum_size = Vector2(120, 0)
	w_row.add_child(w_lbl)
	var w_opt := OptionButton.new()
	w_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for w in ["Clear", "Overcast", "Light Rain"]:
		w_opt.add_item(w)
	w_opt.selected = int(gs.weather_mode)
	w_opt.item_selected.connect(func(i): gs.set_option_weather_mode(i))
	w_row.add_child(w_opt)
	_options_box.add_child(w_row)

	_add_btn(_options_box, "Back", func():
		_options_box.visible = false
		_main_box.visible = true
	)

	# Bot Personality & Cleaning Priority Queue submenu
	_bot_box = VBoxContainer.new()
	_bot_box.visible = false
	_bot_box.add_theme_constant_override("separation", 8)
	stack.add_child(_bot_box)

	var bp_title := Label.new()
	bp_title.text = "BOT PERSONALITY & PRIORITIES"
	bp_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bp_title.add_theme_font_size_override("font_size", 16)
	bp_title.add_theme_color_override("font_color", Color(0.62, 0.88, 1.0))
	_bot_box.add_child(bp_title)

	var prof_row := HBoxContainer.new()
	_bot_box.add_child(prof_row)
	var pf_lbl := Label.new(); pf_lbl.text = "Personality:"; pf_lbl.custom_minimum_size = Vector2(105, 0)
	prof_row.add_child(pf_lbl)
	var prof_opt := OptionButton.new()
	prof_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var profs: Array[BotProfile] = gs.get_bot_profiles()
	var sel_prof := 0
	for pi in range(profs.size()):
		prof_opt.add_item(profs[pi].display_name)
		if profs[pi].id == gs.bot_profile_id:
			sel_prof = pi
	prof_opt.selected = sel_prof
	prof_opt.item_selected.connect(func(i):
		if i >= 0 and i < profs.size():
			gs.set_bot_profile(profs[i].id, true)
			_refresh_bot_priority_ui()
	)
	prof_row.add_child(prof_opt)

	_bot_desc_lbl = Label.new()
	_bot_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bot_desc_lbl.add_theme_font_size_override("font_size", 12)
	_bot_desc_lbl.add_theme_color_override("font_color", Color(0.76, 0.84, 0.94))
	_bot_box.add_child(_bot_desc_lbl)

	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 4)
	_bot_box.add_child(preset_row)
	for pk in ["props_first", "top_down", "glass_highlights", "big_first"]:
		var pb := Button.new()
		pb.text = str(gs.BOT_PRIORITY_PRESETS[pk]["label"]).split(" ")[0]
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.add_theme_font_size_override("font_size", 11)
		var pk_copy := str(pk)
		pb.pressed.connect(func():
			gs.apply_priority_preset(pk_copy)
			_refresh_bot_priority_ui()
		)
		preset_row.add_child(pb)

	var prio_scroll := ScrollContainer.new()
	prio_scroll.custom_minimum_size = Vector2(0, 156)
	_bot_box.add_child(prio_scroll)
	_bot_prio_list = VBoxContainer.new()
	_bot_prio_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bot_prio_list.add_theme_constant_override("separation", 3)
	prio_scroll.add_child(_bot_prio_list)

	var pin_row := HBoxContainer.new()
	_bot_box.add_child(pin_row)
	_bot_pin_opt = OptionButton.new()
	_bot_pin_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bot_pin_opt.add_theme_font_size_override("font_size", 12)
	pin_row.add_child(_bot_pin_opt)
	var pin_btn := Button.new()
	pin_btn.text = "Pin Next"
	pin_btn.pressed.connect(func():
		if _bot_pin_opt.selected >= 0 and _bot_pin_opt.item_count > 0:
			var t_name := _bot_pin_opt.get_item_text(_bot_pin_opt.selected)
			if t_name != "(No remaining)":
				gs.pin_bot_target(t_name)
	)
	pin_row.add_child(pin_btn)

	_add_btn(_bot_box, "Back", func():
		_bot_box.visible = false
		_main_box.visible = true
	)

	# Live Free Play Controls submenu (Time Limit, Reset Timer, All Max Upgrades, Bot, Vision!)
	_freeplay_box = VBoxContainer.new()
	_freeplay_box.visible = false
	_freeplay_box.add_theme_constant_override("separation", 9)
	stack.add_child(_freeplay_box)

	var fp_title := Label.new()
	fp_title.text = "FREE PLAY CONTROLS"
	fp_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fp_title.add_theme_font_size_override("font_size", 16)
	fp_title.add_theme_color_override("font_color", Color(0.55, 0.94, 0.80))
	_freeplay_box.add_child(fp_title)

	var time_row := HBoxContainer.new()
	_freeplay_box.add_child(time_row)
	var t_lbl := Label.new(); t_lbl.text = "Time Limit:"; t_lbl.custom_minimum_size = Vector2(120, 0)
	time_row.add_child(t_lbl)
	var time_opt := OptionButton.new()
	time_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var t_vals := [0.0, 300.0, 900.0, 1500.0, 2100.0]
	for tl in ["Untimed", "5:00", "15:00", "25:00", "35:00"]:
		time_opt.add_item(tl)
	time_opt.item_selected.connect(func(i):
		if _hud: _hud.call("set_time_limit_live", t_vals[i])
	)
	time_row.add_child(time_opt)

	_add_btn(_freeplay_box, "Reset Elapsed Timer", func():
		if _hud: _hud.call("reset_timer_live")
	)

	var upg_chk := CheckBox.new()
	upg_chk.text = "All Max Upgrades (incl. Scrub Mop)"
	upg_chk.button_pressed = bool(gs.free_play_max_upgrades)
	upg_chk.toggled.connect(func(on):
		gs.free_play_max_upgrades = on
		gs.upgrades_changed.emit()
		if _hud: _hud.call("refresh_tool_bar")
	)
	_freeplay_box.add_child(upg_chk)

	var bot_chk := CheckBox.new()
	bot_chk.text = "Auto-Clean Bot Active (T)"
	bot_chk.button_pressed = bool(gs.bot_active)
	bot_chk.toggled.connect(func(on):
		gs.bot_active = on
		if _hud: _hud.call("_update_bot_button")
	)
	_freeplay_box.add_child(bot_chk)

	var bspd_row := HBoxContainer.new()
	_freeplay_box.add_child(bspd_row)
	var bs_lbl := Label.new(); bs_lbl.text = "Bot Speed:"; bs_lbl.custom_minimum_size = Vector2(120, 0)
	bspd_row.add_child(bs_lbl)
	var bspd_opt := OptionButton.new()
	bspd_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bs_vals := [1.0, 1.5, 2.2]
	for bl in ["1.0x Normal", "1.5x Fast", "2.2x Turbo"]:
		bspd_opt.add_item(bl)
	bspd_opt.selected = 0
	bspd_opt.item_selected.connect(func(i): gs.bot_speed = bs_vals[i])
	bspd_row.add_child(bspd_opt)

	var vis_row := HBoxContainer.new()
	_freeplay_box.add_child(vis_row)
	var v_lbl := Label.new(); v_lbl.text = "Clean-o-Vision:"; v_lbl.custom_minimum_size = Vector2(120, 0)
	vis_row.add_child(v_lbl)
	var vis_opt := OptionButton.new()
	vis_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for vl in ["Off", "Thermal", "Wireframe"]:
		vis_opt.add_item(vl)
	vis_opt.item_selected.connect(func(i):
		if _hud: _hud.call("set_vision_mode", i)
	)
	vis_row.add_child(vis_opt)

	var pal_row := HBoxContainer.new()
	_freeplay_box.add_child(pal_row)
	var p_lbl := Label.new(); p_lbl.text = "Vision Color:"; p_lbl.custom_minimum_size = Vector2(120, 0)
	pal_row.add_child(p_lbl)
	var pal_opt := OptionButton.new()
	pal_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for p in gs.VISION_PALETTES:
		pal_opt.add_item(str(p["name"]))
	pal_opt.selected = int(gs.vision_palette)
	pal_opt.item_selected.connect(func(i):
		gs.set_option_vision_palette(i)
		if _hud: _hud.call("set_vision_mode", int(_hud.call("get_vision_mode")))
	)
	pal_row.add_child(pal_opt)

	_add_btn(_freeplay_box, "Back", func():
		_freeplay_box.visible = false
		_main_box.visible = true
	)

	# Results Overlay
	_results_panel = Control.new()
	_results_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_results_panel.visible = false
	add_child(_results_panel)

	var rdim := ColorRect.new()
	rdim.set_anchors_preset(Control.PRESET_FULL_RECT)
	rdim.color = Color(0.03, 0.05, 0.09, 0.78)
	_results_panel.add_child(rdim)

	var rcard := PanelContainer.new()
	rcard.set_anchors_preset(Control.PRESET_CENTER)
	rcard.offset_left = -250.0; rcard.offset_right = 250.0
	rcard.offset_top = -220.0; rcard.offset_bottom = 220.0
	rcard.add_theme_stylebox_override("panel", sb)
	_results_panel.add_child(rcard)

	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 14)
	rcard.add_child(rbox)

	_results_title = Label.new()
	_results_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_title.add_theme_font_size_override("font_size", 26)
	_results_title.add_theme_color_override("font_color", Color(0.98, 0.84, 0.30))
	rbox.add_child(_results_title)

	_results_body = Label.new()
	_results_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_body.add_theme_font_size_override("font_size", 18)
	rbox.add_child(_results_body)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	rbox.add_child(btn_row)

	var retry := Button.new()
	retry.text = "Play Again"
	retry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	retry.custom_minimum_size = Vector2(0, 48)
	retry.pressed.connect(func(): gs.restart_current_level())
	btn_row.add_child(retry)

	var menu := Button.new()
	menu.text = "Main Menu"
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu.custom_minimum_size = Vector2(0, 48)
	menu.pressed.connect(func(): gs.return_to_menu())
	btn_row.add_child(menu)


func _refresh_bot_priority_ui() -> void:
	if _bot_prio_list == null or not has_node("/root/GameState"):
		return
	var gs = get_node("/root/GameState")
	var prof: BotProfile = gs.get_active_bot_profile()
	if _bot_desc_lbl:
		_bot_desc_lbl.text = prof.description
	for ch in _bot_prio_list.get_children():
		ch.queue_free()
	var n: int = gs.bot_priority_order.size()
	for idx in range(n):
		var cat: String = str(gs.bot_priority_order[idx])
		var skipped: bool = gs.bot_skipped_categories.has(cat)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var lbl := Label.new()
		lbl.text = "%d. %s" % [idx + 1, cat.capitalize()]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 13)
		if skipped:
			lbl.modulate = Color(0.6, 0.6, 0.65, 0.7)
		row.add_child(lbl)
		var idx_copy := idx
		var up_b := Button.new(); up_b.text = "▲"; up_b.disabled = (idx == 0)
		up_b.pressed.connect(func(): gs.move_priority_category(idx_copy, -1); _refresh_bot_priority_ui())
		row.add_child(up_b)
		var dn_b := Button.new(); dn_b.text = "▼"; dn_b.disabled = (idx == n - 1)
		dn_b.pressed.connect(func(): gs.move_priority_category(idx_copy, 1); _refresh_bot_priority_ui())
		row.add_child(dn_b)
		var sk_b := CheckBox.new(); sk_b.text = "Skip"; sk_b.button_pressed = skipped
		var cat_copy := cat
		sk_b.toggled.connect(func(_on): gs.toggle_skip_category(cat_copy); _refresh_bot_priority_ui())
		row.add_child(sk_b)
		_bot_prio_list.add_child(row)
	if _bot_pin_opt != null:
		_bot_pin_opt.clear()
		var seen := {}
		for node in get_tree().get_nodes_in_group("cleanable"):
			if node is CleanableSurface:
				var s := node as CleanableSurface
				if not s.is_completed and s.bot_role != CleanableSurface.BotRole.DECOR_ONLY and not seen.has(s.surface_title):
					seen[s.surface_title] = true
					_bot_pin_opt.add_item(s.surface_title)
		if _bot_pin_opt.item_count == 0:
			_bot_pin_opt.add_item("(No remaining)")


func _add_btn(parent: Control, label: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(0, 44)
	b.add_theme_font_size_override("font_size", 17)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _add_slider(parent: Control, label_txt: String, lo: float, hi: float, cur: float, cb: Callable) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_txt
	lbl.custom_minimum_size = Vector2(120, 0)
	row.add_child(lbl)
	var sl := HSlider.new()
	sl.min_value = lo; sl.max_value = hi; sl.step = 0.05
	sl.value = cur
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.value_changed.connect(cb)
	row.add_child(sl)
