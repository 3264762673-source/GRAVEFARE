extends RefCounted

## Internal plain-text presentation for already sanitized console diagnostics.
## Raw output remains untouched; missing observations never become zero.
static func format_result(result: String, command: String) -> String:
	var records: Array[Dictionary] = []
	var pattern := RegEx.new()
	pattern.compile('([a-zA-Z_][a-zA-Z_0-9]*)=("(?:\\\\.|[^"\\\\])*"|\\{[^}]*\\}|[^\\s]+)')
	for line: String in result.split("\n"):
		var fields: Dictionary = {}
		for match_value: RegExMatch in pattern.search_all(line):
			var raw := match_value.get_string(2)
			var parser := JSON.new()
			fields[match_value.get_string(1)] = parser.data if parser.parse(raw) == OK else raw
		if not fields.is_empty(): records.append(fields)
	var common: Dictionary = {}
	var connections: Array[Dictionary] = []
	var streams: Array[Dictionary] = []
	var traffic: Array[Dictionary] = []
	var current: Dictionary = {}
	for record: Dictionary in records:
		if record.has("traffic_scope"):
			current = record.duplicate()
			traffic.append(current)
		elif record.has("lag_stream"):
			current = record.duplicate()
			streams.append(current)
		elif record.has("connection"):
			current = record.duplicate()
			connections.append(current)
		elif not current.is_empty():
			current.merge(record, true)
		else:
			common.merge(record, true)
	var lines: Array[String] = [command.to_upper()]
	match command:
		"net":
			lines.append(_row("State", common.get("connection_status", common.get("session"))))
			_optional(lines, "Transport", common.get("observed_transport", common.get("transport", "")))
			lines.append(_row("Reconnect", common.get("reconnectable")))
			_optional(lines, "Reason", common.get("reason"))
			if _valid_number(common.get("queued_packets")):
				var queue := _number(common.get("queued_packets")) + " packets"
				if _valid_number(common.get("queued_bytes")): queue += " / " + _quantity(common.get("queued_bytes"), 1024.0, "KiB")
				lines.append(_row("Inbound queue", queue))
			for sample: Dictionary in traffic:
				lines.append(_row("ENet UDP up / down", "%s / %s" % [_quantity(sample.get("outbound_bytes_per_second"), 1024.0, "KiB/s"), _quantity(sample.get("inbound_bytes_per_second"), 1024.0, "KiB/s")]))
			_link_rows(lines, streams, int(common.get("observed_links", 0)))
			_connection_rows(lines, connections, "network")
		"perf":
			lines.append(_row("Local work", _work_hint(common, connections)))
			lines.append(_row("FPS / hitches", "%s / %s" % [_number(common.get("fps")), _number(common.get("hitches"))]))
			lines.append(_row("Frame interval", _distribution(common.get("frame_time_ms"), "ms")))
			lines.append(_row("Process / physics", "%s / %s max" % [_milliseconds(common.get("engine_process_max_ms")), _milliseconds(common.get("engine_physics_max_ms"))]))
			var tick_time := _percentile(common.get("tick_loop_elapsed_ms"), "p95", "ms")
			var replay_time := _replay_p95(connections)
			if tick_time != "unavailable": lines.append(_row("Tick loop P95", tick_time))
			if replay_time != "unavailable": lines.append(_row("Replay P95", replay_time))
			if _valid_number(common.get("sim_wall_ratio")) or _valid_number(common.get("backlog_ticks")):
				lines.append(_row("Local sim / backlog", "%s / %s ticks (max %s)" % [_ratio(common.get("sim_wall_ratio")), _number(common.get("backlog_ticks")), _number(common.get("max_backlog_ticks"))]))
			if _valid_number(common.get("world_sim_wall_ratio")) or _distribution_above(common.get("world_send_queue_ms"), -1.0):
				lines.append(_row("World sim / send wait", "%s / %s" % [_ratio(common.get("world_sim_wall_ratio")), _percentile(common.get("world_send_queue_ms"), "p95", "ms")]))
			lines.append(_row("Memory", _quantity(common.get("static_memory_bytes"), 1048576.0, "MiB")))
		"sync":
			lines.append(_row("State", _sync_state(common.get("sync", common.get("session")))))
			lines.append(_row("Mode", common.get("mode")))
			lines.append(_row("No advance / ACK wait", "%s / %s" % [_quantity(common.get("progress_age_ms"), 1000.0, "s"), _quantity(common.get("input_progress_age_ms"), 1000.0, "s")]))
			_optional(lines, "Paused", common.get("pause_reason"))
			_optional(lines, "Stalled", common.get("stall_reason"))
			if common.get("prediction_exhausted") == true: lines.append(_row("Prediction", "exhausted"))
			_stream_rows(lines, streams, int(common.get("observed_streams", 0)), int(common.get("omitted_streams", 0)))
			_connection_rows(lines, connections, "sync")
		"status":
			lines.append(_row("Session", common.get("session")))
			lines.append(_row("Ready", common.get("ready")))
			lines.append(_row("Sync", _sync_state(common.get("sync"))))
			lines.append(_row("No advance", _quantity(common.get("progress_age_ms"), 1000.0, "s")))
			if common.get("prediction_exhausted") == true: lines.append(_row("Prediction", "waiting for authority"))
			_optional(lines, "Error", common.get("last_error"))
			_optional(lines, "Paused", common.get("pause_reason"))
			_optional(lines, "Stalled", common.get("stall_reason"))
			lines.append(_row("Frame interval", _distribution(common.get("frame_ms"), "ms")))
			for connection: Dictionary in connections.slice(0, 2):
				lines.append(_row("RTT [%s]" % _value(connection.get("connection")), _distribution(connection.get("rtt_ms"), "ms")))
		"build":
			lines.append(_row("SDK", common.get("sdk")))
			lines.append(_row("Godot", common.get("godot")))
			lines.append(_row("Platform", common.get("os")))
			lines.append(_row("Renderer", common.get("renderer")))
			lines.append(_row("Internal test", common.get("internal_test")))
			lines.append(_row("Uptime", _quantity(common.get("uptime_ms"), 1000.0, "s")))
		"session":
			for pair: Array in [["State", "session"], ["Ready", "ready"], ["Game", "game_id"], ["World", "world_instance_id"], ["Resumed", "resumed"]]:
				lines.append(_row(pair[0], common.get(pair[1])))
		"players":
			lines.append(_row("Count", common.get("players")))
			var shown := 0
			for record: Dictionary in records:
				if not record.has("peer_id"): continue
				if shown == 8: break
				lines.append(_row("Peer %s" % _value(record.peer_id), record.get("name")))
				shown += 1
			if common.get("players") is int and common.players > shown: lines.append("  + %d more players" % (common.players - shown))
		"room":
			lines.append(_row("Room", common.get("room_id", common.get("room", common.get("session")))))
			for record: Dictionary in records:
				if record.has("room_id"):
					lines.append(_row("Phase / Mode", "%s / %s" % [_value(record.get("phase")), _value(record.get("mode"))]))
				if record.has("run_id"):
					lines.append(_row("Run", record.get("phase")))
					lines.append(_row("Map", record.get("map_id")))
			if common.has("members"):
				lines.append(_row("Occupancy", "%s / %s" % [_value(common.get("members")), _value(common.get("capacity"))]))
			lines.append(_row("Matchmaking", common.get("matchmaking")))
		"chat":
			for record: Dictionary in records:
				if record.has("scope"):
					lines.append(_row(_value(record.scope), "%s · cached %s" % [_value(record.get("available")), _value(record.get("cached_messages"))]))
			if lines.size() == 1: lines.append(_row("State", common.get("chat", common.get("session"))))
		"interaction":
			for pair: Array in [["Busy", "interaction_busy"], ["Offer", "offer"], ["Action", "action"], ["Enabled", "enabled"]]:
				lines.append(_row(pair[0], common.get(pair[1])))
			_optional(lines, "Reason", common.get("reason"))
		_:
			return result
	if command not in ["perf", "sync", "net"]: lines.append("  %s detail" % command)
	return "\n".join(lines)

