"""simlease tests: fake xcrun, adb, orca, ps, lsappinfo and ioreg on PATH, a temp HOME with a T3 events tree, a temp
state dir. Times are set by writing the state file and the T3 log with past timestamps; no test sleeps."""
import json, os, re, shutil, struct, subprocess, sys, tempfile, time, unittest, zlib
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
SIMLEASE = os.path.join(HERE, "..", "bin", "simlease")
UDID = "AAAAAAAA-1111-2222-3333-444444444444"
UDID2 = "BBBBBBBB-1111-2222-3333-444444444444"
SERIAL = "emulator-5554"
WORKTREE = "repo-1::/work/other-tree"

FAKE = """#!{python} -IS
import json, os, shutil, signal, sys
name = os.path.basename(sys.argv[0])
args = sys.argv[1:]
root = os.environ["FAKE_ROOT"]
with open(os.path.join(root, "calls.log"), "a") as log:
    log.write(" ".join([name] + args) + "\\n")
try:
    with open(os.path.join(root, name + ".json")) as f:
        rules = json.load(f)
except FileNotFoundError:
    rules = []
for index, rule in enumerate(rules):
    if args[:len(rule["args"])] != rule["args"]:
        continue
    if "seq" in rule:
        counter = os.path.join(root, name + "." + str(index) + ".count")
        n = int(open(counter).read()) if os.path.exists(counter) else 0
        open(counter, "w").write(str(n + 1))
        rule = rule["seq"][min(n, len(rule["seq"]) - 1)]
    if rule.get("hang"):
        signal.pause()
    if "copy_to_last" in rule:
        shutil.copyfile(rule["copy_to_last"], args[-1])
    if "stdout_file" in rule:
        with open(rule["stdout_file"], "rb") as f:
            sys.stdout.buffer.write(f.read())
    sys.stdout.write(rule.get("stdout", ""))
    sys.exit(rule.get("exit", 0))
sys.stderr.write("fake " + name + ": no rule for " + repr(args) + "\\n")
sys.exit(97)
"""


def png(width, height, row):
    raw = b"".join(b"\x00" + bytes(row(y)) for y in range(height))

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def screen(clock=0, content=0):
    return png(10, 100, lambda y: [clock if y < 5 else content] * 30)


def iso(ts):
    return datetime.fromtimestamp(ts, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")


def sim_list(*devices):
    return json.dumps({"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-27-0": [
        {"udid": u, "name": n, "state": "Booted"} for u, n in devices]}})


def event(command, minutes_ago, kind="action.recorded", status=None, platform="ios", session="t3-test", flags=None):
    e = {"version": 1, "ts": iso(time.time() - minutes_ago * 60), "session": session, "kind": kind, "command": command}
    if status:
        e["status"] = status
    if platform:
        e["details"] = {"command": command, "platform": platform, "flags": dict(flags or {}, platform=platform)}
    return e


