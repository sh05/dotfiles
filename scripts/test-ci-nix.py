#!/usr/bin/env python3
"""Offline tests for the Darwin CI entry point."""
import importlib.util
import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch, call

spec = importlib.util.spec_from_file_location("ci_nix", Path(__file__).with_name("ci-nix.py"))
ci = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ci)


class TestCiNix(unittest.TestCase):
    @patch.object(ci.platform, "system", return_value="Darwin")
    @patch.object(ci.platform, "machine", return_value="arm64")
    @patch.object(ci.subprocess, "check_output")
    @patch.object(ci.subprocess, "run")
    def test_builds_each_configuration_without_links(self, run, output, machine, system):
        output.return_value = json.dumps(["first", "name.with.dot"])
        ci.main()
        self.assertEqual(run.call_args_list, [
            call(("nix", "flake", "check", "--no-write-lock-file"), check=True),
            call(("nix", "build", "--no-write-lock-file", "--no-link", '.#darwinConfigurations."first".system'), check=True),
            call(("nix", "build", "--no-write-lock-file", "--no-link", '.#darwinConfigurations."name.with.dot".system'), check=True),
        ])

    @patch.object(ci.platform, "system", return_value="Darwin")
    @patch.object(ci.platform, "machine", return_value="arm64")
    @patch.object(ci.subprocess, "check_output", return_value="[]")
    @patch.object(ci.subprocess, "run")
    def test_empty_configurations_fail(self, run, output, machine, system):
        with self.assertRaises(SystemExit):
            ci.main()
        self.assertEqual(run.call_count, 1)

    @patch.object(ci.platform, "system", return_value="Linux")
    @patch.object(ci.subprocess, "run")
    def test_wrong_platform_fails_without_running_nix(self, run, system):
        with self.assertRaises(SystemExit):
            ci.main()
        run.assert_not_called()

    @patch.object(ci.platform, "system", return_value="Darwin")
    @patch.object(ci.platform, "machine", return_value="arm64")
    @patch.object(ci.subprocess, "run", side_effect=subprocess.CalledProcessError(1, "nix"))
    @patch.object(ci.subprocess, "check_output")
    def test_flake_failure_stops_build(self, output, run, machine, system):
        with self.assertRaises(subprocess.CalledProcessError):
            ci.main()
        output.assert_not_called()


if __name__ == "__main__":
    unittest.main()