static func _connection_rows(lines: Array[String], connections: Array[Dictionary], section: String) -> void:
	var shown := 0
	for connection: Dictionary in connections:
		var rows: Array[String] = []
		if section == "network":
			if _distribution(connection.get("rtt_ms"), "ms") != "unavailable": rows.append(_row("RTT", _distribution(connection.get("rtt_ms"), "ms")))
			if _valid_number(connection.get("packets_lost")): rows.append(_row("Lost packets", _number(connection.get("packets_lost"))))
			if _valid_number(connection.get("outbound_bytes_per_second")) or _valid_number(connection.get("inbound_bytes_per_second")):
				rows.append(_row("Observed up / down", "%s / %s" % [_quantity(connection.get("outbound_bytes_per_second"), 1024.0, "KiB/s"), _quantity(connection.get("inbound_bytes_per_second"), 1024.0, "KiB/s")]))
		else:
			if _valid_number(connection.get("corrections")): rows.append(_row("Corrections", "%s total / %s visible" % [_number(connection.get("corrections")), _number(connection.get("visible_corrections"))]))
		if rows.is_empty(): continue
		if shown == 2: break
		shown += 1
		lines.append("  [%s]" % _value(connection.get("connection")))
		lines.append_array(rows)

static func _sync_state(value: Variant) -> String:
	var label := _value(value)
	var meaning: Dictionary = {"HEALTHY": "progressing", "STALLED": "progress timeout", "PAUSED": "intentional pause", "RECOVERING": "restoring connection", "UNKNOWN": "not yet observable"}
	return "%s (%s)" % [label, meaning[label.to_upper()]] if meaning.has(label.to_upper()) else label

