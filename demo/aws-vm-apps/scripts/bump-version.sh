#!/usr/bin/env bash
# CI 에서 앱 하나의 배포 버전만 갱신한다.
#   ./scripts/bump-version.sh <app> <version | ami-id> [file]
# 예)
#   ./scripts/bump-version.sh api 1.4.3
#   ./scripts/bump-version.sh api "$(jq -r '.builds[-1].artifact_id' manifest.json | cut -d: -f2)"
#
# 변경 후 커밋/푸시하면 VCS 연동된 TFE workspace 에서 run 이 시작된다.
set -euo pipefail

APP="${1:?usage: $0 <app> <version|ami-id> [file]}"
VERSION="${2:?usage: $0 <app> <version|ami-id> [file]}"
FILE="${3:-versions.auto.tfvars.json}"

command -v jq >/dev/null || { echo "jq 가 필요합니다." >&2; exit 1; }

if [[ ! -f "$FILE" ]]; then
  echo '{"app_versions": {}}' > "$FILE"
fi

PREV="$(jq -r --arg app "$APP" '.app_versions[$app] // "none"' "$FILE")"

tmp="$(mktemp)"
jq --arg app "$APP" --arg ver "$VERSION" \
  '.app_versions[$app] = $ver | .app_versions |= (to_entries | sort_by(.key) | from_entries)' \
  "$FILE" > "$tmp"
mv "$tmp" "$FILE"

echo "${APP}: ${PREV} -> ${VERSION} (${FILE})"
