extends Node2D

## Cavejacked playable harness (Godot 4.8)
## - Hold Left-Click with Iron Pickaxe selected to mine (with break time & line of sight)
## - Smooth continuous movement (tiles/machines are gridded; entities are continuous)
## - 10-slot hotbar (scroll wheel + 1-0) + E inventory (10x4 main + 10x1 hotbar + crafting)

const TILE_PX := 16
const VIEW_RADIUS_TILES := 18
const PLAYER_RADIUS := 4.5
const MOVE_MAX_SPEED := 116.0
const MOVE_ACCEL := 980.0
const MOVE_FRICTION := 1120.0
const DODGE_SPEED := 275.0
const DODGE_DURATION := 0.18
const DODGE_BASE_COOLDOWN := 0.72
const MINE_REACH_SQ := 9 # 3 tiles

const SHORT_NAMES := {
	"iron_pickaxe": "IronP",
	"stone": "Stn",
	"iron_ore": "Iron",
	"iron_plate": "Plt",
	"coal": "Coal",
	"cave_marker": "Mark",
	"compass": "Cmp",
	"belt_t1": "Belt"
}

var world_sim: WorldSim
var lighting_sim: LightingSim
var factory_sim: FactorySim
var progression_sim: ProgressionSim

var player_world_pos: Vector2 = Vector2.ZERO
var player_velocity: Vector2 = Vector2.ZERO
var player_tile: Vector2i = Vector2i.ZERO
var player_facing: Vector2i = Vector2i.RIGHT
var pvp_enabled: bool = false
var markers: Array[Vector2i] = []
var selected_hotbar: int = 0

var dodge_timer: float = 0.0
var dodge_cooldown: float = 0.0
var dodge_dir: Vector2 = Vector2.RIGHT
var invincible_timer: float = 0.0

# Hold-to-mine state
var mining_target_tile: Vector2i = Vector2i(-999, -999)
var mining_progress: float = 0.0
var mining_required_time: float = 0.0

var boss_triggered: bool = false
var boss_intro_timer: float = 0.0
var boss_defeated: bool = false
var camera_base_zoom := Vector2(2.5, 2.5)
var camera_intro_zoom := Vector2(1.75, 1.75)

var hud_label: Label
var compass_arrow: Line2D
var camera: Camera2D

# UI Panels
var inv_panel: PanelContainer
var inv_grid: GridContainer
var inv_hotbar_grid: GridContainer
var inv_craft_box: VBoxContainer
var inv_slot_buttons: Array[Button] = []
var inv_hb_buttons: Array[Button] = []

var station_panel: PanelContainer
var station_info: Label
var station_tile: Vector2i = Vector2i(-1, -1)

var tech_panel: PanelContainer
var tech_info: Label
var tech_btn: Button

var skill_panel: PanelContainer
var skill_info: Label
var skill_btn: Button

var hotbar_buttons: Array[Button] = []

func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.08, 0.09, 0.12, 1.0))

	world_sim = WorldSim.new()
	world_sim.configure_world(1337, Vector2i(8, 8))
	lighting_sim = LightingSim.new()
	factory_sim = FactorySim.new()
	progression_sim = ProgressionSim.new()

	player_world_pos = Vector2.ZERO
	player_tile = Vector2i.ZERO
	lighting_sim.set_light(world_sim, Vector2i.ZERO, 9)

	camera = Camera2D.new()
	camera.enabled = true
	camera.zoom = camera_base_zoom
	add_child(camera)

	var canvas := CanvasLayer.new()
	add_child(canvas)

	hud_label = Label.new()
	hud_label.position = Vector2(12, 10)
	hud_label.add_theme_font_size_override("font_size", 13)
	canvas.add_child(hud_label)

	compass_arrow = Line2D.new()
	compass_arrow.width = 2.5
	compass_arrow.default_color = Color(0.95, 0.35, 0.35)
	compass_arrow.points = PackedVector2Array([Vector2.ZERO, Vector2(18, 0)])
	compass_arrow.position = Vector2(920, 46)
	canvas.add_child(compass_arrow)

	_build_hotbar(canvas)
	_build_inventory_and_crafting_gui(canvas)
	_build_station_gui(canvas)
	_build_tech_gui(canvas)
	_build_skill_gui(canvas)
	_refresh_all_ui()

