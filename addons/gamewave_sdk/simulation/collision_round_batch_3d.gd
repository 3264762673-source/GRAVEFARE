## @experimental: Detached packed sphere/capsule footprint candidates.
## For custom backends that interpret these primitives as horizontal circles.
## Centers include the model pose and local profile transform; radii are authored
## shape parameters, without scale. Unsupported or scripted shapes are explicit.
class_name CollisionRoundBatch3D
extends RefCounted

## True only for native round primitives with ordinary SDK surface metadata.
## False carries no partial results; use the ordinary collider query as fallback.
var complete: bool:
    get: return _complete
## Candidate count. Indices accepted by entity/id are in [0, count).
var count: int:
    get: return _contacts.size()
## Detached backend-owned world-space centers in stable collider-query order.
## Editing this buffer cannot change engine geometry or private contact metadata.
var centers: PackedVector3Array:
    get: return _centers
## Detached backend-owned authored radii, preserving Variant float precision.
## Keep this buffer aligned with centers and count when editing it.
var radii: PackedFloat64Array:
    get: return _radii
var _complete:=true
var _centers:=PackedVector3Array()
var _radii:=PackedFloat64Array()
var _contacts: Array[PhysicsContact3D]=[]

## Return a detached scoped reference for a valid candidate index.
func entity(index: int) -> EntityRef:
    return _contacts[index].entity.copy()

## Return the entity ID without allocating a reference; scope stays in entity().
func entity_id(index: int) -> int:
    return _contacts[index].entity.id

## Return the captured contents bit mask for a valid candidate index.
func contents_mask(index: int) -> int:
    return _contacts[index].contents
