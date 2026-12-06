"""Run the iOS integration test with a bounded VM service startup retry."""
from contextlib import suppress
import os
from pathlib import Path
import signal
import subprocess
import sys
import time


def stop(process):
    with suppress(ProcessLookupError):
        os.killpg(process.pid, signal.SIGTERM)
    try:
        process.wait(timeout=10)
    except subprocess.TimeoutExpired:
        with suppress(ProcessLookupError):
            os.killpg(process.pid, signal.SIGKILL)
        process.wait()


def run_test(command, transcript, *, vm_timeout=90):
    deadline = None
    with (transcript.open('wb') as log,
          subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT, start_new_session=True) as process,
          transcript.open(encoding='utf-8', errors='replace') as output):
        try:
            while True:
                for line in output:
                    sys.stdout.write(line)
                    if 'Waiting for VM Service port to be available' in line:
                        deadline = time.monotonic() + vm_timeout
                    elif 'VM Service URL on device:' in line:
                        deadline = None
                sys.stdout.flush()
                status = process.poll()
                if status is not None:
                    print(output.read(), end='', flush=True)
                    return status
                if deadline is not None and time.monotonic() >= deadline:
                    return None
                time.sleep(0.25)
        finally:
            if process.poll() is None:
                stop(process)


def main():
    simulator = os.environ['SIMULATOR_UDID']
    logs = Path(os.environ['RUNNER_TEMP']) / 'ios-test-logs'
    logs.mkdir(parents=True, exist_ok=True)
    command = ['flutter', '--verbose', 'test', '--no-pub', '--reporter', 'expanded',
               '--dart-define=SABLEEN_VERIFY_PLAYBACK=' + os.environ['SABLEEN_VERIFY_PLAYBACK'],
               'integration_test/playback_test.dart', '-d', simulator]
    for attempt in (1, 2):
        status = run_test(command, logs / f'flutter-{attempt}.log')
        if status is not None:
            return status
        print(f'Flutter VM service did not start within 90 seconds on attempt {attempt}', flush=True)
        with (logs / f'simulator-{attempt}.log').open('wb') as log:
            try:
                subprocess.run(['xcrun', 'simctl', 'spawn', simulator, 'log', 'show', '--last', '3m',
                                '--style', 'compact', '--predicate', 'process == "Runner"'],
                               stdout=log, stderr=subprocess.STDOUT, timeout=30)
            except subprocess.TimeoutExpired:
                log.write(b'\nSimulator log collection timed out\n')
        if attempt == 1:
            subprocess.run(['xcrun', 'simctl', 'shutdown', simulator], check=True, timeout=30)
            subprocess.run(['xcrun', 'simctl', 'bootstatus', simulator, '-b'], check=True, timeout=180)
    return 1


def cancel(signum, _frame):
    raise SystemExit(128 + signum)


if __name__ == '__main__':
    signal.signal(signal.SIGTERM, cancel)
    sys.exit(main())
