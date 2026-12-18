## Internal read-only profile source for Character presentation.
## Authoritative account and storage handles remain server-side in GamePlayer.
@abstract
class_name PlayerProfileSource
extends RefCounted

## Internal read with the source owner's existing cancellation and cache rules.
@abstract func get_profile(refresh := false) -> UserProfileResult

## Internal presentation read. Implementations may use a different appearance source.
func _get_character_profile(refresh: bool, _allowed_asset_hosts: PackedStringArray) -> UserProfileResult:
	return await get_profile(refresh)
