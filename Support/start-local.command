#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
app="$PWD/.build/OpenSkydive.app"
[[ -x "$app/Contents/MacOS/OpenSkydive" ]] || Support/build-app
if /usr/bin/curl -q --silent --noproxy '*' --max-time 1 http://127.0.0.1:18941/health >/dev/null; then
    echo "18941 端口已有服务。请先核实服务来源。"
    exit 1
fi
Support/local-model &
pid=$!
cleanup() {
    if kill -0 "$pid" 2>/dev/null; then kill -TERM "$pid" 2>/dev/null || true; fi
    wait "$pid" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
for ((n=0;n<240;n++)); do
    kill -0 "$pid" 2>/dev/null || { echo "本机模型没有启动。"; exit 1; }
    if /usr/bin/curl -q --silent --fail --noproxy '*' --max-time 1 http://127.0.0.1:18941/health >/dev/null; then
        echo "模型已就绪。请选「悬浮窗滑杆图标 → 模型 → 本机多模态」。退出助手后将一并关闭模型。"
        /usr/bin/open -W "$app"
        exit 0
    fi
    sleep 0.25
done
echo "本机模型启动超时。"
exit 1
