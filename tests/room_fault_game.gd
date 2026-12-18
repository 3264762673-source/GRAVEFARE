extends "res://examples/rooms/coop_game.gd"

func prepare(run: RoomRun) -> SessionResult:
	if run.plan.data().get("slow_prepare") == true:
		print("ROOM_FAULT_PREPARE_BEGIN " + run.id)
		await get_tree().create_timer(float(run.plan.data().get("prepare_seconds", 0.8))).timeout
		print("ROOM_FAULT_PREPARE_DONE " + run.id)
	return SessionResult.success()
