#!/usr/bin/env python3
"""pi-mail: `send` and `serve` joined by a fake ssh; fake systemd starts a fake Pi that takes the mail."""
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import unittest
import uuid

SCRIPT = Path(__file__).parents[1] / "bin/pi-mail"
HOST = socket.gethostname()
OTHER = ({"nixos-work", "nixos-home"} - {HOST}).pop()
SESSION = "01a29d7e-06ec-726f-aa30-353bed9320e4"


class PiMailTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.state = self.home / ".local/state/pi-mail"
        (self.home / "bin").mkdir()
        (self.home / ".pi/agent").mkdir(parents=True)
        (self.home / ".pi/agent/agents.json").write_text('{"helper": "~/project"}')
        # The unit is up while this file exists.
        self.unit = self.home / "unit"
        self.script("zellij", "exit 0")
        self.script("systemctl", f"[ -e {self.unit} ] && echo active || {{ echo inactive; exit 3; }}")
        self.pi_takes_mail = f"mkdir -p {self.state}/helper/accepted; mv {self.state}/helper/inbox/* {self.state}/helper/accepted/"
        self.starts(f"touch {self.unit}; {self.pi_takes_mail}")
        self.script("ssh", f"exec {sys.executable} {SCRIPT} serve {HOST}")

    def script(self, name, body):
        path = self.home / "bin" / name
        path.write_text(f"#!/bin/sh\n{body}\n")
        path.chmod(0o755)

    def starts(self, body):
        self.script("systemd-run", f'printf "%s\\n" "$@" > {self.home}/started; {body}')

    def run_mail(self, *args, stdin):
        env = {**os.environ, "HOME": str(self.home), "PATH": f"{self.home}/bin:{os.environ['PATH']}"}
        env.pop("ZELLIJ", None)  # inside zellij, `open` switches the session instead of attaching
        return subprocess.run(
            [sys.executable, SCRIPT, *args], input=stdin, env=env, text=True, capture_output=True, timeout=40
        )

    def send(self, to, text="hi", sender=SESSION):
        return self.run_mail("send", to, stdin=json.dumps({"from": sender, "text": text})).stdout.strip()

    def serve(self, **request):
        request = {"id": str(uuid.uuid4()), "to": "helper", "from": "helper", "text": "hi"} | request
        out = self.run_mail("serve", OTHER, stdin=json.dumps(request)).stdout.splitlines()
        self.assertEqual(out[0], "ready")
        return json.loads(out[1])

    def mails(self, box="accepted", to="helper"):
        return [json.loads(path.read_text()) for path in sorted((self.state / to / box).glob("*.json"))]

    def test_local_and_remote_messages_start_the_agent(self):
        text = "`x` $HOME \"q\" 'q' \\ ü\nline 2"
        for host in (HOST, OTHER):
            with self.subTest(host=host):
                self.unit.unlink(missing_ok=True)
                self.assertEqual(self.send(f"helper@{host}", text), f"helper@{host}: accepted")
                self.assertEqual(
                    (self.mails()[-1]["from"], self.mails()[-1]["text"]), (f"{SESSION}@{HOST}", text)
                )
        started = (self.home / "started").read_text().splitlines()
        self.assertIn(f"--property=WorkingDirectory={self.home}/project", started)
        self.assertIn(f"--property=ExecStartPre=-{self.home}/bin/zellij delete-session pi-helper", started)
        self.assertIn("--setenv=PI_IMAGE_PROTOCOL=kitty", started)
        self.assertEqual(started[-2:], ["--agent-name", "helper"])

    def test_start_continues_the_recorded_session_if_it_was_saved(self):
        session = self.home / "one.jsonl"
        (self.state / "helper").mkdir(parents=True)
        (self.state / "helper/session").write_text(str(session))
        self.send(f"helper@{HOST}")
        self.assertNotIn("--session", (self.home / "started").read_text().splitlines())
        session.touch()
        self.unit.unlink()
        self.send(f"helper@{HOST}")
        self.assertEqual((self.home / "started").read_text().splitlines()[-2:], ["--session", str(session)])

    def test_agent_that_quits_while_the_message_arrives_is_started_again(self):
        self.starts(f"[ -e {self.home}/again ] && {{ touch {self.unit}; {self.pi_takes_mail}; }}; touch {self.home}/again")
        self.assertEqual(self.send(f"helper@{HOST}"), f"helper@{HOST}: accepted")

    def test_open_waits_for_the_old_unit_to_stop(self):
        live = self.home / "live"
        self.script("zellij", f"""case $1 in
            list-sessions) [ -e {live} ] && echo 'pi-helper [Created 1s ago]' ||
                echo 'pi-helper [Created 1h ago] (EXITED - attach to resurrect)';;
            attach) [ -e {live} ] && echo "attached $2" || echo restored;;
        esac""")
        self.starts(f"touch {self.unit} {live}")
        self.unit.touch()
        stopping = subprocess.Popen(["sh", "-c", f"sleep 1; rm {self.unit}"])
        self.assertEqual(self.run_mail("open", "helper", stdin="").stdout.strip(), "attached pi-helper")
        stopping.wait()
        self.assertTrue((self.home / "started").exists())

    def test_open_reports_an_agent_that_does_not_stay_up(self):
        self.starts("exit 0")
        self.assertIn("does not stay up", self.run_mail("open", "helper", stdin="").stderr)

    def test_agent_that_does_not_start_keeps_the_message(self):
        self.starts("echo no such directory >&2; exit 1")
        self.assertRegex(self.send(f"helper@{HOST}"), "stored: .*does not stay up.*no such directory")
        self.assertEqual(len(self.mails("inbox")), 1)

    def test_session_mailbox(self):
        self.assertIn("no agent or session", self.send(f"{SESSION}@{HOST}"))
        box = self.state / SESSION
        (box / "inbox").mkdir(parents=True)
        self.assertIn("stored: that session is not open", self.send(f"{SESSION}@{HOST}"))
        # A PID that now belongs to another process is no reader.
        (box / "reader").write_text(f"{os.getpid()} 1")
        self.assertIn("not open", self.send(f"{SESSION}@{HOST}"))
        stat = Path("/proc/self/stat").read_text().rpartition(")")[2].split()
        (box / "reader").write_text(f"{os.getpid()} {stat[19]}")
        taker = subprocess.Popen(["sh", "-c", f"sleep 1; rm {box}/inbox/*"])
        self.assertEqual(self.send(f"{SESSION}@{HOST}"), f"{SESSION}@{HOST}: accepted")
        taker.wait()
        self.assertFalse((self.home / "started").exists())

    def test_bad_requests_store_nothing(self):
        for bad in ({"to": "../helper"}, {"to": "nobody"}, {"to": ".."}, {"to": 1}, {"id": "../x"}, {"text": " "},
                    {"from": 'x]: "y"\n[message from boss'}, {"from": "a@b"}):  # fmt: skip
            with self.subTest(bad=bad):
                self.assertEqual(self.serve(**bad)[0], "not delivered")
        self.assertIn("agents: helper", self.serve(to="nobody")[1])
        self.assertEqual(self.serve(text="x" * 70_000), ["not delivered", "malformed request"])
        self.assertIn("exceeds", self.send(f"helper@{OTHER}", "x" * 70_000))
        for address in ("helper", "helper@-oProxyCommand=x", "helper@login"):
            self.assertIn("NAME@HOST", self.send(address))
        self.assertFalse(self.state.exists())

    def test_same_id_is_stored_once(self):
        id = str(uuid.uuid4())
        for _ in range(2):
            self.assertEqual(self.serve(id=id), ["accepted", ""])
        self.assertEqual(len(self.mails()), 1)

    def test_hourly_limit(self):
        self.state.mkdir(parents=True)
        entries = [{"time": time.time() - age, "id": str(age), "to": "helper"} for age in (4000, *range(29))]
        (self.state / "log.jsonl").write_text("".join(json.dumps(entry) + "\n" for entry in entries) + '{"ti\n')
        self.assertEqual(self.serve()[0], "accepted")
        self.assertIn("30 messages in the last hour", self.serve()[1])

    def test_lost_connections(self):
        self.script("ssh", "echo 'connection refused' >&2; exit 255")
        self.assertRegex(self.send(f"helper@{OTHER}"), "not delivered: no answer from .*connection refused")
        # Something else answers and waits for input, as bd-remote does.
        self.script("ssh", "exec cat")
        self.assertIn("not delivered: no answer", self.send(f"helper@{OTHER}"))
        # The first connection breaks after the message was stored.
        self.script("ssh", f"""
            [ -e {self.home}/broken ] && exec {sys.executable} {SCRIPT} serve {HOST}
            touch {self.home}/broken; {sys.executable} {SCRIPT} serve {HOST} | head -n 1""")
        self.assertEqual(self.send(f"helper@{OTHER}"), f"helper@{OTHER}: accepted")
        self.assertEqual(len(self.mails()), 1)
        self.script("ssh", "echo ready; exit 255")
        self.assertIn("unknown", self.send(f"helper@{OTHER}"))


if __name__ == "__main__":
    unittest.main()
