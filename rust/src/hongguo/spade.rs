//! Spade-A content-key recovery.
//!
//! The player receives `spade_a` inside the encrypted representation. The
//! material is a base64 envelope whose first bytes encode the split point; the
//! payload is then un-permuted with a byte-wise rolling transform. This is a
//! local computation and never contacts the license service.

use base64::Engine as _;
use base64::engine::general_purpose::STANDARD;
use zeroize::Zeroizing;

const MAX_SPADE: usize = 16 * 1024;

pub fn derive(spade_a: &str) -> Result<Zeroizing<[u8; 16]>, String> {
    let encoded = spade_a.trim();
    if encoded.is_empty() || encoded.len() > MAX_SPADE {
        return Err("spade_a has an invalid length".into());
    }
    let raw = Zeroizing::new(
        STANDARD
            .decode(encoded)
            .map_err(|_| "spade_a is not base64")?,
    );
    if raw.len() < 4 {
        return Err("spade_a is too short".into());
    }
    let marker = usize::from(raw[0] ^ raw[1] ^ raw[2]);
    let prefix_len = marker
        .checked_sub(0x30)
        .ok_or("spade_a has an invalid marker")?;
    if prefix_len == 0 || prefix_len > raw.len() {
        return Err("spade_a has an invalid prefix".into());
    }
    let out_len = raw
        .len()
        .checked_add(0x2f)
        .and_then(|value| value.checked_sub(marker))
        .ok_or("spade_a has an invalid payload length")?;
    if out_len < 2 || 1 + out_len > raw.len() {
        return Err("spade_a payload is truncated".into());
    }
    let mut buf = Zeroizing::new(raw[1..1 + out_len].to_vec());

    let tail = raw
        .len()
        .checked_sub(prefix_len)
        .ok_or("spade_a prefix exceeds the envelope")?;
    if tail < 2 {
        return Err("spade_a tag is truncated".into());
    }
    let b16 = raw[tail - 2];
    let b14 = raw[tail - 1];
    let mut tag = Vec::with_capacity(prefix_len);
    for i in 0..prefix_len {
        let byte = raw
            .get(i + tail)
            .ok_or("spade_a tag exceeds the envelope")?;
        tag.push(b14 ^ b16 ^ byte);
    }
    let tag_text = String::from_utf8_lossy(&tag);
    scramble(
        &mut buf,
        tag_text.starts_with("app_v2") || tag_text.starts_with("web_v2"),
    );

    let version_len = usize::from(hex_digit(buf[0]).ok_or("spade_a has no version marker")?);
    if version_len == 0 || version_len >= out_len {
        return Err("spade_a version length is invalid".into());
    }
    let key_len = out_len - version_len;
    let hex_key = &buf[1..key_len];
    if hex_key.len() != 32 {
        return Err("spade_a does not contain an AES-128 key".into());
    }
    let mut key = Zeroizing::new([0u8; 16]);
    hex::decode_to_slice(hex_key, &mut *key).map_err(|_| "spade_a key is not hexadecimal")?;
    Ok(key)
}

#[allow(clippy::needless_range_loop)]
fn scramble(buf: &mut [u8], v2: bool) {
    if v2 {
        let last = buf.len() - 1;
        let mut i = 0;
        while i + 1 < buf.len() {
            buf.swap(i, i + 1);
            if i == last.saturating_sub(2) {
                break;
            }
            i += 2;
        }
    }
    let mut prev = 0x55u8;
    let mut cur = 0xfau8;
    for i in 0..buf.len() {
        let byte = buf[i];
        let term = 0x15u8.wrapping_add(i.count_ones() as u8).wrapping_neg();
        if i % 2 == 0 {
            buf[i] = if v2 {
                (cur ^ byte).wrapping_sub(prev).wrapping_add(term)
            } else {
                term.wrapping_add(cur ^ byte)
            };
            cur = byte;
        } else {
            buf[i] = if v2 {
                (prev ^ byte).wrapping_sub(prev).wrapping_add(term)
            } else {
                term.wrapping_add(prev ^ byte)
            };
            prev = byte;
        }
    }
}

fn hex_digit(value: u8) -> Option<u8> {
    match value {
        b'0'..=b'9' => Some(value - b'0'),
        b'a'..=b'f' => Some(value - b'a' + 10),
        b'A'..=b'F' => Some(value - b'A' + 10),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn matches_a_live_episode_key() {
        // Episode 7690261304497458201, captured by the reference implementation.
        let key = derive("nLwSxG6JI85zhT//c7AK4HauO+lzrg7TdZwO0XWrP+J0pDypqQ==").unwrap();
        assert_eq!(hex::encode(*key), "1be760855c48a8c86000eeb8c5bb1010");
    }

    #[test]
    fn rejects_malformed_material() {
        assert!(derive("").is_err());
        assert!(derive("AAAA").is_err());
        assert!(derive("not base64").is_err());
        assert!(derive(&"A".repeat(MAX_SPADE + 1)).is_err());
    }
}
