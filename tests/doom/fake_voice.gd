extends Node
## Minimal voice stub for HUD subtitle checks: only the AUD-03 line_started signal.

signal line_started(protagonist: StringName, line_id: StringName, text: String)
