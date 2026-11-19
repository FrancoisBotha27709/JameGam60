extends Node
class_name DangerTracker
## Rewards near-misses and squeezes with a danger multiplier that scales Run Score
## (not quota progress). Crashing cuts the multiplier; it decays when playing safe.

signal multiplier_changed(value : float)
signal near_miss(rock : AsteroidObject, gap : float, gain : float)
signal squeeze(rock_count : int)

@export var field : AsteroidField
@export var player : Player

@export_group("Graze")
## Gap between ship hull and rock edge (px) that counts as a graze.
@export var graze_distance : float = 70.0
## Ship must be moving at least this fast relative to the rock.
@export var min_relative_speed : float = 150.0
## Minimum time spent in the graze band, filters out incidental brushes.
@export var min_graze_time : float = 0.05
## Broad-phase padding; should be >= the rocks' ship_radius.
@export var ship_reach : float = 60.0
@export var base_gain : float = 0.06
@export var speed_reference : float = 400.0
@export var boost_gain_multiplier : float = 1.5

@export_group("Squeeze")
## Multiplier gained per second per extra rock while threading 2+ rocks.
@export var squeeze_rate : float = 0.35

@export_group("Multiplier")
@export var max_multiplier : float = 5.0
@export var decay_delay : float = 3.0
@export var decay_rate : float = 0.4
## On a crash the bonus part (mult - 1) is multiplied by this.
@export_range(0.0, 1.0, 0.05) var crash_keep : float = 0.4

var multiplier : float = 1.0
## Stats for the current run only. reset() clears them every run, so
## DataCollector._bank_run() merges them into the sortie totals when a run ends.
var stats : Dictionary = {}

var _sessions : Dictionary = {}  # AsteroidObject -> {min_gap, peak_speed, time, boosted}
var _since_gain : float = 0.0
var _last_squeeze_count : int = 0


func _ready() -> void:
	if player != null:
		player.crashed.connect(_on_crashed)
		# Don't reset on explosion: the report still needs this run's stats.
		#player.exploded.connect(_sessions.clear)
	DataCollector.danger_tracker = self
	reset()


func _fresh_stats() -> Dictionary:
	return {
		near_misses = 0, boost_grazes = 0, squeezes = 0, squeeze_time = 0.0,
		closest_gap = INF, peak_multiplier = 1.0, best_gain = 0.0,
		time_above_2 = 0.0, multiplier_lost = 0.0,
	}


func reset() -> void:
	stats = _fresh_stats()
	_sessions.clear()
	_last_squeeze_count = 0
	_since_gain = 0.0
	_set_multiplier(1.0)


func _physics_process(delta : float) -> void:
	if player == null or field == null or not DataCollector.is_running or player.is_exploded():
		_sessions.clear()
		return

	var boosting := player.state_machine.current_state_name == Player.STATE_BOOST
	var in_band : Array[AsteroidObject] = []

	for rock in field.rocks_near(player.global_position, graze_distance + ship_reach):
		var gap := rock.edge_distance(player.global_position) - rock.ship_radius
		if gap < 0.0 or gap > graze_distance:
			continue  # touching = a crash (handled by _on_crashed); too far = no graze
		var rel_speed := (player.velocity - rock.velocity).length()
		if rel_speed < min_relative_speed:
			continue
		in_band.append(rock)

		var s : Dictionary = _sessions.get(rock, {min_gap = INF, peak_speed = 0.0, time = 0.0, boosted = false})
		s.min_gap = minf(s.min_gap, gap)
		s.peak_speed = maxf(s.peak_speed, rel_speed)
		s.time += delta
		s.boosted = s.boosted or boosting
		_sessions[rock] = s

	# Finalize sessions for rocks we've moved away from (or that were destroyed).
	for rock in _sessions.keys():
		if is_instance_valid(rock) and rock in in_band:
			continue
		var s : Dictionary = _sessions[rock]
		_sessions.erase(rock)
		if is_instance_valid(rock) and s.time >= min_graze_time:
			_award_graze(rock, s)

	# Squeezing between 2+ rocks pays continuously.
	if in_band.size() >= 2:
		_add(squeeze_rate * float(in_band.size() - 1) * delta)
		stats.squeeze_time += delta
		if in_band.size() > _last_squeeze_count:
			stats.squeezes += 1
			squeeze.emit(in_band.size())
	_last_squeeze_count = in_band.size()

	if multiplier >= 2.0:
		stats.time_above_2 += delta

	_since_gain += delta
	if _since_gain > decay_delay and multiplier > 1.0:
		_set_multiplier(maxf(multiplier - decay_rate * delta, 1.0))


func _award_graze(rock : AsteroidObject, s : Dictionary) -> void:
	var closeness := 1.0 - clampf(s.min_gap / graze_distance, 0.0, 1.0)
	var speed_factor := clampf(s.peak_speed / speed_reference, 0.25, 2.0)
	var gain : float = base_gain * (0.4 + 0.6 * closeness) * speed_factor
	if s.boosted:
		gain *= boost_gain_multiplier
	_add(gain)
	stats.near_misses += 1
	if s.boosted:
		stats.boost_grazes += 1
	stats.closest_gap = minf(stats.closest_gap, s.min_gap)
	stats.best_gain = maxf(stats.best_gain, gain)
	near_miss.emit(rock, s.min_gap, gain)


func _add(amount : float) -> void:
	_since_gain = 0.0
	_set_multiplier(minf(multiplier + amount, max_multiplier))


func _on_crashed(_impact_speed : float) -> void:
	_sessions.clear()  # a hit voids any graze in progress
	_since_gain = 0.0
	var before := multiplier
	_set_multiplier(1.0 + (multiplier - 1.0) * crash_keep)
	stats.multiplier_lost += before - multiplier


func _set_multiplier(value : float) -> void:
	if is_equal_approx(value, multiplier):
		return
	multiplier = value
	stats.peak_multiplier = maxf(stats.get("peak_multiplier", 1.0), value)
	DataCollector.danger_multiplier = value
	multiplier_changed.emit(value)