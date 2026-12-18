extends RefCounted
## Test stub for SQ-AUD: the static rarity() API of game/squad/run/upgrade_catalog.gd (SQ-RUN),
## used only when that file is not in the branch under test. Rarities copied from SQ-RUN.

const RARITY: Dictionary = {
	&"overclock_chip": 0, &"sharpen_algo": 0, &"sprint_patch": 0, &"repair_script": 0,
	&"firewall_shard": 0, &"bounce_protocol": 0, &"chain_lightning": 1, &"leech_process": 1,
	&"cooldown_cache": 1, &"burst_pack": 1, &"infinite_loop": 2, &"mirror_clone": 2,
}


static func rarity(id: StringName) -> int:
	return int(RARITY.get(id, 0))
