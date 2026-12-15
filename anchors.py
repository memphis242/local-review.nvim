"""Find a unique unchanged source context across branch revisions."""

from functools import lru_cache
import subprocess


def _git(root, *args):
    return subprocess.check_output(["git", "-C", root, *args])


@lru_cache(maxsize=32)
def _changes(root, old, new):
    fields = iter(_git(root, "diff", "--no-ext-diff", "--name-status", "-z",
                       "-M", old, new, "--").decode("utf-8", "surrogateescape").split("\0"))
    paths = {}
    for status in fields:
        if not status:
            break
        path = next(fields)
        if status.startswith("R"):
            paths[path] = next(fields)
        elif status in ("D", "T"):
            paths[path] = None
    return paths


@lru_cache(maxsize=16)
def _lines(root, revision, path):
    # A force-pushed commit may have been garbage-collected locally.
    spec = f"{revision}:{path}"
    probe = subprocess.run(["git", "-C", root, "rev-parse", "--verify", "--quiet", spec],
                           stdout=subprocess.DEVNULL, check=False)
    if probe.returncode == 1:
        return ()
    probe.check_returncode()
    blob = _git(root, "cat-file", "blob", spec)
    if not blob or b"\0" in blob:
        return ()
    return tuple(blob.removesuffix(b"\n").split(b"\n"))


def _unique(lines, context):
    matches = (i for i, item in enumerate(lines)
               if item == context[0] and lines[i:i + len(context)] == context)
    first = next(matches, None)
    return first if next(matches, None) is None else None


def locate(root: str, old: str, new: str, path: str, line: int) -> tuple[str, int] | None:
    """Only map a line when its surrounding text identifies one location."""
    before = _lines(root, old, path)
    if not 1 <= line <= len(before):
        return None
    if old == new:
        return path, line
    dest = _changes(root, old, new).get(path, path)
    if dest is None:
        return None
    after = _lines(root, new, dest)
    if before == after:
        return dest, line

    index = line - 1
    # A unique line needs no surrounding context. For common lines require
    # the same neighboring lines to distinguish occurrences on both sides.
    for radius in range(5):
        start = max(0, index - radius)
        context = before[start:index + radius + 1]
        if _unique(before, context) == start:
            found = _unique(after, context)
            if found is not None:
                return dest, found + index - start + 1
    return None