func _get_held_pickaxe_speed() -> float:
	var slot: Variant = progression_sim.get_hotbar_slot(selected_hotbar)
	if slot == null:
		return 0.0
	var item_id: String = str(slot.get("item_id", ""))
	var def: Dictionary = ContentRegistry.items.get(item_id, {})
	if str(def.get("tool_type", "")) == "pickaxe":
		return float(def.get("mining_speed", 1.0))
	return 0.0

func _is_ui_blocking_mouse() -> bool:
	return inv_panel.visible or station_panel.visible or tech_panel.visible or skill_panel.visible

func _build_hotbar(canvas: CanvasLayer) -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	panel.position = Vector2(-290, -58)
	canvas.add_child(panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 3)
	panel.add_child(hbox)

	hotbar_buttons.clear()
	for i in range(ProgressionSim.HOTBAR_WIDTH):
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(54, 44)
		var idx := i
		btn.pressed.connect(func() -> void:
			selected_hotbar = idx
			_refresh_hotbar()
		)
		hbox.add_child(btn)
		hotbar_buttons.append(btn)

func _build_inventory_and_crafting_gui(canvas: CanvasLayer) -> void:
	inv_panel = PanelContainer.new()
	inv_panel.visible = false
	inv_panel.set_anchors_preset(Control.PRESET_CENTER)
	inv_panel.position = Vector2(-390, -195)
	canvas.add_child(inv_panel)

	var root_hbox := HBoxContainer.new()
	root_hbox.add_theme_constant_override("separation", 14)
	inv_panel.add_child(root_hbox)

	var left_vbox := VBoxContainer.new()
	root_hbox.add_child(left_vbox)

	var inv_title := Label.new()
	inv_title.text = "INVENTORY (10x4 + 10x1 Hotbar)"
	left_vbox.add_child(inv_title)

	inv_grid = GridContainer.new()
	inv_grid.columns = ProgressionSim.HOTBAR_WIDTH
	inv_grid.add_theme_constant_override("h_separation", 2)
	inv_grid.add_theme_constant_override("v_separation", 2)
	left_vbox.add_child(inv_grid)

	inv_slot_buttons.clear()
	for i in range(ProgressionSim.MAIN_ROWS * ProgressionSim.HOTBAR_WIDTH):
		var b := Button.new()
		b.custom_minimum_size = Vector2(46, 40)
		inv_grid.add_child(b)
		inv_slot_buttons.append(b)

	var sep := HSeparator.new()
	left_vbox.add_child(sep)

	inv_hotbar_grid = GridContainer.new()
	inv_hotbar_grid.columns = ProgressionSim.HOTBAR_WIDTH
	inv_hotbar_grid.add_theme_constant_override("h_separation", 2)
	left_vbox.add_child(inv_hotbar_grid)

	inv_hb_buttons.clear()
	for i in range(ProgressionSim.HOTBAR_WIDTH):
		var b := Button.new()
		b.custom_minimum_size = Vector2(46, 40)
		var slot_idx := i
		b.pressed.connect(func() -> void:
			selected_hotbar = slot_idx
			_refresh_hotbar()
		)
		inv_hotbar_grid.add_child(b)
		inv_hb_buttons.append(b)

	var right_vbox := VBoxContainer.new()
	root_hbox.add_child(right_vbox)

	var craft_title := Label.new()
	craft_title.text = "CRAFTING"
	right_vbox.add_child(craft_title)

	inv_craft_box = VBoxContainer.new()
	right_vbox.add_child(inv_craft_box)

	var pvp_btn := Button.new()
	pvp_btn.text = "Toggle PvP"
	pvp_btn.pressed.connect(func() -> void:
		pvp_enabled = not pvp_enabled
		EventBus.pvp_toggled.emit(pvp_enabled)
		_refresh_hud()
	)
	right_vbox.add_child(pvp_btn)

	var close_btn := Button.new()
	close_btn.text = "Close (E)"
	close_btn.pressed.connect(func() -> void: inv_panel.visible = false)
	right_vbox.add_child(close_btn)

