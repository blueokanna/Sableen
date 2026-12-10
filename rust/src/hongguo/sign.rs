//! Playback request signing (multi_video_model V5).

use super::hash;
use super::helios;
use super::medusa;
use super::tt;
use crate::hongguo::profile::Profile;

const VERSION_CODE: &str = "74332";
const VERSION_NAME: &str = "7.4.3.32";

/// The SDK's playback query order is part of the signature.
fn pairs(profile: &Profile) -> Vec<(String, String)> {
    let device = &profile.device;
    let (kind, pad) = ("phone", "0");
    vec![
        ("device_platform".into(), "android".into()),
        ("os".into(), "android".into()),
        ("ssmix".into(), "a".into()),
        ("_rticket".into(), String::new()),
        ("cdid".into(), profile.cdid.clone()),
        ("channel".into(), device.channel.clone()),
        ("aid".into(), "8662".into()),
        ("app_name".into(), "novelread".into()),
        ("version_code".into(), VERSION_CODE.into()),
        ("version_name".into(), VERSION_NAME.into()),
        ("manifest_version_code".into(), VERSION_CODE.into()),
        ("update_version_code".into(), VERSION_CODE.into()),
        ("resolution".into(), device.resolution.clone()),
        ("dpi".into(), device.dpi.to_string()),
        ("device_type".into(), device.model.clone()),
        ("device_brand".into(), device.brand.clone()),
        ("language".into(), "zh".into()),
        ("os_api".into(), device.os_api.to_string()),
        ("os_version".into(), device.os_version.clone()),
        ("ac".into(), "wifi".into()),
        ("host_abi".into(), "arm64-v8a".into()),
        ("dragon_device_type".into(), kind.into()),
        ("pv_player".into(), VERSION_CODE.into()),
        ("compliance_status".into(), "0".into()),
        ("need_personal_recommend".into(), "1".into()),
        ("player_so_load".into(), "1".into()),
        ("is_android_pad_screen".into(), pad.into()),
        ("iid".into(), profile.install_id.clone()),
        ("device_id".into(), profile.device_id.clone()),
    ]
}

/// Ordered query for the non-playback player APIs, matching the reference
/// client. `ts` and `_rticket` are appended by `sign_standard`.
pub fn device_pairs(profile: &Profile) -> Vec<(String, String)> {
    let device = &profile.device;
    let (kind, pad) = ("phone", "0");
    vec![
        ("iid".into(), profile.install_id.clone()),
        ("device_id".into(), profile.device_id.clone()),
        ("ac".into(), "wifi".into()),
        ("channel".into(), device.channel.clone()),
        ("aid".into(), "8662".into()),
        ("app_name".into(), "novelread".into()),
        ("cdid".into(), profile.cdid.clone()),
        ("version_code".into(), tt::VERSION_CODE.into()),
        ("version_name".into(), tt::VERSION_NAME.into()),
        ("device_platform".into(), "android".into()),
        ("os".into(), "android".into()),
        ("ssmix".into(), "a".into()),
        ("device_type".into(), device.model.clone()),
        ("device_brand".into(), device.brand.clone()),
        ("language".into(), "zh".into()),
        ("os_api".into(), device.os_api.to_string()),
        ("os_version".into(), device.os_version.clone()),
        ("manifest_version_code".into(), tt::VERSION_CODE.into()),
        ("resolution".into(), device.resolution.clone()),
        ("dpi".into(), device.dpi.to_string()),
        ("update_version_code".into(), tt::VERSION_CODE.into()),
        ("host_abi".into(), "arm64-v8a".into()),
        ("dragon_device_type".into(), kind.into()),
        ("pv_player".into(), tt::VERSION_CODE.into()),
        ("compliance_status".into(), "0".into()),
        ("need_personal_recommend".into(), "1".into()),
        ("player_so_load".into(), "1".into()),
        ("is_android_pad_screen".into(), pad.into()),
        ("openudid".into(), profile.openudid.clone()),
    ]
}

pub struct Signed {
    pub query: String,
    pub headers: Vec<(String, String)>,
}

