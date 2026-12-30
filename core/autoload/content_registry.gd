extends Node

## Holds declarative definitions loaded from base and community mods.

var mods: Dictionary = {}
var items: Dictionary = {}
var recipes: Dictionary = {}
var machines: Dictionary = {}
var biomes: Dictionary = {}
var techs: Dictionary = {}
var skills: Dictionary = {}
var crystals: Dictionary = {}
var bosses: Dictionary = {}

func clear_all() -> void:
	mods.clear()
	items.clear()
	recipes.clear()
	machines.clear()
	biomes.clear()
	techs.clear()
	skills.clear()
	crystals.clear()
	bosses.clear()

func register_entries(category: String, entries: Array, mod_id: String) -> void:
	var target: Dictionary = _get_category_dict(category)
	if target.is_empty() and category != "items":
		push_warning("ContentRegistry: Unknown category '%s' from mod '%s'" % [category, mod_id])
		return
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var entry_id: String = str(entry.get("id", ""))
		if entry_id.is_empty():
			push_warning("ContentRegistry: Entry missing 'id' in category '%s' from mod '%s'" % [category, mod_id])
			continue
		var copy: Dictionary = entry.duplicate(true)
		copy["_source_mod"] = mod_id
		target[entry_id] = copy

func _get_category_dict(category: String) -> Dictionary:
	match category:
		"items": return items
		"recipes": return recipes
		"machines": return machines
		"biomes": return biomes
		"techs": return techs
		"skills": return skills
		"crystals": return crystals
		"bosses": return bosses
		_: return {}

func finalize_registry() -> void:
	EventBus.registry_rebuilt.emit()
