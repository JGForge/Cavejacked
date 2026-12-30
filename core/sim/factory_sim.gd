class_name FactorySim
extends RefCounted

## Deterministic factory simulation for Cavejacked.
## Uses a unified recipe schema across hand-crafting and machine stations.

var next_instance_id: int = 1
var machines: Dictionary = {} # instance_id -> Dictionary
var machine_by_tile: Dictionary = {} # Vector2i -> instance_id
var power_supply: float = 0.0
var power_demand: float = 0.0
var power_ratio: float = 1.0
var tick_accum: float = 0.0
const STEP_INTERVAL := 0.5

func place_machine(world_sim: WorldSim, def_id: String, tile_coord: Vector2i, facing: Vector2i = Vector2i.RIGHT) -> int:
	var wt: Vector2i = world_sim.wrap_tile(tile_coord)
	if machine_by_tile.has(wt):
		return -1
	var def: Dictionary = ContentRegistry.machines.get(def_id, {})
	if def.is_empty():
		return -1
	var id: int = next_instance_id
	next_instance_id += 1
	var inst := {
		"instance_id": id,
		"def_id": def_id,
		"tile": wt,
		"facing": facing,
		"inv_in": {},
		"inv_out": {},
		"belt_item": "",
		"selected_recipe": "smelt_iron_plate",
		"progress": 0.0,
		"power_demand": float(def.get("power_demand", 0.0)),
		"power_supply": float(def.get("power_supply", 0.0)),
		"category": str(def.get("category", "generic"))
	}
	machines[id] = inst
	machine_by_tile[wt] = id
	_recalc_power()
	EventBus.machine_placed.emit(id, def_id, wt)
	return id

func remove_machine_at(world_sim: WorldSim, tile_coord: Vector2i) -> bool:
	var wt: Vector2i = world_sim.wrap_tile(tile_coord)
	if not machine_by_tile.has(wt):
		return false
	var id: int = int(machine_by_tile[wt])
	machine_by_tile.erase(wt)
	machines.erase(id)
	_recalc_power()
	EventBus.machine_removed.emit(id, wt)
	return true

func get_machine_at(world_sim: WorldSim, tile_coord: Vector2i) -> Dictionary:
	var wt: Vector2i = world_sim.wrap_tile(tile_coord)
	if not machine_by_tile.has(wt):
		return {}
	return machines[int(machine_by_tile[wt])]

