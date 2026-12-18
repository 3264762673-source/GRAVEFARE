## Internal single owner pointer shared with server-side resident RPC endpoints.
## SessionServer retains its typed compatibility property over this same storage.
## The client can load this contract without parsing server implementation.
class_name SessionServerOwner
extends RefCounted

static var current: Node
