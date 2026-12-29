# Seven's station stamp

The macOS plate has a clear margin and a cast-metal rim. The touch plate fills the tile so the phone can apply its own mask. Both use the split clock bezel, bent rail and brass seven from the train. Keep these two vector sources in the frozen tools tree, outside the client and server packs.

## Render inside the private build

Run the existing project preparation and World checks from the project README. In the private packaging copy, use an empty folder for each icon render. Only macOS system tools and Python 3 are needed.

```sh
tool=tools/field/insignia
icons="$(mktemp -d "$PWD/tmp/seven-icons.XXXXXX")"
bash "$tool/render.sh" "$icons"
```

Expect `SEVEN_ICON_RESULT web=2 native=10 failures=0`. Inspect the 16, 32 and 512 pixel plates and the 180 pixel touch tile. A second invocation refuses a nonempty folder.

* Put `Seven.icns` in `Last Train Out.app/Contents/Resources`. Set `CFBundleIconFile` to `Seven.icns` and `CFBundleDevelopmentRegion` to `en`. Retain the existing bundle identifier and save location. Keep the public title and copyright consistent with Last Train Out.
* Finish all sealed files before signing. Preserve the release builder's signing and strict verification steps. If the packaging code builds nested executables independently, sign the inner runtime before the final app. Never patch a signed delivery.
* Use the generated `index.icon.png` and `index.apple-touch-icon.png` as the two Web ZIP members beside `index.html`. Preserve `index.png` and the complete World loader and chunk checks.

## Verify the archived and extracted builds

Use the World root that contains the manifest and actual pack, the new private export directory, and a separate folder the release checks already extracted from the archived Mac ZIP. Both Mac directories should contain the app, README and Chinese subtitle launcher. No new copy is made here.

```sh
python3 -B "$tool/verify.py" "$icons" \
    --world "$world" --staging "$out/Last Train Out" \
    --mac-zip "$out/Last Train Out-macOS-arm64.zip" \
    --web-zip "$out/Last Train Out-Web.zip" --extracted "$standalone"
```

Require a single `SEVEN_PACKAGE_RESULT` with `mac=1 extracted=1 web=1` and `failures=0`. Before extraction, omit `--extracted` for an initial check. The marker will report `extracted=0`.

The verifier is read-only. It checks every Mac archive member against its staged file, including executable flags. It checks both app signatures, each arm64 runtime's nested seal, the icon and World PCK digests in CodeResources, the subtitle launcher, and the two linked Web icons. A local ad-hoc signature provides integrity. It carries no Developer ID or notarization.

The final desktop check still needs actual launches in isolated homes. Start the extracted app and the subtitle command from a different working directory with spaces and Chinese characters in its path. Verify offline menu entry, English audio, both subtitle choices, a new game, checkpoint recovery and normal exit. Check the launched application's icon in Finder and the Dock. Keep release logs and use the regular game and mounted-pack gates for chapter coverage. Avoid touching player saves or changing system security settings.
