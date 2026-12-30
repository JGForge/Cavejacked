class_name WorldSim
extends RefCounted

## Toroidal chunked underground world simulation with tight 3x3 starting cave,
## block break times, and line-of-sight checks.

const CHUNK_SIZE := 32

# Base break times (in seconds) at mining_speed = 1.0 (Iron Pickaxe)
const BASE_BREAK_TIMES := {
	"stone": 0.65,
	"coal": 0.85,
	"iron_ore": 1.15
}

var seed: int = 1337
var world_chunks: Vector2i = Vector2i(8, 8)
var world_tiles: Vector2i = Vector2i(256, 256)
var spawn_tile: Vector2i = Vector2i(0, 0)
var starter_boss_tile: Vector2i = Vector2i(44, 0)
var chunks: Dictionary = {}

func configure_world(p_seed: int, p_world_chunks: Vector2i) -> void:
	seed = p_seed
	world_chunks = Vector2i(max(2, p_world_chunks.x), max(2, p_world_chunks.y))
	world_tiles = world_chunks * CHUNK_SIZE
	spawn_tile = Vector2i(0, 0)
	starter_boss_tile = ToroidalMath.wrap_vec2i(Vector2i(min(44, world_tiles.x / 4), 0), world_tiles)
	chunks.clear()
	_carve_starting_cave()

func wrap_tile(coord: Vector2i) -> Vector2i:
	return ToroidalMath.wrap_vec2i(coord, world_tiles)

func tile_to_chunk(tile_coord: Vector2i) -> Vector2i:
	var w: Vector2i = wrap_tile(tile_coord)
	return Vector2i(w.x / CHUNK_SIZE, w.y / CHUNK_SIZE)

func tile_to_local(tile_coord: Vector2i) -> Vector2i:
	var w: Vector2i = wrap_tile(tile_coord)
	return Vector2i(w.x % CHUNK_SIZE, w.y % CHUNK_SIZE)

func get_or_generate_chunk(chunk_coord: Vector2i) -> CaveChunk:
	var wc: Vector2i = ToroidalMath.wrap_vec2i(chunk_coord, world_chunks)
	if chunks.has(wc):
		return chunks[wc]
	var chunk := _generate_chunk(wc)
	chunks[wc] = chunk
	return chunk

func get_terrain_at(tile_coord: Vector2i) -> String:
	var c: CaveChunk = get_or_generate_chunk(tile_to_chunk(tile_coord))
	var loc: Vector2i = tile_to_local(tile_coord)
	return c.get_terrain(loc.x, loc.y)

func get_ore_at(tile_coord: Vector2i) -> String:
	var c: CaveChunk = get_or_generate_chunk(tile_to_chunk(tile_coord))
	var loc: Vector2i = tile_to_local(tile_coord)
	return c.ore_ids[c.index_of(loc.x, loc.y)]

func get_tile_break_time(tile_coord: Vector2i, tool_speed: float = 1.0) -> float:
	if get_terrain_at(tile_coord) != CaveChunk.TILE_SOLID:
		return 0.0
	var ore_id: String = get_ore_at(tile_coord)
	var base: float = float(BASE_BREAK_TIMES.get(ore_id if ore_id != "" else "stone", 0.65))
	return base / max(0.05, tool_speed)

func has_line_of_sight(from_world_pos: Vector2, target_tile: Vector2i, tile_px: float = 16.0) -> bool:
	var w_target: Vector2i = wrap_tile(target_tile)
	var from_tile: Vector2i = wrap_tile(Vector2i(
		int(floor((from_world_pos.x + tile_px * 0.5) / tile_px)),
		int(floor((from_world_pos.y + tile_px * 0.5) / tile_px))
	))
	var delta_t: Vector2i = ToroidalMath.shortest_delta_vec2i(from_tile, w_target, world_tiles)
	if delta_t == Vector2i.ZERO:
		return true

	# Sample along shortest toroidal ray from player to target tile center
	var start_px := from_world_pos
	var end_px := Vector2(float((from_tile.x + delta_t.x) * tile_px), float((from_tile.y + delta_t.y) * tile_px))
	var dist := start_px.distance_to(end_px)
	var steps: int = max(2, int(ceil(dist / 4.0)))
	for i in range(1, steps):
		var t: float = float(i) / float(steps)
		var sample_px := start_px.lerp(end_px, t)
		var sample_tile := wrap_tile(Vector2i(
			int(floor((sample_px.x + tile_px * 0.5) / tile_px)),
			int(floor((sample_px.y + tile_px * 0.5) / tile_px))
		))
		if sample_tile == w_target:
			return true
		if sample_tile == from_tile:
			continue
		if get_terrain_at(sample_tile) == CaveChunk.TILE_SOLID:
			return false
	return true

