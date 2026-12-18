## @experimental: Optional custom 3D movement source.
## Detached native round source geometry for one custom movement evaluation.
## Contains values only; mutations cannot change canonical shapes or later calls.
class_name CollisionMotionSource3D
extends RefCounted

## The exact authored native primitive class.
enum Kind {
    ## Native SphereShape3D.
    SPHERE,
    ## Native CapsuleShape3D.
    CAPSULE,
}
## Source id for deterministic ties; full scoped identity remains frame.source.
## This scalar grants no entity access.
var entity_id: int
## Source primitive class before applying its local transform.
var kind: Kind = Kind.SPHERE
## Authored native radius, without quantization.
var radius: float
## Native capsule height, or the sphere diameter.
var height: float
## Authored native collision margin.
var margin: float
## Authored native solver bias.
var custom_solver_bias: float
## Source shape's local transform relative to its motion pose.
var transform: Transform3D = Transform3D.IDENTITY
