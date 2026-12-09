use super::*;
use image::{RgbImage, imageops};
use rust_lib_sableen::api::theater::{fetch_publisher_playlist, fetch_publisher_segments};
use std::io::Write;

static CLOCK: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"(\d+):(\d{2})\s*/\s*(\d+):(\d{2})").unwrap());
static CONNECTION: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"(?im)Active default network:\s*(none|null)\s*$").unwrap());

fn publisher_episode(title: &Value) -> Result<(Value, Value)> {
    let edition_sources = read_json("assets/publishers/flickreels-sources.json")?;
    let editions = read_json("assets/publishers/flickreels.json")?;
    let source = rows(&edition_sources)?
        .iter()
        .find(|source| source["catalogId"] == title["id"]);
    let edition = source.and_then(|source| {
        rows(&editions["dramas"])
            .ok()?
            .iter()
            .find(|edition| edition["id"] == source["editionId"])
    });
    let full = rows(&title["episodes"])?
        .iter()
        .filter(|episode| {
            episode["durationMs"]
                .as_u64()
                .zip(episode["listedMs"].as_u64())
                .is_some_and(|(actual, listed)| {
                    actual > 0 && listed > 0 && actual.abs_diff(listed) <= 1000
                })
                && episode["bytes"].as_u64().is_some_and(|bytes| bytes > 0)
                && episode["sha256"]
                    .as_str()
                    .is_some_and(crate::assets::valid_hash)
        })
        .collect::<Vec<_>>();
    let separate = full.is_empty() && edition.is_some_and(|edition| edition["id"] != title["id"]);
    let order = if separate {
        rows(&edition.unwrap()["published_ids"])?
    } else {
        rows(&title["published_ids"])?
    };
    for id in order {
        if let Some(episode) = full.iter().find(|episode| episode["id"] == *id) {
            return Ok(((*episode).clone(), Value::Null));
        }
        if let Some(edition) = edition.filter(|edition| separate || edition["id"] == title["id"])
            && let Some(episode) = rows(&edition["episodes"])?
                .iter()
                .find(|episode| episode["id"] == *id)
        {
            return Ok((
                episode.clone(),
                source
                    .cloned()
                    .context("Missing publisher edition source")?,
            ));
        }
    }
    bail!("No measured full episode for {}", text(title, "title")?);
}

fn reference_input(episode: &Value, source: &Value, scratch: &Path) -> Result<String> {
    let renditions = read_json("assets/renditions/index.json")?;
    if let Some(converted) = renditions.get(text(episode, "sha256")?) {
        return Ok(format!(
            "assets/renditions/{}.mp4",
            text(converted, "sha256")?
        ));
    }
    let url = text(episode, "url")?;
    if source.is_null() {
        return Ok(url.to_owned());
    }
    let number: u32 = url
        .rsplit_once("/episode-")
        .context("Invalid publisher episode URL")?
        .1
        .parse()?;
    let name = text(source, "episodeName")?.replace("{n}", &number.to_string());
    let duration = u32::try_from(
        episode["listedMs"]
            .as_u64()
            .context("Missing listed duration")?,
    )?;
    let playlist = fetch_publisher_playlist(url.into(), name, duration, "DIRECT".into())
        .map_err(anyhow::Error::msg)?;
    let segments = fetch_publisher_segments(playlist, duration, "DIRECT".into())
        .map_err(anyhow::Error::msg)?;
    let path = scratch.join("publisher.ts");
    let mut file = fs::File::create(&path)?;
    for segment in segments {
        let bytes = capture(
            "curl",
            &[
                "-fsS",
                "--proto",
                "=https",
                "--max-time",
                "20",
                "--retry",
                "2",
                "--retry-max-time",
                "32",
                "--max-filesize",
                "33554431",
                "--",
                &segment,
            ],
            36,
        )?;
        ensure!(
            bytes.first() == Some(&0x47) && bytes.len().is_multiple_of(188),
            "Invalid publisher MPEG-TS segment"
        );
        file.write_all(&bytes)?;
    }
    path.into_os_string()
        .into_string()
        .map_err(|_| anyhow::anyhow!("Non-UTF-8 temporary path"))
}

struct Reference {
    aspect: f64,
    frames: Vec<Vec<u8>>,
    minimum: usize,
}