static func _explanation(command: String) -> String:
	var notes: Dictionary = {
		"perf": "Work is elapsed and may overlap; frame budget follows the FPS cap. Timings do not measure CPU utilization or remote server load.",
		"sync": "Age is a tick estimate; gaps are not loss. Draw wait is scheduling, not GPU. Update stalls: server/network cause unknown.",
		"status": "Ready: session readiness; No advance: since authority progressed; Frame interval is not CPU work. See net / sync / perf.",
		"net": "ENet loss is a protocol estimate; inbound queue is local, not retransmits. Missing counters stay unavailable.",
		"session": "Ready: session readiness; Resumed: resumed entry; IDs identify this game and World.",
		"players": "Current session roster; peer numbers are connection IDs, not account IDs.",
		"room": "Room phase and run phase are separate; occupancy is members / capacity.",
		"chat": "Availability is per scope; cached counts are local history, not unread messages.",
		"interaction": "Busy: request in progress; Enabled: current offer can be used; Reason explains blocking.",
		"build": "Local SDK, engine and runtime identity; Uptime is process lifetime, not connection age."
	}
	return str(notes.get(command, "")) + " unavailable = not observed/applicable, not zero."

static func _optional(lines: Array[String], label: String, value: Variant) -> void:
	if value is String and not value.is_empty() and value != "unavailable": lines.append(_row(label, value))

static func _row(label: String, value: Variant) -> String:
	return "  %-20s %s" % [label, _value(value)]

static func _value(value: Variant) -> String:
	if value == null or (value is String and value.is_empty()): return "unavailable"
	if value is bool: return "yes" if value else "no"
	return str(value).replace("\n", "\\n").replace("\r", "\\r").replace("\t", " ")

static func _number(value: Variant) -> String:
	if not (value is int or value is float) or not is_finite(float(value)) or value < 0: return "unavailable"
	return str(value) if value is int else ("%.1f" % value).trim_suffix(".0")

static func _quantity(value: Variant, divisor: float, unit: String) -> String:
	if not (value is int or value is float) or not is_finite(float(value)) or value < 0: return "unavailable"
	var scaled := float(value) / divisor
	var number := ("<0.001" if scaled > 0 and scaled < 0.001 else _detail_value(scaled)) if scaled > 0 and scaled < 0.1 else _number(scaled)
	return "%s %s" % [number, unit]

static func _distribution(value: Variant, unit: String) -> String:
	if not value is Dictionary or value.is_empty(): return "unavailable"
	if value.has("count") and (not (value.count is int or value.count is float) or value.count <= 0): return "unavailable"
	var parts: Array[String] = []
	for key: String in ["last", "p50", "p95"]:
		var number := _number(value.get(key))
		if number != "unavailable": parts.append(("" if key == "last" else key.to_upper() + " ") + number + " " + unit)
	return "  ·  ".join(parts) if not parts.is_empty() else "unavailable"

