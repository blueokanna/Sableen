use crate::assets::{read_json, rows, text};
use anyhow::{Context, Result, bail, ensure};
use regex_lite::Regex;
use serde_json::Value;
use std::{
    env, fs,
    io::Read,
    path::Path,
    process::{Command, Stdio},
    sync::LazyLock,
    thread,
    time::{Duration, Instant},
};
use wait_timeout::ChildExt;

const CATEGORIES: [(&str, &str); 2] = [("红果短剧", "hongguo"), ("红果漫剧", "comic")];
const WINDOW: &str = "/data/local/tmp/sableen-window.xml";

fn capture(program: &str, args: &[&str], seconds: u64) -> Result<Vec<u8>> {
    let mut stdout = tempfile::tempfile()?;
    let mut stderr = tempfile::tempfile()?;
    let mut child = Command::new(program)
        .args(args)
        .stdin(Stdio::null())
        .stdout(stdout.try_clone()?)
        .stderr(stderr.try_clone()?)
        .spawn()?;
    let Some(status) = child.wait_timeout(Duration::from_secs(seconds))? else {
        let _ = child.kill();
        child.wait()?;
        bail!("{program} timed out after {seconds}s");
    };
    use std::io::Seek;
    if !status.success() {
        stderr.rewind()?;
        let mut detail = Vec::new();
        stderr.take(4096).read_to_end(&mut detail)?;
        bail!(
            "{program} failed ({status}): {}",
            String::from_utf8_lossy(&detail).trim()
        );
    }
    stdout.rewind()?;
    let mut result = Vec::new();
    stdout.take(32 << 20).read_to_end(&mut result)?;
    ensure!(
        result.len() < 32 << 20,
        "Unexpectedly large output from {program}"
    );
    Ok(result)
}

fn adb(args: &[&str], seconds: u64) -> Result<Vec<u8>> {
    capture("adb", args, seconds)
}

#[derive(Clone)]
struct Node {
    label: String,
    bounds: String,
}

fn nodes() -> Result<Vec<Node>> {
    adb(&["shell", "rm", "-f", WINDOW], 10)?;
    adb(&["shell", "uiautomator", "dump", WINDOW], 20)?;
    let xml = String::from_utf8(adb(&["exec-out", "cat", WINDOW], 10)?)?;
    Ok(roxmltree::Document::parse(&xml)?
        .descendants()
        .filter(|node| {
            node.has_tag_name("node") && node.attribute("package") == Some("com.blue.sableen")
        })
        .map(|node| Node {
            label: format!(
                "{} {}",
                node.attribute("text").unwrap_or_default(),
                node.attribute("content-desc").unwrap_or_default()
            )
            .trim()
            .to_owned(),
            bounds: node.attribute("bounds").unwrap_or_default().to_owned(),
        })
        .collect())
}

fn wait_for(test: impl Fn(&str) -> bool, seconds: u64) -> Result<Node> {
    let start = Instant::now();
    let mut last = Vec::new();
    while start.elapsed() < Duration::from_secs(seconds) {
        if let Ok(current) = nodes() {
            if let Some(node) = current.iter().find(|node| test(&node.label)) {
                return Ok(node.clone());
            }
            last = current;
        }
        thread::sleep(Duration::from_secs(1));
    }
    let labels = last
        .iter()
        .map(|node| node.label.as_str())
        .filter(|label| !label.is_empty())
        .take(24)
        .collect::<Vec<_>>();
    bail!("Expected Android screen did not appear. Visible labels: {labels:?}");
}

fn tap_at(x: u32, y: u32) -> Result<()> {
    adb(
        &["shell", "input", "tap", &x.to_string(), &y.to_string()],
        10,
    )?;
    Ok(())
}

fn tap(node: Node) -> Result<()> {
    static BOUNDS: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$").unwrap());
    let bounds = BOUNDS
        .captures(&node.bounds)
        .context("Missing Android tap bounds")?;
    let x1: u32 = bounds[1].parse()?;
    let y1: u32 = bounds[2].parse()?;
    let x2: u32 = bounds[3].parse()?;
    let y2: u32 = bounds[4].parse()?;
    ensure!(x1 < x2 && y1 < y2, "Invalid Android tap bounds");
    tap_at(x1.midpoint(x2), y1.midpoint(y2))
}

fn first_title(key: &str) -> Result<Value> {
    let catalog = read_json(format!("assets/catalogs/{key}.json"))?;
    rows(&catalog["dramas"])?
        .first()
        .cloned()
        .context("Empty Android catalog")
}

fn find_title(category: &str, title: &str) -> Result<Node> {
    tap(wait_for(|label| label == category, 60)?)?;
    wait_for(|label| label.lines().any(|line| line == title), 60)
}

fn diagnostic() -> Result<()> {
    if let Some(directory) = env::var_os("RUNNER_TEMP") {
        fs::write(
            Path::new(&directory).join("android-playback.png"),
            adb(&["exec-out", "screencap", "-p"], 12)?,
        )?;
    }
    Ok(())
}

pub fn catalog() -> Result<()> {
    let result = (|| {
        for (label, key) in CATEGORIES {
            let title = first_title(key)?;
            find_title(label, text(&title, "title")?)?;
            println!("Installed APK displays the {key} catalog");
        }
        Ok(())
    })();
    if result.is_err() {
        let _ = diagnostic();
    }
    result
}

#[cfg(feature = "android-offline")]
pub use media::offline;

#[cfg(feature = "android-offline")]
mod media;
