extends RefCounted
## The Host is the sole authority for play access. Never retain an approval
## on disk or submit an independent item purchase for the same journey.


func check(stage: String) -> bool:
	return await GameWave.reach_checkpoint(stage)


func rehearsal() -> bool:
	return false