static func format_detail(result: String, command: String) -> String:
	var pattern := RegEx.new()
	pattern.compile('([a-zA-Z_][a-zA-Z_0-9]*)=("(?:\\\\.|[^"\\\\])*"|\\{[^}]*\\}|[^\\s]+)')
	var lines: Array[String] = [command.to_upper() + " / DETAIL"]
	for source_line: String in result.split("\n"):
		var matches := pattern.search_all(source_line)
		if matches.is_empty():
			lines.append("  " + source_line)
			continue
		if source_line.begins_with("connection="): lines.append("")
		for entry: RegExMatch in matches:
			var key := entry.get_string(1)
			var raw := entry.get_string(2)
			var parser := JSON.new()
			var value: Variant = parser.data if parser.parse(raw) == OK else raw
			var label := _detail_label(key)
			if value is Dictionary:
				lines.append("  " + label)
				var parts: Array[String] = []
				for metric: String in value:
					parts.append("%-26s" % ("%s %s" % [metric.to_upper() if metric in ["p50", "p95"] else metric.capitalize(), _detail_value(value[metric])]))
					if parts.size() == 3:
						lines.append("    " + "  ·  ".join(parts))
						parts.clear()
				if not parts.is_empty(): lines.append("    " + "  ·  ".join(parts))
				if value.is_empty(): lines.append("    unavailable")
			else:
				lines.append("  %-36s %s" % [label, _detail_value(value)])
		var tail := source_line.substr(matches[-1].get_end()).strip_edges()
		if not tail.is_empty(): lines.append("    " + tail)
	lines.append("  " + _explanation(command))
	lines.append("  %s raw  ·  original diagnostic fields" % command)
	return "\n".join(lines)

static func _detail_value(value: Variant) -> String:
	if value is float and is_finite(value):
		return ("%.3f" % value).trim_suffix("000").trim_suffix("00").trim_suffix("0").trim_suffix(".")
	return _value(value)

static func help_text(commands: Dictionary, detailed: bool) -> String:
	var lines: Array[String] = ["HELP"]
	if detailed:
		for item: Array in [["info", "All diagnostic summaries"], ["status", "Session and sync overview"], ["net", "Unified performance, sync and delivery view"], ["sync", "Alias of perf"], ["perf", "Unified performance, sync and delivery view"], ["session", "Session and World identity"], ["players", "Current session roster"], ["room", "Room, run and matchmaking"], ["chat", "Chat availability and cached counts"], ["interaction", "Current prompt and blocked reason"], ["build", "SDK and runtime versions"], ["log", "Capture: warnings / all / off"], ["clear", "Clear local output"], ["help", "Command reference"]]:
			lines.append("  %-20s %s" % [item[0], item[1]])
	else:
		lines.append("  Diagnostics    info  status  net  sync  perf")
		lines.append("  Session        session  players  room")
		lines.append("  Capabilities   chat  interaction  build")
		lines.append("  Console        help  log  clear")
	if not commands.is_empty():
		lines.append("  Game commands")
		var names := commands.keys()
		names.sort()
		for name: String in names:
			lines.append("    %-20s %s" % [name, _value(commands[name].help)] if detailed else "    " + name)
	lines.append("  <command> detail  ·  expanded view     <command> raw  ·  exact fields")
	lines.append("  perf / sync / net: live 1s refresh  ·  q: return to prompt")
	lines.append("  Tab complete  ·  Up/Down history  ·  PgUp/PgDn scroll  ·  Esc close")
	return "\n".join(lines)

static func _detail_label(key: String) -> String:
	if key == "stall_seconds": return "Stall threshold (s)"
	if key == "progress_age_ms": return "Since authority advanced (ms)"
	if key == "authority_tick": return "Last observed authority tick"
	if key == "input_progress_age_ms": return "Outstanding input ACK age (ms)"
	var words: PackedStringArray = []
	for word: String in key.split("_"):
		if word in ["rtt", "fps", "sdk", "cpu", "id", "ids", "os"]: words.append(word.to_upper())
		elif word == "ms": words.append("(ms)")
		else: words.append(word.capitalize())
	return " ".join(words)

static func _milliseconds(value: Variant) -> String:
	if not (value is int or value is float) or not is_finite(float(value)) or value < 0: return "unavailable"
	if value > 0 and value < 0.001: return "<0.001 ms"
	return _detail_value(value) + " ms"

