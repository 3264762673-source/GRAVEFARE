extends SimCommand

## Shared by damageable models; collision alone does not authorize damage.
@export_range(1, 100) var amount: int = 10
