extends Node

## Central decoupled signal hub for simulation -> presentation and UI updates.

signal mod_loaded(mod_id: String, mod_version: String)
signal registry_rebuilt()
signal tile_changed(coord: Vector2i, tile_id: String)
signal machine_placed(instance_id: int, def_id: String, coord: Vector2i)
signal machine_removed(instance_id: int, coord: Vector2i)
signal power_network_updated(network_id: int, supply: float, demand: float, ratio: float)
signal tech_unlocked(tech_id: String)
signal skill_upgraded(skill_id: String, new_rank: int)
signal pvp_toggled(enabled: bool)
signal boss_intro_started(boss_id: String, arena_center: Vector2i)
signal boss_intro_finished(boss_id: String)
signal boss_defeated(boss_id: String, crystal_drops: Array)
signal save_completed(slot_name: String, success: bool)
