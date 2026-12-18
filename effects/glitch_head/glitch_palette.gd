class_name GlitchPalette
extends Resource
## Colours of the glitch head / screen family for one chapter. Edit palettes/chapter1.tres and
## palettes/chapter2.tres in the editor; GlitchHead, ScreenGlitch and GlitchShards read them.

@export var normal: Color = Color("#35e8ff")
@export var ghost: Color = Color("#ff2ad6")
@export var alert: Color = Color("#ff2a3a")
@export var alert_ghost: Color = Color("#ffd23a")
@export var executable: Color = Color("#3dff6a")
@export var executable_ghost: Color = Color("#ffffff")
## Keyboard warrior screen text (red in both chapters, per target art B).
@export var keyboard: Color = Color("#ff3b30")
## Colossus LOADING screen.
@export var loading: Color = Color("#7dff5a")
## Shard colours picked at random per particle.
@export var shards: Gradient
## Background fill of opaque screens (multiplied by the text colour in the shader).
@export_range(0.0, 0.5) var screen_bg: float = 0.07
