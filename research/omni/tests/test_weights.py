"""Exercise the snapshot and installer checks offline with tiny files."""

import io
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from hashlib import sha256
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from openskydive_omni import weights


def snapshot(data):
    return {
        "id": "test/snapshot",
        "revision": "a" * 40,
        "files": {k: [len(v), sha256(v).hexdigest()] for k, v in data.items()},
    }


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.folder = self.root / "snapshot"
        self.folder.mkdir()
        self.path = self.folder / "tokens.txt"
        self.part = self.folder / "tokens.txt.part"
        self.data = b"sample"
        self.lock = snapshot({self.path.name: self.data})
        self.enterContext(patch.object(weights, "manifest", return_value=self.lock))
        # Even if verification regresses, no test can invoke an actual downloader.
        self.curl = self.enterContext(patch.object(subprocess, "Popen"))
        self.process = self.curl.return_value.__enter__.return_value
        self.process.wait.return_value = 0

    def test_verify_never_fetches_or_creates_missing_directories(self):
        with self.assertRaises(FileNotFoundError):
            weights.verify("asr", self.root / "absent")
        self.assertFalse((self.root / "absent").exists())
        with self.assertRaisesRegex(ValueError, "missing"):
            weights.verify("asr", self.folder)
        self.path.write_bytes(self.data)
        self.assertEqual(weights.verify("asr", self.folder), self.lock["revision"])
        self.assertEqual(weights.fetch("asr", self.folder), self.lock["revision"])
        self.curl.assert_not_called()

    def test_corruption_and_extra_files_block_download(self):
        for wrong in (self.data[:-1], b"tamper"):
            self.path.write_bytes(wrong)
            with self.assertRaises(ValueError):
                weights.fetch("asr", self.folder)
            self.assertEqual(self.path.read_bytes(), wrong)
        self.path.unlink()
        (self.folder / "unexpected.bin").touch()
        with self.assertRaisesRegex(ValueError, "unexpected entries"):
            weights.fetch("asr", self.folder)
        self.curl.assert_not_called()

    def test_resume_checks_the_entire_digest(self):
        self.part.write_bytes(self.data[:2])
        self.process.stdout = io.BytesIO(self.data[2:])
        self.assertEqual(weights.fetch("asr", self.folder), self.lock["revision"])
        self.assertEqual(self.path.read_bytes(), self.data)
        self.assertFalse(self.part.exists())
        command = self.curl.call_args.args[0]
        self.assertEqual(command[command.index("--continue-at") + 1], "2")
        self.assertEqual(
            command[-1],
            "https://huggingface.co/test/snapshot/resolve/" + self.lock["revision"] + "/tokens.txt",
        )
        self.assertEqual(command[:2], ["curl", "-q"])
        for opt in ("--proto", "--proto-redir"):
            self.assertEqual(command[command.index(opt) + 1], "=https")

    def test_bad_partial_cannot_be_published(self):
        self.part.write_bytes(b"XX")
        self.process.stdout = io.BytesIO(self.data[2:])
        with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
            weights.fetch("asr", self.folder)
        self.assertFalse(self.path.exists())

    def test_oversized_http_response_is_bounded(self):
        self.process.stdout = io.BytesIO(self.data + b"extra")
        with self.assertRaisesRegex(ValueError, "exceeds"):
            weights.fetch("asr", self.folder)
        self.process.kill.assert_called_once()
        self.assertFalse(self.path.exists())
        self.assertLessEqual(self.part.stat().st_size, len(self.data))

    def test_fetch_does_not_overwrite_a_late_existing_file(self):
        def transfer(url, dest, size):
            dest.write(self.data)
            self.path.write_bytes(b"late")
            return 0

        with (
            patch.object(weights, "_download", side_effect=transfer),
            self.assertRaises(FileExistsError),
        ):
            weights.fetch("asr", self.folder)
        self.assertEqual(self.path.read_bytes(), b"late")

    def test_conflicting_files_and_oversized_partials_block_fetch(self):
        self.part.write_bytes(self.data + b"more")
        with self.assertRaisesRegex(ValueError, "oversized"):
            weights.fetch("asr", self.folder)
        self.path.write_bytes(self.data)
        with self.assertRaisesRegex(ValueError, "both final and partial"):
            weights.fetch("asr", self.folder)
        self.curl.assert_not_called()

    def test_insufficient_storage_stops_before_fetch(self):
        with (
            patch.object(os, "fstatvfs", return_value=SimpleNamespace(f_bavail=0, f_frsize=4096)),
            self.assertRaisesRegex(ValueError, "insufficient"),
        ):
            weights.fetch("asr", self.folder)
        self.assertFalse(self.part.exists())
        self.curl.assert_not_called()

    def test_links_cannot_redirect_reads_or_writes(self):
        other = self.root / "other"
        other.write_bytes(self.data)
        for path in (self.path, self.part):
            for link in (os.symlink, os.link):
                with self.subTest(path=path.name, link=link.__name__):
                    link(other, path)
                    with self.assertRaises((ValueError, OSError)):
                        weights.fetch("asr", self.folder)
                    self.assertEqual(other.read_bytes(), self.data)
                    path.unlink()
        alias = self.root / "alias"
        alias.symlink_to(self.folder)
        for location in (alias, alias / "nested"):
            with self.assertRaises(OSError):
                weights.fetch("asr", location)
        self.assertFalse((self.folder / "nested").exists())
        self.curl.assert_not_called()

    def test_tensor_index_must_match_the_shards(self):
        files = {
            "model.safetensors.index.json": b'{"weight_map":{"key":"other.safetensors"}}',
            "model.safetensors": b"mock",
        }
        self.lock.update(snapshot(files))
        for name, data in files.items():
            (self.folder / name).write_bytes(data)
        with self.assertRaisesRegex(ValueError, "shard"):
            weights.verify("omni", self.folder)


class ManifestTests(unittest.TestCase):
    def test_known_models_only_and_all_hashes_are_sha256(self):
        for name, n in (("asr", 4), ("omni", 16)):
            lock = weights.manifest(name)
            self.assertEqual(len(lock["files"]), n)
            self.assertRegex(lock["revision"], r"^[0-9a-f]{40}$")
            for key, (size, digest) in lock["files"].items():
                self.assertRegex(key, r"^[A-Za-z0-9_][A-Za-z0-9_.-]+$")
                self.assertGreater(size, 0)
                self.assertRegex(digest, r"^[0-9a-f]{64}$")
        with self.assertRaisesRegex(ValueError, "unknown model"):
            weights.manifest("../omni")
        with (
            patch.object(Path, "read_bytes", return_value=b"{}"),
            self.assertRaisesRegex(ValueError, "unexpected contents"),
        ):
            weights.manifest("omni")

    def test_setup_lock_and_probe_are_pinned(self):
        source = Path(__file__).resolve().parents[1] / "setup"
        wheels = json.loads((source / "wheels.json").read_bytes())
        entries = [w["requirement"] + " --hash=sha256:" + w["sha256"] for w in wheels]
        self.assertEqual((source / "requirements.lock").read_text().splitlines(), entries)
        with tempfile.TemporaryDirectory() as tmp:
            folder = shutil.copytree(source, Path(tmp) / "setup")
            args = ["bash", str(folder / "install.sh"), "--check-lock"]
            subprocess.run(args, check=True, capture_output=True)
            (folder / "smoke.py").write_bytes(b"")
            broken = subprocess.run(args, check=False, capture_output=True)
            self.assertNotEqual(broken.returncode, 0)
            self.assertIn(b"SHA-256 mismatch", broken.stderr)


if __name__ == "__main__":
    unittest.main()
