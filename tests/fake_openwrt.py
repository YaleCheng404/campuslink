#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only

import json
import os
from pathlib import Path
import sys
import time


command = Path(sys.argv[0]).name
args = sys.argv[1:]
root = Path(os.environ["CAMPUSLINK_FIXTURE"])
settings = json.loads((root / "settings.json").read_text())


def record(event, value=None):
    with (root / "events.jsonl").open("a", encoding="utf-8") as handle:
        handle.write(json.dumps([event, value]) + "\n")


if command == "ifstatus":
    record(command, args)
    if args != [settings.get("uplink", "wwan")]:
        sys.exit(1)
    print(json.dumps(settings.get("status", {"up": True, "l3_device": "wlan-test"})))
elif command == "jsonfilter":
    assert len(args) == 2 and args[0] == "-e" and args[1].startswith("@.")
    try:
        value = json.load(sys.stdin)
        for part in args[1][2:].split("."):
            value = value[part]
    except (ValueError, KeyError, TypeError):
        sys.exit(1)
    print(value if isinstance(value, str) else json.dumps(value))
elif command in ("iw", "iwinfo"):
    record(command, args)
    ssid = settings.get(command, "TJ-DORM-WIFI")
    if ssid:
        print(f"\tSSID: {ssid}" if command == "iw" else f'ESSID: "{ssid}"')
elif command == "curl":
    if settings.get("pause_during_probe") and "--get" not in args:
        config = root / "router/etc/config/campuslink"
        values = json.loads(config.read_text())
        values["enabled"] = "0"
        config.write_text(json.dumps(values))
    url = args[args.index("--url") + 1]
    assert args[0] == "-q" and "--ipv4" in args
    assert args[args.index("--interface") + 1] == settings.get("dev", "wlan-test")
    assert args[args.index("--noproxy") + 1] == "*"
    assert args[args.index("--connect-timeout") + 1] == "4"
    assert args[args.index("--max-time") + 1] == "12"
    if "--get" in args:
        assert url == "http://172.21.0.62/drcom/login"
        fields = []
        for i, arg in enumerate(args):
            if arg == "--data":
                fields.extend(args[i + 1].split("&"))
            elif arg == "--data-urlencode":
                key, filename = args[i + 1].split("@", 1)
                assert key in ("DDDDD", "upass")
                secret = Path(filename)
                assert secret.stat().st_mode & 0o777 == 0o600
                assert secret.parent.stat().st_mode & 0o777 == 0o700
                fields.append(f"{key}={secret.read_text()}")
        record("login", fields)
        if settings.get("hold_login"):
            deadline = time.monotonic() + 8
            while not (root / "release-login").exists():
                if time.monotonic() >= deadline:
                    sys.exit(28)
                time.sleep(0.03)
        if settings.get("curl_status"):
            sys.exit(settings["curl_status"])
        (root / "portal-answered").touch()
        print(settings.get("response", 'dr1003({"result":1});'))
    else:
        record("probe", url)
        assert args[args.index("-w") + 1] == "%{http_code}"
        online = settings.get("online", [])
        if (root / "portal-answered").exists():
            online = settings.get("online_after", ["http://connect.rom.miui.com/generate_204"])
        print("204" if url in online else "302", end="")
elif command == "logger":
    record(command, args[-1])
elif command == "uci":
    assert args[:2] == ["-q", "get"]
    config = root / "router/etc/config/campuslink"
    key = args[2].removeprefix("campuslink.main.")
    if not config.is_file():
        sys.exit(1)
    values = json.loads(config.read_text())
    if key not in values:
        sys.exit(1)
    print(values[key])
elif command == "ubus":
    assert args[:3] == ["call", "service", "list"]
    print(json.dumps({"campuslink": {"instances": {"main": {
        "running": settings.get("running", True)
    }}}}))
else:
    sys.exit(f"Unexpected fixture command: {command}")
