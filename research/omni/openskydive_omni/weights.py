"""Fetch or verify the two pinned public model snapshots. Only fetch uses curl."""

import argparse
import fcntl
import hashlib
import json
import os
import stat
import subprocess
import threading
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from pathlib import Path
from typing import BinaryIO

# Each lock fixes the repository, revision, exact file set, lengths and SHA-256s.
_LOCK_HASHES = {
    "omni": "45e9c0e3856c4e68c8b48563c2d62a1ca17cda3f50390fbdb941c93f151e72b8",
    "asr": "b68c04dcf8c6b3074300512d1aa9a6ddcab4ca720705658818e15e8f0375a6d7",
}
_INDEX = "model.safetensors.index.json"


def manifest(model: str) -> dict:
    """Read a fresh copy so callers cannot change the next verification."""
    if model not in _LOCK_HASHES:
        raise ValueError(f"unknown model: {model}")
    data = Path(__file__).with_name(f"{model}.lock.json").read_bytes()
    if hashlib.sha256(data).hexdigest() != _LOCK_HASHES[model]:
        raise ValueError(f"unexpected contents of {model}.lock.json")
    return json.loads(data)


@contextmanager
def _directory(path: Path, *, create: bool) -> Iterator[int]:
    # Walk one component at a time. Keep the descriptor throughout to avoid
    # following a replaced directory or a symlink while downloads are in flight.
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    fd = os.open(path.anchor or ".", flags)
    try:
        for part in path.parts[1:] if path.anchor else path.parts:
            try:
                child = os.open(part, flags, dir_fd=fd)
            except FileNotFoundError:
                if not create or part == "..":
                    raise
                try:
                    os.mkdir(part, mode=0o700, dir_fd=fd)
                except FileExistsError:
                    pass
                child = os.open(part, flags, dir_fd=fd)
            os.close(fd)
            fd = child
        mode = fcntl.LOCK_EX if create else fcntl.LOCK_SH
        fcntl.flock(fd, mode | fcntl.LOCK_NB)
        yield fd
    finally:
        os.close(fd)


def _regular(info: os.stat_result, name: str) -> int:
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        raise ValueError(f"expected a regular file with no other links: {name}")
    return info.st_size


def _length(fd: int, name: str) -> int:
    return _regular(os.stat(name, dir_fd=fd, follow_symlinks=False), name)


def _open(fd: int, name: str, *, append: bool = False) -> BinaryIO:
    flags = os.O_WRONLY | os.O_APPEND | os.O_CREAT if append else os.O_RDONLY
    handle = os.open(name, flags | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600, dir_fd=fd)
    try:
        _regular(os.fstat(handle), name)
        os.set_blocking(handle, True)
        return os.fdopen(handle, "ab" if append else "rb")
    except BaseException:
        os.close(handle)
        raise


def _check(fd: int, name: str, size: int, expected: str) -> None:
    with _open(fd, name) as src:
        if os.fstat(src.fileno()).st_size != size:
            raise ValueError(f"wrong byte count: {name}")
        if hashlib.file_digest(src, "sha256").hexdigest() != expected:
            raise ValueError(f"SHA-256 mismatch: {name}")


def _download(url: str, dest: BinaryIO, size: int) -> int:
    # curl writes to a pipe. It never opens local paths or reads personal
    # curl configuration. Redirect URLs may be signed, so suppress curl logs.
    offset = os.fstat(dest.fileno()).st_size
    remaining = size - offset
    if remaining <= 0:
        raise ValueError("unexpected partial file size")
    args = [
        "curl",
        "-q",
        "-fsL",
        "--proto",
        "=https",
        "--proto-redir",
        "=https",
        "--max-redirs",
        "6",
        "--connect-timeout",
        "10",
        "--max-time",
        "300",
        "--speed-time",
        "25",
        "--speed-limit",
        "1024",
        "--max-filesize",
        str(max(size, 8192)),
    ]
    if offset:
        args.extend(["--continue-at", str(offset)])
    with subprocess.Popen(
        [*args, url], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL
    ) as process:
        try:
            # Also enforce the byte limit on responses without Content-Length.
            while data := process.stdout.read(min(1024 * 1024, remaining + 1)):
                if len(data) > remaining:
                    raise ValueError("response exceeds pinned length")
                dest.write(data)
                remaining -= len(data)
        except BaseException:
            process.kill()
            raise
        return process.wait()


