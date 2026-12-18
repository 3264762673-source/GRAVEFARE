"""Turn the Belfry crank parts around local Y. Dimensions are in metres."""

from math import cos, pi, sin


def _turn(profile, segments):
    """Walk the outer profile from the negative to positive axle end."""
    circles = [[(r*cos(i*2*pi/segments), h, r*sin(i*2*pi/segments))
                for i in range(segments)] for h, r in profile]
    faces = []
    for i in range(segments):
        j = (i+1) % segments
        faces.append(((0, profile[0][0], 0), circles[0][i], circles[0][j]))
        for a, b in zip(circles, circles[1:]):
            faces.extend([(a[i], b[i], b[j]), (a[i], b[j], a[j])])
        faces.append(((0, profile[-1][0], 0), circles[-1][j], circles[-1][i]))
    return faces


def _symmetric(end, segments):
    return _turn([(-y, r) for y, r in reversed(end)] + end, segments)


def shaft():
    # The collar seats in the drum and the neck stops inside the cross grip.
    return _turn([(-.230, .047), (-.145, .047), (-.135, .060), (-.088, .060),
                  (-.080, .052), (-.073, .052), (-.068, .045), (-.065, .036),
                  (.136, .032), (.149, .044), (.155, .046), (.176, .046),
                  (.185, .039), (.230, .039)], 12)


def grip():
    # Two rolled shoulders separated by a narrow cut, with dished end caps.
    # Leave the middle unsplit so the join does not shimmer at grazing angles.
    return _symmetric([(.058, .054), (.068, .058), (.078, .058),
                       (.085, .052), (.111, .052), (.116, .058),
                       (.125, .058), (.132, .069), (.158, .069),
                       (.170, .057), (.170, .040), (.163, .033)], 16)


def hub():
    return _symmetric([(.048, .112), (.056, .120), (.077, .120),
                       (.085, .112), (.085, .085), (.077, .078),
                       (.077, .058), (.090, .049)], 20)


def guide():
    """Folded red channel behind the original pivot and split brass dial."""
    def rim(x, y, cut, z):
        return [(a, b, z) for a, b in (
            (x, y-cut), (x-cut, y), (cut-x, y), (-x, y-cut),
            (-x, cut-y), (cut-x, -y), (x-cut, -y), (x, cut-y))]
    layers = [rim(.070, .340, .031, -.030),
              rim(.080, .350, .035, -.017),
              rim(.080, .350, .035, .018),
              rim(.071, .341, .030, .030),
              rim(.049, .322, .026, .030),
              rim(.042, .315, .021, .020)]
    faces = []
    for i in range(8):
        j = (i+1) % 8
        for a, b in zip(layers, layers[1:]):
            faces.extend([(a[i], a[j], b[j]), (a[i], b[j], b[i])])
    for i in range(1, 7):
        a, b = layers[0], layers[-1]
        faces.extend([(a[0], a[i+1], a[i]), (b[0], b[i], b[i+1])])
    return faces
