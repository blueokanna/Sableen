//! x-helios for the playback request.

use super::hash::{le32, md5, ror64};

const LICENSE: &str = "646637794";
const AID: &str = "8662";

pub fn helios(ts: u32, random: u32) -> String {
    let mut seed_input = Vec::with_capacity(8);
    seed_input.extend_from_slice(&le32(random));
    seed_input.extend_from_slice(AID.as_bytes());
    let seed = md5(&seed_input);
    let ascii = hex::encode(seed);
    let bytes = ascii.as_bytes();
    let mut words = [0u64; 4];
    for (i, word) in words.iter_mut().enumerate() {
        *word = u64::from_le_bytes(bytes[i * 8..i * 8 + 8].try_into().expect("16-byte md5 hex"));
    }
    let table = diffuse(words);
    let mut text = format!("{ts}-{LICENSE}-{AID}").into_bytes();
    let padding = 16 - text.len() % 16;
    text.resize(text.len() + padding, padding as u8);

    let mut out = le32(random).to_vec();
    for chunk in text.as_chunks::<16>().0 {
        let mut a = u64::from_le_bytes(chunk[..8].try_into().expect("block"));
        let mut b = u64::from_le_bytes(chunk[8..].try_into().expect("block"));
        for key in table.iter().take(34) {
            b = key ^ a.wrapping_add(ror64(b, 8));
            a = b ^ ror64(a, 61);
        }
        out.extend_from_slice(&a.to_le_bytes());
        out.extend_from_slice(&b.to_le_bytes());
    }
    base64::Engine::encode(&base64::engine::general_purpose::STANDARD, out)
}

fn diffuse(words: [u64; 4]) -> Vec<u64> {
    let mut table = Vec::with_capacity(35);
    table.push(words[0]);
    let mut b0 = words[0];
    let mut b8 = words[1];
    let mut queue = vec![words[2], words[3]];
    for i in 0..34u64 {
        let mut x8 = ror64(b8, 8).wrapping_add(b0);
        x8 ^= i;
        queue.push(x8);
        x8 ^= ror64(b0, 61);
        table.push(x8);
        b0 = x8;
        b8 = queue.remove(0);
    }
    table
}
