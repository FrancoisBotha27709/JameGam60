extends Node
# Market: a global economy of randomly moving price indices, like a stock exchange.
# An index of 1.0 is the baseline; shop prices are base price * index.
#  - CREDITS: how much things cost in credits. Pushed up by credits the player earns.
#  - One index per material (every Debris.Tag): how much of that material things need.

signal prices_changed
signal market_event(series_id : String, shock : float)

const CREDITS_ID := "CREDITS"
const IGNORED_TAGS : Array[String] = ["NULL"]
const TICK_SECONDS := 20.0
const MAX_CATCHUP_TICKS := 180
const HISTORY_LENGTH := 60
const BASELINE_PRICE := 1.0
# Log-price pushed onto CREDITS per credit earned: 10,000 credits is about +35%.
const INFLATION_PER_CREDIT := 0.00003
const EVENT_MIN_STRENGTH := 0.5
const EVENT_UP_CHANCE := 0.5

# volatility: random noise per tick. reversion: pull back to baseline per tick.
# event_chance / event_size: rare boom-or-crash shocks. min/max_price: hard limits.
const DEFAULT_PROFILE := {
	volatility = 0.06, reversion = 0.04, min_price = 0.5, max_price = 3.0,
	event_chance = 0.04, event_size = 0.25,
}
const PROFILE_OVERRIDES := {
	"CREDITS": {volatility = 0.015, reversion = 0.005, max_price = 4.0, event_chance = 0.02},
	"PLASTIC": {volatility = 0.04},
	"METAL": {volatility = 0.08},
}

# Credits earned this run. Applied to the CREDITS index by settle_run().
var pending_credits : int = 0

var _series : Dictionary = {}  # series id -> {log_price, history}
var _rng := RandomNumberGenerator.new()
var _tick_clock : float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SaveGame.saving.connect(_write_to_save)
	SaveGame.loaded.connect(_restore_from_save)
	_restore_from_save()


func _process(delta : float) -> void:
	_tick_clock += delta
	while _tick_clock >= TICK_SECONDS:
		_tick_clock -= TICK_SECONDS
		_advance()
		prices_changed.emit()


#region Public API

## Current index for a series id (CREDITS or a Debris.Tag name). Unknown ids read as baseline.
func price_level(series_id : String) -> float:
	if not _series.has(series_id):
		return BASELINE_PRICE
	return exp(_series[series_id].log_price)


func index_for_tag(tag : Debris.Tag) -> float:
	return price_level(Debris.Tag.keys()[tag])


## Credit price of something that costs base_credits at baseline.
func credit_cost(base_credits : int) -> int:
	return roundi(base_credits * price_level(CREDITS_ID))


## Units of a material needed for something that needs base_amount at baseline.
func material_cost(tag : Debris.Tag, base_amount : int) -> int:
	if base_amount <= 0:
		return 0
	return maxi(ceili(base_amount * index_for_tag(tag)), 1)


## Recent prices, oldest first, for drawing a chart.
func history(series_id : String) -> Array[float]:
	var recent : Array[float] = []
	if _series.has(series_id):
		recent.assign(_series[series_id].history)
	return recent


## Change since the previous tick, e.g. 0.05 for +5%. For up/down arrows in the UI.
func change_ratio(series_id : String) -> float:
	var recent := history(series_id)
	if recent.size() < 2:
		return 0.0
	return recent[-1] / recent[-2] - 1.0


func series_ids() -> Array[String]:
	var ids : Array[String] = [CREDITS_ID]
	for tag_name in Debris.Tag.keys():
		if tag_name not in IGNORED_TAGS:
			ids.append(tag_name)
	return ids


func note_credits_earned(amount : int) -> void:
	pending_credits += amount


## Called once when a run ends: a big payout devalues credits.
func settle_run() -> void:
	_shift(CREDITS_ID, pending_credits * INFLATION_PER_CREDIT)
	pending_credits = 0

#endregion
#region Simulation

# One tick for every series: pull toward baseline, random noise, rare boom or crash.
func _advance() -> void:
	for series_id in _series:
		var series : Dictionary = _series[series_id]
		var profile := _profile_for(series_id)
		var drift : float = -profile.reversion * series.log_price
		var noise := _rng.randfn(0.0, profile.volatility)
		var event := _roll_event(series_id, profile)
		series.log_price = _clamp_log_price(profile, series.log_price + drift + noise + event)
		_record(series)


func _roll_event(series_id : String, profile : Dictionary) -> float:
	if _rng.randf() >= profile.event_chance:
		return 0.0
	var direction := 1.0 if _rng.randf() < EVENT_UP_CHANCE else -1.0
	var shock : float = direction * profile.event_size * _rng.randf_range(EVENT_MIN_STRENGTH, 1.0)
	market_event.emit(series_id, shock)
	return shock


func _shift(series_id : String, log_amount : float) -> void:
	if not _series.has(series_id) or is_zero_approx(log_amount):
		return
	var series : Dictionary = _series[series_id]
	series.log_price = _clamp_log_price(_profile_for(series_id), series.log_price + log_amount)
	_record(series)
	prices_changed.emit()


func _record(series : Dictionary) -> void:
	series.history.append(exp(series.log_price))
	if series.history.size() > HISTORY_LENGTH:
		series.history.pop_front()


func _clamp_log_price(profile : Dictionary, log_price : float) -> float:
	return clampf(log_price, log(profile.min_price), log(profile.max_price))


func _profile_for(series_id : String) -> Dictionary:
	var profile := DEFAULT_PROFILE.duplicate()
	profile.merge(PROFILE_OVERRIDES.get(series_id, {}), true)
	return profile

#endregion
#region Saving and loading

# Called by SaveGame right before it writes. The RNG state is stored as text because JSON
# would round a 64-bit number, and keeping it means reloading can't reroll the market.
func _write_to_save() -> void:
	SaveGame.market_state = {
		series = _series.duplicate(true),
		rng_state = str(_rng.state),
		saved_at = Time.get_unix_time_from_system(),
	}


# Restores the saved prices, then plays the ticks missed while the game was closed.
func _restore_from_save() -> void:
	var saved : Dictionary = SaveGame.market_state
	pending_credits = 0
	_rng.randomize()
	_series = _load_series(saved.get("series", {}))

	if saved.has("rng_state"):
		_rng.state = String(saved.rng_state).to_int()
		var elapsed := Time.get_unix_time_from_system() - float(saved.get("saved_at", 0.0))
		for missed_tick in clampi(floori(elapsed / TICK_SECONDS), 0, MAX_CATCHUP_TICKS):
			_advance()

	prices_changed.emit()


# Builds a series for every current id, so a newly added Debris.Tag appears automatically.
func _load_series(saved_series : Dictionary) -> Dictionary:
	var loaded := {}
	for series_id in series_ids():
		var saved : Dictionary = saved_series.get(series_id, {})
		var saved_history : Array[float] = []
		for price in saved.get("history", []):
			saved_history.append(float(price))
		if saved_history.is_empty():
			saved_history.append(BASELINE_PRICE)
		loaded[series_id] = {
			log_price = float(saved.get("log_price", 0.0)),
			history = saved_history,
		}
	return loaded

#endregion