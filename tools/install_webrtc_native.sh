#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST_DIR="${1:-${PROJECT_ROOT}}/addons/webrtc_native"
source "${PROJECT_ROOT}/tools/webrtc-native.version"
if [[ -f "${DEST_DIR}/webrtc_native.gdextension" && -f "${DEST_DIR}/.archive-sha256" ]] \
	&& [[ "$(cat "${DEST_DIR}/.archive-sha256")" == "${ARCHIVE_SHA256}" ]]; then
	exit 0
fi
archive="${PROJECT_ROOT}/${ARCHIVE_FILE:?Missing bundled WebRTC archive path}"
if [[ ! -f "${archive}" ]]; then
	printf '%s\n' 'Missing bundled WebRTC archive; restore the matching SDK template tools.' >&2
	exit 1
fi
staging="$(mktemp -d -t goal-walk-webrtc.XXXXXX)"
trap 'rm -rf "${staging}"' EXIT
printf '%s  %s\n' "${ARCHIVE_SHA256}" "${archive}" | shasum -a 256 -c -
unzip -q "${archive}" -d "${staging}"
[[ -f "${staging}/addons/webrtc_native/webrtc_native.gdextension" ]]
mkdir -p "$(dirname "${DEST_DIR}")"
rm -rf "${DEST_DIR}"
mv "${staging}/addons/webrtc_native" "${DEST_DIR}"
printf '%s\n' "${ARCHIVE_SHA256}" > "${DEST_DIR}/.archive-sha256"
echo "Installed webrtc-native ${VERSION}: ${DEST_DIR}"