def _transfer(fd: int, lock: dict, name: str, stop: threading.Event) -> None:
    size, digest = lock["files"][name]
    partial = name + ".part"
    url = f"https://huggingface.co/{lock['id']}/resolve/{lock['revision']}/{name}"
    for delay in (1, 2, 0):
        if stop.is_set():
            return
        with _open(fd, partial, append=True) as dest:
            if os.fstat(dest.fileno()).st_size == size:
                break
            status = _download(url, dest, size)
        if _length(fd, partial) == size:
            break
        if not delay:
            raise OSError(f"incomplete {name} (curl exit {status}), rerun fetch to resume")
        stop.wait(delay)
    _check(fd, partial, size, digest)
    # An exclusive link, unlike rename(), never replaces another file.
    os.link(partial, name, src_dir_fd=fd, dst_dir_fd=fd, follow_symlinks=False)
    os.unlink(partial, dir_fd=fd)


def _prepare(model: str, directory: Path | str, *, download: bool) -> str:
    lock = manifest(model)
    files = lock["files"]
    with _directory(Path(directory), create=download) as fd:
        present = set(os.listdir(fd))
        allowed = set(files)
        if download:
            allowed.update(name + ".part" for name in files)
        if present - allowed:
            raise ValueError("unexpected entries in snapshot directory, use a dedicated folder")

        missing = []
        needed = 0
        # Refuse existing corrupt files before spending bandwidth on missing ones.
        for name, (size, digest) in files.items():
            partial = name + ".part"
            if name in present:
                if partial in present:
                    raise ValueError(f"both final and partial files exist: {name}")
                _check(fd, name, size, digest)
            elif not download:
                raise ValueError(f"missing snapshot file: {name}")
            else:
                done = _length(fd, partial) if partial in present else 0
                if done > size:
                    raise ValueError(f"oversized partial file: {name}")
                missing.append(name)
                needed += size - done

        if missing:
            disk = os.fstatvfs(fd)
            if disk.f_bavail * disk.f_frsize < needed:
                raise ValueError(f"insufficient disk space, need {needed} bytes")
            stop = threading.Event()

            def transfer(name: str) -> None:
                try:
                    _transfer(fd, lock, name, stop)
                except Exception:
                    stop.set()
                    raise

            with ThreadPoolExecutor(max_workers=4) as pool:
                list(pool.map(transfer, sorted(missing, key=lambda n: -files[n][0])))

        if set(os.listdir(fd)) != set(files):
            raise ValueError("incomplete or changed snapshot")
        if _INDEX in files:
            with _open(fd, _INDEX) as src:
                shards = set(json.load(src)["weight_map"].values())
            if shards != {n for n in files if n.endswith(".safetensors")}:
                raise ValueError("unexpected tensor shard set")
    return lock["revision"]


def verify(model: str, directory: Path | str) -> str:
    """Check every file offline without creating or changing anything."""
    return _prepare(model, directory, download=False)


def fetch(model: str, directory: Path | str) -> str:
    """Download missing files, resuming .part files without replacing snapshots."""
    return _prepare(model, directory, download=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("fetch", "verify"))
    parser.add_argument("model", choices=tuple(_LOCK_HASHES))
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    command = fetch if args.command == "fetch" else verify
    try:
        revision = command(args.model, args.directory)
        lock = manifest(args.model)
    except (OSError, ValueError) as exc:
        parser.exit(1, f"{args.command} failed: {exc}\n")
    print(
        json.dumps(
            {
                "model": lock["id"],
                "revision": revision,
                "files": len(lock["files"]),
                "bytes": sum(size for size, _ in lock["files"].values()),
                "full_hash_verified": True,
            }
        )
    )


if __name__ == "__main__":
    main()
