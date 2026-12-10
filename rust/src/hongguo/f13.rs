//! Field 13 of x-medusa (the request digest).
//!
//! The SDK selects one of sixteen digest schemes from the request; this port
//! implements the two the current client uses (variants 5 and 12).

use super::hash::{get_iv, le32, rol32, ror8, ror32};

const IV: [u32; 4] = [0x79e0_f2fb, 0xc8b5_2570, 0xebc2_f8cd, 0x7c10_4d93];
const FINAL: [u32; 4] = [0x19be_4866, 0xe859_86b4, 0xe19b_326e, 0x71d1_d7d4];
const PAD: [u8; 8] = [0x84, 0x96, 0x77, 0x9d, 0xd4, 0x15, 0x0b, 0xf8];
const K: [u32; 64] = [
    0xa7ae_fe20,
    0x7149_f1d6,
    0x47e4_ca07,
    0xe9b5_8f67,
    0x93b9_24de,
    0xc614_d0f5,
    0x38af_e0ef,
    0xb2bb_ad73,
    0xe244_44c3,
    0x9d3a_ec9b,
    0xdf7b_37e4,
    0xd8b1_6d40,
    0xf8ac_31b8,
    0x76b9_a90b,
    0x31d8_33ee,
    0x953f_ce64,
    0x6a6b_2b48,
    0x8c13_8276,
    0x6d24_a010,
    0x18da_124b,
    0xbbeb_82ee,
    0x39f7_ea56,
    0x149f_4fe1,
    0x2299_46bc,
    0x0327_f309,
    0xf4f5_0e66,
    0x62d5_69aa,
    0x7841_9f92,
    0x4db0_88a7,
    0x7430_a018,
    0xf31d_88f4,
    0x2f4e_d651,
    0x9b13_fe59,
    0x45c5_910d,
    0x374b_f0ec,
    0xd5a5_b69e,
    0xefac_eb16,
    0x714f_4811,
    0x4c98_233b,
    0xc9e6_e7b1,
    0xd062_3b3f,
    0xdf5e_4f6f,
    0xccb3_1244,
    0xadda_b856,
    0x6faf_9c9e,
    0x6280_4e10,
    0x6fa7_e29d,
    0x7e42_9d51,
    0xcdb3_1e01,
    0xb339_e419,
    0xe497_a8a3,
    0xebec_a6bc,
    0x1746_cd57,
    0xfbf4_f54a,
    0xd5ea_2a8b,
    0xb4f0_2ed2,
    0x0512_b192,
    0xefad_4d29,
    0xd59b_ec05,
    0x2a14_36e2,
    0xfaea_73c1,
    0x1ebd_bae8,
    0x8ff2_57bd,
    0x2d59_351d,
];
const ORDER: [usize; 64] = [
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0, 10, 5, 14, 3, 4, 15, 13, 6, 1, 12, 8,
    9, 7, 11, 2, 8, 10, 3, 1, 14, 3, 7, 2, 5, 0, 13, 9, 11, 4, 15, 12, 8, 9, 15, 10, 2, 6, 5, 13,
    13, 1, 7, 3, 11, 14, 4, 12,
];
const SHIFT: [u32; 64] = [
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9,
    14, 20, 5, 9, 14, 20, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 6, 10, 15,
    21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
];

