extends Node

## Discovers and loads mod folders under res://mods/ in dependency/load_order sequence.

const MODS_ROOT := "res://mods"
const DATA_FILES := [
	"items",
	"recipes",
	"machines",
	"biomes",
	"techs",
	"skills",
	"crystals",
	"bosses"
]

func _ready() -> void:
	load_all_mods()

func load_all_mods() -> void:
	ContentRegistry.clear_all()
	var discovered: Array[Dictionary] = _discover_mods()
	discovered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var order_a: int = int(a.get("load_order", 100))
		var order_b: int = int(b.get("load_order", 100))
		if order_a != order_b:
			return order_a < order_b
		return str(a.get("id", "")) < str(b.get("id", ""))
	)

	for mod_meta in discovered:
		var mod_id: String = str(mod_meta.get("id", ""))
		var mod_dir: String = str(mod_meta.get("_dir", ""))
		ContentRegistry.mods[mod_id] = mod_meta
		for category in DATA_FILES:
			var json_path := "%s/data/%s.json" % [mod_dir, category]
			if FileAccess.file_exists(json_path):
				var parsed: Variant = _read_json(json_path)
				if typeof(parsed) == TYPE_ARRAY:
					ContentRegistry.register_entries(category, parsed, mod_id)
		EventBus.mod_loaded.emit(mod_id, str(mod_meta.get("version", "0.0.0")))

	ContentRegistry.finalize_registry()

func _discover_mods() -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var dir := DirAccess.open(MODS_ROOT)
	if dir == null:
		push_warning("ModLoader: Could not open %s" % MODS_ROOT)
		return results
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if dir.current_is_dir() and not entry.begins_with("."):
			var mod_dir := "%s/%s" % [MODS_ROOT, entry]
			var manifest_path := "%s/mod.json" % mod_dir
			if FileAccess.file_exists(manifest_path):
				var meta: Variant = _read_json(manifest_path)
				if typeof(meta) == TYPE_DICTIONARY and bool(meta.get("enabled", true)):
					meta["_dir"] = mod_dir
					results.append(meta)
		entry = dir.get_next()
	dir.list_dir_end()
	return results

func _read_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("ModLoader: Failed to open %s" % path)
		return null
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		push_warning("ModLoader: JSON parse error in %s at line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return null
	return json.data
