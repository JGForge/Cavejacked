extends Node

## Versioned save/load coordinator (stubbed for MVP).

const SAVE_ROOT := "user://saves"

func save_slot(slot_name: String, payload: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(SAVE_ROOT)
	var path := "%s/%s.json" % [SAVE_ROOT, slot_name]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		EventBus.save_completed.emit(slot_name, false)
		return false
	payload["schema_version"] = 1
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	EventBus.save_completed.emit(slot_name, true)
	return true

func load_slot(slot_name: String) -> Dictionary:
	var path := "%s/%s.json" % [SAVE_ROOT, slot_name]
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {}
	return json.data
