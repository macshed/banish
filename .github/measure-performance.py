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
    cpu = re.search(r"([\d.]+)\s+user\s+([\d.]+)\s+sys", result.stderr)
    if not rss or not cpu:
        raise RuntimeError("macOS time did not report peak RSS and CPU time.")
    return {
        "rss": int(rss[1]),
        "elapsed_ms": round((time.monotonic() - start) * 1000),
        "cpu_ms": round((float(cpu[1]) + float(cpu[2])) * 1000),
        "stdout": result.stdout,
    }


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
        env = {**os.environ, "HOME": temp, "CFFIXED_USER_HOME": temp, "LC_ALL": "C"}
        rss = []
        for _ in range(5):
            timing = timed([cli, "list", "--json"], env)
            if not isinstance(json.loads(timing["stdout"]), list):
                raise RuntimeError("Banish list did not return an application list.")
            rss.append(timing["rss"])
        output = home / "screens"
        render = timed([app], {**env, "BANISH_RENDER": str(output)})
        screens = sorted(path.name for path in output.glob("*.png") if path.stat().st_size)
        if not screens:
            raise RuntimeError("Banish offscreen fixture rendered no screenshots.")
    print(json.dumps({"screens": screens, "render_elapsed_ms": render["elapsed_ms"], "metrics": {
        "app_text_bytes": code_bytes(app),
        "cli_text_bytes": code_bytes(cli),
        "cli_peak_rss_bytes": statistics.median(rss),
        "render_peak_rss_bytes": render["rss"],
        "render_cpu_ms": render["cpu_ms"],
    }}))


if __name__ == "__main__":
    main()
