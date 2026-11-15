# SPDX-License-Identifier: GPL-3.0-only

import json
import os
from pathlib import Path
import re
import shlex
import shutil
import stat
import subprocess
import tempfile
import time
import unittest


REPO = Path(__file__).resolve().parents[1]
MAIN_PROBE = "http://connect.rom.miui.com/generate_204"
FALLBACK_PROBE = "http://www.gstatic.com/generate_204"
DEVICE_PATHS = (
    "/etc/campus-auth.conf",
    "/etc/campus-auth.disabled",
    "/etc/crontabs/root",
    "/etc/hotplug.d/iface/95-campus-auth",
    "/etc/init.d/cron",
    "/etc/openwrt_release",
    "/tmp/campus-auth.flock",
    "/usr/bin/campus-auth.sh",
)


class CampusLinkTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="campuslink-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.source = self.root / "source"
        self.device = self.root / "router"
        self.commands = self.root / "commands"
        self.commands.mkdir()
        self.env = dict(
            os.environ,
            CAMPUSLINK_FIXTURE=str(self.root),
            PATH=f"{self.commands}:{os.environ['PATH']}",
        )
        self.shell = shlex.split(os.environ.get("TEST_SHELL", "sh"))
        self.config = self.device / "etc/campus-auth.conf"
        self.disabled = self.device / "etc/campus-auth.disabled"
        self.crontab = self.device / "etc/crontabs/root"
        self.auth = self.device / "usr/bin/campus-auth.sh"
        self.hook = self.device / "etc/hotplug.d/iface/95-campus-auth"
        self.lock = self.device / "tmp/campus-auth.flock"
        for directory in (self.config.parent, self.auth.parent, self.lock.parent):
            directory.mkdir(parents=True)
        (self.device / "etc/openwrt_release").touch()

        fixture = self.root / "fake_openwrt.py"
        shutil.copyfile(REPO / "tests/fake_openwrt.py", fixture)
        fixture.chmod(0o755)
        for name in ("ifstatus", "jsonfilter", "iw", "iwinfo", "curl", "logger", "id"):
            (self.commands / name).symlink_to(fixture)
        cron = self.device / "etc/init.d/cron"
        cron.parent.mkdir()
        cron.symlink_to(fixture)

        # Stage the real scripts, translating only their fixed router paths.
        paths = re.compile("|".join(map(re.escape, DEVICE_PATHS)))
        for name in ("campus-auth.sh", "95-campus-auth", "install.sh", "uninstall.sh",
                     "scripts/deploy-lib.sh", "campus-auth.conf.example"):
            content = (REPO / name).read_text(encoding="utf-8")
            staged = self.source / name
            staged.parent.mkdir(parents=True, exist_ok=True)
            staged.write_text(
                paths.sub(lambda match: f"{self.device}{match[0]}", content), encoding="utf-8"
            )
        self.settings()

    def settings(self, **values):
        (self.root / "settings.json").write_text(json.dumps(values), encoding="utf-8")

    def configure(self, **values):
        config = (self.source / "campus-auth.conf.example").read_text(encoding="utf-8")
        values = {"USERNAME": "fixture-user", "PASSWORD": "fixture-password", **values}
        for key, value in values.items():
            config = re.sub(rf"^{key}=.*$", lambda _: f"{key}={shlex.quote(value)}", config, flags=re.M)
        self.config.write_text(config, encoding="utf-8")

    def events(self, event):
        path = self.root / "events.jsonl"
        if not path.exists():
            return []
        return [value for name, value in map(json.loads, path.read_text().splitlines()) if name == event]

    def run_script(self, name, *args, rc=0):
        result = subprocess.run(
            [*self.shell, self.source / name, *args], env=self.env,
            text=True, capture_output=True, timeout=12,
        )
        self.assertEqual(result.returncode, rc, result.stdout + result.stderr)

    def wait_for(self, event, timeout=5):
        until = time.monotonic() + timeout
        while not self.events(event):
            self.assertLess(time.monotonic(), until, f"No {event} event")
            time.sleep(0.03)

    def test_pause_without_configuration(self):
        self.disabled.touch()
        self.run_script("campus-auth.sh", "--force")
        self.assertEqual(self.events("ifstatus"), [])
        self.assertEqual(self.events("login"), [])

    def test_missing_configuration(self):
        self.run_script("campus-auth.sh", rc=1)
        self.assertEqual(self.events("login"), [])

    def test_placeholder_and_required_ssid(self):
        self.configure(USERNAME="填写你的校园网账号")
        self.run_script("campus-auth.sh", rc=1)
        self.configure(EXPECTED_SSID="")
        self.run_script("campus-auth.sh", "--force", rc=1)
        self.assertEqual(self.events("ifstatus"), [])

    def test_inactive_interface_and_wrong_or_unknown_ssid(self):
        self.configure()
        for settings in ({"status": {"up": False}}, {"iw": "home-wifi"}, {"iw": "", "iwinfo": ""}):
            with self.subTest(settings=settings):
                self.settings(**settings)
                self.run_script("campus-auth.sh", "--force")
        self.assertEqual(self.events("login"), [])
        self.assertEqual(self.events("probe"), [])

    def test_fallback_device_ssid_and_online_probe(self):
        self.configure()
        self.settings(status={"up": True, "device": "wlan-fallback"}, dev="wlan-fallback",
                      iw="", online=[FALLBACK_PROBE])
        self.run_script("campus-auth.sh")
        self.assertEqual(self.events("iwinfo"), [["wlan-fallback", "info"]])
        self.assertEqual(self.events("probe"), [MAIN_PROBE, FALLBACK_PROBE])
        self.assertEqual(self.events("login"), [])

    def test_force_and_special_characters(self):
        user = "fixture+user@example"
        password = "f'£$\\ &+#?=:\""
        self.configure(USERNAME=user, PASSWORD=password)
        self.settings(online=[MAIN_PROBE], response=' \n dr1003({\n"result":"ok"\n}); \n')
        self.run_script("campus-auth.sh", "--force")
        login, = self.events("login")
        self.assertIn(f"DDDDD={user}", login)
        self.assertIn(f"upass={password}", login)
        self.assertEqual([value for value in login if value.startswith("lang=")], ["lang=zh-cn", "lang=zh"])
        self.assertEqual(self.events("probe"), [MAIN_PROBE])
        logs = "\n".join(self.events("logger"))
        self.assertIn("SUCCESS:", logs)
        self.assertNotIn(password, logs)
        self.assertNotIn(user, logs)

    def test_portal_timeout(self):
        self.configure()
        self.settings(curl_status=28)
        self.run_script("campus-auth.sh", rc=1)
        self.assertEqual(self.events("probe"), [MAIN_PROBE, FALLBACK_PROBE])
        self.assertEqual(len(self.events("login")), 1)
        self.assertIn("curl=28", "\n".join(self.events("logger")))

    def test_portal_rejection_and_malformed_jsonp(self):
        self.configure()
        for response in ('dr1003({"result":0});', 'dr1003({broken});',
                         'other({"result":1});', 'dr1003({"nested":{"result":1}});'):
            with self.subTest(response=response):
                self.settings(response=response)
                self.run_script("campus-auth.sh", "--force", rc=1)
        self.assertEqual(self.events("probe"), [])

    def test_accepted_but_offline(self):
        self.configure()
        self.settings(online_after=[], response='dr1003({"result":"1"});')
        self.run_script("campus-auth.sh", rc=1)
        self.assertEqual(self.events("probe"), [MAIN_PROBE, FALLBACK_PROBE] * 2)
        self.assertIn("网络检测失败", "\n".join(self.events("logger")))

    def test_concurrent_triggers_submit_once(self):
        self.configure()
        self.settings(hold_login=True)
        first = subprocess.Popen([*self.shell, self.source / "campus-auth.sh"], env=self.env)
        try:
            self.wait_for("login")
            self.run_script("campus-auth.sh", "--force")
            self.assertEqual(len(self.events("login")), 1)
        finally:
            (self.root / "release-login").touch()
            self.assertEqual(first.wait(timeout=10), 0)

    def test_lock_released_when_holder_is_killed(self):
        self.configure()
        with subprocess.Popen(
            ["flock", "--no-fork", str(self.lock), "sh", "-c", "echo ready; exec /bin/sleep 30"],
            stdout=subprocess.PIPE, text=True,
        ) as holder:
            try:
                self.assertEqual(holder.stdout.readline().strip(), "ready")
                self.run_script("campus-auth.sh", "--force")
                self.assertEqual(self.events("login"), [])
            finally:
                holder.kill()
                holder.wait(timeout=5)
        self.assertTrue(self.lock.is_file())
        self.run_script("campus-auth.sh", "--force")
        self.assertEqual(len(self.events("login")), 1)

    def test_install_upgrade_and_uninstall(self):
        self.crontab.parent.mkdir()
        other = "0 2 * * * /usr/bin/existing-job\n# local note\n"
        legacy = f"*/5 * * * * {self.auth} >/dev/null 2>&1\n"
        self.crontab.write_text(other + legacy + legacy)
        self.run_script("install.sh")
        self.assertTrue(self.disabled.exists())
        for file, mode in ((self.config, 0o600), (self.auth, 0o700), (self.hook, 0o755)):
            self.assertEqual(stat.S_IMODE(file.stat().st_mode), mode)
        self.configure(UPLINK="custom-uplink")
        original_config = self.config.read_bytes()
        self.disabled.unlink()
        self.run_script("install.sh")
        self.assertFalse(self.disabled.exists())
        self.assertEqual(self.config.read_bytes(), original_config)
        self.assertEqual(self.crontab.read_text(), other + legacy.rstrip("\n") + " # campuslink\n")

        self.run_script("uninstall.sh")
        self.assertEqual(self.crontab.read_text(), other)
        self.assertEqual(self.config.read_bytes(), original_config)
        self.assertTrue(self.disabled.exists())
        self.assertFalse(self.auth.exists())
        self.assertFalse(self.hook.exists())
        self.run_script("uninstall.sh", "--purge")
        self.assertFalse(self.config.exists())
        self.assertFalse(self.disabled.exists())
        self.assertEqual(self.crontab.read_text(), other)

    def test_hotplug_uses_configured_uplink_and_returns_to_dispatcher(self):
        self.run_script("install.sh")
        self.configure(UPLINK="custom-uplink")
        self.disabled.unlink()
        self.settings(uplink="custom-uplink", online=[MAIN_PROBE])
        for action, interface in (("ifup", "wwan"), ("ifdown", "custom-uplink"),
                                  ("ifup", "custom-uplink")):
            env = dict(self.env, ACTION=action, INTERFACE=interface)
            dispatched_at = time.monotonic()
            result = subprocess.run(
                [*self.shell, "-c", '. "$1"; echo dispatcher-continues', "hotplug", self.hook],
                env=env, capture_output=True, text=True, check=True, timeout=5,
            )
            self.assertEqual(result.stdout.strip(), "dispatcher-continues")
        self.wait_for("probe", timeout=16)
        self.assertGreaterEqual(time.monotonic() - dispatched_at, 8)
        self.assertEqual(self.events("ifstatus"), [["custom-uplink"]])
        self.assertEqual(self.events("login"), [])
