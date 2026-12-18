class_name PlatformRuntimeClient
extends RefCounted

## Client-side facade for joining the dedicated game runtime.
## The admission credential is kept inside the SDK and is sent by request_admission().

var _protocol: Node
var _join_credential := ""

func _init(protocol: Node) -> void:
	_protocol = protocol

func set_join_credential(value: Variant) -> void:
	_join_credential = JSON.stringify(value) if value is Dictionary else str(value)

func clear_join_credential() -> void:
	_join_credential = ""

## Local identity and incarnation are debug fixtures, never authenticated credentials.
func request_admission(display_name: String = "", local_user_id: String = "", local_client_instance_id: String = "") -> void:
	if is_instance_valid(_protocol):
		var credential := _join_credential
		if OS.is_debug_build() and credential.is_empty() and not local_user_id.is_empty():
			var fixture := {"local_user_id": local_user_id}
			if not local_client_instance_id.is_empty():
				fixture["local_client_instance_id"] = local_client_instance_id
			credential = JSON.stringify(fixture)
		_protocol.request_admission(display_name, credential)
