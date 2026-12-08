/// Inclusive bounds for one HTTP byte range, clipped to the representation.
pub fn byte_range(header: &str, size: u64) -> Option<(u64, u64)> {
    let (start, end) = header.trim().strip_prefix("bytes=")?.split_once('-')?;
    let last = size.checked_sub(1)?;
    let decimal = |s: &str| {
        s.bytes()
            .all(|b| b.is_ascii_digit())
            .then(|| s.parse::<u64>().ok())
            .flatten()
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
