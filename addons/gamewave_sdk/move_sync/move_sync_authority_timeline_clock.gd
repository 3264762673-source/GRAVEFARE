extends NetworkClocks.SystemClock
## Client synchronizer reference that follows the authority's executed timeline.
## netfox samples the server process clock; a server whose ticks fall behind its
## own clock is then outrun by every client. The clock recovery adapter installs
## this wrapper on clients only and estimates `lag` from accepted authority ticks.
## Sampling keeps using the wrapped raw time and this offset, so probe arithmetic
## is unchanged; only the time reported to NetworkTime subtracts the lag.

var source: NetworkClocks.SystemClock
var lag := 0.0
var input_lead := 0.0


func _init(p_source: NetworkClocks.SystemClock) -> void:
	source = p_source
	offset = p_source.offset


func get_raw_time() -> float:
	return source.get_raw_time()


func get_time() -> float:
	return presentation_time() + input_lead


## Remote presentation excludes the soft input reference lead.
func presentation_time() -> float:
	return get_raw_time() + offset - lag


## The synchronized estimate of the server process clock, before the lag.
func process_time() -> float:
	return get_raw_time() + offset
