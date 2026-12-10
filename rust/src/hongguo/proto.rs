//! Minimal protobuf writer for the x-medusa envelope.

pub fn varint(value: u64, out: &mut Vec<u8>) {
    let mut value = value;
    while value > 127 {
        out.push((value as u8 & 127) | 128);
        value >>= 7;
    }
    out.push(value as u8);
}

pub fn key(tag: u32, wire: u8, out: &mut Vec<u8>) {
    varint((u64::from(tag) << 3) | u64::from(wire), out);
}

/// Length-delimited field. Empty bodies are omitted, matching the SDK's
/// protobuf builder.
pub fn bytes(tag: u32, body: &[u8], out: &mut Vec<u8>) {
    if body.is_empty() {
        return;
    }
    key(tag, 2, out);
    varint(body.len() as u64, out);
    out.extend_from_slice(body);
}

pub fn string(tag: u32, value: &str, out: &mut Vec<u8>) {
    bytes(tag, value.as_bytes(), out);
}

pub fn sint(tag: u32, value: i64, out: &mut Vec<u8>) {
    key(tag, 0, out);
    varint(super::hash::zigzag(value), out);
}

pub fn float(tag: u32, value: f32, out: &mut Vec<u8>) {
    key(tag, 5, out);
    out.extend_from_slice(&value.to_le_bytes());
}

pub fn empty(tag: u32, out: &mut Vec<u8>) {
    key(tag, 2, out);
    out.push(0);
}