const BRANCH_TT: [u32; 64] = [
    0xebb6_4faf,
    0x07aa_dcc2,
    0xcf31_87bf,
    0xe011_38ff,
    0x6d0b_fcff,
    0x5a30_a3be,
    0xb41a_d638,
    0x3418_0eb8,
    0xf233_eb6f,
    0xb1a5_84cc,
    0xccc3_0dc7,
    0x47d1_db51,
    0xd556_53de,
    0x70a8_4fa1,
    0x5747_3c12,
    0xf76f_0288,
    0x2c07_7f0a,
    0xda0d_cad0,
    0xfbb8_6f6c,
    0xfdc4_cf00,
    0x688a_020d,
    0xe676_c6a6,
    0x8cd6_338b,
    0x1a3c_8d0e,
    0xcce8_b06b,
    0x6ad0_ed0b,
    0xa052_2717,
    0xdc71_ac83,
    0x2285_db71,
    0xd5b4_dda6,
    0x736f_8650,
    0x6560_306c,
    0x617c_e2a6,
    0xe423_417e,
    0x0a40_e143,
    0x544e_4032,
    0x88df_fb2a,
    0x716c_1ae0,
    0x4c46_7a88,
    0x05b2_3bb3,
    0xe1d0_b866,
    0xbaa3_dcb8,
    0xae33_74d3,
    0xc338_1a50,
    0x1702_f75b,
    0xfe6d_a368,
    0xf0b4_cf48,
    0x4e0f_fbb8,
    0x72aa_d10d,
    0x26c5_3a3d,
    0xf2bc_e0f6,
    0xb455_7581,
    0x4a25_7fdd,
    0x8c31_82a2,
    0xab0b_3b86,
    0x3d5d_fb14,
    0x4f10_3634,
    0xd37b_52d7,
    0x444e_ff16,
    0xeb0a_33d1,
    0x6ca8_6f6e,
    0x0028_4ba7,
    0x0838_7cfa,
    0x5fb3_7586,
];
const BRANCH_INIT: [u32; 8] = [
    0x7aba_4fc8,
    0x6716_6507,
    0x6403_fa00,
    0x340f_512f,
    984_304_912,
    3_005_047_866,
    2_874_125_293,
    2_152_413_264,
];
const MIX_ROUNDS: [usize; 11] = [96, 1, 3, 4, 0, 6, 5, 2, 0, 7, 7];

pub fn variant(query_sm3: &[u8; 32], body_md5: &[u8; 16], ts: u32) -> u32 {
    let a = get_iv(get_iv(get_iv(0x2023_0928, query_sm3), body_md5), &le32(ts));
    a & 15
}

/// Returns field 13 when the request selects a supported variant.
pub fn digest(query_sm3: &[u8; 32], body_md5: &[u8; 16], ts: u32) -> Option<[u8; 20]> {
    let head = match variant(query_sm3, body_md5, ts) {
        5 => head_md5(query_sm3, body_md5, ts),
        12 => head_sha(query_sm3, body_md5, ts),
        _ => return None,
    };
    let mut out = [0u8; 20];
    out[..16].copy_from_slice(&head);
    out[16..].copy_from_slice(&tail(&head));
    Some(out)
}

pub(super) fn tail(head: &[u8; 16]) -> [u8; 4] {
    let mut h = 0x2022_0420u32;
    for (i, byte) in head[..8].iter().copied().enumerate() {
        if i & 1 == 0 {
            h = (h << 7) ^ u32::from(byte) ^ (h >> 3) ^ h;
        } else {
            h = !(((h << 11) | u32::from(byte)) ^ (h >> 5) ^ h);
        }
    }
    let mut out = le32(h);
    out[0] &= 0xdb;
    out[3] ^= 1;
    out
}

pub(super) fn head_md5(query_sm3: &[u8; 32], body_md5: &[u8; 16], ts: u32) -> [u8; 16] {
    let mut input = [0u8; 52];
    input[..32].copy_from_slice(query_sm3);
    input[32..48].copy_from_slice(body_md5);
    input[48..].copy_from_slice(&ts.to_le_bytes());
    let word = |at: usize| u32::from_le_bytes(input[at..at + 4].try_into().expect("word"));

    let mut pad = [0u8; 8];
    for (i, byte) in PAD.iter().copied().enumerate() {
        pad[i] = ror8(byte, (ts.wrapping_sub(1)) & 7);
    }
    let m = [
        word(36),
        word(32),
        u32::from_le_bytes(pad[..4].try_into().expect("pad")),
        word(24),
        word(40),
        word(28),
        u32::from_le_bytes(pad[4..].try_into().expect("pad")),
        word(44),
        word(0),
        word(4),
        word(8),
        0x1a0,
        word(48),
        word(16),
        word(20),
        word(12),
    ];

    let mut iv = [0u32; 4];
    for (i, value) in IV.iter().copied().enumerate() {
        iv[i] = ror32(value, (ts.wrapping_add(2)) & 31);
    }
    let (mut a, mut b, mut c, mut d) = (iv[0], iv[1], iv[2], iv[3]);
    for i in 0..64 {
        let f = match i / 16 {
            0 => d ^ (b & (c ^ d)),
            1 => c ^ (d & (b ^ c)),
            2 => b ^ c ^ d,
            _ => c ^ (b | !d),
        };
        let k = ror32(
            K[i],
            (ts.wrapping_add(3).wrapping_add((i / 16) as u32)) & 31,
        );
        let x = a.wrapping_add(f).wrapping_add(m[ORDER[i]]).wrapping_add(k);
        (a, b, c, d) = (d, b.wrapping_add(rol32(x, SHIFT[i])), b, c);
    }
    let state = [a, b, c, d];
    let mut out = [0u8; 16];
    for i in 0..4 {
        let value = iv[i].wrapping_add(state[i]) ^ ror32(FINAL[i], (ts.wrapping_add(8)) & 31);
        out[i * 4..i * 4 + 4].copy_from_slice(&value.to_le_bytes());
    }
    out
}