func _build_station_gui(canvas: CanvasLayer) -> void:
	station_panel = PanelContainer.new()
	station_panel.visible = false
	station_panel.position = Vector2(650, 96)
	station_panel.custom_minimum_size = Vector2(270, 160)
	canvas.add_child(station_panel)

	var vbox := VBoxContainer.new()
	station_panel.add_child(vbox)

	var title := Label.new()
	title.text = "MACHINE STATION"
	vbox.add_child(title)

	station_info = Label.new()
	vbox.add_child(station_info)

	var feed_btn := Button.new()
	feed_btn.text = "Feed Iron Ore + Coal"
	feed_btn.pressed.connect(func() -> void:
		if station_tile != Vector2i(-1, -1):
			factory_sim.feed_machine_from_inventory(world_sim, station_tile, "iron_ore", progression_sim)
			factory_sim.feed_machine_from_inventory(world_sim, station_tile, "coal", progression_sim)
			_refresh_all_ui()
	)
	vbox.add_child(feed_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(func() -> void: station_panel.visible = false)
	vbox.add_child(close_btn)

func _build_tech_gui(canvas: CanvasLayer) -> void:
	tech_panel = PanelContainer.new()
	tech_panel.visible = false
	tech_panel.position = Vector2(24, 96)
	tech_panel.custom_minimum_size = Vector2(260, 130)
	canvas.add_child(tech_panel)

	var vbox := VBoxContainer.new()
	tech_panel.add_child(vbox)
	tech_info = Label.new()
	vbox.add_child(tech_info)
	tech_btn = Button.new()
	tech_btn.text = "Unlock Basic Conveyors"
	tech_btn.pressed.connect(func() -> void:
		progression_sim.unlock_tech("basic_conveyors")
		_refresh_all_ui()
	)
	vbox.add_child(tech_btn)

func _build_skill_gui(canvas: CanvasLayer) -> void:
	skill_panel = PanelContainer.new()
	skill_panel.visible = false
	skill_panel.position = Vector2(24, 96)
	skill_panel.custom_minimum_size = Vector2(260, 130)
	canvas.add_child(skill_panel)

	var vbox := VBoxContainer.new()
	skill_panel.add_child(vbox)
	skill_info = Label.new()
	vbox.add_child(skill_info)
	skill_btn = Button.new()
	skill_btn.text = "Upgrade Dodge Roll (+1)"
	skill_btn.pressed.connect(func() -> void:
		progression_sim.upgrade_skill("dodge_roll")
		_refresh_all_ui()
	)
	vbox.add_child(skill_btn)

func _refresh_all_ui() -> void:
	_refresh_hotbar()
	_refresh_inventory_gui()
	_refresh_station_gui()
	_refresh_tech_skill_gui()
	_refresh_hud()

func _refresh_hotbar() -> void:
	for i in range(ProgressionSim.HOTBAR_WIDTH):
		var s: Variant = progression_sim.get_hotbar_slot(i)
		var prefix := ">" if i == selected_hotbar else ""
		if s == null:
			hotbar_buttons[i].text = "%s%d\n-" % [prefix, (i + 1) % 10]
		else:
			var id_str: String = str(s["item_id"])
			var short_n: String = str(SHORT_NAMES.get(id_str, id_str.left(4)))
			hotbar_buttons[i].text = "%s%d:%s\n%d" % [prefix, (i + 1) % 10, short_n, int(s["count"])]

func _refresh_inventory_gui() -> void:
	if not inv_panel.visible:
		return
	var main_count := ProgressionSim.MAIN_ROWS * ProgressionSim.HOTBAR_WIDTH
	for i in range(main_count):
		var s: Variant = progression_sim.slots[i]
		if s == null:
			inv_slot_buttons[i].text = "-"
		else:
			var id_str: String = str(s["item_id"])
			var short_n: String = str(SHORT_NAMES.get(id_str, id_str.left(4)))
			inv_slot_buttons[i].text = "%s\n%d" % [short_n, int(s["count"])]

	var hb_start := main_count
	for i in range(ProgressionSim.HOTBAR_WIDTH):
		var s: Variant = progression_sim.slots[hb_start + i]
		if s == null:
			inv_hb_buttons[i].text = "-"
		else:
			var id_str: String = str(s["item_id"])
			var short_n: String = str(SHORT_NAMES.get(id_str, id_str.left(4)))
			inv_hb_buttons[i].text = "%s\n%d" % [short_n, int(s["count"])]

	for child in inv_craft_box.get_children():
		child.queue_free()
	var recipes := factory_sim.get_recipes_for_station("inventory")
	for r in recipes:
		var btn := Button.new()
		var out_arr: Array = r.get("outputs", [])
		var out_label := str(out_arr[0].get("item", "item")) if not out_arr.is_empty() else "item"
		var out_cnt := int(out_arr[0].get("count", 1)) if not out_arr.is_empty() else 1
		btn.text = "Craft %dx %s" % [out_cnt, out_label]
		btn.disabled = not factory_sim.can_craft_recipe(r, progression_sim.to_count_dict())
		var rec_copy: Dictionary = r
		btn.pressed.connect(func() -> void:
			_craft_from_inventory(rec_copy)
		)
		inv_craft_box.add_child(btn)

func _craft_from_inventory(recipe: Dictionary) -> void:
	for inp in recipe.get("inputs", []):
		if not progression_sim.remove_item(str(inp.get("item", "")), int(inp.get("count", 1))):
			return
	for outp in recipe.get("outputs", []):
		progression_sim.add_item(str(outp.get("item", "")), int(outp.get("count", 1)))
	_refresh_all_ui()

func _refresh_station_gui() -> void:
	if not station_panel.visible or station_tile == Vector2i(-1, -1):
		return
	var m := factory_sim.get_machine_at(world_sim, station_tile)
	if m.is_empty():
		station_panel.visible = false
		return
	station_info.text = "Type: %s\nIn: %s\nOut: %s\nProgress: %.1fs" % [
		str(m["def_id"]), str(m["inv_in"]), str(m["inv_out"]), float(m["progress"])
	]

func _refresh_tech_skill_gui() -> void:
	if tech_panel.visible:
		var unlocked := progression_sim.unlocked_techs.has("basic_conveyors")
		tech_info.text = "Basic Conveyors: %s\nCost: 10 Iron Plate" % ("UNLOCKED" if unlocked else "LOCKED")
		tech_btn.disabled = not progression_sim.can_unlock_tech("basic_conveyors")
	if skill_panel.visible:
		var rank := int(progression_sim.skill_ranks.get("dodge_roll", 0))
		skill_info.text = "SP: %d | Dodge Roll: %d/5" % [progression_sim.skill_points, rank]
		skill_btn.disabled = (rank >= 5 or progression_sim.skill_points < 1)

func _refresh_hud() -> void:
	if hud_label == null:
		return
	var boss_delta := ToroidalMath.shortest_delta_vec2i(player_tile, world_sim.starter_boss_tile, world_sim.world_tiles)
	var compass_dir := Vector2(boss_delta).normalized() if boss_delta != Vector2i.ZERO else Vector2.ZERO
	compass_arrow.rotation = compass_dir.angle()

	hud_label.text = (
		"Tile: (%d, %d)  |  Machines: %d  |  Power: %.0f%%  |  PvP: %s\n" % [
			player_tile.x, player_tile.y, factory_sim.machines.size(), factory_sim.power_ratio * 100.0,
			"ON" if pvp_enabled else "OFF"
		]
		+ "Compass -> Boss: (%+d, %+d)  |  SP: %d\n" % [boss_delta.x, boss_delta.y, progression_sim.skill_points]
		+ "WASD Move | Wheel/1-0 Hotbar | Hold LMB (Pickaxe) Mine | E Inv+Craft | Space Dodge | T/K Trees"
	)

func _process(delta: float) -> void:
	if dodge_cooldown > 0.0:
		dodge_cooldown = max(0.0, dodge_cooldown - delta)
	if invincible_timer > 0.0:
		invincible_timer = max(0.0, invincible_timer - delta)

	if boss_intro_timer > 0.0:
		boss_intro_timer = max(0.0, boss_intro_timer - delta)
		var boss_delta := ToroidalMath.shortest_delta_vec2i(player_tile, world_sim.starter_boss_tile, world_sim.world_tiles)
		var target_pos := player_world_pos + Vector2(boss_delta.x * TILE_PX, boss_delta.y * TILE_PX) * 0.55
		camera.position = camera.position.lerp(target_pos, clampf(delta * 4.0, 0.0, 1.0))
		camera.zoom = camera.zoom.lerp(camera_intro_zoom, clampf(delta * 4.0, 0.0, 1.0))
		if boss_intro_timer <= 0.0:
			EventBus.boss_intro_finished.emit("slag_warden")
	else:
		_handle_continuous_movement(delta)
		camera.position = player_world_pos
		camera.zoom = camera.zoom.lerp(camera_base_zoom, clampf(delta * 6.0, 0.0, 1.0))

	player_tile = world_sim.wrap_tile(Vector2i(
		int(floor((player_world_pos.x + TILE_PX * 0.5) / TILE_PX)),
		int(floor((player_world_pos.y + TILE_PX * 0.5) / TILE_PX))
	))

	_handle_hold_to_mine(delta)

	if not boss_triggered and not boss_defeated:
		var dist_sq := ToroidalMath.toroidal_distance_sq(player_tile, world_sim.starter_boss_tile, world_sim.world_tiles)
		if dist_sq <= 36:
			boss_triggered = true
			boss_intro_timer = 2.2
			EventBus.boss_intro_started.emit("slag_warden", world_sim.starter_boss_tile)

	factory_sim.tick(delta, world_sim, progression_sim)
	_refresh_hotbar()
	_refresh_station_gui()
	_refresh_hud()
	queue_redraw()

func _handle_hold_to_mine(delta: float) -> void:
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or _is_ui_blocking_mouse():
		_reset_mining()
		return

	var tool_speed: float = _get_held_pickaxe_speed()
	if tool_speed <= 0.0:
		_reset_mining()
		return

	var world_click: Vector2 = get_global_mouse_position()
	var target_tile := world_sim.wrap_tile(Vector2i(
		int(floor((world_click.x + TILE_PX * 0.5) / TILE_PX)),
		int(floor((world_click.y + TILE_PX * 0.5) / TILE_PX))
	))

	var dist_sq: int = ToroidalMath.toroidal_distance_sq(player_tile, target_tile, world_sim.world_tiles)
	if dist_sq > MINE_REACH_SQ or world_sim.get_terrain_at(target_tile) != CaveChunk.TILE_SOLID:
		_reset_mining()
		return

	if not world_sim.has_line_of_sight(player_world_pos, target_tile, float(TILE_PX)):
		_reset_mining()
		return

	if target_tile != mining_target_tile:
		mining_target_tile = target_tile
		mining_progress = 0.0
		mining_required_time = world_sim.get_tile_break_time(target_tile, tool_speed)

	mining_progress += delta
	if mining_progress >= mining_required_time:
		var result: Dictionary = world_sim.dig_tile(target_tile)
		if int(result.get("stone_amount", 0)) > 0:
			progression_sim.add_item("stone", int(result["stone_amount"]))
		if int(result["ore_amount"]) > 0 and str(result["ore_id"]) != "":
			progression_sim.add_item(str(result["ore_id"]), int(result["ore_amount"]))
		_reset_mining()
		_refresh_all_ui()

func _reset_mining() -> void:
	mining_target_tile = Vector2i(-999, -999)
	mining_progress = 0.0
	mining_required_time = 0.0

func _handle_continuous_movement(delta: float) -> void:
	if dodge_timer > 0.0:
		dodge_timer = max(0.0, dodge_timer - delta)
		var dodge_rank: int = int(progression_sim.skill_ranks.get("dodge_roll", 0))
		player_velocity = dodge_dir * (DODGE_SPEED * (1.0 + float(dodge_rank) * 0.1))
	else:
		var input_vec := Vector2.ZERO
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): input_vec.y -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): input_vec.y += 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): input_vec.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): input_vec.x += 1.0
		if input_vec.length_squared() > 0.0:
			input_vec = input_vec.normalized()
			player_facing = Vector2i(int(round(input_vec.x)), int(round(input_vec.y)))
			player_velocity = player_velocity.move_toward(input_vec * MOVE_MAX_SPEED, MOVE_ACCEL * delta)
		else:
			player_velocity = player_velocity.move_toward(Vector2.ZERO, MOVE_FRICTION * delta)

	var world_px := Vector2(world_sim.world_tiles.x * TILE_PX, world_sim.world_tiles.y * TILE_PX)
	var step_x := Vector2(player_world_pos.x + player_velocity.x * delta, player_world_pos.y)
	if not _collides_solid_circle(step_x, PLAYER_RADIUS):
		player_world_pos.x = fposmod(step_x.x, world_px.x)
	else:
		player_velocity.x = 0.0

	var step_y := Vector2(player_world_pos.x, player_world_pos.y + player_velocity.y * delta)
	if not _collides_solid_circle(step_y, PLAYER_RADIUS):
		player_world_pos.y = fposmod(step_y.y, world_px.y)
	else:
		player_velocity.y = 0.0

