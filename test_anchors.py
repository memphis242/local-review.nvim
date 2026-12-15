import subprocess
import tempfile
import unittest
from pathlib import Path

from anchors import locate


class AnchorTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        subprocess.run(["git", "-C", str(self.root), "config", "user.name", "Review Test"], check=True)
        subprocess.run(["git", "-C", str(self.root), "config", "user.email", "review@example.invalid"], check=True)

    def tearDown(self):
        self.temp.cleanup()

    def commit(self, files, message):
        for name, content in files.items():
            target = self.root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(content)
        subprocess.run(["git", "-C", str(self.root), "add", "-A"], check=True)
        subprocess.run(["git", "-C", str(self.root), "commit", "-qm", message], check=True)
        return subprocess.check_output(["git", "-C", str(self.root), "rev-parse", "HEAD"], text=True).strip()

    def test_maps_shifted_unchanged_lines(self):
        old = self.commit({"src/a.py": "one\ntwo\nthree\nfour\n"}, "old")
        new = self.commit({"src/a.py": "zero\none\ntwo\nthree\nfour\n"}, "new")
        self.assertEqual(locate(str(self.root), old, new, "src/a.py", 3), ("src/a.py", 4))

    def test_changed_or_deleted_line_is_stale(self):
        old = self.commit({"a": "one\ntwo\nthree\n"}, "old")
        new = self.commit({"a": "one\nchanged\n"}, "new")
        self.assertIsNone(locate(str(self.root), old, new, "a", 2))
        self.assertIsNone(locate(str(self.root), old, new, "a", 3))

    def test_maps_renamed_file(self):
        old = self.commit({"old name": "one\ntwo\nthree\n"}, "old")
        (self.root / "old name").unlink()
        new = self.commit({"new name": "zero\none\ntwo\nthree\n"}, "new")
        self.assertEqual(locate(str(self.root), old, new, "old name", 2), ("new name", 3))

    def test_unrelated_change(self):
        old = self.commit({"a": "one"}, "old")
        new = self.commit({"b": "two"}, "new")
        self.assertEqual(locate(str(self.root), old, new, "a", 1), ("a", 1))

    def test_ambiguous_duplicate(self):
        old = self.commit({"a": "one\n"}, "old")
        new = self.commit({"a": "one\none\n"}, "new")
        self.assertIsNone(locate(str(self.root), old, new, "a", 1))

    def test_rejects_invalid_line_and_unknown_path(self):
        old = self.commit({"a": "one\n"}, "old")
        new = self.commit({"a": "one\ntwo\n"}, "new")
        self.assertIsNone(locate(str(self.root), old, new, "missing", 1))
        self.assertIsNone(locate(str(self.root), old, new, "a", 0))


if __name__ == "__main__":
    unittest.main()
