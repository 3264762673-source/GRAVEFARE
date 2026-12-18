extends WorldPersistence

## Game supplies its schema/actor adapter; SDK owns World persistence lifecycle.
## On the platform each record belongs to the selected World and account; keep
## account-wide progress (currency, inventory, unlocks) in a Player Store.
const Adapter := preload("res://game/progress_adapter.gd")

func _init() -> void:
    adapter = Adapter.new()
