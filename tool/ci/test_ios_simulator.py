import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from ios_simulator_test import main, run_test


class SimulatorTestRunnerTests(unittest.TestCase):
    def test_a_started_suite_keeps_its_failure_status(self):
        command = [sys.executable, '-u', '-c',
                   'print("Waiting for VM Service port to be available..."); '
                   'print("VM Service URL on device: http://127.0.0.1:1234/"); raise SystemExit(7)']
        with TemporaryDirectory() as folder, patch('sys.stdout'):
            self.assertEqual(run_test(command, Path(folder) / 'flutter.log', vm_timeout=1), 7)

    def test_only_vm_service_timeout_reboots_and_retries(self):
        with TemporaryDirectory() as folder, patch.dict(os.environ, {
            'RUNNER_TEMP': folder, 'SIMULATOR_UDID': 'simulator', 'SABLEEN_VERIFY_PLAYBACK': 'true',
        }), patch('builtins.print'), patch('ios_simulator_test.run_test', side_effect=[None, 7]) as test, \
                patch('ios_simulator_test.subprocess.run') as simulator:
            self.assertEqual(main(), 7)
            self.assertEqual(test.call_count, 2)
            self.assertIn('--dart-define=SABLEEN_VERIFY_PLAYBACK=true', test.call_args.args[0])
            commands = [call.args[0] for call in simulator.call_args_list]
            self.assertEqual(commands[-2:], [['xcrun', 'simctl', 'shutdown', 'simulator'],
                                             ['xcrun', 'simctl', 'bootstatus', 'simulator', '-b']])
