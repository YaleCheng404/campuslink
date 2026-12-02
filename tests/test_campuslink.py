# SPDX-License-Identifier: GPL-3.0-only

import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import time
import unittest


REPO = Path(__file__).resolve().parents[1]
MAIN_PROBE = "http://connect.rom.miui.com/generate_204"
FALLBACK_PROBE = "http://www.gstatic.com/generate_204"
DEVICE_PATHS = ("/etc/config/campuslink", "/usr/sbin/campuslink", "/var/run/campuslink")
PACKAGE = REPO / "luci-app-campuslink/root"


class CampusLinkTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="campuslink-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.device = self.root / "router"
        self.commands = self.root / "commands"
        self.commands.mkdir()
        self.env = dict(
            os.environ,
            CAMPUSLINK_FIXTURE=str(self.root),
            PATH=f"{self.commands}:{os.environ['PATH']}",
        )
        self.shell = shlex.split(os.environ.get("TEST_SHELL", "sh"))
        self.config = self.device / "etc/config/campuslink"
        self.runtime = self.device / "var/run/campuslink"
        self.lock = self.runtime / "lock"
        self.config.parent.mkdir(parents=True)
        self.runtime.mkdir(parents=True)

        fixture = self.root / "fake_openwrt.py"
        shutil.copyfile(REPO / "tests/fake_openwrt.py", fixture)
        fixture.chmod(0o755)
        for name in ("ifstatus", "jsonfilter", "iw", "iwinfo", "curl", "logger", "uci", "ubus"):
            (self.commands / name).symlink_to(fixture)
        paths = re.compile("|".join(map(re.escape, DEVICE_PATHS)))
        for name in ("usr/sbin/campuslink", "etc/hotplug.d/iface/95-campuslink",
                     "usr/libexec/rpcd/campuslink"):
            content = (PACKAGE / name).read_text(encoding="utf-8")
            staged = self.device / name
            staged.parent.mkdir(parents=True, exist_ok=True)
            staged.write_text(
                paths.sub(lambda match: f"{self.device}{match[0]}", content), encoding="utf-8"
            )
            staged.chmod(0o755)
        self.auth = self.device / "usr/sbin/campuslink"
        self.settings()

    def settings(self, **values):
        (self.root / "settings.json").write_text(json.dumps(values), encoding="utf-8")

    def configure(self, **values):
        config = {
            "enabled": "1",
            "username": "fixture-user",
            "password": "fixture-password",
            "uplink": "wwan",
            "expected_ssid": "TJ-DORM-WIFI",
            "login_url": "http://172.21.0.62/drcom/login",
            "probe_url": MAIN_PROBE,
            "probe_fallback_url": FALLBACK_PROBE,
            **values,
        }
        self.config.write_text(json.dumps(config), encoding="utf-8")

    def events(self, event):
        path = self.root / "events.jsonl"
        if not path.exists():
            return []
        return [value for name, value in map(json.loads, path.read_text().splitlines()) if name == event]

    def run_script(self, *args, rc=0, path=None):
        result = subprocess.run(
            [*self.shell, path or self.auth, *args], env=self.env,
            text=True, capture_output=True, timeout=12,
        )
        self.assertEqual(result.returncode, rc, result.stdout + result.stderr)
        return result.stdout

    def wait_for(self, event, timeout=5):
        until = time.monotonic() + timeout
        while not self.events(event):
            self.assertLess(time.monotonic(), until, f"No {event} event")
            time.sleep(0.03)

    def test_disabled_without_configuration(self):
        self.run_script("run")
        self.assertEqual(self.events("ifstatus"), [])
        self.assertEqual(self.events("login"), [])
        output = self.run_script("request", "force")
        self.assertEqual(json.loads(output)["result"], "disabled")

    def test_invalid_configuration(self):
        for values in (
            {"username": ""},
            {"expected_ssid": ""},
            {"login_url": "file:///tmp/something"},
            {"login_url": "http://user@172.21.0.62/drcom/login"},
            {"login_url": "http://172.21.0.62/\ndrcom/login"},
        ):
            with self.subTest(values=values):
                self.configure(**values)
                self.run_script("run", rc=1)
                self.assertEqual(json.loads(self.run_script("status"))["network"], "invalid_config")
        self.assertEqual(self.events("ifstatus"), [])

    def test_disable_during_probe(self):
        self.configure()
        self.settings(pause_during_probe=True)
        self.run_script("run")
        self.assertEqual(self.events("login"), [])

    def test_inactive_interface_and_wrong_or_unknown_ssid(self):
        self.configure()
        for settings, network in (
            ({"status": {"up": False}}, "interface_down"),
            ({"iw": "home-wifi"}, "ssid_mismatch"),
            ({"iw": "", "iwinfo": ""}, "ssid_mismatch"),
        ):
            with self.subTest(settings=settings):
                self.settings(**settings)
                self.assertEqual(json.loads(self.run_script("request", "force"))["result"], "accepted")
                self.wait_for_status("none")
                self.assertEqual(json.loads(self.run_script("status"))["network"], network)
                self.assertEqual(self.events("login"), [])
                self.assertEqual(self.events("probe"), [])

    def test_fallback_device_ssid_and_online_probe(self):
        self.configure()
        self.settings(status={"up": True, "device": "wlan-fallback"}, dev="wlan-fallback",
                      iw="", online=[FALLBACK_PROBE])
        self.run_script("run")
        self.assertEqual(self.events("iwinfo"), [["wlan-fallback", "info"]])
        self.assertEqual(self.events("probe"), [MAIN_PROBE, FALLBACK_PROBE])
        self.assertEqual(self.events("login"), [])

    def test_force_and_special_characters(self):
        user = "fixture+user@example"
        password = "f'£$\\ &+#?=:\""
        self.configure(username=user, password=password)
        self.settings(online=[MAIN_PROBE], response=' \n dr1003({\n"result":"ok"\n}); \n')
        self.run_script("request", "force")
        self.wait_for("login")
        self.wait_for_status("succeeded")
        self.assertEqual(json.loads(self.run_script("status"))["link"], "matched")
        self.assertEqual(list(self.runtime.glob("request.*")), [])
        login, = self.events("login")
        self.assertEqual(login[:-2], [
            "callback=dr1003", f"DDDDD={user}", f"upass={password}", "0MKKey=123456",
            "R1=0", "R2=", "R3=0", "R6=0", "para=00", "v6ip=", "terminal_type=1",
            "lang=zh-cn", "jsVersion=4.1",
        ])
        self.assertRegex(login[-2], r"^v=\d+$")
        self.assertEqual(login[-1], "lang=zh")
        self.assertEqual(self.events("probe"), [MAIN_PROBE])
        logs = "\n".join(self.events("logger"))
        self.assertIn("校园网已连接", logs)
        self.assertNotIn(password, logs)
        self.assertNotIn(user, logs)

    def test_portal_timeout(self):
        self.configure()
        self.settings(curl_status=28)
        self.run_script("run", rc=1)
        self.assertEqual(self.events("probe"), [MAIN_PROBE, FALLBACK_PROBE])
        self.assertEqual(len(self.events("login")), 1)
        self.assertIn("curl=28", "\n".join(self.events("logger")))

    def test_portal_rejection_and_malformed_jsonp(self):
        self.configure()
        for response in ('dr1003({"result":0});', 'dr1003({broken});',
                         'other({"result":1});', 'dr1003({"nested":{"result":1}});'):
            with self.subTest(response=response):
                (self.runtime / "state").unlink(missing_ok=True)
                self.settings(response=response)
                self.assertEqual(json.loads(self.run_script("request", "force"))["result"], "accepted")
                self.wait_for_status("rejected")
        self.assertEqual(self.events("probe"), [])

    def test_accepted_but_offline(self):
        self.configure()
        self.settings(online_after=[], response='dr1003({"result":"1"});')
        self.run_script("run", rc=1)
        status = json.loads(self.run_script("status"))
        self.assertEqual((status["network"], status["auth"]), ("offline", "accepted_offline"))
        self.assertEqual(self.events("probe"), [MAIN_PROBE, FALLBACK_PROBE] * 2)
        self.assertIn("网络检测失败", "\n".join(self.events("logger")))

    def test_concurrent_triggers_submit_once(self):
        self.configure()
        self.settings(hold_login=True)
        first = subprocess.Popen([*self.shell, self.auth, "run"], env=self.env)
        try:
            self.wait_for("login")
            self.assertEqual(json.loads(self.run_script("request", "force"))["result"], "busy")
            self.assertEqual(len(self.events("login")), 1)
        finally:
            (self.root / "release-login").touch()
            self.assertEqual(first.wait(timeout=10), 0)

    def test_lock_released_when_holder_is_killed(self):
        self.configure()
        (self.runtime / "state").write_text("offline authenticating 1 1 matched\n", encoding="utf-8")
        with subprocess.Popen(
            ["flock", "--no-fork", str(self.lock), "sh", "-c", "echo ready; exec /bin/sleep 30"],
            stdout=subprocess.PIPE, text=True,
        ) as holder:
            try:
                self.assertEqual(holder.stdout.readline().strip(), "ready")
                self.run_script("request", "force")
                self.assertEqual(self.events("login"), [])
            finally:
                holder.kill()
                holder.wait(timeout=5)
        self.assertTrue(self.lock.is_file())
        self.assertEqual(json.loads(self.run_script("status"))["auth"], "interrupted")
        self.run_script("request", "force")
        self.wait_for("login")
        self.wait_for_status("succeeded")
        self.assertEqual(len(self.events("login")), 1)

    def wait_for_status(self, expected, timeout=7):
        deadline = time.monotonic() + timeout
        while True:
            data = json.loads(self.run_script("status"))
            if data["auth"] == expected and not data["busy"]:
                return
            self.assertLess(time.monotonic(), deadline, data)
            time.sleep(0.06)

    def test_rpc_contract(self):
        rpc = self.device / "usr/libexec/rpcd/campuslink"
        self.assertEqual(set(json.loads(self.run_script("list", path=rpc))),
                         {"status", "check", "authenticate", "logs"})
        self.run_script("call", "other", rc=1, path=rpc)
        self.configure()
        self.settings(running=False)
        self.assertEqual(json.loads(self.run_script("call", "check", path=rpc))["result"], "stopped")
        self.assertEqual(self.events("login"), [])

    def test_hotplug_uses_configured_uplink_and_returns_to_dispatcher(self):
        self.configure(uplink="custom-uplink")
        hook = self.device / "etc/hotplug.d/iface/95-campuslink"
        self.settings(uplink="custom-uplink", online=[MAIN_PROBE])
        for action, interface in (("ifup", "wwan"), ("ifdown", "custom-uplink"),
                                  ("ifup", "custom-uplink")):
            env = dict(self.env, ACTION=action, INTERFACE=interface)
            dispatched_at = time.monotonic()
            result = subprocess.run(
                [*self.shell, "-c", '. "$1"; echo dispatcher-continues', "hotplug", hook],
                env=env, capture_output=True, text=True, check=True, timeout=5,
            )
            self.assertEqual(result.stdout.strip(), "dispatcher-continues")
        self.wait_for("probe", timeout=16)
        self.assertGreaterEqual(time.monotonic() - dispatched_at, 8)
        self.assertEqual(self.events("ifstatus"), [["custom-uplink"]])
        self.assertEqual(self.events("login"), [])
