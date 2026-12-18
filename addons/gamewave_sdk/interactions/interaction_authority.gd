## Internal server-side receiver contract for the resident interaction endpoint.
## Shared client RPC metadata does not load authoritative player handles.
@abstract
class_name InteractionAuthority
extends Node

## Internal subscription dispatch; the service retains ownership validation.
@abstract func subscribe(peer: int, token: String, generation: int, ready: bool) -> void
## Internal command dispatch; the service retains all interaction rules.
@abstract func receive(peer: int, token: String, lease: String, serial: int, wire: Dictionary) -> void
