class_name LightingSim
extends RefCounted

## Simple chunk-friendly lighting & darkness-spawn helper.
## Player/artificial lights suppress nearby spawns; dark floors allow farming.

const MAX_LIGHT := 15
const SPAWN_LIGHT_THRESHOLD := 4

var light_sources: Dictionary = {} # Vector2i (wrapped tile) -> int intensity

func set_light(world_sim: WorldSim, tile_coord: Vector2i, intensity: int) -> void:
	var wt: Vector2i = world_sim.wrap_tile(tile_coord)
	if intensity <= 0:
		light_sources.erase(wt)
	else:
		light_sources[wt] = clampi(intensity, 1, MAX_LIGHT)
	_mark_nearby_dirty(world_sim, wt)

func get_effective_light(world_sim: WorldSim, tile_coord: Vector2i) -> int:
	var wt: Vector2i = world_sim.wrap_tile(tile_coord)
	var best: int = 0
	for src_pos in light_sources.keys():
		var intensity: int = int(light_sources[src_pos])
		var d: Vector2i = ToroidalMath.shortest_delta_vec2i(src_pos, wt, world_sim.world_tiles)
		var manhattan: int = abs(d.x) + abs(d.y)
		var level: int = intensity - manhattan
		if level > best:
			best = level
	return best

func can_spawn_enemy_at(world_sim: WorldSim, tile_coord: Vector2i) -> bool:
	if world_sim.get_terrain_at(tile_coord) != CaveChunk.TILE_FLOOR:
		return false
	return get_effective_light(world_sim, tile_coord) <= SPAWN_LIGHT_THRESHOLD

func _mark_nearby_dirty(world_sim: WorldSim, center: Vector2i) -> void:
	var c: CaveChunk = world_sim.get_or_generate_chunk(world_sim.tile_to_chunk(center))
	c.dirty_light = true