class Rig:
    def __init__(self, test):
        self.test = test
        self.dir = tempfile.mkdtemp(prefix="simlease-test.")
        test.addCleanup(shutil.rmtree, self.dir, True)
        self.home, self.state, self.fake, self.bin, self.sdk = (os.path.join(self.dir, d) for d in ("home", "state", "fake", "bin", "sdk"))
        for d in (self.home, self.state, self.fake, self.bin):
            os.makedirs(d)
        os.symlink(sys.executable, os.path.join(self.bin, "python3"))
        self.env = {"PATH": f"{self.bin}:/usr/bin:/bin", "HOME": self.home, "XDG_STATE_HOME": self.state,
                    "FAKE_ROOT": self.fake, "LANG": "C.UTF-8"}
        for name in ("xcrun", "orca", "ps", "lsappinfo", "ioreg"):
            self.install(os.path.join(self.bin, name))
        self.set_screen(screen())
        self.rules("xcrun", [
            {"args": ["simctl", "list", "devices", "booted", "-j"], "stdout": sim_list((UDID, "iPhone Test"))},
            {"args": ["simctl", "spawn"], "stdout": "ok\n"},
            {"args": ["simctl", "io"], "copy_to_last": self.screen_path},
            {"args": ["simctl", "shutdown"]},
            {"args": ["simctl", "boot"]},
        ])
        self.orca_sessions([])
        self.rules("ps", [{"args": [], "stdout": ""}])
        self.front("Terminal")
        self.hid_idle(5)

    def install(self, path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(FAKE.replace("{python}", sys.executable))
        os.chmod(path, 0o755)

    def rules(self, name, rules):
        with open(os.path.join(self.fake, name + ".json"), "w") as f:
            json.dump(rules, f)

    def set_screen(self, data):
        self.screen_path = os.path.join(self.fake, "screen.png")
        with open(self.screen_path, "wb") as f:
            f.write(data)

    def orca_sessions(self, sessions):
        self.rules("orca", [
            {"args": ["emulator", "list", "--worktree", "all", "--json"], "stdout": json.dumps({"ok": True, "result": {"sessions": sessions}})},
            {"args": ["emulator", "kill"], "stdout": "{}"},
            {"args": ["emulator", "attach"], "stdout": "{}"},
        ])

    def no_orca(self):
        os.remove(os.path.join(self.bin, "orca"))

    def front(self, name):
        self.rules("lsappinfo", [{"args": ["front"], "stdout": "ASN:0x0-0x1:\n"},
                                 {"args": ["info", "-only", "name"], "stdout": f'"{name}" ASN:0x0-0x1: (in front)\n'}])

    def hid_idle(self, seconds):
        self.rules("ioreg", [{"args": ["-c", "IOHIDSystem"], "stdout": f'    | |   "HIDIdleTime" = {int(seconds * 1e9)}\n'}])

    def android(self, orca=True):
        self.install(os.path.join(self.sdk, "platform-tools", "adb"))
        self.install(os.path.join(self.sdk, "emulator", "emulator"))
        self.env["ANDROID_HOME"] = self.sdk
        self.adb_rules()
        if not orca:
            self.no_orca()

    def adb_rules(self, getprop=None):
        self.rules("adb", [
            {"args": ["devices"], "stdout": f"List of devices attached\n{SERIAL}\tdevice\n\n"},
            {"args": ["-s", SERIAL, "shell", "getprop", "sys.boot_completed"], **(getprop or {"stdout": "1\n"})},
            {"args": ["-s", SERIAL, "exec-out", "screencap", "-p"], "stdout_file": self.screen_path},
            {"args": ["-s", SERIAL, "emu", "avd", "name"], "stdout": "Pixel_Test\nOK\n"},
            {"args": ["-s", SERIAL, "emu", "kill"], "stdout": "OK\n"},
        ])

    def run(self, *args, env=None, as_json=True):
        cmd = [SIMLEASE, *args] + (["--json"] if as_json else [])
        p = subprocess.run(cmd, env=dict(self.env, **(env or {})), capture_output=True, text=True, timeout=60)
        self.test.assertNotIn("Traceback", p.stderr + p.stdout)
        data = json.loads(p.stdout) if as_json and p.stdout.lstrip().startswith("{") else None
        return p.returncode, data, p

    def state_file(self, platform="ios", device=UDID):
        return os.path.join(self.state, "simlease", f"{platform}-{device}.json")

    def load(self, platform="ios", device=UDID):
        with open(self.state_file(platform, device)) as f:
            return json.load(f)

    def edit(self, platform="ios", device=UDID, **fields):
        path = self.state_file(platform, device)
        try:
            st = self.load(platform, device)
        except FileNotFoundError:
            st = {"version": 1, "platform": platform, "device": device, "lease": None, "samples": [], "failures": [], "notice": None}
        st.update(fields)
        os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
        with open(path, "w") as f:
            json.dump(st, f)
        return st

    def backdated_samples(self, minutes_ago, platform="ios", device=UDID):
        rc, data, p = self.run("sample", platform)
        self.test.assertEqual(rc, 0, p.stderr)
        now = time.time()
        self.edit(platform, device, samples=[{"ts": now - m * 60, "hash": data["hash"]} for m in minutes_ago])
        return data["hash"]

    def t3(self, session, events):
        d = os.path.join(self.home, ".t3", "userdata", "device", "agent-device", "sessions", session)
        os.makedirs(d, exist_ok=True)
        path = os.path.join(d, "events.ndjson")
        with open(path, "w") as f:
            for e in events:
                f.write(json.dumps(e) + "\n")
        return path

    def stale_t3(self, minutes_ago=25, session="t3-stale"):
        return self.t3(session, [event("open", minutes_ago + 1, session=session), event("snapshot", minutes_ago, session=session)])

    def calls(self):
        try:
            with open(os.path.join(self.fake, "calls.log")) as f:
                return f.read().splitlines()
        except FileNotFoundError:
            return []

    def status(self, *extra, platform="ios"):
        rc, data, p = self.run("status", platform, *extra)
        self.test.assertEqual(rc, 0, p.stderr)
        return data


class Checkpoints(unittest.TestCase):
    def test_stale_t3_session_with_unchanged_screen_is_abandoned_until_the_screen_changes(self):
        rig = Rig(self)
        rig.stale_t3(25)
        rig.backdated_samples([30, 20, 10, 2])
        data = rig.status()
        self.assertEqual(data["verdict"], "abandoned", data["reason"])
        self.assertEqual([(h["kind"], h["who"]) for h in data["holders"]], [("t3", "t3-stale")])
        self.assertGreaterEqual(data["idle_minutes"], 25)
        rig.set_screen(screen(content=200))
        rc, sample, _ = rig.run("sample", "ios")
        self.assertTrue(sample["changed"])
        data = rig.status()
        self.assertEqual(data["verdict"], "busy")
        self.assertIn("activity 0 min ago", data["reason"])

    def test_free_refuses_without_a_five_minute_old_notice_and_then_stops_the_other_worktrees_orca_helper(self):
        rig = Rig(self)
        t3_log = rig.stale_t3(25)

        def fingerprint():
            with open(t3_log) as f:
                return f.read(), os.stat(t3_log).st_mtime_ns

        before = fingerprint()
        rig.orca_sessions([{"worktreeId": WORKTREE, "backend": "ios", "deviceUdid": UDID}])
        rig.backdated_samples([30, 20, 10, 2])
        rc, data, _ = rig.run("free", "ios", "--holder", "builder")
        self.assertEqual(rc, 3)
        self.assertIn("no notice", data["refused"])
        rc, data, _ = rig.run("notice", "ios", "--holder", "builder")
        self.assertEqual(rc, 0)
        text = data["notice"]["text"]
        for part in (UDID, "iPhone Test", "t3 t3-stale", f"orca {WORKTREE}", "idle 25 min", "in 5 min", "builder", "leave it booted"):
            self.assertIn(part, text)
        rc, data, _ = rig.run("free", "ios", "--holder", "builder")
        self.assertEqual(rc, 3)
        self.assertIn("s old", data["refused"])
        self.assertFalse([c for c in rig.calls() if "emulator kill" in c])
        notice = rig.load()["notice"]
        rig.edit(notice=dict(notice, ts=notice["ts"] - 301))
        rc, data, p = rig.run("free", "ios", "--holder", "builder")
        self.assertEqual(rc, 0, p.stdout)
        self.assertTrue(data["freed"])
        self.assertIn(f"orca emulator kill --device {UDID} --worktree id:{WORKTREE} --json", rig.calls())
        self.assertEqual(rig.load()["lease"]["holder"], "builder")
        self.assertIsNone(rig.load()["notice"])
        self.assertEqual(fingerprint(), before)
        self.assertFalse([c for c in rig.calls() if "shutdown" in c or re.search(r"erase|wipe|delete", c)])
        self.assertEqual(rig.status()["verdict"], "busy")

    def test_two_health_timeouts_sixty_seconds_apart_are_frozen_and_free_shuts_down_and_boots(self):
        rig = Rig(self)
        rig.rules("xcrun", [
            {"args": ["simctl", "list", "devices", "booted", "-j"], "stdout": sim_list((UDID, "iPhone Test"))},
            {"args": ["simctl", "spawn"], "hang": True},
            {"args": ["simctl", "shutdown"]},
            {"args": ["simctl", "boot"]},
        ])
        fast = {"SIMLEASE_HEALTH_TIMEOUT": "1"}
        rc, data, _ = rig.run("status", "ios", env=fast)
        self.assertEqual(data["verdict"], "free")
        self.assertIn("timed out", data["health"]["detail"])
        first = rig.load()["failures"]
        self.assertEqual(len(first), 1)
        rig.edit(failures=[first[0] - 61])
        rc, data, _ = rig.run("status", "ios", env=fast)
        self.assertEqual(data["verdict"], "frozen")
        rc, data, _ = rig.run("free", "ios", "--holder", "builder", env=fast)
        self.assertEqual(rc, 3)
        self.assertIn("no notice", data["refused"])
        rc, data, _ = rig.run("notice", "ios", "--holder", "builder", env=fast)
        self.assertEqual(rc, 0)
        self.assertIn("shut it down and boot it again", data["notice"]["text"])
        rc, data, p = rig.run("free", "ios", "--holder", "builder", env=fast)
        self.assertEqual(rc, 0, p.stdout)
        calls = rig.calls()
        shutdown, boot = calls.index(f"xcrun simctl shutdown {UDID}"), calls.index(f"xcrun simctl boot {UDID}")
        self.assertLess(shutdown, boot)
        self.assertFalse([c for c in calls if re.search(r"erase|wipe|delete", c)])
        st = rig.load()
        self.assertEqual(st["failures"], [])
        self.assertEqual(st["lease"]["holder"], "builder")

    def test_health_failures_under_sixty_seconds_apart_are_not_frozen(self):
        rig = Rig(self)
        rig.rules("xcrun", [{"args": ["simctl", "list", "devices", "booted", "-j"], "stdout": sim_list((UDID, "iPhone Test"))},
                            {"args": ["simctl", "spawn"], "exit": 1}])
        rig.status()
        rig.edit(failures=[rig.load()["failures"][0] - 30])
        self.assertEqual(rig.status()["verdict"], "free")

    def test_frozen_android_is_killed_and_reattached_through_orca(self):
        rig = Rig(self)
        rig.android()
        fail, ok = {"stdout": "0\n"}, {"stdout": "1\n"}
        rig.adb_rules(getprop={"seq": [fail, fail, fail, fail, ok]})
        rig.status(platform="android")
        rig.edit("android", SERIAL, failures=[rig.load("android", SERIAL)["failures"][0] - 61])
        self.assertEqual(rig.status(platform="android")["verdict"], "frozen")
        rc, _, _ = rig.run("notice", "android", "--holder", "builder")
        self.assertEqual(rc, 0)
        rc, data, p = rig.run("free", "android", "--holder", "builder")
        self.assertEqual(rc, 0, p.stdout)
        calls = rig.calls()
        kill, attach = calls.index(f"adb -s {SERIAL} emu kill"), calls.index("orca emulator attach Pixel_Test --json")
        self.assertLess(kill, attach)
        self.assertFalse([c for c in calls if re.search(r"erase|wipe|delete", c)])


class EdgeCases(unittest.TestCase):
    def test_two_booted_simulators_without_device_is_an_error_listing_both(self):
        rig = Rig(self)
        rig.rules("xcrun", [{"args": ["simctl", "list", "devices", "booted", "-j"], "stdout": sim_list((UDID, "One"), (UDID2, "Two"))},
                            {"args": ["simctl", "spawn"]}])
        rc, _, p = rig.run("status", "ios")
        self.assertEqual(rc, 2)
        self.assertIn(UDID, p.stderr)
        self.assertIn(UDID2, p.stderr)
        rc, data, _ = rig.run("status", "ios", "--device", UDID2)
        self.assertEqual((rc, data["device"], data["name"]), (0, UDID2, "Two"))

    def test_owner_at_the_simulator_is_busy_regardless_of_other_sources(self):
        rig = Rig(self)
        rig.stale_t3(25)
        rig.backdated_samples([30, 20, 10, 2])
        rig.edit(failures=[time.time() - 120, time.time() - 30])
        rig.front("Simulator")
        rig.hid_idle(120)
        data = rig.status()
        self.assertEqual(data["verdict"], "busy")
        self.assertIn("owner", data["reason"])
        rig.hid_idle(25 * 60)
        rig.edit(failures=[])
        self.assertEqual(rig.status()["verdict"], "abandoned")

    def test_owner_at_a_different_front_app_does_not_count(self):
        rig = Rig(self)
        rig.android()
        rig.front("Simulator")
        rig.hid_idle(1)
        self.assertEqual(rig.status(platform="android")["verdict"], "free")
        rig.front("qemu-system-aarch64")
        self.assertEqual(rig.status(platform="android")["verdict"], "busy")

    def test_huge_t3_log_is_read_from_its_last_64_kb_only(self):
        rig = Rig(self)
        path = rig.t3("t3-huge", [])
        head = json.dumps(event("open", -60, session="t3-huge"))
        with open(path, "w") as f:
            f.write(head + "\n")
            filler = json.dumps(event("snapshot", 40, kind="request.finished", session="t3-huge")) + "\n"
            f.write(filler * (2 * 1024 * 1024 // len(filler)))
            f.write(json.dumps(event("close", 30, session="t3-huge")) + "\n")
        self.assertGreater(os.path.getsize(path), 2 * 1024 * 1024)
        self.assertEqual(rig.status()["holders"], [])

    def test_nan_infinity_or_future_t3_timestamps_cannot_crash_or_pin_the_device_busy(self):
        rig = Rig(self)
        future = time.time() + 24 * 3600
        for ts in (float("nan"), float("inf"), -float("inf"), iso(future), future * 1000, 10 ** 400):
            with self.subTest(ts=str(ts)[:30]):
                base = event("open", 0, session="t3-bad")
                rig.t3("t3-bad", [dict(base, ts=ts), dict(event("snapshot", 0, session="t3-bad"), ts=ts)])
                data = rig.status()
                self.assertEqual((data["verdict"], data["holders"]), ("free", []), data["reason"])

    def test_t3_timestamps_up_to_five_minutes_ahead_still_count_as_clock_skew(self):
        rig = Rig(self)
        rig.t3("t3-skew", [event("open", -4, session="t3-skew"), event("press", -4, session="t3-skew")])
        self.assertEqual(rig.status()["verdict"], "busy")

    def test_group_writable_or_symlinked_state_dir_is_refused(self):
        rig = Rig(self)
        state = os.path.join(rig.state, "simlease")
        os.makedirs(state, mode=0o700)
        os.chmod(state, 0o770)
        rc, _, p = rig.run("acquire", "ios", "--holder", "me")
        self.assertEqual(rc, 2)
        self.assertIn("unsafe state dir", p.stderr)
        os.rmdir(state)
        elsewhere = os.path.join(rig.dir, "elsewhere")
        os.makedirs(elsewhere, mode=0o700)
        os.symlink(elsewhere, state)
        rc, _, p = rig.run("acquire", "ios", "--holder", "me")
        self.assertEqual(rc, 2)
        self.assertIn("unsafe state dir", p.stderr)
        self.assertEqual(os.listdir(elsewhere), [])

    def test_lock_file_that_is_a_symlink_is_never_followed(self):
        rig = Rig(self)
        os.makedirs(os.path.join(rig.state, "simlease"), mode=0o700)
        target = os.path.join(rig.dir, "target")
        with open(target, "w") as f:
            f.write("keep\n")
        os.symlink(target, rig.state_file() + ".lock")
        rc, _, p = rig.run("acquire", "ios", "--holder", "me")
        self.assertEqual(rc, 2)
        self.assertIn("cannot open the lock", p.stderr)
        with open(target) as f:
            self.assertEqual(f.read(), "keep\n")

    def test_missing_orca_and_adb_degrade_to_unknown_without_a_crash(self):
        rig = Rig(self)
        rig.no_orca()
        data = rig.status()
        self.assertEqual(data["verdict"], "free")
        self.assertEqual([u["source"] for u in data["unknown_sources"]], ["orca"])
        self.assertIn("unknown: orca", data["reason"])
        rc, _, p = rig.run("status", "android")
        self.assertEqual(rc, 2)
        self.assertIn("adb not found", p.stderr)

    def test_each_failing_source_is_unknown_and_the_rest_still_decide(self):
        rig = Rig(self)
        rig.rules("ps", [{"args": [], "exit": 1}])
        rig.rules("orca", [{"args": ["emulator", "list"], "stdout": "not json"}])
        rig.rules("lsappinfo", [{"args": ["front"], "exit": 1}])
        os.makedirs(os.path.join(rig.home, ".t3/userdata/device/agent-device/sessions/t3-dir/events.ndjson"))
        data = rig.status()
        self.assertEqual(sorted(u["source"] for u in data["unknown_sources"]), ["human", "orca", "process", "t3"])
        self.assertEqual(data["verdict"], "free")
        self.assertIn("unknown: t3, orca, process, human", data["reason"])
        rig.edit(lease={"holder": "other", "acquired": time.time(), "heartbeat": time.time()})
        self.assertEqual(rig.status()["verdict"], "busy")

    def test_every_source_unknown_and_no_samples_is_busy(self):
        rig = Rig(self)
        rig.no_orca()
        rig.rules("ps", [{"args": [], "exit": 1}])
        rig.rules("lsappinfo", [{"args": ["front"], "exit": 1}])
        os.makedirs(os.path.join(rig.home, ".t3/userdata/device/agent-device/sessions/t3-dir/events.ndjson"))
        os.makedirs(os.path.dirname(rig.state_file()))

        def corrupt_state():
            with open(rig.state_file(), "w") as f:
                f.write("{not json")

        corrupt_state()
        data = rig.status()
        self.assertEqual(len(data["unknown_sources"]), 5)
        self.assertEqual(data["verdict"], "busy")
        self.assertIn("no evidence", data["reason"])
        corrupt_state()
        rc, _, _ = rig.run("acquire", "ios", "--holder", "me")
        self.assertEqual(rc, 3)

    def test_lease_past_its_heartbeat_is_stale_and_ignored(self):
        rig = Rig(self)
        now = time.time()
        rig.edit(lease={"holder": "ghost", "acquired": now - 3600, "heartbeat": now - 11 * 60})
        data = rig.status()
        self.assertEqual(data["verdict"], "free")
        self.assertFalse(data["lease"]["live"])
        rc, data, _ = rig.run("acquire", "ios", "--holder", "me")
        self.assertEqual(rc, 0)
        self.assertEqual(rig.load()["lease"]["holder"], "me")

    def test_sleep_gap_or_clock_jump_restarts_the_idle_clock(self):
        rig = Rig(self)
        rig.stale_t3(60)
        rig.backdated_samples([50, 45, 18, 10, 1])
        data = rig.status()
        self.assertEqual(data["verdict"], "busy")
        self.assertIn("20 continuous minutes", data["reason"])
        rig.backdated_samples([60, 50, 40, 30, 25])
        self.assertEqual(rig.status()["verdict"], "busy")
        h = rig.backdated_samples([30, 20, 10])
        rig.edit(samples=rig.load()["samples"] + [{"ts": time.time() + 3600, "hash": h}])
        self.assertEqual(rig.status()["verdict"], "busy")

    def test_free_rechecks_and_refuses_when_the_holder_came_back_after_the_notice(self):
        rig = Rig(self)
        rig.stale_t3(25)
        rig.backdated_samples([30, 20, 10, 2])
        rc, _, _ = rig.run("notice", "ios", "--holder", "builder")
        self.assertEqual(rc, 0)
        notice = rig.load()["notice"]
        rig.edit(notice=dict(notice, ts=notice["ts"] - 400))
        rig.t3("t3-stale", [event("open", 26, session="t3-stale"), event("press", 1, session="t3-stale")])
        rc, data, _ = rig.run("free", "ios", "--holder", "builder")
        self.assertEqual(rc, 3)
        self.assertIn("busy", data["refused"])
        self.assertIsNone(rig.load()["lease"])

    def test_notice_is_invalid_after_activity_between_notice_and_free(self):
        rig = Rig(self)
        rig.stale_t3(40)
        now = time.time()
        rig.edit(samples=[{"ts": now - m * 60, "hash": "before"} for m in (60, 50, 40, 30, 25)]
                 + [{"ts": now - m * 60, "hash": "after"} for m in (22, 15, 10, 5, 1)],
                 notice={"ts": now - 23 * 60, "holder": "builder", "verdict": "abandoned", "text": "notice"})
        self.assertEqual(rig.status()["verdict"], "abandoned")
        rc, data, _ = rig.run("free", "ios", "--holder", "builder")
        self.assertEqual(rc, 3)
        self.assertIn("used after the notice", data["refused"])

    def test_notice_is_refused_when_the_device_is_free_or_busy(self):
        rig = Rig(self)
        rc, data, _ = rig.run("notice", "ios", "--holder", "builder")
        self.assertEqual(rc, 3)
        self.assertFalse(data["noticed"])
        self.assertIsNone(rig.load()["notice"])


class T3Hold(unittest.TestCase):
    WEEKS = 27 * 24 * 60

    def test_weeks_old_unclosed_t3_session_next_to_a_fresh_acquire_is_free(self):
        rig = Rig(self)
        for session, minutes_ago in (("t3-orphan-1", self.WEEKS), ("t3-orphan-2", self.WEEKS - 7 * 24 * 60)):
            rig.t3(session, [event("open", minutes_ago + 30, session=session), event("screenshot", minutes_ago, session=session)])
        data = rig.status()
        self.assertEqual((data["verdict"], data["holders"]), ("free", []), data["reason"])
        rc, data, p = rig.run("acquire", "ios", "--holder", "qa")
        self.assertEqual(rc, 0, p.stdout)
        self.assertEqual(rig.status("--holder", "qa")["verdict"], "free")
        self.assertEqual(rig.run("release", "ios", "--holder", "qa")[0], 0)
        self.assertEqual(rig.run("acquire", "ios", "--holder", "next")[0], 0)

    def test_unclosed_t3_session_older_than_the_last_free_stays_ignored_after_release(self):
        rig = Rig(self)
        t3_log = rig.stale_t3(40)
        with open(t3_log) as f:
            before = f.read()
        rig.backdated_samples([60, 45, 30, 15, 2])
        self.assertEqual(rig.status()["verdict"], "abandoned")
        self.assertEqual(rig.run("notice", "ios", "--holder", "builder")[0], 0)
        rig.edit(notice=dict(rig.load()["notice"], ts=time.time() - 301))
        rc, data, p = rig.run("free", "ios", "--holder", "builder")
        self.assertEqual((rc, data["freed"]), (0, True), p.stdout)
        self.assertEqual(rig.run("release", "ios", "--holder", "builder")[0], 0)
        data = rig.status()
        self.assertEqual((data["verdict"], data["holders"]), ("free", []), data["reason"])
        rc, _, p = rig.run("acquire", "ios", "--holder", "next")
        self.assertEqual(rc, 0, p.stdout)
        with open(t3_log) as f:
            self.assertEqual(f.read(), before)

    def test_callers_own_t3_session_is_not_a_holder_and_is_ignored_after_its_acquire(self):
        rig = Rig(self)
        rig.t3("t3-mine", [event("open", 3, session="t3-mine"), event("press", 1, session="t3-mine")])
        self.assertEqual(rig.status("--holder", "qa")["verdict"], "busy")
        self.assertEqual(rig.status("--holder", "qa", "--owns", "t3-mine")["verdict"], "free")
        rc, _, p = rig.run("acquire", "ios", "--holder", "qa", "--owns", "t3-mine")
        self.assertEqual(rc, 0, p.stdout)
        self.assertEqual(rig.run("release", "ios", "--holder", "qa")[0], 0)
        self.assertEqual(rig.status()["verdict"], "free")

    def test_t3_session_that_names_another_device_is_ignored(self):
        rig = Rig(self)
        for named, expected in ((UDID2, "free"), (UDID, "busy"), ("iPhone Test", "busy")):
            with self.subTest(named):
                rig.t3("t3-named", [event("open", 3, session="t3-named", flags={"device": named}),
                                    event("press", 1, session="t3-named")])
                self.assertEqual(rig.status()["verdict"], expected)


class Commands(unittest.TestCase):
    def test_acquire_heartbeat_release_only_by_the_holder(self):
        rig = Rig(self)
        rc, data, _ = rig.run("acquire", "ios", "--holder", "me")
        self.assertEqual((rc, data["lease"]["holder"]), (0, "me"))
        self.assertEqual(rig.status()["verdict"], "busy")
        self.assertEqual(rig.status("--holder", "me")["verdict"], "free")
        rc, data, _ = rig.run("acquire", "ios", "--holder", "other")
        self.assertEqual((rc, data["acquired"], data["status"]["verdict"]), (3, False, "busy"))
        self.assertEqual(rig.run("acquire", "ios", "--holder", "me")[0], 0)
        self.assertEqual(rig.run("heartbeat", "ios", "--holder", "other")[0], 3)
        self.assertEqual(rig.run("release", "ios", "--holder", "other")[0], 3)
        before = rig.load()["lease"]["heartbeat"]
        self.assertEqual(rig.run("heartbeat", "ios", "--holder", "me")[0], 0)
        self.assertGreaterEqual(rig.load()["lease"]["heartbeat"], before)
        self.assertEqual(rig.run("release", "ios", "--holder", "me")[0], 0)
        self.assertIsNone(rig.load()["lease"])
        self.assertEqual(rig.status()["verdict"], "free")
        self.assertEqual(rig.run("release", "ios", "--holder", "me")[0], 0)

    def test_release_finds_the_lease_after_the_device_shut_down(self):
        rig = Rig(self)
        rig.run("acquire", "ios", "--holder", "me")
        rig.rules("xcrun", [{"args": ["simctl", "list", "devices", "booted", "-j"], "stdout": sim_list()}])
        rc, _, p = rig.run("release", "ios", "--holder", "me")
        self.assertEqual(rc, 0, p.stderr)
        self.assertIsNone(rig.load()["lease"])

    def test_no_booted_device_is_free_and_not_booted(self):
        rig = Rig(self)
        rig.rules("xcrun", [{"args": ["simctl", "list", "devices", "booted", "-j"], "stdout": sim_list()}])
        data = rig.status()
        self.assertEqual((data["verdict"], data["booted"], data["device"]), ("free", False, None))
        rc, _, p = rig.run("acquire", "ios", "--holder", "me")
        self.assertEqual(rc, 2)
        self.assertIn("--device", p.stderr)

    def test_dry_run_prints_would_free_and_runs_nothing(self):
        rig = Rig(self)
        rig.stale_t3(25)
        rig.orca_sessions([{"worktreeId": WORKTREE, "backend": "ios", "deviceUdid": UDID}])
        rig.backdated_samples([30, 20, 10, 2])
        rig.run("notice", "ios", "--holder", "builder")
        rig.edit(notice=dict(rig.load()["notice"], ts=time.time() - 301))
        rc, _, p = rig.run("free", "ios", "--holder", "builder", "--dry-run", as_json=False)
        self.assertEqual(rc, 0)
        self.assertTrue(p.stdout.startswith(f"WOULD FREE ios iPhone Test ({UDID}): abandoned"))
        self.assertIn(f"orca emulator kill --device {UDID} --worktree id:{WORKTREE} --json", p.stdout)
        self.assertFalse([c for c in rig.calls() if "emulator kill" in c])
        self.assertIsNone(rig.load()["lease"])

    def test_dry_run_for_frozen_android_without_orca_starts_the_sdk_emulator(self):
        rig = Rig(self)
        rig.android(orca=False)
        rig.adb_rules(getprop={"stdout": "0\n"})
        rig.status(platform="android")
        rig.edit("android", SERIAL, failures=[rig.load("android", SERIAL)["failures"][0] - 61])
        rig.run("notice", "android", "--holder", "builder")
        rc, data, _ = rig.run("free", "android", "--holder", "builder", "--dry-run")
        self.assertEqual(rc, 0)
        emulator = os.path.join(rig.sdk, "emulator", "emulator")
        self.assertEqual(data["commands"][:2], [f"{os.path.join(rig.sdk, 'platform-tools', 'adb')} -s {SERIAL} emu kill", f"{emulator} -avd Pixel_Test"])
        self.assertFalse([c for c in rig.calls() if "emu kill" in c])

    def test_status_bar_changes_do_not_count_as_screen_activity(self):
        rig = Rig(self)
        first = rig.run("sample", "ios")[1]
        rig.set_screen(screen(clock=255))
        second = rig.run("sample", "ios")[1]
        self.assertEqual(first["hash"], second["hash"])
        self.assertFalse(second["changed"])
        rig.set_screen(b"not a png")
        third = rig.run("sample", "ios")[1]
        self.assertTrue(third["hash"].startswith("file:"))

    def test_android_sample_hashes_screencap(self):
        rig = Rig(self)
        rig.android()
        rc, data, p = rig.run("sample", "android")
        self.assertEqual(rc, 0, p.stderr)
        self.assertTrue(data["hash"].startswith("rows:"))
        self.assertIn(f"adb -s {SERIAL} exec-out screencap -p", rig.calls())

    def test_rehydration_drops_malformed_state_entries(self):
        rig = Rig(self)
        rig.edit(lease={"holder": 5}, samples=[{"ts": "x"}, 7, {"ts": time.time(), "hash": "h"}], failures=["x", None], notice="bad")
        data = rig.status()
        self.assertEqual((data["verdict"], data["lease"], data["notice"]), ("free", None, None))
        st = rig.load()
        self.assertEqual(len(st["samples"]), 1)
        self.assertEqual(st["failures"], [])

    def test_invalid_device_and_holder_are_rejected(self):
        rig = Rig(self)
        self.assertEqual(rig.run("status", "ios", "--device", "-rf")[0], 2)
        self.assertEqual(rig.run("acquire", "ios", "--holder", "a\nb")[0], 2)
        self.assertEqual(rig.run("free", "ios")[0], 2)

    def test_process_holders_are_classified_by_their_ancestors(self):
        rig = Rig(self)
        rows = [
            (100, 1, "/Applications/T3 Code.app/Contents/MacOS/T3 Code"),
            (101, 100, f"xcodebuild test-without-building -destination id={UDID}"),
            (200, 1, "/Applications/Orca.app/Contents/MacOS/Orca"),
            (201, 200, f"serve-sim --device {UDID}"),
            (300, 1, "-zsh"),
            (301, 300, f"xcrun simctl spawn {UDID} log stream"),
            (400, 1, "/Applications/Xcode.app/Contents/MacOS/Xcode"),
            (401, 400, f"lldb-rpc-server {UDID}"),
            (500, 1, f"/Users/me/Library/Developer/CoreSimulator/Devices/{UDID}/data/App.app/App"),
            (501, 1, f"launchd_sim /Users/me/Library/Developer/CoreSimulator/Devices/{UDID}/data/var/run/launchd_bootstrap.plist"),
            (502, 300, f"/bin/sh simlease status ios --device {UDID}"),
            (503, 300, f"tool {UDID}0"),
        ]
        rig.rules("ps", [{"args": [], "stdout": "".join(f"{p:>5} {pp:>5} 01:00 {c}\n" for p, pp, c in rows)}])
        data = rig.status()
        self.assertEqual([h["who"] for h in data["holders"]], ["t3 pid 101", "orca pid 201", "terminal pid 301", "xcode pid 401"])
        self.assertEqual({h["kind"] for h in data["holders"]}, {"process"})
        self.assertEqual([h["detail"] for h in data["holders"]],
                         ["xcodebuild pid 101", "serve-sim pid 201", "xcrun pid 301", "lldb-rpc-server pid 401"])


class TruthTable(unittest.TestCase):
    def test_verdict_across_sources(self):
        def lease(who, minutes_ago):
            return lambda rig: rig.edit(lease={"holder": who, "acquired": time.time() - 3600, "heartbeat": time.time() - minutes_ago * 60})

        def orca(rig):
            rig.orca_sessions([{"worktreeId": WORKTREE, "backend": "ios", "deviceUdid": UDID}])

        def orca_other_device(rig):
            rig.orca_sessions([{"worktreeId": WORKTREE, "backend": "ios", "deviceUdid": UDID2}])

        def process(rig):
            rig.rules("ps", [{"args": [], "stdout": f"  300     1 01:00 -zsh\n  301   300 01:00 xcrun simctl spawn {UDID} log stream\n"}])

        def watched(rig):
            rig.backdated_samples([30, 20, 10, 2])

        def changed_recently(rig):
            rig.backdated_samples([30, 20, 10])
            rig.set_screen(screen(content=99))
            rig.run("sample", "ios")

        def human(rig):
            rig.front("Simulator")
            rig.hid_idle(60)

        def frozen(rig):
            rig.rules("xcrun", [{"args": ["simctl", "list", "devices", "booted", "-j"], "stdout": sim_list((UDID, "iPhone Test"))},
                                {"args": ["simctl", "spawn"], "exit": 1}, {"args": ["simctl", "io"], "copy_to_last": rig.screen_path}])
            rig.edit(failures=[time.time() - 90])

        def t3(minutes_ago, closed=False, platform="ios"):
            def setup(rig):
                events = [event("open", minutes_ago + 1, platform=platform), event("snapshot", minutes_ago, platform=platform)]
                rig.t3("t3-row", events + ([event("close", minutes_ago, platform=platform)] if closed else []))
            return setup

        def t3_alive(status):
            def setup(rig):
                rig.t3("t3-row", [event("open", 5), event("snapshot", 0.5, kind="request.finished", status=status)])
            return setup

        def t3_failed_open(rig):
            rig.t3("t3-row", [event("open", 3, kind="request.finished", status="error", platform=None)])

        me = ["--holder", "me"]
        rows = [
            ("nothing holds it", [], None, "free"),
            ("live lease of another holder", [lease("other", 1)], None, "busy"),
            ("my own live lease", [lease("me", 1)], me, "free"),
            ("stale lease, watched", [lease("other", 11), watched], None, "free"),
            ("t3 session active 2 min ago", [t3(2)], None, "busy"),
            ("t3 session closed", [t3(30, closed=True), watched], None, "free"),
            ("t3 open that failed", [t3_failed_open], None, "free"),
            ("t3 session on android only", [t3(30, platform="android"), watched], None, "free"),
            ("t3 stale and watched 30 min", [t3(25), watched], None, "abandoned"),
            ("t3 stale, screen never sampled", [t3(25)], None, "busy"),
            ("t3 stale, screen changed recently", [t3(25), changed_recently], None, "busy"),
            ("t3 session weeks old, never closed", [t3(27 * 24 * 60)], None, "free"),
            ("orca helper, watched", [orca, watched], None, "abandoned"),
            ("orca helper on another device", [orca_other_device, watched], None, "free"),
            ("orca helper the caller owns", [orca, watched], me + ["--owns", WORKTREE], "free"),
            ("orca helper of the caller's worktree as holder", [orca, watched], ["--holder", WORKTREE], "free"),
            ("orca helper, screen changed recently", [orca, changed_recently], None, "busy"),
            ("terminal process, watched", [process, watched], None, "abandoned"),
            ("owner at the Simulator", [human], None, "busy"),
            ("owner at the Simulator beats frozen", [frozen, human], None, "busy"),
            ("frozen, no holder", [frozen], None, "frozen"),
            ("frozen beats abandoned", [t3(25), watched, frozen], None, "frozen"),
            ("frozen, another holder heartbeat after the first failure", [frozen, lease("other", 1)], None, "busy"),
            ("frozen, another holder heartbeat before the first failure", [frozen, lease("other", 5)], None, "frozen"),
            ("frozen, screen changed after the first failure", [frozen, changed_recently], None, "busy"),
            ("frozen, a T3 event without an error 30 s ago", [frozen, t3_alive("ok")], None, "busy"),
            ("frozen, a T3 event with an error 30 s ago", [frozen, t3_alive("error")], None, "frozen"),
        ]
        for name, setups, args, expected in rows:
            with self.subTest(name):
                rig = Rig(self)
                for setup in setups:
                    setup(rig)
                data = rig.status(*(args or []))
                self.assertEqual(data["verdict"], expected, f"{name}: {data['reason']}")


class Invariants(unittest.TestCase):
    def test_no_erase_wipe_or_delete_anywhere_in_simlease(self):
        with open(SIMLEASE, encoding="utf-8") as f:
            source = f.read()
        self.assertIsNone(re.search(r"erase|wipe|delete", source, re.I))

    def test_lease_section_never_frees_from_a_qa_run(self):
        with open(os.path.join(HERE, "..", "skills", "qa-run", "references", "native.md"), encoding="utf-8") as f:
            native = f.read()
        for step in ("simlease status <ios|android>", "simlease acquire <platform> --holder", "simlease heartbeat <platform>",
                     "simlease release <platform>", "Never `free` or `notice` from a QA run"):
            self.assertTrue(step in native, step)
        self.assertIsNone(re.search(r"\berase\b|\bwipe\b|wipe-data", native, re.I))


if __name__ == "__main__":
    unittest.main(verbosity=1)