static func _timing_distribution(value: Variant) -> String:
	if not value is Dictionary or value.is_empty(): return "unavailable"
	if value.has("count") and (not (value.count is int or value.count is float) or value.count <= 0): return "unavailable"
	var parts: Array[String] = []
	for key: String in ["last", "p50", "p95"]:
		var number := _milliseconds(value.get(key))
		if number != "unavailable": parts.append(("" if key == "last" else key.to_upper() + " ") + number)
	return "  ·  ".join(parts) if not parts.is_empty() else "unavailable"

# Compact evidence, not a classifier that guesses a remote server's health.
static func _valid_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= 0

static func _percentile(value: Variant, key: String, unit: String) -> String:
	if not value is Dictionary or value.get("count", 0) <= 0: return "unavailable"
	return _quantity(value.get(key), 1.0, unit)

static func _ratio(value: Variant) -> String:
	if not _valid_number(value): return "unavailable"
	var percent := float(value) * 100.0
	if percent > 0 and percent < 0.001: return "<0.001%"
	if percent > 0 and percent < 0.1: return _detail_value(percent) + "%"
	return "%.1f%%" % percent

static func _replay_p95(connections: Array[Dictionary]) -> String:
	var largest := -1.0
	for entry: Dictionary in connections:
		var distribution: Variant = entry.get("replay_elapsed_ms")
		if not distribution is Dictionary: continue
		if distribution.get("count", 0) > 0 and _valid_number(distribution.get("p95")):
			largest = maxf(largest, float(distribution.p95))
	return _milliseconds(largest)

static func _work_hint(common: Dictionary, connections: Array[Dictionary]) -> String:
	var budget: Variant = common.get("frame_budget_ms")
	var frame: Dictionary = common.get("frame_time_ms", {}) if common.get("frame_time_ms") is Dictionary else {}
	var reasons: Array[String] = []
	var tick_budget: Variant = common.get("tick_interval_ms")
	var tick: Dictionary = common.get("network_tick_elapsed_ms", {}) if common.get("network_tick_elapsed_ms") is Dictionary else {}
	if _valid_number(tick_budget) and tick_budget > 0 and tick.get("count", 0) > 0 and _valid_number(tick.get("p95")) and tick.p95 > tick_budget:
		return "OVER BUDGET: simulation tick"
	if _valid_number(budget) and budget > 0:
		for pair: Array in [["Process", "engine_process_max_ms"], ["Physics", "engine_physics_max_ms"]]:
			if _valid_number(common.get(pair[1])) and common[pair[1]] > budget: reasons.append(pair[0])
		for entry: Dictionary in connections:
			var replay: Variant = entry.get("replay_elapsed_ms")
			if not replay is Dictionary: continue
			if replay.get("count", 0) > 0 and _valid_number(replay.get("p95")) and replay.p95 > budget:
				reasons.append("Replay"); break
		if not reasons.is_empty(): return "OVER BUDGET: " + "/".join(reasons) + " (elapsed)"
		if frame.get("count", 0) > 0 and _valid_number(frame.get("p95")) and frame.p95 > budget * 1.2:
			return "frame slow; CPU/GPU cause unknown"
	if _valid_number(common.get("backlog_ticks")) and common.backlog_ticks > 0: return "simulation backlog"
	if _valid_number(common.get("hitches")) and common.hitches > 0: return "frame hitches observed; check timings"
	return "no over-budget evidence" if frame.get("count", 0) > 0 and _valid_number(budget) else ("no tick overload; frame budget unknown" if tick.get("count", 0) > 0 and _valid_number(tick_budget) and tick_budget > 0 else "waiting for timings")

