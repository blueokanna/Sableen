//! Hongguo anonymous device protocol, playback resolution and Spade-A keys.
//!
//! The wire layout and the fixed test vectors follow the Apache-2.0
//! openhongguo project (github.com/beilunyang/openhongguo); this module is an
//! independent Rust implementation of the same public protocol observations.

mod aes;
pub(crate) mod api;
mod f13;
mod hash;
mod helios;
mod medusa;
mod playback;
mod profile;
mod proto;
mod sign;
mod spade;
mod tt;

#[cfg(test)]
mod tests {
    use super::*;
    use base64::Engine as _;
    use base64::engine::general_purpose::STANDARD;
    use nextjson::Value;

    const HEADERS: &str = include_str!("../../tests/data/hongguo-headers-v5.tsv");
    const MEDUSA: &str = include_str!("../../tests/data/hongguo-medusa-v5.tsv");
    const F13: &str = include_str!("../../tests/data/hongguo-f13-v5.txt");

    #[test]
    fn helios_matches_sdk_vectors() {
        let mut checked = 0;
        for line in data_lines(HEADERS) {
            let cols: Vec<&str> = line.split('\t').collect();
            assert_eq!(cols.len(), 5, "malformed header vector");
            let ts: u32 = cols[2].parse().unwrap();
            let decoded = STANDARD.decode(cols[4]).unwrap();
            let random = u32::from_le_bytes(decoded[..4].try_into().unwrap());
            assert_eq!(helios::helios(ts, random), cols[4], "line {}", checked);
            checked += 1;
        }
        assert!(checked >= 8);
    }

    #[test]
    fn medusa_matches_sdk_vectors() {
        let mut checked = 0;
        for line in data_lines(MEDUSA) {
            let cols: Vec<&str> = line.split('\t').collect();
            assert_eq!(cols.len(), 7, "malformed medusa vector");
            let body = (cols[1] != "-").then(|| hex::decode(cols[1]).unwrap());
            let ts: u32 = cols[2].parse().unwrap();
            let device = cols[3];
            let env_json: Value = nextjson::from_str(cols[4]).unwrap();
            let int = |name: &str| env_json.get(name).and_then(Value::as_i64).unwrap();
            let text = |name: &str| {
                env_json
                    .get(name)
                    .and_then(Value::as_str)
                    .unwrap()
                    .to_owned()
            };
            let env = medusa::Env {
                pid: int("PID"),
                ppid: int("PPID"),
                launch_millis: int("LaunchMillis"),
                clock18: int("Clock18"),
                clock19: int("Clock19"),
                clock20: int("Clock20"),
                channel: text("Channel"),
                unh: int("UnH"),
                fkd: int("Fkd"),
                pd: int("Pd"),
                sts: int("Sts"),
                lp: text("Lp"),
                fl: text("Fl"),
                status: 377,
                device: None,
            };
            let random: Value = nextjson::from_str(cols[5]).unwrap();
            let random = medusa::Random {
                message: random.get("Message").and_then(Value::as_u64).unwrap() as u32,
                key: random.get("Key").and_then(Value::as_u64).unwrap() as u32,
                packed: random.get("Packed").and_then(Value::as_u64).unwrap() as u32,
            };
            let query = cols[0].split_once('?').unwrap().1;
            let input = medusa::Input::new(query, body.as_deref(), ts)
                .expect("vector selects a supported field-13 variant");
            assert_eq!(
                medusa::assemble(&input, device, &env, random),
                cols[6],
                "line {}",
                checked
            );
            checked += 1;
        }
        assert!(checked >= 8);
    }

