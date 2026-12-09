//! AES primitives used by the playback envelope.
//!
//! The playback signer uses the SDK's modified three-round block cipher, while
//! the registration and URL envelopes use textbook AES-128-CBC.

use super::hash::le32;
use aes::Aes128;
use aes::cipher::{BlockCipherDecrypt, BlockCipherEncrypt, KeyInit};
use std::sync::LazyLock;

const PLAYBACK_SBOX_HEX: &str = concat!(
    "53290fe9e51f316f90f74a7e034d367784ab49237cd0135cdc632c322fd3be0e2624a417ecd9151a7ff64f60730a87f9445ec6ada2f865d22b696c4188f24c0d",
    "f37b75510b939f6bc2fe6883e68bc8c722181ba0bdb08c9871b50c9a16b46eea8eed20ba4b8a14e0fcf1468dbbef05a93e5a9d7dcf06898635c1fd99f5de287a",
    "80c594daaab19b6279fbd75070cb52eb2555c456e39e7839853874e2f0013ac0b64742d8ca10e4b79c955de8b843ce4ed464a6a72ed508091c92e7b3eedd1e1d",
    "d12afac321618fa3d65f9167c982f43d66a53c6a1997585b346dbf9672ff37cdbc073b2dae11453304df00815476b2a13fccdb30b957a8acafe1274002485912",
    "38922563e36406d37a24100b7902a028044e218453c2a399199c9d13dc40c55ba67e502273850ebdc1a2e2188b8f2d9e3cb909b8c46a2a9f4a6dd93007eafa65",
    "b7b3a881aa908cc74f0ad76bbbb58617c37012ca05a469fd44e62eecf1e4272ce860c0ae5eadf99b20d8f0234174006f3f110d7657d01645d4eff8f71471cbfe",
    "1cb2f52648727bf3c9de55153e031b4d61757db63dbf7782eeafe9018a8891362fb14759ac32bab03b349aeb5a377c5156be4c8dfbe13a684bda39cf836697c8",
    "94545fe0f2491acea9fc6252f4ff1e0fe72bd2df6e67a7f635e5bcc6d1a5dd951d89960887a18eb40c785cdb1f80ed42299333ab98cdd67f316cd54346585dcc",
    "d759fb722789b08807cc0fda293f7e5e1819bb0353517020b31d3d00374952bea2c421e862040a9ec892a05b266b7a0d0cc316f483b81af39715657ffe32ad8d",
    "e0c13077646035236ee5363e5f900e9a7cf850a81cd9960b6df73317226f99eaa6fff15cec34acb98246639b918ab2851466a7cdfc4ad1b52c2ae95a58d3734e",
    "47ddd5b7560193f644ef9c408b7dee39b4d6aabf4de761e3252d4c7ba3843187745d55e6a5db05d42b45caed43c0c5d0b64bfa9d94a4a9d8f2f0e1a108dcfd28",
    "8fd2bc1fc7bd675412138169cb09249875ba3b68cfb11180afae104fc9789571c6dfce02413886796ae21e3c488cc21b9f423a066c2eabf98e2fdeeb5776e4f5",
    "d09a515ba58cbbab3e37b09fd4f6d9244df80512e84cd7956be301cf64f1429d58577cc241f3a2c655144f81aaf95a4e108da894b38970561ae9002619fbbac9",
    "1fa922ed202bfc62cb08e0de2a7f3631435f8b47c8a3c563b4db4071ce74c46da6fa696a9e282d1e825d663b93bfd56c48dce1884bb10fccea063929f746443f",
    "d830a4232e53da21a1f2d1bdfebc3a02c10a1b8ad31d04fd616590d272ac737e98eb33af60528716bee78ec0ee8699031177277d9cff32542c67caf5f4459168",
    "1335ae0e178f3409a7803db83892dde5b9b7f0c750e24aef077badd678a09b850b84ec1597e4963cb5e675df1c0d6fb618496ecd76c35c798325590c2fb27a5e",
);

static PLAYBACK_SBOX: LazyLock<Vec<u8>> =
    LazyLock::new(|| hex::decode(PLAYBACK_SBOX_HEX).expect("embedded playback S-box"));

