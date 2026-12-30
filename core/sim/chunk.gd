class_name CaveChunk
extends RefCounted

## Fixed-size tile chunk for Cavejacked's toroidal world.

const TILE_SOLID := "solid_rock"
const TILE_FLOOR := "cave_floor"
const TILE_ORE := "ore_vein"

var coord: Vector2i
var size: int
var terrain: PackedStringArray
var ore_ids: PackedStringArray
var ore_amounts: PackedInt32Array
var light_levels: PackedInt32Array
var explored: PackedByteArray
var dirty_render: bool = true
var dirty_light: bool = true

func _init(p_coord: Vector2i, p_size: int = 32) -> void:
	coord = p_coord
	size = p_size
	var total: int = size * size
	terrain = PackedStringArray()
	terrain.resize(total)
	terrain.fill(TILE_SOLID)
	ore_ids = PackedStringArray()
	ore_ids.resize(total)
	ore_ids.fill("")
	ore_amounts = PackedInt32Array()
	ore_amounts.resize(total)
	ore_amounts.fill(0)
	light_levels = PackedInt32Array()
	light_levels.resize(total)
	light_levels.fill(0)
	explored = PackedByteArray()
	explored.resize(total)
	explored.fill(0)

func index_of(local_x: int, local_y: int) -> int:
	return local_y * size + local_x

func get_terrain(local_x: int, local_y: int) -> String:
	return terrain[index_of(local_x, local_y)]

func set_terrain(local_x: int, local_y: int, tile_id: String) -> void:
	var idx: int = index_of(local_x, local_y)
	if terrain[idx] != tile_id:
		terrain[idx] = tile_id
		dirty_render = true
		dirty_light = true

func set_ore(local_x: int, local_y: int, ore_id: String, amount: int) -> void:
	var idx: int = index_of(local_x, local_y)
	ore_ids[idx] = ore_id
	ore_amounts[idx] = max(0, amount)
	dirty_render = true
