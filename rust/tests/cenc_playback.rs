#![cfg(not(target_arch = "wasm32"))]

use courierust::courierust_client::Client;
use courierust::courierust_crypto::sha256::sha256;
use courierust::courierust_http::method::Method;
use rust_lib_sableen::api::media::{close_cenc_playback, open_cenc_playback};
use std::process::Command;

// One second of FFmpeg testsrc2 and sine, encrypted with the public test key below.
const PATH: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/data/cenc-av.mp4");
const INPUT: &[u8] = include_bytes!("data/cenc-av.mp4");
const KEYS: &str = r#"{"101112131415161718191a1b1c1d1e1f":"000102030405060708090a0b0c0d0e0f"}"#;

struct Session(String);
impl Drop for Session {
    fn drop(&mut self) {
        close_cenc_playback(self.0.clone());
    }
}

fn open(keys: &str) -> Result<Session, String> {
    open_cenc_playback(
        PATH.into(),
        INPUT.len() as u32,
        keys.into(),
        "DIRECT".into(),
    )
    .map(Session)
}

#[test]
fn decrypts_both_tracks_and_serves_seek_ranges() {
    assert!(open("{}").is_err());
    let session = open(KEYS).unwrap();
    let url = &session.0;
    assert!(url.starts_with("http://127.0.0.1:"));
    let client = Client::new();
    let head = client.head(url).unwrap();
    assert_eq!(head.status.as_u16(), 200);
    assert_eq!(
        head.headers.get("cache-control").unwrap().to_str().unwrap(),
        "no-store"
    );
    assert_eq!(
        head.headers
            .get("content-length")
            .unwrap()
            .to_str()
            .unwrap(),
        INPUT.len().to_string()
    );
    assert!(head.body.collect().unwrap().is_empty());
    let range_head = client
        .request(url, Method::HEAD)
        .header("range", "bytes=12-31")
        .send()
        .unwrap();
    assert_eq!(range_head.status.as_u16(), 206);
    assert_eq!(
        range_head
            .headers
            .get("content-length")
            .unwrap()
            .to_str()
            .unwrap(),
        "20"
    );
    assert!(range_head.body.collect().unwrap().is_empty());
    let full = client.get(url).unwrap().bytes().unwrap();
    assert_eq!(full.len(), INPUT.len());
    for (range, expected) in [
        ("BYTES=-16", &full[full.len() - 16..]),
        ("bytes=12-999999999999999999999", &full[12..]),
    ] {
        let response = client
            .request(url, Method::GET)
            .header("range", range)
            .send()
            .unwrap();
        assert_eq!(response.status.as_u16(), 206);
        assert_eq!(response.bytes().unwrap().as_slice(), expected);
    }
    for kind in [b"sinf", b"encv", b"enca", b"senc", b"saio", b"saiz"] {
        assert!(INPUT.windows(4).any(|v| v == kind));
        assert!(!full.windows(4).any(|v| v == kind));
    }
    let offset = INPUT.windows(4).position(|v| v == b"mdat").unwrap() + 4;
    // SHA-256 of mdat in an independently encoded, unencrypted copy of this fixture.
    assert_eq!(
        hex::encode(sha256(&full[offset..])),
        "4ac51bc490c19cabab426d2ab7868bced0c961751a3666e4cbe8076dbc9d1c77"
    );
    for range in [
        5..19,
        offset - 10..offset + 7,
        offset + 19..offset + 500,
        full.len() - 16..full.len(),
    ] {
        let r = client
            .request(url, Method::GET)
            .header("range", format!("bytes={}-{}", range.start, range.end - 1))
            .send()
            .unwrap();
        assert_eq!(r.status.as_u16(), 206);
        assert_eq!(r.bytes().unwrap().as_slice(), &full[range]);
    }
    assert_eq!(
        client
            .request(url, Method::GET)
            .header("range", "bytes=999999-")
            .send()
            .unwrap()
            .status
            .as_u16(),
        416
    );
    let origin = url.rsplit_once('/').unwrap().0;
    assert_eq!(
        client
            .get(&format!("{origin}/other.mp4"))
            .unwrap()
            .status
            .as_u16(),
        404
    );
    close_cenc_playback(url.clone());
    let revoked = client.get(url).unwrap();
    assert_eq!(revoked.status.as_u16(), 404);
    assert_eq!(
        revoked
            .headers
            .get("cache-control")
            .unwrap()
            .to_str()
            .unwrap(),
        "no-store"
    );
}

#[test]
#[ignore = "requires the FFmpeg executable on PATH"]
fn ffmpeg_decodes_identical_video_and_audio_over_loopback() {
    let ffmpeg = std::env::var_os("SABLEEN_FFMPEG").unwrap_or_else(|| "ffmpeg".into());
    let streamhash = |args: &[&str]| {
        let output = Command::new(&ffmpeg)
            .args(["-nostdin", "-loglevel", "error", "-xerror"])
            .args(args)
            .args([
                "-map",
                "0:v",
                "-map",
                "0:a",
                "-f",
                "streamhash",
                "-hash",
                "sha256",
                "-",
            ])
            .output()
            .unwrap();
        assert!(
            output.status.success(),
            "{}",
            String::from_utf8_lossy(&output.stderr)
        );
        output.stdout
    };
    let session = open(KEYS).unwrap();
    let reference = streamhash(&[
        "-decryption_key",
        "000102030405060708090a0b0c0d0e0f",
        "-i",
        PATH,
    ]);
    assert_eq!(streamhash(&["-i", &session.0]), reference);
}