/// Standard AES-128-CBC encryption. The caller supplies final padding.
#[allow(clippy::needless_range_loop)]
pub fn cbc_encrypt(key: &[u8], iv: &[u8], data: &[u8]) -> Vec<u8> {
    let cipher = Aes128::new_from_slice(key).expect("16-byte AES key");
    let mut previous = [0u8; 16];
    previous.copy_from_slice(iv);
    let mut out = Vec::with_capacity(data.len());
    for chunk in data.as_chunks::<16>().0 {
        let mut block = [0u8; 16];
        for i in 0..16 {
            block[i] = chunk[i] ^ previous[i];
        }
        let mut value = aes::Block::from(block);
        cipher.encrypt_block(&mut value);
        previous.copy_from_slice(&value);
        out.extend_from_slice(&value);
    }
    out
}

/// Standard AES-128-CBC decryption without padding removal.
#[allow(clippy::needless_range_loop)]
pub fn cbc_decrypt(key: &[u8], iv: &[u8], data: &[u8]) -> Vec<u8> {
    let cipher = Aes128::new_from_slice(key).expect("16-byte AES key");
    let mut previous = [0u8; 16];
    previous.copy_from_slice(iv);
    let mut out = Vec::with_capacity(data.len());
    for chunk in data.as_chunks::<16>().0 {
        let mut block = aes::Block::from(*chunk);
        cipher.decrypt_block(&mut block);
        for i in 0..16 {
            out.push(block[i] ^ previous[i]);
        }
        previous.copy_from_slice(chunk);
    }
    out
}

struct Round {
    sbox: &'static [u8],
    con2: [usize; 4],
    order: [usize; 16],
    keys: [[u8; 4]; 12],
}

fn expand(key: &[u8], init: u32, sbox: &[u8]) -> [[u8; 4]; 12] {
    let mut initial = [0u8; 16];
    for i in 0..4 {
        initial[i * 4..i * 4 + 4].copy_from_slice(&le32(init));
    }
    let mut expanded = [0u8; 48];
    for i in 0..16 {
        expanded[i] = initial[i] ^ key[i % key.len()];
    }
    let mut rounds = 8u32;
    for i in 4..12 {
        let at = 4 * (i - 1);
        let (mut a, mut b, mut c, mut d) = (
            expanded[at],
            expanded[at + 1],
            expanded[at + 2],
            expanded[at + 3],
        );
        if i & 3 == 0 {
            let t = ((init >> (rounds & 24)) ^ u32::from(sbox[b as usize])) & 255;
            b = sbox[c as usize];
            c = sbox[d as usize];
            d = sbox[a as usize];
            a = t as u8;
        }
        rounds += 2;
        expanded[at + 4] = a ^ expanded[at - 12];
        expanded[at + 5] = b ^ expanded[at - 11];
        expanded[at + 6] = c ^ expanded[at - 10];
        expanded[at + 7] = d ^ expanded[at - 9];
    }
    let mut keys = [[0u8; 4]; 12];
    for (i, key) in keys.iter_mut().enumerate() {
        key.copy_from_slice(&expanded[i * 4..i * 4 + 4]);
    }
    keys
}

fn add_con(state: &mut [[u8; 4]; 4], keys: &[[u8; 4]], con2: [usize; 4]) {
    for i in 0..4 {
        for j in 0..4 {
            state[i][j] ^= keys[i][con2[j]];
        }
    }
}

fn substitute(round: &Round, state: &mut [[u8; 4]; 4]) {
    for row in state.iter_mut() {
        for value in row.iter_mut() {
            *value = round.sbox[*value as usize];
        }
    }
    let old = *state;
    for i in 0..4 {
        state[i] = old[round.con2[i]];
    }
}

fn shift(round: &Round, state: &mut [[u8; 4]; 4]) {
    let mut flat = [0u8; 16];
    for i in 0..4 {
        flat[i * 4..i * 4 + 4].copy_from_slice(&state[i]);
    }
    for i in 0..16 {
        state[i / 4][i % 4] = flat[round.order[i]];
    }
}

fn shift_con(state: &mut [[u8; 4]; 4], con2: [usize; 4]) {
    let old = *state;
    for i in 0..4 {
        for j in 0..4 {
            state[i][j] = old[i][con2[j]];
        }
    }
}

fn mix_columns(state: &mut [[u8; 4]; 4]) {
    let xt = |x: u8| -> u8 {
        let mut value = x << 1;
        if x & 128 != 0 {
            value ^= 0x1b;
        }
        value
    };
    let [first, second, third, fourth] = state;
    for (i, first_byte) in first.iter_mut().enumerate() {
        let original = *first_byte;
        let total = original ^ second[i] ^ third[i] ^ fourth[i];
        *first_byte ^= total ^ xt(original ^ second[i]);
        second[i] ^= total ^ xt(second[i] ^ third[i]);
        third[i] ^= total ^ xt(third[i] ^ fourth[i]);
        fourth[i] ^= total ^ xt(fourth[i] ^ original);
    }
}

