#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=".build/OpenSkydive.app/Contents/MacOS/OpenSkydive"
if [[ ! -x "$app" ]]; then
    echo "请先运行 Support/build-app。"
    exit 1
fi
exec "$app" --agent-settings
