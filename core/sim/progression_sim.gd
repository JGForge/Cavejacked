class_name ProgressionSim
extends RefCounted

## Tracks 50-slot inventory (4x10 main + 1x10 hotbar), Tech Tree unlocks, and Skill Tree ranks.

const HOTBAR_WIDTH := 10
const MAIN_ROWS := 4
const TOTAL_SLOTS := HOTBAR_WIDTH * (MAIN_ROWS + 1) # 50 slots

var slots: Array = [] # Array of Dictionary {item_id: String, count: int} or null
var unlocked_techs: Dictionary = {}
var skill_points: int = 1
var skill_ranks: Dictionary = {}

func _init() -> void:
	slots.resize(TOTAL_SLOTS)
	for i in range(TOTAL_SLOTS):
		slots[i] = null
	_seed_starter_slots()

func _seed_starter_slots() -> void:
	var hb_start := MAIN_ROWS * HOTBAR_WIDTH
	slots[hb_start + 0] = {"item_id": "iron_pickaxe", "count": 1}
	slots[hb_start + 1] = {"item_id": "cave_marker", "count": 5}
	slots[hb_start + 2] = {"item_id": "compass", "count": 1}

func get_hotbar_slot(index: int) -> Variant:
	var hb_start := MAIN_ROWS * HOTBAR_WIDTH
	return slots[hb_start + clampi(index, 0, HOTBAR_WIDTH - 1)]

func get_item_count(item_id: String) -> int:
	var total := 0
	for s in slots:
		if s != null and str(s.get("item_id", "")) == item_id:
			total += int(s.get("count", 0))
	return total

func add_item(item_id: String, amount: int) -> int:
	if amount <= 0 or item_id.is_empty():
		return 0
	var def: Dictionary = ContentRegistry.items.get(item_id, {})
	var stack_max: int = int(def.get("stack_max", 99))
	var remaining := amount

	var order: Array[int] = []
	for i in range(MAIN_ROWS * HOTBAR_WIDTH, TOTAL_SLOTS):
		order.append(i)
	for i in range(0, MAIN_ROWS * HOTBAR_WIDTH):
		order.append(i)

	for idx in order:
		var s: Variant = slots[idx]
		if s != null and str(s["item_id"]) == item_id and int(s["count"]) < stack_max:
			var space := stack_max - int(s["count"])
			var add_now := mini(space, remaining)
			s["count"] = int(s["count"]) + add_now
			remaining -= add_now
			if remaining <= 0:
				return 0

	for idx in order:
		if slots[idx] == null:
			var add_now := mini(stack_max, remaining)
			slots[idx] = {"item_id": item_id, "count": add_now}
			remaining -= add_now
			if remaining <= 0:
				return 0

	return remaining

func remove_item(item_id: String, amount: int) -> bool:
	if get_item_count(item_id) < amount:
		return false
	var remaining := amount
	for i in range(TOTAL_SLOTS - 1, -1, -1):
		var s: Variant = slots[i]
		if s != null and str(s["item_id"]) == item_id:
			var take := mini(int(s["count"]), remaining)
			s["count"] = int(s["count"]) - take
			remaining -= take
			if int(s["count"]) <= 0:
				slots[i] = null
			if remaining <= 0:
				return true
	return false

func to_count_dict() -> Dictionary:
	var d: Dictionary = {}
	for s in slots:
		if s != null:
			var k: String = str(s["item_id"])
			d[k] = int(d.get(k, 0)) + int(s["count"])
	return d

func can_unlock_tech(tech_id: String) -> bool:
	if unlocked_techs.has(tech_id):
		return false
	var def: Dictionary = ContentRegistry.techs.get(tech_id, {})
	if def.is_empty():
		return false
	for p in def.get("prereq_ids", []):
		if not unlocked_techs.has(str(p)):
			return false
	var cost: Dictionary = def.get("cost", {})
	for item_id in cost.keys():
		if get_item_count(str(item_id)) < int(cost[item_id]):
			return false
	return true

func unlock_tech(tech_id: String) -> bool:
	if not can_unlock_tech(tech_id):
		return false
	var cost: Dictionary = ContentRegistry.techs[tech_id].get("cost", {})
	for item_id in cost.keys():
		remove_item(str(item_id), int(cost[item_id]))
	unlocked_techs[tech_id] = true
	EventBus.tech_unlocked.emit(tech_id)
	return true

func consume_crystal(crystal_id: String) -> bool:
	var def: Dictionary = ContentRegistry.crystals.get(crystal_id, {})
	if def.is_empty():
		return false
	skill_points += int(def.get("skill_points", 1))
	return true

func upgrade_skill(skill_id: String) -> bool:
	var def: Dictionary = ContentRegistry.skills.get(skill_id, {})
	if def.is_empty():
		return false
	var cur_rank: int = int(skill_ranks.get(skill_id, 0))
	var max_rank: int = int(def.get("max_rank", 1))
	var cost: int = int(def.get("point_cost", 1))
	if cur_rank >= max_rank or skill_points < cost:
		return false
	skill_points -= cost
	skill_ranks[skill_id] = cur_rank + 1
	EventBus.skill_upgraded.emit(skill_id, cur_rank + 1)
	return true