#[allow(clippy::needless_range_loop)]
fn block(round: &Round, value: &[u8; 16]) -> [u8; 16] {
    let mut state = [[0u8; 4]; 4];
    for i in 0..4 {
        state[i].copy_from_slice(&value[i * 4..i * 4 + 4]);
    }
    add_con(&mut state, &round.keys[0..4], round.con2);
    for i in 1..3 {
        substitute(round, &mut state);
        shift(round, &mut state);
        if i == 1 {
            shift_con(&mut state, round.con2);
            mix_columns(&mut state);
        }
        add_con(&mut state, &round.keys[i * 4..i * 4 + 4], round.con2);
    }
    for i in 0..4 {
        for j in 0..4 {
            state[i][j] ^= round.keys[4 + i][j];
        }
    }
    let mut out = [0u8; 16];
    for i in 0..4 {
        out[i * 4..i * 4 + 4].copy_from_slice(&state[i]);
    }
    out
}

/// Encrypts the x-medusa packed frame with the playback cipher.
#[allow(clippy::needless_range_loop)]
pub fn encrypt_playback_v5(data: &[u8], key: &[u8], iv: &[u8], timestamp: u32) -> Vec<u8> {
    let word = (timestamp & 3) as usize;
    let sbox: &'static [u8] = &PLAYBACK_SBOX[word * 256..(word + 1) * 256];
    let con2 = [[2, 0, 3, 1], [1, 3, 2, 0], [3, 2, 1, 0], [2, 3, 1, 0]][word];
    let order = [
        [0, 9, 14, 15, 4, 13, 2, 7, 8, 1, 6, 3, 12, 5, 10, 11],
        [0, 9, 14, 11, 4, 13, 2, 3, 8, 1, 6, 15, 12, 5, 10, 7],
        [0, 9, 14, 3, 4, 13, 2, 15, 8, 1, 6, 11, 12, 5, 10, 7],
        [0, 9, 14, 15, 4, 13, 2, 3, 8, 1, 6, 11, 12, 5, 10, 7],
    ][word];
    let initial = [0xbbb5de72, 0xd4638d5b, 0x92a5f73b, 0x89f8a1c9][word];
    let round = Round {
        sbox,
        con2,
        order,
        keys: expand(key, initial, sbox),
    };

    const WIRE: [usize; 8] = [6, 5, 3, 4, 2, 7, 1, 0];
    const COMPACT: [usize; 8] = [1, 7, 3, 6, 2, 0, 4, 5];
    let mut plain = [0u8; 32];
    for i in 0..31 {
        for j in 0..8 {
            let at = i * 8 + j;
            if at < data.len() {
                plain[i] |= ((data[at] >> WIRE[j]) & 1) << COMPACT[j];
            }
        }
    }
    plain[31] = 1;

    let mut first_input = [0u8; 16];
    for i in 0..16 {
        first_input[i] = plain[i] ^ iv[i];
    }
    let first = block(&round, &first_input);
    let mut second_input = [0u8; 16];
    for i in 0..16 {
        second_input[i] = plain[16 + i] ^ first[i];
    }
    let second = block(&round, &second_input);
    let mut bits = [0u8; 32];
    bits[..16].copy_from_slice(&first);
    bits[16..].copy_from_slice(&second);

    let mut out = data.to_vec();
    for i in 0..31 {
        for j in 0..8 {
            let at = i * 8 + j;
            if at < out.len() {
                out[at] = (out[at] & !(1 << WIRE[j])) | (((bits[i] >> COMPACT[j]) & 1) << WIRE[j]);
            }
        }
    }
    let mut result = Vec::with_capacity(out.len() + 1);
    result.push(bits[31]);
    result.extend_from_slice(&out);
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn textbook_cbc_roundtrip() {
        let key = [7u8; 16];
        let iv = [9u8; 16];
        let plain = [3u8; 32];
        let encrypted = cbc_encrypt(&key, &iv, &plain);
        assert_ne!(encrypted, plain);
        assert_eq!(cbc_decrypt(&key, &iv, &encrypted), plain);
    }
}
