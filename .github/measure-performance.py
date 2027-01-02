"""Measure release code bytes and native Banish fixture resource use."""

import json
import os
from pathlib import Path
import re
import statistics
import subprocess
import sys
import tempfile
import time


def timed(args, env):
    start = time.monotonic()
    result = subprocess.run(
        ["/usr/bin/time", "-l", *map(str, args)], env=env, text=True,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True, timeout=180,
    )
    rss = re.search(r"^\s*(\d+)\s+maximum resident set size", result.stderr, re.M)
    if not rss:
        raise RuntimeError("macOS time did not report peak RSS.")
    return int(rss[1]), round((time.monotonic() - start) * 1000), result.stdout


def code_bytes(binary):
    result = subprocess.check_output(["xcrun", "size", "-m", str(binary)], text=True)
    return int(re.search(r"^\s*Section __text: (\d+)", result, re.M)[1])


def main():
    source = Path(sys.argv[2])
    subprocess.run(["swift", "build", "-c", "release"], cwd=source,
                   stdout=sys.stderr, check=True)
    binaries = Path(subprocess.check_output(
        ["swift", "build", "-c", "release", "--show-bin-path"], cwd=source, text=True,
    ).strip())
    app, cli = binaries / "Banish", binaries / "banish-cli"
    with tempfile.TemporaryDirectory(prefix="banish-metrics-") as temp:
        home = Path(temp)
        env = {**os.environ, "HOME": temp, "CFFIXED_USER_HOME": temp}
        rss = []
        for _ in range(5):
            peak, _, answer = timed([cli, "list", "--json"], env)
            if not isinstance(json.loads(answer), list):
                raise RuntimeError("Banish list did not return an application list.")
            rss.append(peak)
        output = home / "screens"
        render_peak, render_ms, _ = timed([app], {**env, "BANISH_RENDER": str(output)})
        screens = sorted(path.name for path in output.glob("*.png") if path.stat().st_size)
        if not screens:
            raise RuntimeError("Banish offscreen fixture rendered no screenshots.")
    print(json.dumps({"screens": screens, "metrics": {
        "app_text_bytes": code_bytes(app),
        "cli_text_bytes": code_bytes(cli),
        "cli_peak_rss_bytes": statistics.median(rss),
        "render_peak_rss_bytes": render_peak,
        "render_elapsed_ms": render_ms,
    }}))


if __name__ == "__main__":
    main()
