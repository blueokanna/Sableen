//! Hash and small integer primitives shared by the Hongguo wire format.

use md5::{Digest as _, Md5};
use sha2::Sha512;

pub fn md5(data: &[u8]) -> [u8; 16] {
    Md5::digest(data).into()
}

pub fn sha512(data: &[u8]) -> [u8; 64] {
    Sha512::digest(data).into()
}

pub fn rol32(value: u32, count: u32) -> u32 {
    value.rotate_left(count & 31)
}

pub fn ror32(value: u32, count: u32) -> u32 {
    value.rotate_right(count & 31)
}

pub fn ror64(value: u64, count: u64) -> u64 {
    value.rotate_right((count & 63) as u32)
}

pub fn ror8(value: u8, count: u32) -> u8 {
    value.rotate_right(count & 7)
}

pub fn le32(value: u32) -> [u8; 4] {
    value.to_le_bytes()
}

pub fn get_iv(iv: u32, data: &[u8]) -> u32 {
    let mut value = iv;
    for (i, byte) in data.iter().copied().enumerate() {
        if i & 1 == 0 {
            value = (value >> 4) ^ value ^ (value << 6) ^ u32::from(byte);
        } else {
            value = !((value >> 7) ^ value ^ (u32::from(byte) | (value << 12)));
        }
    }
    value
}

pub fn zigzag(value: i64) -> u64 {
    ((value << 1) ^ (value >> 63)) as u64
}

/// SM3 (GM/T 0004-2012), matching the published digest of `abc`.
pub fn sm3(message: &[u8]) -> [u8; 32] {
    let mut state = [
        0x7380_166f,
        0x4914_b2b9,
        0x1724_42d7,
        0xda8a_0600,
        0xa96f_30bc,
        0x1631_38aa,
        0xe38d_ee4d,
        0xb0fb_0e4e,
    ];
    let mut padded = Vec::with_capacity(message.len() + 72);
    padded.extend_from_slice(message);
    padded.push(0x80);
    while !(padded.len() + 8).is_multiple_of(64) {
        padded.push(0);
    }
    padded.extend_from_slice(&((message.len() as u64) * 8).to_be_bytes());

    for block in padded.as_chunks::<64>().0 {
        let mut w = [0u32; 68];
        let mut wp = [0u32; 64];
        for i in 0..16 {
            w[i] = u32::from_be_bytes(block[i * 4..i * 4 + 4].try_into().expect("word"));
        }
        for j in 16..68 {
            let x = w[j - 16] ^ w[j - 9] ^ rol32(w[j - 3], 15);
            w[j] = p1(x) ^ rol32(w[j - 13], 7) ^ w[j - 6];
        }
        for j in 0..64 {
            wp[j] = w[j] ^ w[j + 4];
        }
        let (mut a, mut b, mut c, mut d) = (state[0], state[1], state[2], state[3]);
        let (mut e, mut f, mut g, mut h) = (state[4], state[5], state[6], state[7]);
        for j in 0..64 {
            let tj = if j < 16 { 0x79cc_4519 } else { 0x7a87_9d8a };
            let ss1 = rol32(
                rol32(a, 12)
                    .wrapping_add(e)
                    .wrapping_add(rol32(tj, j as u32)),
                7,
            );
            let ss2 = ss1 ^ rol32(a, 12);
            let tt1 = ff(j, a, b, c)
                .wrapping_add(d)
                .wrapping_add(ss2)
                .wrapping_add(wp[j]);
            let tt2 = gg(j, e, f, g)
                .wrapping_add(h)
                .wrapping_add(ss1)
                .wrapping_add(w[j]);
            d = c;
            c = rol32(b, 9);
            b = a;
            a = tt1;
            h = g;
            g = rol32(f, 19);
            f = e;
            e = p0(tt2);
        }
        for (slot, value) in state.iter_mut().zip([a, b, c, d, e, f, g, h]) {
            *slot ^= value;
        }
    }

    let mut out = [0u8; 32];
    for (i, value) in state.iter().enumerate() {
        out[i * 4..i * 4 + 4].copy_from_slice(&value.to_be_bytes());
    }
    out
}

fn ff(j: usize, x: u32, y: u32, z: u32) -> u32 {
    if j < 16 {
        x ^ y ^ z
    } else {
        (x & y) | (x & z) | (y & z)
    }
}

fn gg(j: usize, x: u32, y: u32, z: u32) -> u32 {
    if j < 16 {
        x ^ y ^ z
    } else {
        (x & y) | (!x & z)
    }
}

fn p0(x: u32) -> u32 {
    x ^ rol32(x, 9) ^ rol32(x, 17)
}

fn p1(x: u32) -> u32 {
    x ^ rol32(x, 15) ^ rol32(x, 23)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn published_vectors() {
        assert_eq!(
            hex::encode(sm3(b"abc")),
            "66c7f0f462eeedd9d1f2d46bdc10e4e24167c4875cf2f7a2297da02b8f4ba8e0"
        );
        assert_eq!(hex::encode(md5(b"abc")), "900150983cd24fb0d6963f7d28e17f72");
        assert_eq!(
            hex::encode(sha512(b"abc")),
            "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a\
             2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f"
        );
    }
}
