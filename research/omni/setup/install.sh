#!/usr/bin/env bash
# Linux-only installer. The default and --check-lock never install anything.
set -euo pipefail
umask 077
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
fail() { echo "$*" >&2; exit 1; }
digest() {
    if command -v sha256sum >/dev/null; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}
verify() {
    [[ -f "$1" && ! -L "$1" && "$(digest "$1")" == "$2" ]] || fail "SHA-256 mismatch or absent: $1"
}
verify "$here/requirements.lock" c03147052ec0e6b0ed18c7db19e777fff515b9bf35d3ec2ac73da7f5cc621ae0
verify "$here/wheels.json" 05525f4cc8d5a7cae92eda55016d7785f0648947364387e4510f352363dd8857
verify "$here/smoke.py" e8bc6fdd1c689c04a2e59e1bee576680c0d819e3839968aae99cbcf46be55e49
if [[ $# == 0 || ( $# == 1 && $1 == --check-lock ) ]]; then
    echo 'Verified Linux x86_64 wheel manifest, lock and CUDA probe. No installation attempted.'
    exit 0
fi

[[ $# == 1 && "$1" == /* && "$1" != / && "$1" != */ ]] || fail 'Expected a fresh absolute path to the venv.'
target="$1"
base="$target.runtime"
[[ "$(uname -s)" == Linux && "$(uname -m)" == x86_64 ]] || fail 'Only Linux x86_64 is supported.'
for exe in nvidia-smi getconf tar gzip awk sort curl sha256sum realpath; do
    command -v "$exe" >/dev/null || fail "Missing $exe"
done
atleast() { [[ "$(printf '%s\n' "$1" "$2" | sort -V | head -1)" == "$2" ]]; }
glibc="$(getconf GNU_LIBC_VERSION)"
if [[ "$glibc" != glibc* ]] || ! atleast "${glibc#glibc }" 2.35; then
    fail 'glibc >= 2.35 required for this preset'
fi
name="$(nvidia-smi --query-gpu=name --format=csv,noheader)"
[[ "$name" == *H200* && "$name" != *NVL* ]] || fail 'Expected NVIDIA H200 SXM'
driver="$(nvidia-smi --query-gpu=driver_version --format=csv,noheader)"
if [[ ! "$driver" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || ! atleast "$driver" 570.124.06; then
    fail 'Expected one GPU with driver >= 570.124.06'
fi
[[ ! -e "$target" && ! -L "$target" && ! -e "$base" && ! -L "$base" ]] || fail 'Destination already exists. Use a fresh path.'
[[ "$(realpath -m -- "$target")" == "$target" ]] || fail 'Use an absolute physical path with no symlinks or relative components.'
mkdir -p "$(dirname "$target")"
mkdir "$base" "$base/python" "$base/uv"
fetch() {
    curl -q -fsL --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 120 --retry 2 -o "$1" "$2" || fail "Transfer failed for $(basename "$1")"
    verify "$1" "$3"
}
fetch "$base/uv.tgz" 'https://github.com/astral-sh/uv/releases/download/0.10.2/uv-x86_64-unknown-linux-gnu.tar.gz' 6aa4576c31f791c0b9d4739e256d07358d45e7535695287fec03cf6839e25512
fetch "$base/python.tgz" 'https://github.com/astral-sh/python-build-standalone/releases/download/20260203/cpython-3.11.14%2B20260203-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz' e5696efed11346d8c53ec89587bbd3e4bce79cabdd67a62e7af60af62f01159c
tar -xzf "$base/uv.tgz" --strip-components=1 -C "$base/uv"
tar -xzf "$base/python.tgz" --strip-components=1 -C "$base/python"
unset PYTHONHOME PYTHONPATH VIRTUAL_ENV CONDA_PREFIX UV_INDEX_URL UV_INDEX UV_EXTRA_INDEX_URL UV_FIND_LINKS UV_TORCH_BACKEND UV_INSECURE_HOST UV_NO_INDEX
unset UV_DEFAULT_INDEX UV_INSECURE_HOSTS UV_PYTHON UV_PYTHON_INSTALL_DIR UV_OFFLINE UV_CONSTRAINT UV_OVERRIDE UV_LINK_MODE
export UV_CACHE_DIR="$base/cache" UV_NO_PROGRESS=1 UV_PYTHON_DOWNLOADS=never PYTHONNOUSERSITE=1 PYTHONDONTWRITEBYTECODE=1
uvbin="$base/uv/uv"
"$uvbin" --no-config venv --python "$base/python/bin/python3.11" "$target"
"$uvbin" --no-config pip install --python "$target/bin/python" --default-index https://pypi.org/simple --only-binary :all: --require-hashes -r "$here/requirements.lock"
"$uvbin" --no-config --offline pip check --python "$target/bin/python"
"$target/bin/python" -I -B "$here/smoke.py"
