#!/bin/bash
# Prepare fonts, licenses, Godot font resources, and project locale settings for target locales.
set -eo pipefail

fail() { printf 'Font preparation failed: %s\n' "$*" >&2; exit 1; }
script_dir=$(cd "$(dirname "$0")" && pwd -P)
project_root="$script_dir/.."
requested=(en)
while [ "$#" -gt 0 ]; do
    case "$1" in
        --project)
            [ "$#" -ge 2 ] || fail '--project requires a project directory path'
            project_root=$2; shift 2 ;;
        --locales)
            shift
            requested=()
            while [ "$#" -gt 0 ] && [[ "$1" != --* ]]; do requested+=("$1"); shift; done
            [ "${#requested[@]}" -gt 0 ] || fail '--locales requires at least one locale' ;;
        -h|--help)
            printf 'Usage: %s [--project <project-dir>] [--locales en zh id ...]\n' "$0"
            exit 0 ;;
        *) fail "Unknown option: $1" ;;
    esac
done
for dependency in curl jq; do command -v "$dependency" >/dev/null || fail "Missing required dependency: $dependency"; done
if command -v sha256sum >/dev/null; then hash_command=(sha256sum)
elif command -v shasum >/dev/null; then hash_command=(shasum -a 256)
else fail 'sha256sum or shasum is required'; fi
project_root=$(cd "$project_root" && pwd -P) || fail 'Project directory does not exist'
project="$project_root/project.godot"
destination="$project_root/assets/fonts/generated"
plan="$project_root/.gamewave/fonts.json"
lock_dir="$project_root/.prepare-fonts.lock"
for relative in project.godot assets assets/fonts assets/fonts/generated .gamewave .gamewave/fonts.json .prepare-fonts.lock; do
    [ ! -L "$project_root/$relative" ] || fail "Cannot write font configuration through symlink: $relative"
done
[ -f "$project" ] || fail 'Project is missing project.godot'
[ ! -e "$plan" ] || [ -f "$plan" ] || fail 'fonts.json must be a regular file'
[ ! -e "$destination" ] || [ -d "$destination" ] || fail 'assets/fonts/generated must be a directory'
if [ -d "$destination" ] && [ -n "$(find "$destination" -type l -print -quit)" ]; then
    fail 'Generated font directory must not contain symlinks'
fi

