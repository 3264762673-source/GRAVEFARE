"""Bind offline fields and retain the camera, gameplay and animation terms."""

from pathlib import Path
import re

DATA = "assets/client/greyline/mobile/"
TABLES = {
    "nave_ink": DATA + "NaveInk.png",
    "works": DATA + "WorksAtlas.png",
    "room_slices": DATA + "RoomReturn.png",
    "kiln_deck": DATA + "KilnDeck.png",
    "jet_cards": DATA + "JetCards.png",
}
ROOM = "game/seven/alloy/room.gdshaderinc"
HALL = "game/greyline/hall/"
VENT = "effects/grey_blast/vent.gdshader"
STEAM = "effects/grey_steam/steam.gdshader"
SOURCES = Path(__file__).with_name("mobile")


def snippet(name):
    return (SOURCES / (name + ".gdshaderinc.in")).read_text()


def substitute(code, start, end, replacement):
    """Require named boundaries so authoring changes never silently disable a bake."""
    first = code.index(start)
    last = code.index(end, first + len(start))
    return code[:first] + replacement + "\n" + code[last:]


def shared(root, family):
    if family in ("paint", "enemy", "armor"):
        room = (root / ROOM).read_text()
        # Direction, moving highlights and shell response remain live.
        return snippet("room") + room[room.index("vec3 alloy_direction()"):]
    if family == "iron":
        return "uniform sampler2D kiln_deck : filter_linear_mipmap, repeat_disable;"
    if family == "spray":
        return snippet("jet")
    return ""


def table(path, group):
    if group in ("nave", "windows"):
        return "nave_ink"
    if group == "atlas":
        return "works"
    if group in ("armor", "enemy", "paint"):
        return "room_slices"
    if path in (HALL + "wet_iron.gdshader", HALL + "cast.gdshader"):
        return "kiln_deck"
    if path in (VENT, STEAM):
        return "jet_cards"
    return None


def simplify(path, code):
    if path == "game/greyline/nave/ground.gdshader":
        code = substitute(code, "float pane(", "float reflection_visibility(", snippet("nave"))
        # The shipped twill replaces the analytic weave. Keep view-dependent
        # glints, the existing carpet footprint and the window switch.
        begin = code.index("float reflection_visibility(")
        code = code[:begin] + substitute(code[begin:], "vec3 twill(", "void fragment()", "")
        code = substitute(code, "vec2 win =", "float stair =", """
        float aa = clamp(length(fwidth(p.xz)),.001,.18);
        vec3 imprint = deck_ink((p.xz-vec2(2.))/vec2(56.,50.),vec2(0.));
        float entrance = plane == 1 ? relay_sun(p)*(.18+.82*relay_bars(relay_pane(p),.105+aa*.9)) : imprint.b;
        float sun = relay_window ? daylight*entrance*broad : 0.;
        vec3 key = RELAY_SKY;
        float fill = imprint.g*(1.-smoothstep(2.05,4.15,p.y));""")
        code = substitute(code, "vec2 piers=", "vec3 ref=", "ao *= imprint.r;")
    elif path == "game/greyline/nave/canopy.gdshader":
        code = substitute(code, "vec3 bearing_glass(", "void fragment()", """
        uniform sampler2D nave_ink : filter_linear_mipmap, repeat_disable;
        vec3 bearing_glass(vec2 q,float clarity,float west) {
            vec2 point = (q-vec2(2.))/vec2(48.,12.);
            vec2 uv = (8.+clamp(point,vec2(0.),vec2(1.))*vec2(496.,240.))/1024.;
            vec2 width = fwidth(point)*vec2(496.,240.);
            float lod = clamp(log2(max(.001,max(width.x,width.y))),0.,3.);
            vec3 east = textureLod(nave_ink,vec2(.5,.75)+uv,lod).rgb;
            vec3 near_side = textureLod(nave_ink,vec2(.5)+uv,lod).rgb;
            return mix(east,near_side,west)*(.45+.618*clarity);
        }""")
    elif path == HALL + "wet_iron.gdshader":
        code = substitute(code, "bool ironwork=", "vec3 cast_light=", snippet("deck"))
        code = substitute(code, "*(.34+.51*wear.w", ";", "*.7")
        code = substitute(code, "float oxide_mask = max(age,", "METALLIC =", """
        NORMAL = pitted(VERTEX,NORMAL,(rough+scale*.5)*.002*(1.-wet*.83));""")
        code = substitute(code, "float bay(vec2", "void vertex()", "")
        code = re.sub(r"uniform sampler2D (iron|stone) :[^;]*;", "", code)
        code = substitute(code, "vec4 weather_at(", "vec3 pitted(", "")
    elif path == HALL + "cast.gdshader":
        code = substitute(code, "vec2 uv = UV*0.91;", "float patina =", """
        vec2 face_uv = UV*.08;
        vec2 dx = dFdx(face_uv), dy = dFdy(face_uv);
        float mip = clamp(.5*log2(max(dot(dx,dx),dot(dy,dy))*984064.+.00001),0.,4.);
        vec4 stock = textureLod(kiln_deck,vec2(.5)+(fract(face_uv)*992.+16.)/2048.,mip);
        vec3 grit = vec3(stock.r);
        float rough = stock.g;
        float natural = stock.b;
        float streak = economy ? rough : stock.a;""")
        code = re.sub(r"uniform sampler2D (surface_texture|pit) :[^;]*;", "", code)
    elif path == STEAM:
        code = substitute(code, "swirl = vec2(seed", "float thermal =", """
        swirl = vec2(fract(lane+seed*1.4+clock*mix(.16+.08*seed,.46,jet))*16.,seed<.5 ? -1. : 1.);""")
        code = substitute(code, "float curl = texture(vortices", "}", """
        vec4 card = jet_pair(vec2(swirl.y*UV.x,UV.y),vec2(shape.y*.5,0.),swirl.x,true);
        ALBEDO = tint*(card.r*1.5625);
        ALPHA = shape.x*card.a;""")
        code = re.sub(r"uniform sampler2D vortices[^;]*;", "", code)
    elif path == VENT:
        code = substitute(code, "eddy = UV *", "}", "eddy = vec2(life*15.,seed<.5 ? -1. : 1.);")
        code = substitute(code, "float cell = texture(convection", "} else if (kind < 4.5)", """
        vec4 card = jet_pair(vec2(eddy.y*UV.x,UV.y),vec2(kind<2.5 ? .5 : 0.,.5),eddy.x,false);
        float lit = smoothstep(-.65,.72,dot(vec3(UV*1.28,max(0.,1.-1.45*r2)),inward));
        cover *= card.a;
        pigment *= (card.r*1.6)*(.81+.33*lit);
        pigment += vec3(.75,.31,.09)*heat*card.g*(.65+.71*lit);
        pigment += vec3(.44,.26,.13)*heat*heat*card.a;
        pigment += vec3(.25,.21,.17)*card.b*(.16+.84*flare);""")
    return code
