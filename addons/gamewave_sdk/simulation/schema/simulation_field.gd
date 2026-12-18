@tool
class_name SimulationField
extends Resource

## Internal, generated fixed-field codec descriptor.
@export var field_name: String = ""
@export var variant_type: int = TYPE_NIL
@export var nullable: bool = false
@export var bounds: PackedFloat64Array = PackedFloat64Array()
@export var enum_values: PackedInt64Array = PackedInt64Array()
@export var record_schema: SimulationSchema
@export var element: SimulationField
@export var array_bounds: Vector2i = Vector2i(-1, -1)


func descriptor() -> Array:
	var result: Array = [field_name, variant_type, nullable, Array(bounds), Array(enum_values)]
	# Keep existing scalar descriptors and fingerprints unchanged.
	if record_schema != null: result.append([record_schema.type_id, record_schema.fingerprint])
	if element != null: result.append([array_bounds.x, array_bounds.y, element.descriptor()])
	return result
