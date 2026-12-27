#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$PROJECT_DIR/dist"
PORT="${PORT:-3000}"
OPENCODE_WEB_DIR="${OPENCODE_WEB_DIR:-${RUNNER_TEMP:-/tmp}/omgithub-web}"
export PORT

time_cmd() { /usr/bin/time -p "$@"; }

cd "$PROJECT_DIR"
# This is a dependency-free static project; copying public/ is the complete build.
time_cmd test -f "$PROJECT_DIR/public/index.html"
time_cmd mkdir -p "$BUILD_DIR" "$OPENCODE_WEB_DIR"
time_cmd find "$BUILD_DIR" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
time_cmd cp -a "$PROJECT_DIR/public/." "$BUILD_DIR/"
time_cmd node -e 'const fs=require("node:fs"); const project=process.argv[1], directory=process.argv[2], output=process.argv[3]; fs.writeFileSync(output, JSON.stringify({project,directory}, null, 2)+"\n")' \
  "$PROJECT_DIR" "$BUILD_DIR" "$OPENCODE_WEB_DIR/deployment-output.json"

# Keep the server in the foreground for the controller's tmux lifecycle.
time_cmd python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$BUILD_DIR"
