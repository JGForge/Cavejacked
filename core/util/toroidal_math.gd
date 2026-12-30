class_name ToroidalMath
extends RefCounted

## Utility helpers for finite toroidal ("globe") tile coordinates.

static func wrap_coord(value: int, size: int) -> int:
	if size <= 0:
		return 0
	return posmod(value, size)

static func wrap_vec2i(coord: Vector2i, world_size: Vector2i) -> Vector2i:
	return Vector2i(
		wrap_coord(coord.x, world_size.x),
		wrap_coord(coord.y, world_size.y)
	)

static func shortest_delta_1d(a: int, b: int, size: int) -> int:
	if size <= 0:
		return b - a
	var wa: int = wrap_coord(a, size)
	var wb: int = wrap_coord(b, size)
	var delta: int = wb - wa
	var half: int = size / 2
	if delta > half:
		delta -= size
	elif delta < -half:
		delta += size
	return delta

static func shortest_delta_vec2i(from_pos: Vector2i, to_pos: Vector2i, world_size: Vector2i) -> Vector2i:
	return Vector2i(
		shortest_delta_1d(from_pos.x, to_pos.x, world_size.x),
		shortest_delta_1d(from_pos.y, to_pos.y, world_size.y)
	)

static func toroidal_distance_sq(from_pos: Vector2i, to_pos: Vector2i, world_size: Vector2i) -> int:
	var d: Vector2i = shortest_delta_vec2i(from_pos, to_pos, world_size)
	return d.x * d.x + d.y * d.y
