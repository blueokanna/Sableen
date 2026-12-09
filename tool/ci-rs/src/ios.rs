use anyhow::{Context, Result, bail, ensure};
use serde_json::Value;
use std::{
    env,
    fs::{self, File},
    io::{self, Read, Write},
    os::unix::process::CommandExt,
    path::Path,
    process::{Child, Command, ExitStatus, Stdio},
    thread,
    time::{Duration, Instant},
};

const STARTUP_TIMEOUT: Duration = Duration::from_secs(90);
const POLL: Duration = Duration::from_millis(250);

fn device(devices: &Value) -> Result<&str> {
    let prefix = "com.apple.CoreSimulator.SimRuntime.iOS-";
    let mut runtimes = devices["devices"]
        .as_object()
        .context("Missing simulator runtimes")?
        .iter()
        .filter_map(|(name, entries)| {
            Some((
                name.strip_prefix(prefix)?
                    .split('-')
                    .map(str::parse::<u32>)
                    .collect::<Result<Vec<_>, _>>()
                    .ok()?,
                entries,
            ))
        })
        .collect::<Vec<_>>();
    runtimes.sort_unstable_by(|a, b| b.0.cmp(&a.0));
    for (_, entries) in runtimes {
        let entries = entries
            .as_array()
            .context("Invalid simulator device list")?;
        if let Some(phone) = entries
            .iter()
            .filter(|device| {
                device["isAvailable"] == true
                    && device["name"]
                        .as_str()
                        .is_some_and(|name| name.starts_with("iPhone"))
            })
            .min_by_key(|device| device["state"] != "Booted")
        {
            return phone["udid"].as_str().context("Missing simulator UDID");
        }
    }
    bail!("No available iPhone simulator")
}

pub fn select_device() -> Result<()> {
    let list = serde_json::from_reader(io::stdin().lock())?;
    println!("{}", device(&list)?);
    Ok(())
}

struct Process(Child);

impl Process {
    fn start(command: &mut Command, transcript: Option<&Path>) -> Result<Self> {
        if let Some(path) = transcript {
            let log = File::create(path)?;
            command.stdout(log.try_clone()?).stderr(log);
        }
        Ok(Self(command.stdin(Stdio::null()).process_group(0).spawn()?))
    }
}

impl Drop for Process {
    fn drop(&mut self) {
        if self.0.try_wait().is_ok_and(|status| status.is_some()) {
            return;
        }
        let group = -(self.0.id() as libc::pid_t);
        // The child leads its own process group, which includes Flutter's tools.
        unsafe { libc::kill(group, libc::SIGTERM) };
        let deadline = Instant::now() + Duration::from_secs(10);
        while Instant::now() < deadline {
            if self.0.try_wait().is_ok_and(|status| status.is_some()) {
                break;
            }
            thread::sleep(POLL);
        }
        unsafe { libc::kill(group, libc::SIGKILL) };
        let _ = self.0.wait();
    }
}

fn simctl(args: &[&str], timeout: u64, log: Option<&Path>) -> Result<()> {
    let mut process = Process::start(Command::new("xcrun").arg("simctl").args(args), log)?;
    let deadline = Instant::now() + Duration::from_secs(timeout);
    loop {
        if let Some(status) = process.0.try_wait()? {
            ensure!(status.success(), "simctl {} failed: {status}", args[0]);
            return Ok(());
        }
        ensure!(Instant::now() < deadline, "simctl {} timed out", args[0]);
        thread::sleep(POLL);
    }
}

fn run_test(command: &mut Command, log: &Path, timeout: Duration) -> Result<Option<ExitStatus>> {
    let mut process = Process::start(command, Some(log))?;
    let mut file = File::open(log)?;
    let mut pending = Vec::new();
    let mut deadline = None;
    loop {
        let status = process.0.try_wait()?;
        file.read_to_end(&mut pending)?;
        let complete = if status.is_some() {
            pending.len()
        } else {
            pending
                .iter()
                .rposition(|&byte| byte == b'\n')
                .map_or(0, |position| position + 1)
        };
        let lines = String::from_utf8_lossy(&pending[..complete]);
        for line in lines.lines() {
            println!("{line}");
            if line.contains("Waiting for VM Service port to be available") {
                deadline.get_or_insert_with(|| Instant::now() + timeout);
            } else if line.contains("VM Service URL on device:") {
                deadline = None;
            }
        }
        pending.drain(..complete);
        io::stdout().flush()?;
        if let Some(status) = status {
            return Ok(Some(status));
        }
        if deadline.is_some_and(|deadline| Instant::now() >= deadline) {
            return Ok(None);
        }
        thread::sleep(POLL);
    }
}

pub fn run() -> Result<()> {
    let simulator = env::var("SIMULATOR_UDID")?;
    let verify = env::var("SABLEEN_VERIFY_PLAYBACK")?;
    let logs = Path::new(&env::var("RUNNER_TEMP")?).join("ios-test-logs");
    fs::create_dir_all(&logs)?;
    for attempt in 1..=2 {
        let mut command = Command::new("flutter");
        command.args([
            "--verbose",
            "test",
            "--no-pub",
            "--reporter",
            "expanded",
            &format!("--dart-define=SABLEEN_VERIFY_PLAYBACK={verify}"),
            "integration_test/playback_test.dart",
            "-d",
            &simulator,
        ]);
        if let Some(status) = run_test(
            &mut command,
            &logs.join(format!("flutter-{attempt}.log")),
            STARTUP_TIMEOUT,
        )? {
            ensure!(status.success(), "iOS integration tests failed: {status}");
            return Ok(());
        }
        eprintln!("Flutter VM service did not start within 90 seconds on attempt {attempt}");
        if let Err(error) = simctl(
            &[
                "spawn",
                &simulator,
                "log",
                "show",
                "--last",
                "3m",
                "--style",
                "compact",
                "--predicate",
                "process == \"Runner\"",
            ],
            30,
            Some(&logs.join(format!("simulator-{attempt}.log"))),
        ) {
            eprintln!("Simulator diagnostics: {error}");
        }
        if attempt == 1 {
            simctl(&["shutdown", &simulator], 30, None)?;
            simctl(&["bootstatus", &simulator, "-b"], 180, None)?;
        }
    }
    bail!("Flutter VM service timed out twice")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn started_suite_retains_its_test_failure() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let mut command = Command::new("sh");
        command.args(["-c", "echo 'Waiting for VM Service port to be available'; echo 'VM Service URL on device: ready'; exit 7"]);
        assert_eq!(
            run_test(
                &mut command,
                &dir.path().join("flutter.log"),
                STARTUP_TIMEOUT
            )?
            .unwrap()
            .code(),
            Some(7)
        );
        Ok(())
    }

    #[test]
    fn newest_ios_runtime_wins_and_booted_iphone_is_preferred() {
        let device_list = serde_json::json!({"devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-18-9": [{"udid":"old","isAvailable":true,"name":"iPhone","state":"Booted"}],
            "com.apple.CoreSimulator.SimRuntime.iOS-18-10": [
                {"udid":"off","isAvailable":true,"name":"iPhone","state":"Shutdown"},
                {"udid":"tablet","isAvailable":true,"name":"iPad","state":"Booted"},
                {"udid":"chosen","isAvailable":true,"name":"iPhone","state":"Booted"}
            ]
        }});
        assert_eq!(device(&device_list).unwrap(), "chosen");
    }
}