fn signature(frame: &RgbImage) -> Vec<u8> {
    imageops::crop_imm(frame, 4, 8, 24, 16)
        .to_image()
        .into_raw()
}

fn reference_frames(episode: &Value, source: &Value) -> Result<Reference> {
    let scratch = tempfile::tempdir()?;
    let input = reference_input(episode, source, scratch.path())?;
    let probe = capture(
        "ffprobe",
        &[
            "-v",
            "error",
            "-rw_timeout",
            "15000000",
            "-select_streams",
            "v:0",
            "-show_entries",
            "stream=width,height",
            "-of",
            "json",
            &input,
        ],
        30,
    )?;
    let info: Value = serde_json::from_slice(&probe)?;
    let width = info["streams"][0]["width"]
        .as_f64()
        .context("Missing video width")?;
    let height = info["streams"][0]["height"]
        .as_f64()
        .context("Missing video height")?;
    ensure!(width > 0.0 && height > 0.0, "Invalid reference dimensions");
    let frames = capture(
        "ffmpeg",
        &[
            "-nostdin",
            "-v",
            "error",
            "-rw_timeout",
            "15000000",
            "-i",
            &input,
            "-t",
            "24",
            "-an",
            "-vf",
            "fps=4,scale=32:32:flags=area",
            "-pix_fmt",
            "rgb24",
            "-f",
            "rawvideo",
            "-",
        ],
        80,
    )?;
    let stride = 32 * 32 * 3;
    ensure!(
        frames.len().is_multiple_of(stride) && frames.len() >= 12 * stride,
        "Not enough reference frames"
    );
    let frames = frames
        .chunks_exact(stride)
        .map(|frame| signature(&RgbImage::from_raw(32, 32, frame.to_vec()).unwrap()))
        .collect();
    let minimum = if episode["durationMs"].as_u64().unwrap_or(0) > 15_000 {
        40
    } else {
        0
    };
    Ok(Reference {
        aspect: width / height,
        frames,
        minimum,
    })
}

fn difference(left: &[u8], right: &[u8]) -> f64 {
    let sum: u32 = left
        .iter()
        .zip(right)
        .map(|(&a, &b)| u32::from(a.abs_diff(b)))
        .sum();
    f64::from(sum) / left.len() as f64
}

fn observe(reference: &Reference) -> Result<(u32, u32)> {
    let start = Instant::now();
    let mut first: Option<usize> = None;
    let mut best = (f64::INFINITY, Vec::new());
    while start.elapsed() < Duration::from_secs(65) {
        let png = adb(&["exec-out", "screencap", "-p"], 12)?;
        let image = image::load_from_memory_with_format(&png, image::ImageFormat::Png)?.into_rgb8();
        let (w, h) = image.dimensions();
        let (width, height) = (f64::from(w), f64::from(h));
        let player_width = width.min(height * 9.0 / 16.0);
        let player_height = height.min(width * 16.0 / 9.0);
        let video_width = player_width.min(player_height * reference.aspect);
        let video_height = player_height.min(player_width / reference.aspect);
        let left = ((width - video_width) / 2.0).round() as u32;
        let top = ((height - video_height) / 2.0).round() as u32;
        let size = (video_width.round() as u32, video_height.round() as u32);
        ensure!(
            size.0 > 0 && size.1 > 0 && left + size.0 <= w && top + size.1 <= h,
            "Invalid screenshot crop"
        );
        let region = imageops::crop_imm(&image, left, top, size.0, size.1);
        let actual = signature(&imageops::resize(
            &*region,
            32,
            32,
            imageops::FilterType::Triangle,
        ));
        let (frame, error) = reference
            .frames
            .iter()
            .enumerate()
            .map(|(i, expected)| (i, difference(&actual, expected)))
            .min_by(|a, b| a.1.total_cmp(&b.1))
            .context("No reference frame")?;
        if error < best.0 {
            best = (error, png);
        }
        if error < 20.0 && frame > reference.minimum {
            match first {
                None => first = Some(frame),
                Some(origin)
                    if frame >= 9.max(origin + 3)
                        && difference(&reference.frames[origin], &reference.frames[frame])
                            > 6.0 =>
                {
                    println!(
                        "Decoded publisher frames at {:.2}s and {:.2}s",
                        origin as f64 / 4.0,
                        frame as f64 / 4.0
                    );
                    return Ok((w, h));
                }
                _ => {}
            }
        }
        thread::sleep(Duration::from_millis(200));
    }
    if let Some(directory) = env::var_os("RUNNER_TEMP")
        && !best.1.is_empty()
    {
        fs::write(Path::new(&directory).join("android-playback.png"), &best.1)?;
    }
    bail!(
        "No advancing publisher frames. Minimum RGB difference {:.1}, first match {first:?}",
        best.0
    );
}