pub(super) fn head_sha(query_sm3: &[u8; 32], body_md5: &[u8; 16], ts: u32) -> [u8; 16] {
    const SEED: u32 = 0x9d4a_97c2;
    let count = SEED.wrapping_add(ts);
    let mut table = [0u32; 64];
    for (i, value) in BRANCH_TT.iter().copied().enumerate() {
        table[i] = ror32(value, count.wrapping_add(1));
    }
    let mut pad = [0xfa, 0x45, 0x61, 0xd7];
    for value in &mut pad {
        *value = (((u16::from(*value) | (u16::from(*value) << 8)) >> (count.wrapping_add(2) & 7))
            & 0xff) as u8;
    }
    let mut data = Vec::with_capacity(64);
    data.extend_from_slice(query_sm3);
    data.extend_from_slice(body_md5);
    data.extend_from_slice(&le32(ts));
    data.extend_from_slice(&pad);
    data.extend_from_slice(&[0, 0, 0, 0, 0, 0, 1, 0xa0]);
    let words = expand_words(&data);
    let mut initial = [0u32; 8];
    for (i, value) in BRANCH_INIT.iter().copied().enumerate() {
        initial[i] = ror32(value, count);
    }
    let state = mix_rounds(&initial, &MIX_ROUNDS, &words, &table, SEED);
    let mut result = [0u8; 32];
    for i in 0..8 {
        result[i * 4..i * 4 + 4].copy_from_slice(&state[i].wrapping_add(initial[i]).to_be_bytes());
    }
    let mut out = [0u8; 16];
    for i in 0..16 {
        out[i] = result[i] ^ result[i + 16];
    }
    out
}

fn expand_words(data: &[u8]) -> Vec<u32> {
    let mut words = Vec::with_capacity(128);
    for chunk in data.as_chunks::<4>().0 {
        words.push(u32::from_be_bytes(*chunk));
    }
    let mut di0 = words[0];
    for i in 0..112 {
        let di1 = words[i + 1];
        let di14 = words[i + 14];
        let r1 = rol32(di1, 14) ^ rol32(di1, 25) ^ (di1 >> 3);
        let r2 = rol32(di14, 13) ^ rol32(di14, 15) ^ (di14 >> 10);
        let next = di0
            .wrapping_add(words[i + 9])
            .wrapping_add(r1)
            .wrapping_add(r2);
        words.push(next);
        di0 = di1;
    }
    words
}

fn mix_rounds(
    initial: &[u32; 8],
    rounds: &[usize; 11],
    words: &[u32],
    table: &[u32; 64],
    iv: u32,
) -> [u32; 8] {
    let mut state = *initial;
    for i in 0..rounds[0] as u32 {
        let base = iv.wrapping_add(i);
        let w = words[(base & 127) as usize];
        let n1 = ((state[rounds[3]] ^ state[rounds[4]]) & state[rounds[1]]) ^ state[rounds[3]];
        let n2 =
            rol32(state[rounds[1]], 26) ^ rol32(state[rounds[1]], 21) ^ rol32(state[rounds[1]], 7);
        let n4 = w
            .wrapping_add(n1)
            .wrapping_add(n2)
            .wrapping_add(table[(base & 63) as usize])
            .wrapping_add(state[rounds[5]]);
        let n5 =
            rol32(state[rounds[2]], 30) ^ rol32(state[rounds[2]], 19) ^ rol32(state[rounds[2]], 10);
        let n6 = (state[rounds[2]] & state[rounds[6]])
            | ((state[rounds[2]] | state[rounds[6]]) & state[rounds[7]]);
        let n7 = n5.wrapping_add(n6);
        let old = state[rounds[9]];
        state.rotate_right(1);
        state[rounds[10]] = n7.wrapping_add(n4);
        state[rounds[8]] = old.wrapping_add(n4);
    }
    state
}
