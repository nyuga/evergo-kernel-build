#!/usr/bin/env python3
"""Summarize Clang missing-include errors from a serial Kbuild log."""

import posixpath
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path, PurePosixPath


BUILD_TARGET = re.compile(r"^\s*(?:CC|AS|DTC|HOSTCC)(?:\s+\[M\])?\s+(\S+)")
MISSING_INCLUDE = re.compile(r"^(.+?:\d+:\d+): (?:fatal )?error: '([^']+)' file not found\b")


def main(log):
    errors = defaultdict(set)
    target = None
    with Path(log).open(encoding="utf-8", errors="replace") as stream:
        for line in stream:
            if match := BUILD_TARGET.match(line):
                target = match[1]
            if match := MISSING_INCLUDE.match(line):
                location, header = match.groups()
                targets = errors[header, location]
                if target:
                    targets.add(target)

    if not errors:
        print("No missing-include diagnostics found; see the build log above.")
        return

    # Candidates are suggestions only. Generated headers may not be tracked by Git.
    tracked = subprocess.check_output(["git", "ls-files", "-z"]).decode(errors="replace")
    by_name = defaultdict(list)
    tracked = set(filter(None, tracked.split("\0")))
    for path in sorted(tracked):
        by_name[PurePosixPath(path).name].append(path)

    for (header, location), targets in sorted(errors.items()):
        requested = PurePosixPath(header)
        paths = by_name.get(requested.name, [])
        if requested.parts[:1] == ("..",):
            source = location.rsplit(":", 2)[0]
            directories = {PurePosixPath(source).parent, *(PurePosixPath(t).parent for t in targets)}
            paths = sorted({posixpath.normpath(str(d / requested)) for d in directories} & tracked)
        elif len(requested.parts) > 1:
            suffix = requested.as_posix()
            paths = [path for path in paths if path == suffix or path.endswith("/" + suffix)]
        print(f"{location}: missing {header}")
        if targets:
            print(f"  Build targets: {', '.join(sorted(targets))}")
        if not paths:
            print("  No tracked source matches this include path (it may be generated).")
        for path in paths[:6]:
            print(f"  Source candidate: {path}")
        if len(paths) > 6:
            print(f"  ... and {len(paths) - 6} more candidates")


if __name__ == "__main__":
    main(sys.argv[1])
