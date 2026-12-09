/// Inclusive bounds for one HTTP byte range, clipped to the representation.
pub fn byte_range(header: &str, size: u64) -> Option<(u64, u64)> {
    let (unit, range) = header.trim().split_once('=')?;
    if !unit.eq_ignore_ascii_case("bytes") {
        return None;
    }
    let (start, end) = range.split_once('-')?;
    let last = size.checked_sub(1)?;
    let decimal = |s: &str| {
        if s.is_empty() {
            return None;
        }
        s.bytes().try_fold(0u64, |n, b| {
            b.is_ascii_digit()
                .then(|| n.saturating_mul(10).saturating_add(u64::from(b - b'0')))
        })
    };
    if start.is_empty() {
        let length = decimal(end)?;
        return (length > 0).then_some((size.saturating_sub(length), last));
    }
    let start = decimal(start)?;
    let end = if end.is_empty() {
        last
    } else {
        decimal(end)?.min(last)
    };
    (start <= end).then_some((start, end))
}