func _collides_solid_circle(pos: Vector2, radius: float) -> bool:
	var min_tx := int(floor((pos.x - radius + TILE_PX * 0.5) / TILE_PX))
	var max_tx := int(floor((pos.x + radius + TILE_PX * 0.5) / TILE_PX))
	var min_ty := int(floor((pos.y - radius + TILE_PX * 0.5) / TILE_PX))
	var max_ty := int(floor((pos.y + radius + TILE_PX * 0.5) / TILE_PX))
	for ty in range(min_ty, max_ty + 1):
		for tx in range(min_tx, max_tx + 1):
			if world_sim.get_terrain_at(Vector2i(tx, ty)) == CaveChunk.TILE_SOLID:
				return true
	return false

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			selected_hotbar = posmod(selected_hotbar - 1, ProgressionSim.HOTBAR_WIDTH)
			_reset_mining()
			_refresh_hotbar()
			return
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			selected_hotbar = posmod(selected_hotbar + 1, ProgressionSim.HOTBAR_WIDTH)
			_reset_mining()
			_refresh_hotbar()
			return

		var world_click: Vector2 = get_global_mouse_position()
		var target_tile := world_sim.wrap_tile(Vector2i(
			int(floor((world_click.x + TILE_PX * 0.5) / TILE_PX)),
			int(floor((world_click.y + TILE_PX * 0.5) / TILE_PX))
		))

		if event.button_index == MOUSE_BUTTON_RIGHT:
			if factory_sim.machine_by_tile.has(target_tile):
				station_tile = target_tile
				station_panel.visible = true
				_refresh_station_gui()
			return

		if event.button_index == MOUSE_BUTTON_LEFT and not _is_ui_blocking_mouse():
			var slot: Variant = progression_sim.get_hotbar_slot(selected_hotbar)
			var held_id: String = str(slot["item_id"]) if slot != null else ""
			if held_id == "belt_t1":
				if progression_sim.remove_item("belt_t1", 1):
					factory_sim.place_machine(world_sim, "belt_t1", target_tile, player_facing)
				_refresh_all_ui()
				return

	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				if dodge_cooldown <= 0.0 and boss_intro_timer <= 0.0:
					var dodge_rank: int = int(progression_sim.skill_ranks.get("dodge_roll", 0))
					dodge_dir = Vector2(player_facing).normalized() if player_facing != Vector2i.ZERO else Vector2.RIGHT
					dodge_timer = DODGE_DURATION
					invincible_timer = DODGE_DURATION + float(dodge_rank) * 0.04
					dodge_cooldown = max(0.25, DODGE_BASE_COOLDOWN - float(dodge_rank) * 0.08)
			KEY_1: selected_hotbar = 0; _reset_mining(); _refresh_hotbar()
			KEY_2: selected_hotbar = 1; _reset_mining(); _refresh_hotbar()
			KEY_3: selected_hotbar = 2; _reset_mining(); _refresh_hotbar()
			KEY_4: selected_hotbar = 3; _reset_mining(); _refresh_hotbar()
			KEY_5: selected_hotbar = 4; _reset_mining(); _refresh_hotbar()
			KEY_6: selected_hotbar = 5; _reset_mining(); _refresh_hotbar()
			KEY_7: selected_hotbar = 6; _reset_mining(); _refresh_hotbar()
			KEY_8: selected_hotbar = 7; _reset_mining(); _refresh_hotbar()
			KEY_9: selected_hotbar = 8; _reset_mining(); _refresh_hotbar()
			KEY_0: selected_hotbar = 9; _reset_mining(); _refresh_hotbar()
			KEY_E:
				inv_panel.visible = not inv_panel.visible
				_refresh_inventory_gui()
			KEY_R:
				player_facing = Vector2i(-player_facing.y, player_facing.x)
			KEY_X:
				factory_sim.remove_machine_at(world_sim, player_tile)
			KEY_M:
				if progression_sim.remove_item("cave_marker", 1):
					markers.append(player_tile)
					_refresh_all_ui()
			KEY_T:
				tech_panel.visible = not tech_panel.visible
				skill_panel.visible = false
				_refresh_tech_skill_gui()
			KEY_K:
				skill_panel.visible = not skill_panel.visible
				tech_panel.visible = false
				_refresh_tech_skill_gui()

