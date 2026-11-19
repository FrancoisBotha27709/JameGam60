extends Node
# SaveGame: persistent per-save profile (currency, records, popularity stats).
# Settings stays separate because it is per-install, not per-save.

signal credits_changed(amount : int)
## Emitted right before writing, so other systems can put their state into the save.
signal saving
## Emitted after a save was loaded or deleted, so other systems can re-read their state.
signal loaded

const SAVE_VERSION := 1
const MAX_TOP_SCORES := 10
const DEFAULT_TOP_UPGRADES := 5
const DEFAULT_TOP_SHIPS := 3

var slot : int = 0

var credits : int = 0
var total_runs : int = 0          # every finished run (quota to quota)
var total_sorties : int = 0       # every sortie started
var best_run_score : int = 0
var best_sortie_score : int = 0
var best_sortie_runs : int = 0    # most runs survived in a single sortie
var top_sortie_scores : Array[int] = []
var upgrade_picks : Dictionary = {}   # resource_path -> times chosen
var ship_picks : Dictionary = {}      # resource_path -> sorties flown
var market_state : Dictionary = {}    # owned and written by Market



func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_game()


#region Credits

func set_credits(value : int) -> void:
	value = maxi(value, 0)
	if value == credits:
		return
	credits = value
	credits_changed.emit(credits)


func spend_credits(amount : int) -> bool:
	if amount < 0 or amount > credits:
		return false
	set_credits(credits - amount)
	return true

#endregion
#region Recording

func record_sortie_start(ship : ShipDesign) -> void:
	total_sorties += 1
	if ship != null and not ship.resource_path.is_empty():
		_bump(ship_picks, ship.resource_path)


func record_upgrade(upgrade : Upgrade) -> void:
	if upgrade == null or upgrade.resource_path.is_empty():
		return
	_bump(upgrade_picks, upgrade.resource_path)


## Returns true if this run beat the old record.
## Pass 0 for runs that were completed without being played (carried quotas).
func record_run(score : int) -> bool:
	total_runs += 1
	if score > best_run_score:
		best_run_score = score
		return true
	return false


## Returns true if the sortie set a new record.
func record_sortie_end(score : int, runs : int) -> bool:
	best_sortie_runs = maxi(best_sortie_runs, runs)

	if score <= 0:
		return false

	top_sortie_scores.append(score)
	top_sortie_scores.sort()
	top_sortie_scores.reverse()
	if top_sortie_scores.size() > MAX_TOP_SCORES:
		top_sortie_scores.resize(MAX_TOP_SCORES)

	if score > best_sortie_score:
		best_sortie_score = score
		return true
	return false


func _bump(counts : Dictionary, id : String) -> void:
	counts[id] = int(counts.get(id, 0)) + 1

#endregion
#region Queries

## Returns [{id, count}, ...] sorted by count, highest first.
func top_upgrades(limit : int = DEFAULT_TOP_UPGRADES) -> Array[Dictionary]:
	return _top(upgrade_picks, limit)


func top_ships(limit : int = DEFAULT_TOP_SHIPS) -> Array[Dictionary]:
	return _top(ship_picks, limit)


func _top(counts : Dictionary, limit : int) -> Array[Dictionary]:
	var entries : Array[Dictionary] = []
	for id in counts:
		entries.append({id = id, count = counts[id]})
	entries.sort_custom(
		func(first : Dictionary, second : Dictionary) -> bool:
			return first.count > second.count
	)
	var result : Array[Dictionary] = []
	result.assign(entries.slice(0, limit))
	return result


## Turns a stored id back into the resource (null if it was deleted or moved).
func resolve(id : String) -> Resource:
	return load(id) if ResourceLoader.exists(id) else null

#endregion
#region Saving and loading

func _path() -> String:
	return "user://save_%d.json" % slot


## Only called by DataCollector at the start and end of a run, never mid-run.
## Writes to a temp file first so a crash mid-write can't corrupt the save.
func save() -> void:
	saving.emit()

	var data := {
		version = SAVE_VERSION,
		credits = credits,
		total_runs = total_runs,
		total_sorties = total_sorties,
		best_run_score = best_run_score,
		best_sortie_score = best_sortie_score,
		best_sortie_runs = best_sortie_runs,
		top_sortie_scores = top_sortie_scores,
		upgrade_picks = upgrade_picks,
		ship_picks = ship_picks,
		market = market_state,
	}

	var temp_path := _path() + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		push_warning("SaveGame: could not open %s (error %s)" % [temp_path, FileAccess.get_open_error()])
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()

	var error := DirAccess.rename_absolute(temp_path, _path())
	if error != OK:
		push_warning("SaveGame: could not finalise save (error %s)" % error)
		return



## JSON returns floats for every number, so values are cast explicitly.
func load_game() -> void:
	_read_file()
	loaded.emit()


func _read_file() -> void:
	_reset_data()

	if not FileAccess.file_exists(_path()):
		return

	var parsed : Variant = JSON.parse_string(FileAccess.get_file_as_string(_path()))
	if not parsed is Dictionary:
		push_warning("SaveGame: save file unreadable, starting fresh.")
		return

	credits = int(parsed.get("credits", 0))
	total_runs = int(parsed.get("total_runs", 0))
	total_sorties = int(parsed.get("total_sorties", 0))
	best_run_score = int(parsed.get("best_run_score", 0))
	best_sortie_score = int(parsed.get("best_sortie_score", 0))
	best_sortie_runs = int(parsed.get("best_sortie_runs", 0))

	for stored_score in parsed.get("top_sortie_scores", []):
		top_sortie_scores.append(int(stored_score))

	upgrade_picks = _load_counts(parsed.get("upgrade_picks", {}))
	ship_picks = _load_counts(parsed.get("ship_picks", {}))

	var saved_market : Variant = parsed.get("market", {})
	if saved_market is Dictionary:
		market_state = saved_market


func _load_counts(raw : Variant) -> Dictionary:
	var counts := {}
	if raw is Dictionary:
		for key in raw:
			counts[String(key)] = int(raw[key])
	return counts


func _reset_data() -> void:
	credits = 0
	total_runs = 0
	total_sorties = 0
	best_run_score = 0
	best_sortie_score = 0
	best_sortie_runs = 0
	top_sortie_scores.clear()
	upgrade_picks.clear()
	ship_picks.clear()
	market_state = {}


func delete_save() -> void:
	if FileAccess.file_exists(_path()):
		DirAccess.remove_absolute(_path())
	_reset_data()
	loaded.emit()


#endregion