func dig_tile(tile_coord: Vector2i) -> Dictionary:
	var w: Vector2i = wrap_tile(tile_coord)
	var c: CaveChunk = get_or_generate_chunk(tile_to_chunk(w))
	var loc: Vector2i = tile_to_local(w)
	var idx: int = c.index_of(loc.x, loc.y)
	var prev_terrain: String = c.terrain[idx]
	var dropped_ore: String = c.ore_ids[idx]
	var dropped_amt: int = c.ore_amounts[idx]
	var was_solid: bool = (prev_terrain == CaveChunk.TILE_SOLID)
	if was_solid:
		c.set_terrain(loc.x, loc.y, CaveChunk.TILE_FLOOR)
		c.ore_ids[idx] = ""
		c.ore_amounts[idx] = 0
		EventBus.tile_changed.emit(w, CaveChunk.TILE_FLOOR)
	return {
		"coord": w,
		"was_solid": was_solid,
		"ore_id": dropped_ore,
		"ore_amount": dropped_amt,
		"stone_amount": 1 if was_solid else 0
	}

func _carve_starting_cave() -> void:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var t: Vector2i = wrap_tile(spawn_tile + Vector2i(dx, dy))
			var c: CaveChunk = get_or_generate_chunk(tile_to_chunk(t))
			var loc: Vector2i = tile_to_local(t)
			c.set_terrain(loc.x, loc.y, CaveChunk.TILE_FLOOR)
			c.light_levels[c.index_of(loc.x, loc.y)] = 10

func _generate_chunk(chunk_coord: Vector2i) -> CaveChunk:
	var chunk := CaveChunk.new(chunk_coord, CHUNK_SIZE)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, chunk_coord.x, chunk_coord.y])

	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 0.06

	for ly in range(CHUNK_SIZE):
		for lx in range(CHUNK_SIZE):
			var world_t: Vector2i = Vector2i(chunk_coord.x * CHUNK_SIZE + lx, chunk_coord.y * CHUNK_SIZE + ly)
			var delta_spawn: Vector2i = ToroidalMath.shortest_delta_vec2i(spawn_tile, world_t, world_tiles)
			var is_start_room: bool = abs(delta_spawn.x) <= 1 and abs(delta_spawn.y) <= 1
			var dist_spawn: float = delta_spawn.length()

			var n_val: float = noise.get_noise_2d(float(world_t.x), float(world_t.y))
			if is_start_room:
				chunk.set_terrain(lx, ly, CaveChunk.TILE_FLOOR)
			elif n_val > 0.42 and dist_spawn > 4.0:
				chunk.set_terrain(lx, ly, CaveChunk.TILE_FLOOR)
			else:
				chunk.set_terrain(lx, ly, CaveChunk.TILE_SOLID)
				if rng.randf() < 0.07:
					var ore_id: String = "coal" if rng.randf() < 0.45 else "iron_ore"
					chunk.set_ore(lx, ly, ore_id, rng.randi_range(1, 3))

	var boss_delta: Vector2i = ToroidalMath.shortest_delta_vec2i(
		Vector2i(chunk_coord.x * CHUNK_SIZE + CHUNK_SIZE / 2, chunk_coord.y * CHUNK_SIZE + CHUNK_SIZE / 2),
		starter_boss_tile,
		world_tiles
	)
	if abs(boss_delta.x) <= CHUNK_SIZE and abs(boss_delta.y) <= CHUNK_SIZE:
		for dy in range(-3, 4):
			for dx in range(-3, 4):
				if dx * dx + dy * dy <= 10:
					var bt: Vector2i = wrap_tile(starter_boss_tile + Vector2i(dx, dy))
					if tile_to_chunk(bt) == chunk_coord:
						var loc: Vector2i = tile_to_local(bt)
						chunk.set_terrain(loc.x, loc.y, CaveChunk.TILE_FLOOR)

	return chunk