func get_recipes_for_station(station_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r_id in ContentRegistry.recipes.keys():
		var r: Dictionary = ContentRegistry.recipes[r_id]
		if str(r.get("station", "")) == station_id:
			out.append(r)
	return out

func can_craft_recipe(recipe: Dictionary, inv: Dictionary) -> bool:
	var inputs: Array = recipe.get("inputs", [])
	for inp in inputs:
		var item_id: String = str(inp.get("item", ""))
		var need: int = int(inp.get("count", 1))
		if int(inv.get(item_id, 0)) < need:
			return false
	return true

func craft_recipe_once(recipe: Dictionary, inv: Dictionary) -> bool:
	if not can_craft_recipe(recipe, inv):
		return false
	for inp in recipe.get("inputs", []):
		var item_id: String = str(inp.get("item", ""))
		var need: int = int(inp.get("count", 1))
		inv[item_id] = int(inv.get(item_id, 0)) - need
	for outp in recipe.get("outputs", []):
		var item_id: String = str(outp.get("item", ""))
		var amt: int = int(outp.get("count", 1))
		inv[item_id] = int(inv.get(item_id, 0)) + amt
	return true

func tick(delta: float, world_sim: WorldSim, progression_sim: ProgressionSim) -> void:
	if machines.is_empty():
		return
	var scaled_dt: float = delta * max(0.15, power_ratio)
	tick_accum += scaled_dt
	if tick_accum < STEP_INTERVAL:
		return
	tick_accum -= STEP_INTERVAL

	# 1. Drills extract ore/stone
	for id in machines.keys():
		var m: Dictionary = machines[id]
		if m["category"] == "miner":
			m["progress"] = float(m["progress"]) + STEP_INTERVAL
			if float(m["progress"]) >= 1.5:
				m["progress"] = 0.0
				var wt: Vector2i = m["tile"]
				var chunk: CaveChunk = world_sim.get_or_generate_chunk(world_sim.tile_to_chunk(wt))
				var loc: Vector2i = world_sim.tile_to_local(wt)
				var idx: int = chunk.index_of(loc.x, loc.y)
				var ore_id: String = chunk.ore_ids[idx]
				var out_item: String = ore_id if ore_id != "" else "stone"
				_push_item_to_target(world_sim, wt + m["facing"], out_item, m)

	# 2. Crafters process unified recipe inputs -> outputs
	for id in machines.keys():
		var m: Dictionary = machines[id]
		if m["category"] == "crafter":
			var recipe_id: String = str(m.get("selected_recipe", ""))
			var recipe: Dictionary = ContentRegistry.recipes.get(recipe_id, {})
			if recipe.is_empty():
				continue
			var inv_in: Dictionary = m["inv_in"]
			if can_craft_recipe(recipe, inv_in):
				m["progress"] = float(m["progress"]) + STEP_INTERVAL
				var craft_time: float = float(recipe.get("craft_time_sec", 2.0))
				if float(m["progress"]) >= craft_time:
					m["progress"] = 0.0
					for inp in recipe.get("inputs", []):
						var item_id: String = str(inp.get("item", ""))
						inv_in[item_id] = int(inv_in.get(item_id, 0)) - int(inp.get("count", 1))
					for outp in recipe.get("outputs", []):
						var item_id: String = str(outp.get("item", ""))
						var amt: int = int(outp.get("count", 1))
						_push_item_to_target(world_sim, m["tile"] + m["facing"], item_id, m)

	# 3. Belts advance belt_item along facing
	var belt_moves: Array = []
	for id in machines.keys():
		var m: Dictionary = machines[id]
		if m["category"] == "belt" and str(m.get("belt_item", "")) != "":
			var next_tile: Vector2i = world_sim.wrap_tile(m["tile"] + m["facing"])
			belt_moves.append({"src_id": id, "dst_tile": next_tile, "item": str(m["belt_item"])})

	for move in belt_moves:
		var src: Dictionary = machines.get(move["src_id"], {})
		if src.is_empty():
			continue
		var dst_tile: Vector2i = move["dst_tile"]
		var item: String = move["item"]
		if machine_by_tile.has(dst_tile):
			var dst: Dictionary = machines[int(machine_by_tile[dst_tile])]
			if dst["category"] == "belt" and str(dst.get("belt_item", "")) == "":
				dst["belt_item"] = item
				src["belt_item"] = ""
			elif dst["category"] == "crafter":
				var dst_in: Dictionary = dst["inv_in"]
				if int(dst_in.get(item, 0)) < 16:
					dst_in[item] = int(dst_in.get(item, 0)) + 1
					src["belt_item"] = ""
		else:
			progression_sim.add_item(item, 1)
			src["belt_item"] = ""

func feed_machine_from_inventory(world_sim: WorldSim, tile_coord: Vector2i, item_id: String, progression_sim: ProgressionSim) -> bool:
	var wt: Vector2i = world_sim.wrap_tile(tile_coord)
	if not machine_by_tile.has(wt):
		return false
	if int(progression_sim.inventory.get(item_id, 0)) <= 0:
		return false
	var m: Dictionary = machines[int(machine_by_tile[wt])]
	if m["category"] == "crafter":
		m["inv_in"][item_id] = int(m["inv_in"].get(item_id, 0)) + 1
		progression_sim.inventory[item_id] = int(progression_sim.inventory[item_id]) - 1
		return true
	return false

func _push_item_to_target(world_sim: WorldSim, target_tile: Vector2i, item_id: String, src: Dictionary) -> void:
	var wt: Vector2i = world_sim.wrap_tile(target_tile)
	if machine_by_tile.has(wt):
		var dst: Dictionary = machines[int(machine_by_tile[wt])]
		if dst["category"] == "belt" and str(dst.get("belt_item", "")) == "":
			dst["belt_item"] = item_id
			return
		elif dst["category"] == "crafter":
			dst["inv_in"][item_id] = int(dst["inv_in"].get(item_id, 0)) + 1
			return
	src["inv_out"][item_id] = int(src["inv_out"].get(item_id, 0)) + 1

func _recalc_power() -> void:
	var sup: float = 0.0
	var dem: float = 0.0
	for id in machines.keys():
		var m: Dictionary = machines[id]
		sup += float(m.get("power_supply", 0.0))
		dem += float(m.get("power_demand", 0.0))
	power_supply = sup
	power_demand = dem
	if dem <= 0.0:
		power_ratio = 1.0
	elif sup <= 0.0:
		power_ratio = 0.0
	else:
		power_ratio = clampf(sup / dem, 0.0, 1.0)
	EventBus.power_network_updated.emit(0, power_supply, power_demand, power_ratio)
