class_name RuntimeChatConnection
extends RefCounted

## Internal runtime-only connection material; never serialized to game clients.
var url := ""
var credential := ""
var binding: RuntimeBinding