static func _stream_rows(lines: Array[String], streams: Array[Dictionary], total: int, omitted: int) -> void:
	if streams.is_empty(): lines.append(_row("Player / World", "unavailable"))
	for stream: Dictionary in streams.slice(0, 2):
		var label := str(stream.get("lag_stream", "stream"))
		lines.append(_row(label, "seq %s; tick %s/%s; no update %s" % [_number(stream.get("latest_sequence")), _number(stream.get("local_tick")), _number(stream.get("authority_tick")), _quantity(stream.get("progress_age_ms"), 1000.0, "s") + ("; STALLED (cause unknown)" if _valid_number(stream.get("progress_age_ms")) and stream.progress_age_ms >= 3000 else "")]))
		lines.append(_row("  Age / gaps / stale", "%s / %s / %s" % [_signed_age(stream.get("tick_age_estimate_ms")), _number(stream.get("unobserved_sequence_steps")), _number(stream.get("stale_or_duplicate"))]))
		var apply := _percentile(stream.get("processing_ms"), "p95", "ms")
		var draw := _percentile(stream.get("received_to_draw_ms"), "p95", "ms")
		if apply != "unavailable": lines.append(_row("  Apply P95", apply))
		if draw != "unavailable": lines.append(_row("  Draw wait P95", draw + ("; HIGH draw wait" if _distribution_above(stream.get("received_to_draw_ms"), 40.0) else "")))
		var interval := _percentile(stream.get("arrival_interval_ms"), "p95", "ms")
		if interval != "unavailable": lines.append(_row("  Receive gap P95", interval))
	if total > 2 or omitted > 0: lines.append("  + %d more streams; %d omitted by monitoring" % [maxi(0, total - 2), omitted])

static func _distribution_above(value: Variant, limit: float) -> bool:
	return value is Dictionary and value.get("count", 0) > 0 and _valid_number(value.get("p95")) and value.p95 > limit

static func _link_rows(lines: Array[String], streams: Array[Dictionary], total: int) -> void:
	if streams.is_empty(): lines.append(_row("RTT", "waiting for link samples"))
	for link: Dictionary in streams.slice(0, 2):
		var rtt: Variant = link.get("rtt_ms")
		var parts: Array[String] = ["RTT " + (_milliseconds(rtt) if _valid_number(rtt) else "waiting")]
		if link.get("coverage") == "webrtc_probe":
			for entry: Array in [["jitter", "rtt_jitter_ms"], ["age", "sample_age_ms"]]:
				if _valid_number(link.get(entry[1])): parts.append(entry[0] + " " + _milliseconds(link[entry[1]]))
			if _valid_number(link.get("probe_timeout_ratio")): parts.append("probe timeout " + _ratio(link.probe_timeout_ratio))
		else:
			if _valid_number(link.get("rtt_variance_ms")): parts.append("variance " + _milliseconds(link.rtt_variance_ms))
			if _valid_number(link.get("packet_loss_ratio")): parts.append("loss " + _ratio(link.packet_loss_ratio))
		if _valid_number(link.get("buffered_bytes")): parts.append("channel buffer " + _quantity(link.buffered_bytes, 1024.0, "KiB"))
		if link.has("native_send_queue_availability"):
			parts.append("native pending " + _native_pending_text(link.native_send_queue_availability, link.get("native_pending_bytes")))
		if _valid_number(rtt) and rtt >= 250: parts.append("HIGH RTT")
		if _valid_number(link.get("packet_loss_ratio")) and link.packet_loss_ratio >= 0.01: parts.append("loss observed")
		lines.append(_row(str(link.get("lag_stream", "link")), "; ".join(parts)))
		if link.has("server_sctp"):
			lines.append(_row("  Server SCTP", server_sctp_text(link)))
	if total > 2: lines.append("  + %d more links" % (total - 2))

static func _native_pending_text(availability: Variant, pending: Variant) -> String:
	# The raw console's JSON parser represents integral byte counts as floats.
	if availability == "available" and _valid_number(pending) and pending == floor(float(pending)):
		return "available " + _quantity(pending, 1024.0, "KiB")
	return "unsupported" if availability == "unsupported" else "unavailable"

static func server_sctp_text(link: Dictionary) -> String:
	var status: Variant = link.get("server_sctp")
	if status not in ["available", "stale"] or not _valid_number(link.get("cwnd")) or not _valid_number(link.get("flight_size")):
		return "unavailable"
	var text := "cwnd %s B / flight_size %s B" % [_number(link.cwnd), _number(link.flight_size)]
	if _valid_number(link.get("sctp_sample_age_upper_bound_ms")):
		text += ", age ≤ " + _milliseconds(link.sctp_sample_age_upper_bound_ms)
	if status == "stale": text += " (stale)"
	return text


static func _signed_age(value: Variant) -> String:
	if not value is Dictionary or value.get("count", 0) <= 0: return "unavailable"
	var age: Variant = value.get("p95")
	if not (age is int or age is float) or not is_finite(float(age)): return "unavailable"
	return "%.1f ms" % float(age)
