#!/usr/bin/env python3
"""wifi-watchdog: when it reloads the driver, and how it reads ping."""
import importlib.machinery
import importlib.util
from math import inf
from pathlib import Path
from statistics import median
import sys
import unittest
from unittest import mock

sys.dont_write_bytecode = True
SCRIPT = Path(__file__).parents[1] / "scripts/wifi-watchdog"
loader = importlib.machinery.SourceFileLoader("wifi_watchdog", str(SCRIPT))
spec = importlib.util.spec_from_loader(loader.name, loader)
watchdog = importlib.util.module_from_spec(spec)
loader.exec_module(watchdog)


def reloads(delays):
    """The minutes at which a reload happens, with one check per minute."""
    policy = watchdog.Policy(300)
    return [minute for minute, delay in enumerate(delays) if policy.step(minute * 60, delay)]


class PolicyTest(unittest.TestCase):
    def test_reloads_after_three_bad_checks_in_a_row(self):
        self.assertEqual(reloads([2, 5600, inf, 301, 2, 2]), [3])
        self.assertEqual(reloads([5600, 5600, 2, 5600, 5600, 300, 5600]), [])

    def test_pauses_ten_minutes_then_an_hour_when_reloads_do_not_help(self):
        self.assertEqual(reloads([inf] * 140), [2, 12, 72, 132])

    def test_pauses_two_minutes_when_the_last_reload_helped(self):
        self.assertEqual(reloads([inf] * 13 + [2] + [inf] * 20), [2, 12, 16, 26])
        policy = watchdog.Policy(300)
        self.assertEqual([policy.step(now, inf) for now in (0, 10, 20)], [False, False, True])
        policy.good()
        self.assertEqual([policy.step(now, inf) for now in (60, 70, 80, 139, 140)], [False] * 4 + [True])

    def test_checks_again_soon_only_until_the_decision(self):
        policy, waits = watchdog.Policy(300), []
        for now, delay in enumerate([2, inf, inf, inf, inf, inf, inf, 2]):
            policy.step(now, delay)
            waits.append(policy.wait_s())
        self.assertEqual(waits, [60, 10, 10, 60, 10, 10, 60, 60])


class PingTest(unittest.TestCase):
    def test_lost_pings_count_as_infinite(self):
        answers = "64 bytes from 192.168.0.1: icmp_seq=1 ttl=64 time=5600 ms\n64 bytes from 192.168.0.1: icmp_seq=3 ttl=64 time=1.05 ms\n"
        self.assertEqual(watchdog.parse_pings(answers), [5600, 1.05, inf, inf, inf])
        self.assertEqual(median(watchdog.parse_pings("")), inf)

    def test_no_route_is_a_bad_check(self):
        for output in ("", "[]"):
            with mock.patch.object(watchdog, "run", return_value=output):
                self.assertEqual(watchdog.ping_router(), [inf] * 5)


class ReloadTest(unittest.TestCase):
    def test_loads_the_module_and_connects_until_the_router_answers(self):
        calls = []
        with (
            mock.patch.object(watchdog, "run", side_effect=lambda *args: calls.append(args[:2]) or ""),
            mock.patch.object(watchdog, "ping_router", side_effect=[[inf] * 5, [2.0] * 5]),
            mock.patch.object(watchdog.time, "sleep"),
            mock.patch("builtins.print"),
        ):
            self.assertEqual(watchdog.reload_driver(), 2)
        self.assertEqual(calls, [("modprobe", "-r"), ("modprobe", "rtl8192ee"), ("nmcli", "--wait")])


if __name__ == "__main__":
    unittest.main()