work=""
lock_acquired=0
fonts_saved=0
fonts_installed=0
project_replaced=0
plan_replaced=0
committed=0
cleanup() {
    status=$?
    trap - EXIT
    set +e
    restore_failed=0
    if [ "$committed" -eq 0 ]; then
        if [ "$fonts_installed" -eq 1 ]; then rm -rf "$destination" || restore_failed=1; fi
        if [ "$fonts_saved" -eq 1 ]; then
            if [ -e "$destination" ]; then restore_failed=1
            else mv "$work/fonts.before" "$destination" || restore_failed=1; fi
        fi
        if [ "$project_replaced" -eq 1 ]; then mv -f "$work/project.before" "$project" || restore_failed=1; fi
        if [ "$plan_replaced" -eq 1 ]; then
            if [ -f "$work/plan.before" ]; then mv -f "$work/plan.before" "$plan" || restore_failed=1
            else rm -f "$plan" || restore_failed=1; fi
        fi
    fi
    if [ "$restore_failed" -eq 0 ]; then
        [ -z "$work" ] || rm -rf "$work"
        if [ "$lock_acquired" -eq 1 ]; then rmdir "$lock_dir" 2>/dev/null || true; fi
    else
        printf 'Automatic rollback did not complete; original backups remain at: %s (lock: %s)\n' "$work" "$lock_dir" >&2
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if ! mkdir "$lock_dir" 2>/dev/null; then
    fail "Another font preparation is already running for this project (lock: $lock_dir)"
fi
lock_acquired=1

work=$(mktemp -d "$project_root/.prepare-fonts.XXXXXX")
mkdir "$work/fonts"
cp -p "$project" "$work/project.before"
[ ! -f "$plan" ] || cp -p "$plan" "$work/plan.before"
requested_json=$(jq -n --args '$ARGS.positional' -- "${requested[@]}")
# jq's unique sorts keys; preserve first-seen order so the first locale remains the default.
jq --argjson requested "$requested_json" '
    def ordered_unique: reduce .[] as $item ([]; if index($item) == null then . + [$item] else . end);
    def parts: gsub("^\\s+|\\s+$"; "") | ascii_downcase | gsub("-"; "_") | split("_");
    . as $catalog |
    [$requested[] | . as $raw | parts as $parts |
        (if $parts[0] == "zh" then
            if ($parts | index("hant")) != null or
               (($parts | index("hans")) == null and any($parts[]; . == "tw" or . == "hk" or . == "mo"))
            then "zh_TW" else "zh_CN" end
         elif $parts[0] == "in" then "id" else $parts[0] end) as $candidate |
        (if $catalog.locales | has($candidate) then $candidate else "en" end) as $locale |
        {requested: $raw, locale: $locale, unsupported: ($locale == "en" and $parts[0] != "en")}
    ] as $resolved |
    ($resolved | map(.locale) + ["en"] | ordered_unique) as $locales |
    ([$locales[] | $catalog.locales[.]] | ordered_unique) as $identifiers |
    {schema_version: 1, requested_locales: $requested, locales: $locales,
     default_locale: $locales[0], fallback_locales: [$resolved[] | select(.unsupported) | .requested],
     fonts: [$identifiers[] as $id | {id: $id} + $catalog.fonts[$id]]} +
    (if $catalog.source_commit then {source_commit: $catalog.source_commit} else {} end)
' "$script_dir/font_catalog.json" > "$work/plan.next"
jq -e 'all(.fonts[]; (.filename | test("^[A-Za-z0-9_-]+\\.(ttf|woff2)$")) and
    (.sha256 | test("^[0-9a-f]{64}$")) and (.license_sha256 | test("^[0-9a-f]{64}$")) and
    ((.license_filename // (.filename | sub("\\.(ttf|woff2)$"; "-OFL.txt"))) | test("^[A-Za-z0-9_-]+-OFL\\.txt$")) and
    (if .bold then (.bold.filename | test("^[A-Za-z0-9_-]+-700\\.woff2$")) and
        (.bold.url | startswith("https://")) and (.bold.sha256 | test("^[0-9a-f]{64}$")) else true end))' \
    "$work/plan.next" >/dev/null || fail 'Font catalog contains an invalid filename or SHA-256 digest'

file_hash() {
    local sum
    sum=$(LC_ALL=C "${hash_command[@]}" "$1")
    printf '%s' "${sum%% *}"
}
copy_mode() {
    local mode
    mode=$(stat -c '%a' "$1" 2>/dev/null) || mode=$(stat -f '%Lp' "$1")
    chmod "$mode" "$2"
}
verified_file() {
    local name=$1 url=$2 digest=$3 target="$work/fonts/$1" existing="$destination/$1"
    if [ -f "$existing" ] && [ "$(file_hash "$existing")" = "$digest" ]; then
        cp -p "$existing" "$target"
        # Unchanged fonts keep Godot's import settings and cache references.
        # Changed or removed fonts must not inherit an obsolete import record.
        case "$name" in
            *.ttf|*.woff2)
                if [ -f "$existing.import" ]; then
                    cp -p "$existing.import" "$target.import"
                fi
                ;;
        esac
        return
    fi
    curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
        --max-time 60 --max-filesize 33554432 --output "$target" "$url" || fail "Failed to download font: $url"
    [ "$(wc -c < "$target")" -le 33554432 ] || fail 'Downloaded font exceeds size limit'
    [ "$(file_hash "$target")" = "$digest" ] || fail "SHA-256 verification failed: $url"
    if [ -f "$existing" ]; then copy_mode "$existing" "$target"; else chmod 644 "$target"; fi
}
while IFS=$'\t' read -r filename url digest license_name license_url license_digest; do
    verified_file "$filename" "$url" "$digest"
    verified_file "$license_name" "$license_url" "$license_digest"
done < <(jq -r '.fonts[] | [.filename, .url, .sha256,
    (.license_filename // (.filename | sub("\\.(ttf|woff2)$"; "-OFL.txt"))), .license_url, .license_sha256] | @tsv' "$work/plan.next")

font_count=$(jq '.fonts | length' "$work/plan.next")
{
    printf '[gd_resource type="FontVariation" load_steps=%d format=3]\n\n' "$((2 * font_count))"
    index=0
    while IFS= read -r filename; do
        index=$((index + 1))
        printf '[ext_resource type="FontFile" path="res://assets/fonts/generated/%s" id="%d"]\n' "$filename" "$index"
    done < <(jq -r '.fonts[].filename' "$work/plan.next")
    for ((index=2; index<=font_count; index++)); do
        printf '\n[sub_resource type="FontVariation" id="fallback_%d"]\nbase_font = ExtResource("%d")\n' "$index" "$index"
        printf 'variation_opentype = {"weight": 400.0}\n'
    done
    printf '\n[resource]\nbase_font = ExtResource("1")\nvariation_opentype = {"weight": 400.0}\n'
    if [ "$font_count" -gt 1 ]; then
        printf 'fallbacks = Array[Font](['
        for ((index=2; index<=font_count; index++)); do
            [ "$index" -eq 2 ] || printf ', '
            printf 'SubResource("fallback_%d")' "$index"
        done
        printf '])\n'
    fi
} > "$work/fonts/ui_font.tres"

# Bold initially reuses bundled 400 fonts; remote_fonts aligns 1:1 with .fonts slots
# (null marks bundled-only fonts that must be preserved when 700 weights load asynchronously).
{
    printf '[gd_resource type="FontVariation" load_steps=2 format=3]\n\n'
    printf '[ext_resource type="Font" path="res://assets/fonts/generated/ui_font.tres" id="1"]\n\n'
    printf '[resource]\nbase_font = ExtResource("1")\n'
    printf 'metadata/remote_fonts = %s\n' "$(jq -c '[.fonts[] | if .bold then {url: .bold.url, sha256: .bold.sha256} else null end]' "$work/plan.next")"
} > "$work/fonts/ui_font_bold.tres"

# Update only gamewave/ui_locale while preserving all other sections, keys, and values.
locale=$(jq -r '.default_locale' "$work/plan.next")
awk -v setting="ui_locale=\"$locale\"" '
    function finish_section() { if (section == "gamewave" && !written) { print setting; written = 1 } }
    /^\[.*\]$/ { finish_section(); section = substr($0, 2, length($0) - 2); if (section == "gamewave") found = 1 }
    section == "gamewave" && /^[[:space:]]*ui_locale[[:space:]]*=/ {
        if (!written) { print setting; written = 1 }; next
    }
    { print }
    END { if (!found) { print "\n[gamewave]\n"; print setting } else finish_section() }
' "$project" > "$work/project.next"
copy_mode "$project" "$work/project.next"
if [ -f "$plan" ]; then copy_mode "$plan" "$work/plan.next"; else chmod 644 "$work/plan.next"; fi

# Commit only after all downloads and checksum checks pass; EXIT trap restores prior state on failure.
mkdir -p "$(dirname "$destination")" "$(dirname "$plan")"
if [ -d "$destination" ]; then mv "$destination" "$work/fonts.before"; fonts_saved=1; fi
[ ! -e "$destination" ] || fail "Destination directory unexpectedly exists: $destination"
mv "$work/fonts" "$destination"
fonts_installed=1
mv -f "$work/project.next" "$project"
project_replaced=1
mv -f "$work/plan.next" "$plan"
plan_replaced=1
committed=1
cat "$plan"
if [ "$(jq '.fallback_locales | length' "$plan")" -gt 0 ]; then
    printf 'Unsupported locales fell back to English; author their UI text in English. This tool does not translate text.\n' >&2
fi