fn shell(args: &[&str]) -> Result<Vec<u8>> {
    adb(&[&["shell"], args].concat(), 20)
}

fn playing(label: &str) -> bool {
    let Some(clock) = CLOCK.captures(label) else {
        return false;
    };
    let seconds = |minute: usize, second: usize| {
        clock[minute]
            .parse::<u64>()
            .unwrap_or(0)
            .saturating_mul(60)
            .saturating_add(clock[second].parse::<u64>().unwrap_or(0))
    };
    seconds(1, 2) >= 2 && seconds(3, 4) > 2
}

fn wait_for_downloads(count: usize) -> Result<()> {
    let start = Instant::now();
    while start.elapsed() < Duration::from_secs(60) {
        let items = nodes()?;
        ensure!(
            !items.iter().any(|node| node.label.contains("下载失败")),
            "Android download failed"
        );
        if items
            .iter()
            .filter(|node| node.label.contains("已保存"))
            .count()
            >= count
        {
            return Ok(());
        }
        thread::sleep(Duration::from_secs(1));
    }
    bail!("Expected {count} saved Android downloads");
}

fn verify_offline() -> Result<()> {
    ensure!(
        String::from_utf8(shell(&["getprop", "ro.kernel.qemu"])?)?.trim() == "1",
        "The offline playback check requires an Android emulator"
    );
    let mut verified = Vec::new();
    for (label, key) in CATEGORIES {
        let title = first_title(key)?;
        let title_name = text(&title, "title")?;
        let (episode, source) = publisher_episode(&title)?;
        let reference = reference_frames(&episode, &source)?;
        tap(find_title(label, title_name)?)?;
        let (width, height) = observe(&reference)?;
        tap_at(width / 2, height / 2)?;
        wait_for(playing, 30)?;
        tap(wait_for(|name| name.contains("离线下载"), 15)?)?;
        let action = format!("下载 {}", text(&episode, "title")?);
        tap(wait_for(|name| name.contains(&action), 15)?)?;
        wait_for_downloads(verified.len() + 1)?;
        shell(&["input", "keyevent", "4"])?;
        wait_for(|name| name.contains("离线下载"), 15)?;
        shell(&["input", "keyevent", "4"])?;
        println!("Installed APK played and saved the {key} episode");
        verified.push((label, title_name.to_owned(), reference));
    }
    let disconnected = (|| {
        shell(&["svc", "wifi", "disable"])?;
        shell(&["svc", "data", "disable"])?;
        let start = Instant::now();
        while !CONNECTION.is_match(&String::from_utf8_lossy(&shell(&[
            "dumpsys",
            "connectivity",
        ])?)) {
            ensure!(
                start.elapsed() < Duration::from_secs(15),
                "Emulator still has a default network"
            );
            thread::sleep(Duration::from_millis(500));
        }
        for (label, title, frames) in &verified {
            shell(&["am", "force-stop", "com.blue.sableen"])?;
            shell(&["am", "start", "-W", "-n", "com.blue.sableen/.MainActivity"])?;
            tap(find_title(label, title)?)?;
            observe(frames)?;
            println!("Verified cold-start offline playback: {title}");
        }
        Ok(())
    })();
    let wifi = shell(&["svc", "wifi", "enable"]);
    let data = shell(&["svc", "data", "enable"]);
    disconnected.and(wifi.map(|_| ())).and(data.map(|_| ()))
}

pub fn offline() -> Result<()> {
    let result = verify_offline();
    if result.is_err()
        && let Some(directory) = env::var_os("RUNNER_TEMP")
        && !Path::new(&directory).join("android-playback.png").exists()
    {
        let _ = diagnostic();
    }
    result
}
