#!/usr/bin/env bash
# Opens an issue when cef-builds.spotifycdn.com has a newer stable Linux arm64
# build than CEF_VERSION, once per version. Used by .github/workflows/watch.yml.
# With DRY_RUN=true, only prints it.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
current="$(tr -d '[:space:]' < "$root/CEF_VERSION")"
pattern='^[0-9]+\.[0-9]+\.[0-9]+\+g[0-9a-f]+\+chromium-[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'

latest="$(curl -fsSL --retry 3 https://cef-builds.spotifycdn.com/index.json |
  jq -r '.linuxarm64.versions[] | select(.channel == "stable") | .cef_version' | sort -V | tail -n 1)"
[[ $latest =~ $pattern ]] || { echo "::error::Not a CEF version: '$latest'"; exit 1; }

echo "CEF_VERSION: $current; latest stable: $latest"
if [[ "$(printf '%s\n%s\n' "$current" "$latest" | sort -V | tail -n 1)" == "$current" ]]; then exit 0; fi

# The CEF version that the cef crate is bound to, for information.
crate="$(curl -fsSL --retry 3 -A cef-builds-watch https://crates.io/api/v1/crates/cef | jq -r '.crate.max_stable_version' || true)"
[[ $crate =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9.]+$ ]] || crate="没查到"

title="CEF 有新版本：$latest"
body="仓库现在编的是 \`$current\`，官方 linuxarm64 稳定版已到 \`$latest\`。
cef crate 最新版：\`$crate\`（加号后面是它绑定的 CEF 版本）。

要编的话：改 \`CEF_VERSION\` 并推送，再运行 Build CEF。不会自动编。"

if [[ "${DRY_RUN:-}" == true ]]; then printf '%s\n\n%s\n' "$title" "$body"; exit 0; fi
if gh issue list --state all --limit 200 --json title --jq '.[].title' | grep -qxF "$title"; then
  echo "There is an issue already."
  exit 0
fi
gh issue create --title "$title" --body "$body"