func _draw() -> void:
	var base_tile_x := int(floor((player_world_pos.x + TILE_PX * 0.5) / TILE_PX))
	var base_tile_y := int(floor((player_world_pos.y + TILE_PX * 0.5) / TILE_PX))

	for dy in range(-VIEW_RADIUS_TILES, VIEW_RADIUS_TILES + 1):
		for dx in range(-VIEW_RADIUS_TILES, VIEW_RADIUS_TILES + 1):
			var raw_tile := Vector2i(base_tile_x + dx, base_tile_y + dy)
			var wrapped := world_sim.wrap_tile(raw_tile)
			var chunk := world_sim.get_or_generate_chunk(world_sim.tile_to_chunk(wrapped))
			var loc := world_sim.tile_to_local(wrapped)
			var idx := chunk.index_of(loc.x, loc.y)
			var terrain: String = chunk.terrain[idx]
			var ore_id: String = chunk.ore_ids[idx]

			var tile_center := Vector2(float(raw_tile.x * TILE_PX), float(raw_tile.y * TILE_PX))
			var rect := Rect2(tile_center - Vector2(TILE_PX * 0.5, TILE_PX * 0.5), Vector2(TILE_PX, TILE_PX))

			var col := Color(0.16, 0.17, 0.22) if terrain == CaveChunk.TILE_FLOOR else Color(0.32, 0.34, 0.40)
			if terrain == CaveChunk.TILE_SOLID and ore_id == "iron_ore":
				col = Color(0.60, 0.44, 0.35)
			elif terrain == CaveChunk.TILE_SOLID and ore_id == "coal":
				col = Color(0.18, 0.18, 0.20)
			if wrapped == world_sim.starter_boss_tile and not boss_defeated:
				col = Color(0.85, 0.22, 0.22)

			var dist_px: float = player_world_pos.distance_to(tile_center)
			var lantern_bright: float = clampf(1.0 - (dist_px / (TILE_PX * 11.5)), 0.22, 1.0)
			var spawn_delta := ToroidalMath.shortest_delta_vec2i(world_sim.spawn_tile, wrapped, world_sim.world_tiles)
			var spawn_bright: float = 0.78 if (abs(spawn_delta.x) <= 2 and abs(spawn_delta.y) <= 2) else 0.0
			var brightness: float = max(lantern_bright, spawn_bright)
			col = Color(col.r * brightness, col.g * brightness, col.b * brightness, 1.0)
			draw_rect(rect, col)

			if wrapped == mining_target_tile and mining_required_time > 0.0:
				var ratio := clampf(mining_progress / mining_required_time, 0.0, 1.0)
				draw_rect(rect, Color(1.0, 1.0, 1.0, 0.12 + ratio * 0.35))
				var bar_w := float(TILE_PX - 2) * ratio
				draw_rect(Rect2(rect.position + Vector2(1, TILE_PX - 3), Vector2(bar_w, 2)), Color(0.95, 0.85, 0.25))

			if factory_sim.machine_by_tile.has(wrapped):
				var m_id: int = int(factory_sim.machine_by_tile[wrapped])
				var m: Dictionary = factory_sim.machines[m_id]
				var m_col := Color(0.45, 0.72, 0.95)
				if m["def_id"] == "drill_t1":
					m_col = Color(0.95, 0.65, 0.25)
				elif m["def_id"] == "smelter_t1":
					m_col = Color(0.95, 0.42, 0.22)
				draw_rect(Rect2(rect.position + Vector2(2, 2), Vector2(TILE_PX - 4, TILE_PX - 4)), m_col)
				if str(m.get("belt_item", "")) != "":
					draw_circle(tile_center, 3.0, Color(0.95, 0.95, 0.95))

	for m_tile in markers:
		var delta := ToroidalMath.shortest_delta_vec2i(player_tile, m_tile, world_sim.world_tiles)
		if abs(delta.x) <= VIEW_RADIUS_TILES and abs(delta.y) <= VIEW_RADIUS_TILES:
			var m_pos := Vector2((base_tile_x + delta.x) * TILE_PX, (base_tile_y + delta.y) * TILE_PX)
			draw_rect(Rect2(m_pos - Vector2(3, 3), Vector2(6, 6)), Color(0.25, 0.9, 0.95))

	var p_col := Color(0.45, 0.95, 1.0) if invincible_timer > 0.0 else Color(0.95, 0.85, 0.25)
	draw_circle(player_world_pos, PLAYER_RADIUS, p_col)
