#!/bin/bash
# Render the two original vector masters with macOS ImageIO and iconutil.
# The first argument always points to a new or empty build directory.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
out="${1:?Specify a temporary output directory.}"
test "$#" -eq 1
test ! -L "$out"
mkdir -p "$out"
out="$(cd "$out" && pwd -P)"
first="$(/usr/bin/find "$out" -mindepth 1 -maxdepth 1 -print -quit)"
if test -n "$first"; then
    echo "Choose an empty icon directory." >&2
    exit 1
fi
set_dir="$out/Seven.iconset"
mkdir "$set_dir"
render_plate() {
    local source="$1" size="$2" destination="$3"
    /usr/bin/sips -s format png -z "$size" "$size" "$here/$source.svg" --out "$destination" >/dev/null
    test -s "$destination"
}
for n in 16 32 128 256 512; do
    render_plate seven-mac "$n" "$set_dir/icon_${n}x${n}.png"
    render_plate seven-mac "$((n*2))" "$set_dir/icon_${n}x${n}@2x.png"
done
/usr/bin/iconutil -c icns -o "$out/Seven.icns" "$set_dir"
cp "$set_dir/icon_128x128.png" "$out/index.icon.png"
render_plate seven-touch 180 "$out/index.apple-touch-icon.png"
exec python3 -B "$here/verify.py" "$out"
