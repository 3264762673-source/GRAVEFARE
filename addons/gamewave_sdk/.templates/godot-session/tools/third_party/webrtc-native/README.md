# Vendored WebRTC dependency

The unmodified `godot-extension-webrtc_native-1.2.1-stable.zip` is the upstream
[webrtc-native 1.2.1-stable release](https://github.com/godotengine/webrtc-native/releases/tag/1.2.1-stable).
Its SHA-256 is
`f37d03da03da3ff0d092542a04586644f889135cb7a1c3566ad57513203a553b`.
The archive retains the upstream licenses and notices.

Git LFS stores this archive. SDK source packages and initialized World projects
include its actual bytes so `tools/install_webrtc_native.sh` needs no network.
The URL in `tools/webrtc-native.version` records provenance and remains usable by
older installers; the current installer reads only `ARCHIVE_FILE`.

To update the dependency, review the upstream release and license, replace the
archive, update its filename/version/hash in `tools/webrtc-native.version` and
the tracked path in `.gitignore`, and validate offline installation and exports.
Coordinate the version with Runtime Host before publication. Export presets
exclude `tools/*`; Server Pack keeps the extension descriptor while Runtime Host
supplies the native libraries.
