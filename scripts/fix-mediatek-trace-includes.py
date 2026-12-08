#!/usr/bin/env python3
"""Fix MediaTek trace headers whose TRACE_INCLUDE_PATH points at the wrong directory."""

import re
import subprocess
from pathlib import Path


SCOPE = (
    "drivers/gpu/drm/mediatek",
    "drivers/input/touchscreen/mediatek",
    "drivers/misc/mediatek",
)
REQUIRED = Path("drivers/gpu/drm/mediatek/mtk_layer_layout_trace.h")
DOT_PATH = re.compile(rb"^(#[ \t]*define[ \t]+TRACE_INCLUDE_PATH[ \t]+)\.(?=[ \t]*\r?$)", re.M)
TRACE_FILE = re.compile(rb"^#[ \t]*define[ \t]+TRACE_INCLUDE_FILE[ \t]+(\S+)", re.M)
DEFINE_TRACE = re.compile(rb'^#[ \t]*include[ \t]+[<"]trace/define_trace\.h[>"]', re.M)


def main():
    # Run from the pinned kernel source root. Only inspect tracked MediaTek headers.
    result = subprocess.run(
        ["git", "grep", "-I", "-l", "-z", "-E",
         r"^#[[:blank:]]*define[[:blank:]]+TRACE_INCLUDE_PATH[[:blank:]]+\.[[:space:]]*$",
         "--", *SCOPE],
        stdout=subprocess.PIPE,
        check=True,
    )
    fixes = {}
    for name in result.stdout.decode().split("\0"):
        header = Path(name)
        if header.suffix != ".h" or not header.is_file() or header.is_symlink():
            continue
        data = header.read_bytes()
        # Do not rewrite paths used to include a different header or a mach/ variant.
        if set(TRACE_FILE.findall(data)) != {header.stem.encode()} or not DEFINE_TRACE.search(data):
            continue
        # The generated includes run in include/trace/{define_trace,trace_events,perf}.h.
        path = "../../" + header.parent.as_posix()
        fixed = DOT_PATH.sub(lambda match: match[1] + path.encode(), data)
        if fixed != data:
            fixes[header] = (fixed, path)

    if REQUIRED not in fixes:
        raise SystemExit(f"Expected MediaTek trace re-include not found in {REQUIRED}")
    for header, (data, path) in sorted(fixes.items()):
        header.write_bytes(data)
        print(f"Fixing trace re-include: {header} -> {path}")


if __name__ == "__main__":
    main()
