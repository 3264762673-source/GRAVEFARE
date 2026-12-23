# South Bank at night

The single displaced beach mesh spans both wet sand and open water. Its
ground material blends the original sand, shingle and wave maps across the
moving wash line in film time. Splitting it would introduce a seam in that
transition. The sea and its bed remain part of the marked ground.

## Narrow surface exceptions in FrontLine

* `NightSky` is the procedural landward hemisphere at the original 134 m
  boundary. Its depth keeps the distant playable rail yard out of the port
  skyline during the turn. The sea is open to the active environment sky.
  Both use `calder_clouds.gdshaderinc` for the same moon and storm clouds.
  Texturing this sky like a solid object would pin detail to its mesh.
* `SaltMist1` through `SaltMist5` are translucent banks of wind-blown spray.
  Each card extends across the sea to avoid exposing a screen edge in the
  crane move. The shader `salt_mist.gdshader` controls alpha and drift using
  the production clock. These visible layers do not write depth or form a
  solid surface over the textured shoreline.
* `Port/Smoke1` through `Smoke5` are translucent, depth-write-disabled
  harbour plumes. Their cards represent the extents of moving smoke and
  embers. Their procedural density, flame, feathered alpha and drift come
  from `harbour_smoke.gdshader`. An opaque wall texture would show a rectangle.
* `Port/DialLights` and `Port/AviationLights` are unshaded high-intensity
  marker lights. They trace the clock graduation marks and hands, the arch
  and the distant red obstacle beacons. Their narrow lines and dots read as
  luminous points at the film camera's scale. Surface variation on these
  lights would interfere with their colour and the continuity of the dial.
  The underlying clock, shell, steel truss and buildings use textured
  materials and are separate batches.