    #[test]
    fn field13_matches_sdk_vectors() {
        let mut tails = 0;
        let mut heads = 0;
        for line in data_lines(F13) {
            let cols: Vec<&str> = line.split(':').collect();
            assert_eq!(cols.len(), 3, "malformed f13 vector");
            let input = hex::decode(cols[0]).unwrap();
            assert_eq!(input.len(), 52);
            let variant: u32 = cols[1].parse().unwrap();
            let expected = hex::decode(cols[2]).unwrap();
            assert_eq!(expected.len(), 20);
            let query: [u8; 32] = input[..32].try_into().unwrap();
            let body: [u8; 16] = input[32..48].try_into().unwrap();
            let ts = u32::from_le_bytes(input[48..].try_into().unwrap());
            let head: [u8; 16] = expected[..16].try_into().unwrap();
            assert_eq!(f13::tail(&head).as_slice(), &expected[16..], "line {tails}");
            tails += 1;
            let computed = match variant {
                5 => Some(f13::head_md5(&query, &body, ts)),
                12 => Some(f13::head_sha(&query, &body, ts)),
                _ => None,
            };
            if let Some(computed) = computed {
                assert_eq!(computed.as_slice(), &expected[..16], "line {tails}");
                heads += 1;
            }
        }
        assert!(tails >= 320);
        assert!(heads >= 60);
    }

    #[test]
    #[ignore = "live Hongguo API; set SABLEEN_HONGGUO_LIVE_EPISODE"]
    fn live_anonymous_playback_decodes() {
        let id = std::env::var("SABLEEN_HONGGUO_LIVE_EPISODE")
            .expect("set SABLEEN_HONGGUO_LIVE_EPISODE to run the live test");
        let prepared = api::prepare("", &id, "DIRECT").expect("anonymous playback");
        assert!(prepared.stream_url.starts_with("https://"));
        assert!(prepared.size > 0);
        assert!(prepared.encrypted);
        println!(
            "episode={id} size={} duration={} encrypted={}",
            prepared.size, prepared.duration_ms, prepared.encrypted
        );
        let url = api::start(&prepared.token, "DIRECT").expect("CENC proxy");
        let ffmpeg = std::env::var("SABLEEN_FFMPEG").unwrap_or_else(|_| "ffmpeg".into());
        let output = std::process::Command::new(ffmpeg)
            .args([
                "-nostdin",
                "-loglevel",
                "error",
                "-xerror",
                "-i",
                &url,
                "-map",
                "0:v:0",
                "-map",
                "0:a:0",
                "-t",
                "3",
                "-f",
                "null",
                "-",
            ])
            .output()
            .expect("run ffmpeg");
        crate::api::media::close_cenc_playback(url);
        assert!(
            output.status.success(),
            "{}",
            String::from_utf8_lossy(&output.stderr)
        );
    }

    #[test]
    fn playback_model_selects_a_clearor_encrypted_mp4() {
        let model = r#"{
          "video_duration": 12.5,
          "video_list": [
            {"main_url":"https://cdn.example/low.mp4",
             "video_meta":{"vheight":360,"vwidth":640,"size":100,"codec_type":"bytevc1"}},
            {"main_url":"https://cdn.example/high.mp4",
             "video_meta":{"vheight":720,"vwidth":1280,"size":200,"codec_type":"bytevc1"},
             "encrypt_info":{"spade_a":"opaque","kid":"kid","encryption_method":"cenc-aes-ctr"}}
          ]
        }"#;
        let raw = format!(
            r#"{{"code":"0","data":{{"1004":{{"12345":{{"video_model":{}}}}}}}}}"#,
            nextjson::to_string(model).unwrap()
        );
        let parsed = playback::parse(raw.as_bytes(), "12345").unwrap();
        assert_eq!(parsed.duration_ms, 12500);
        let best = parsed.best().unwrap();
        assert_eq!(best.url, "https://cdn.example/high.mp4");
        assert!(best.encrypted);
        assert_eq!(best.size, 200);
    }

    fn data_lines(text: &str) -> impl Iterator<Item = &str> {
        text.lines()
            .map(str::trim)
            .filter(|line| !line.is_empty() && !line.starts_with('#'))
    }
}