/// Signs a non-playback request with the standard player query layout.
/// `ts` and `_rticket` are appended in the reference client's order.
pub fn sign_standard(
    profile: &Profile,
    mut values: Vec<(String, String)>,
    body: &[u8],
    now_millis: i64,
) -> Result<Signed, String> {
    let ts_slot = values.len();
    values.push(("ts".into(), String::new()));
    let ticket_slot = values.len();
    values.push(("_rticket".into(), String::new()));
    for offset in 0..1024i64 {
        let ticket = now_millis + offset;
        let ts = u32::try_from(ticket / 1000).map_err(|_| "system clock is out of range")?;
        values[ts_slot].1 = ts.to_string();
        values[ticket_slot].1 = ticket.to_string();
        let query = encode_query(&values);
        let Some(input) = medusa::Input::new(&query, Some(body), ts) else {
            continue;
        };
        let random = entropy()?;
        let env = medusa::Env::for_request(&query, &profile.device_id, ticket);
        let headers = vec![
            ("x-khronos".into(), ts.to_string()),
            ("x-helios".into(), helios::helios(ts, random.helios)),
            (
                "x-medusa".into(),
                medusa::assemble(&input, &profile.device_id, &env, random.medusa),
            ),
            (
                "Content-Type".into(),
                "application/json; charset=UTF-8".into(),
            ),
            ("x-ss-stub".into(), hex::encode_upper(hash::md5(body))),
        ];
        return Ok(Signed { query, headers });
    }
    Err("standard request signing branch unavailable".into())
}

pub fn sign(profile: &Profile, body: &[u8], now_millis: i64) -> Result<Signed, String> {
    let ts = u32::try_from(now_millis / 1000).map_err(|_| "system clock is out of range")?;
    let mut values = pairs(profile);
    let slot = values
        .iter()
        .position(|(name, _)| name == "_rticket")
        .expect("ticket slot");
    for offset in 0..1024i64 {
        values[slot].1 = (now_millis + offset).to_string();
        let query = encode_query(&values);
        let Some(input) = medusa::Input::new(&query, Some(body), ts) else {
            continue;
        };
        let random = entropy()?;
        let env = medusa::Env::for_request(&query, &profile.device_id, now_millis);
        let headers = vec![
            ("x-khronos".into(), ts.to_string()),
            ("x-helios".into(), helios::helios(ts, random.helios)),
            (
                "x-medusa".into(),
                medusa::assemble(&input, &profile.device_id, &env, random.medusa),
            ),
            (
                "Content-Type".into(),
                "application/json; charset=utf-8".into(),
            ),
            ("x-ss-stub".into(), hex::encode_upper(hash::md5(body))),
        ];
        return Ok(Signed { query, headers });
    }
    Err("playback signing branch unavailable".into())
}

struct Entropy {
    medusa: medusa::Random,
    helios: u32,
}

fn entropy() -> Result<Entropy, String> {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).map_err(|_| "secure random unavailable")?;
    let word = |at: usize| u32::from_le_bytes(bytes[at..at + 4].try_into().expect("random word"));
    Ok(Entropy {
        medusa: medusa::Random {
            message: word(0) & 0x7fff_ffff,
            key: word(4) & 0x7fff_ffff,
            packed: word(8) & 0x7fff_ffff,
        },
        helios: word(12),
    })
}

fn encode_query(values: &[(String, String)]) -> String {
    let mut out = String::new();
    for (i, (key, value)) in values.iter().enumerate() {
        if i > 0 {
            out.push('&');
        }
        encode_component(key, &mut out);
        out.push('=');
        encode_component(value, &mut out);
    }
    out
}

fn encode_component(value: &str, out: &mut String) {
    const UNRESERVED: &[u8] = b"-_.!~*'()";
    for byte in value.bytes() {
        if byte.is_ascii_alphanumeric() || UNRESERVED.contains(&byte) {
            out.push(byte as char);
        } else {
            out.push_str(&format!("%{byte:02X}"));
        }
    }
}

/// The V5 playback User-Agent names the playback client version.
pub fn user_agent(profile: &Profile) -> String {
    format!(
        "com.phoenix.read/{VERSION_CODE} (Linux; U; Android {}; zh_CN; {}; Build/{}; Cronet/TTNetVersion:8d40f833 2026-03-03 QuicVersion:21ac1950 2025-11-18)",
        profile.device.os_version, profile.device.model, profile.device.build
    )
}

/// The standard player APIs identify as the captured 7.3.9.32 install.
pub fn standard_user_agent(profile: &Profile) -> String {
    format!(
        "com.phoenix.read/{} (Linux; U; Android {}; zh_CN; {}; Build/{}; Cronet/TTNetVersion:8d40f833 2026-03-03 QuicVersion:21ac1950 2025-11-18)",
        tt::VERSION_CODE,
        profile.device.os_version,
        profile.device.model,
        profile.device.build
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn query_keeps_the_ticket_slot_and_escapes_like_the_sdk() {
        let values = vec![
            ("a".to_string(), "1".to_string()),
            ("_rticket".to_string(), "123".to_string()),
            ("q".to_string(), "a b&c".to_string()),
        ];
        assert_eq!(encode_query(&values), "a=1&_rticket=123&q=a%20b%26c");
    }
}
