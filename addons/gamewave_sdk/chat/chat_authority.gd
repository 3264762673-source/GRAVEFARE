## Internal server-side receiver contract for the resident chat RPC endpoint.
## The client endpoint depends on this contract without loading session authority.
@abstract
class_name ChatAuthority
extends Node

## Internal subscription dispatch; the concrete service retains admission checks.
@abstract func subscribe(peer: int, token: String) -> void
## Internal command dispatch; the concrete service retains validation and policy.
@abstract func receive(peer: int, token: String, lease: String, serial: int, scope: int, target: String, epoch: int, text: String) -> void
## Internal history dispatch; authorization remains with the concrete service.
@abstract func fetch_history(peer: int, token: String, lease: String, serial: int, scope: int, target: String, epoch: int, before: String, limit: int) -> void
