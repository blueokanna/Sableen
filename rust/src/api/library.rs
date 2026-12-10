use courierust::courierust_http::uri::Url;
use nextjson::NsonDeserialize;
use std::collections::{HashMap, HashSet};
use std::net::{IpAddr, Ipv4Addr};
use tzcraft::Duration;

const MAX_HISTORY_BYTES: usize = 1 << 20;
const MAX_CATALOG_BYTES: usize = 64 << 20;
const MAX_SEASON_EPISODES: usize = 2000;
const HISTORY_LIMIT: usize = 512;
const HISTORY_VERSION: [u8; 4] = *b"SW01";
const WATCH_PRIOR_MS: f64 = 60_000.0;

#[derive(Clone, Debug, NsonDeserialize)]
pub struct VideoEncoding {
    pub width: u32,
    pub height: u32,
    pub url: String,
    pub bytes: u32,
    pub sha256: String,
    #[nextjson(rename = "clearKeyUrl")]
    pub clear_key_url: Option<String>,
}

#[derive(Clone, Debug, NsonDeserialize)]
pub struct Episode {
    pub id: String,
    pub title: String,
    pub url: String,
    #[nextjson(rename = "clearKeyUrl")]
    pub clear_key_url: Option<String>,
    pub page: Option<String>,
    pub bytes: Option<u32>,
    pub sha256: Option<String>,
    pub mirrors: Option<Vec<String>>,
    pub encodings: Option<Vec<VideoEncoding>>,
    #[nextjson(rename = "durationMs")]
    pub duration_ms: Option<u32>,
    #[nextjson(rename = "listedMs")]
    pub listed_ms: Option<u32>,
}

#[derive(Clone, Debug, NsonDeserialize)]
pub struct Drama {
    pub id: String,
    pub title: String,
    pub tags: Vec<String>,
    pub cover: Option<String>,
    pub series_group: Option<String>,
    pub season_number: Option<u32>,
    pub episode_count: Option<u32>,
    pub published_ids: Option<Vec<String>>,
    pub episodes: Vec<Episode>,
}

#[derive(NsonDeserialize)]
struct Catalog {
    version: u32,
    dramas: Vec<Drama>,
}

#[derive(Clone, Debug, PartialEq, rustbinary::CompactBinary)]
pub struct Progress {
    pub drama: String,
    pub episode: String,
    pub position_ms: u32,
    pub duration_ms: u32,
    pub watched_ms: u32,
    pub updated: u32,
    pub completed: bool,
}

pub struct Candidate {
    pub id: String,
    pub tags: Vec<String>,
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

fn valid_text(s: &str, max: usize) -> bool {
    !s.trim().is_empty() && s.len() <= max && !s.chars().any(char::is_control)
}

pub fn valid_address(address: &str) -> bool {
    let Some(rest) = address.strip_prefix("https://") else {
        return false;
    };
    if address.len() > 4096
        || address
            .bytes()
            .any(|b| b <= 32 || b >= 127 || matches!(b, b'\\' | b'#'))
    {
        return false;
    }
    let authority = rest.split(['/', '?']).next().unwrap_or_default();
    if authority.contains('@') {
        return false;
    }
    let end = "https://".len() + authority.len();
    let Ok(url) = Url::parse(&address[..end]) else {
        return false;
    };
    match (authority.starts_with('['), url.host.parse::<IpAddr>()) {
        (false, Ok(IpAddr::V4(ip))) => public_ipv4(ip),
        (true, Ok(IpAddr::V6(ip))) => ip
            .to_ipv4_mapped()
            .map_or_else(|| ip.segments()[0] & 0xe000 == 0x2000, public_ipv4),
        (false, Err(_)) => public_dns_name(&url.host),
        _ => false,
    }
}

fn public_ipv4(ip: Ipv4Addr) -> bool {
    let [first, second, ..] = ip.octets();
    first != 0
        && first < 224
        && !(first == 100 && (64..=127).contains(&second))
        && !ip.is_loopback()
        && !ip.is_private()
        && !ip.is_link_local()
}

fn public_dns_name(host: &str) -> bool {
    let Some((_, suffix)) = host.rsplit_once('.') else {
        return false;
    };
    host.len() <= 253
        && !matches!(suffix, "local" | "localhost" | "internal")
        && suffix
            .as_bytes()
            .first()
            .is_some_and(u8::is_ascii_alphabetic)
        && host.split('.').all(|label| {
            (1..=63).contains(&label.len())
                && !label.starts_with('-')
                && !label.ends_with('-')
                && label
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'-')
        })
}

fn valid_digest(hash: &str, size: u32) -> bool {
    (1..=536_870_912).contains(&size)
        && hash.len() == 64
        && hash
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

fn valid_encodings(ep: &Episode, files: &[VideoEncoding]) -> bool {
    let mut sizes = HashSet::new();
    let mut hashes = HashSet::new();
    let mut urls = HashSet::new();
    files.len() >= 2
        && files.iter().all(|f| {
            f.width > 0
                && f.height > 0
                && valid_address(&f.url)
                && f.clear_key_url.as_deref().is_none_or(valid_address)
                && valid_digest(&f.sha256, f.bytes)
                && sizes.insert((f.width, f.height))
                && hashes.insert(&f.sha256)
                && urls.insert(&f.url)
        })
        && files.iter().any(|f| {
            f.url == ep.url
                && Some(&f.sha256) == ep.sha256.as_ref()
                && Some(f.bytes) == ep.bytes
                && f.clear_key_url == ep.clear_key_url
        })
}

pub fn parse_catalog(bytes: Vec<u8>) -> Result<Vec<Drama>, String> {
    if bytes.len() > MAX_CATALOG_BYTES {
        return Err("size".into());
    }
    let catalog: Catalog = nextjson::nextdecode(&bytes).map_err(|_| "json")?;
    if catalog.version != 1 || catalog.dramas.len() > 1000 {
        return Err("catalog".into());
    }
    let mut ids = HashSet::with_capacity(catalog.dramas.len());
    let mut seasons = HashSet::new();
    for drama in &catalog.dramas {
        if !valid_text(&drama.id, 96)
            || !ids.insert(&drama.id)
            || !valid_text(&drama.title, 384)
            || drama.tags.is_empty()
            || drama.tags.len() > 12
            || drama
                .tags
                .iter()
                .enumerate()
                .any(|(index, tag)| !valid_text(tag, 72) || drama.tags[..index].contains(tag))
            || drama.cover.as_ref().is_some_and(|s| !valid_address(s))
            || (drama.episodes.is_empty() && drama.published_ids.as_ref().is_none_or(Vec::is_empty))
            || drama.episodes.len() > MAX_SEASON_EPISODES
            || drama.episode_count.is_some_and(|total| {
                !(drama.episodes.len()..=MAX_SEASON_EPISODES).contains(&(total as usize))
            })
        {
            return Err("drama".into());
        }
        match (&drama.series_group, drama.season_number) {
            (None, None) => (),
            (Some(group), Some(number))
                if !group.is_empty()
                    && group.len() <= 20
                    && group.bytes().all(|byte| byte.is_ascii_digit())
                    && (1..=9999).contains(&number)
                    && seasons.insert((group, number)) => {}
            _ => return Err("season".into()),
        }
        if drama
            .published_ids
            .as_ref()
            .is_some_and(|ids| Some(ids.len() as u32) != drama.episode_count)
        {
            return Err("episode list".into());
        }
        let mut episodes = HashSet::with_capacity(drama.episodes.len());
        let published = drama
            .published_ids
            .as_ref()
            .map(|ids| ids.iter().collect::<HashSet<_>>());
        if let (Some(ids), Some(unique)) = (&drama.published_ids, &published)
            && (unique.len() != ids.len() || ids.iter().any(|id| !valid_text(id, 96)))
        {
            return Err("episode list".into());
        }
        let series_page = format!("https://hongguoduanju.com/player/{}", drama.id);
        let mut full_media = HashMap::new();
        for ep in &drama.episodes {
            if !valid_text(&ep.id, 96)
                || !episodes.insert(&ep.id)
                || published.as_ref().is_some_and(|ids| !ids.contains(&ep.id))
                || !valid_text(&ep.title, 384)
                || ep.duration_ms == Some(0)
                || !valid_address(&ep.url)
                || ep
                    .clear_key_url
                    .as_ref()
                    .is_some_and(|url| !valid_address(url) || ep.bytes.is_none())
                || ep.mirrors.as_ref().is_some_and(|urls| {
                    urls.len() > 3
                        || urls.iter().enumerate().any(|(index, url)| {
                            url == &ep.url || urls[..index].contains(url) || !valid_address(url)
                        })
                })
                || match (&ep.sha256, ep.bytes) {
                    (Some(hash), Some(size)) => !valid_digest(hash, size),
                    (None, None) => false,
                    _ => true,
                }
                || ep
                    .encodings
                    .as_ref()
                    .is_some_and(|files| !valid_encodings(ep, files))
                || ep.page.as_ref().is_some_and(|page| {
                    !valid_address(page)
                        || (page != &series_page
                            && page
                                .strip_prefix(&series_page)
                                .and_then(|s| s.strip_prefix('/'))
                                != Some(ep.id.as_str()))
                })
            {
                return Err("episode".into());
            }
            if matches!((ep.duration_ms, ep.listed_ms), (Some(actual), Some(listed)) if listed > 0 && actual.abs_diff(listed) <= 1000)
            {
                for hash in ep
                    .sha256
                    .iter()
                    .chain(ep.encodings.iter().flatten().map(|file| &file.sha256))
                {
                    if full_media
                        .insert(hash, &ep.id)
                        .is_some_and(|previous| previous != &ep.id)
                    {
                        return Err("same full media for different episodes".into());
                    }
                }
            }
        }
    }
    Ok(catalog.dramas)
}

fn validate_history(entries: &[Progress]) -> Result<(), String> {
    let mut ids = HashSet::new();
    if entries.len() > HISTORY_LIMIT
        || entries.iter().any(|p| {
            !valid_text(&p.drama, 96)
                || !valid_text(&p.episode, 96)
                || !ids.insert((&p.drama, &p.episode))
                || p.position_ms > p.duration_ms
                || p.watched_ms > p.duration_ms
        })
    {
        return Err("history".into());
    }
    Ok(())
}

pub fn pack_history(entries: Vec<Progress>) -> Result<Vec<u8>, String> {
    validate_history(&entries)?;
    let mut frame = rustbinary::options()
        .with_limit((MAX_HISTORY_BYTES - HISTORY_VERSION.len()) as u64)
        .with_compact_format()
        .serialize(&entries)
        .map_err(|_| "encode")?;
    drop(frame.splice(..0, HISTORY_VERSION));
    Ok(frame)
}

pub fn unpack_history(bytes: Vec<u8>) -> Result<Vec<Progress>, String> {
    if bytes.len() > MAX_HISTORY_BYTES {
        return Err("version".into());
    }
    let frame = bytes.strip_prefix(&HISTORY_VERSION).ok_or("version")?;
    let entries: Vec<Progress> = rustbinary::options()
        .with_limit(MAX_HISTORY_BYTES as u64)
        .with_collection_limit(HISTORY_LIMIT as u64)
        .with_compact_format()
        .deserialize(frame)
        .map_err(|_| "decode")?;
    validate_history(&entries)?;
    Ok(entries)
}

pub fn recommendations(
    mut candidates: Vec<Candidate>,
    entries: Vec<Progress>,
    now: u32,
) -> Vec<String> {
    let mut scores = recommendation_scores(&candidates, &entries, now, 1.0);
    scores.sort_unstable_by(|a, b| b.0.total_cmp(&a.0).then(a.1.cmp(&b.1)));
    scores
        .into_iter()
        .map(|(_, i)| std::mem::take(&mut candidates[i].id))
        .collect()
}

fn recommendation_scores(
    candidates: &[Candidate],
    entries: &[Progress],
    now: u32,
    tag_baseline: f64,
) -> Vec<(f64, usize)> {
    let mut episodes = HashMap::with_capacity(entries.len());
    let half_life = Duration::days(21).as_seconds_f64();
    for p in entries {
        if p.watched_ms == 0 || p.duration_ms == 0 {
            continue;
        }
        let fraction = f64::from(p.watched_ms.min(p.duration_ms))
            / (f64::from(p.duration_ms) + WATCH_PRIOR_MS);
        let age = f64::from(now.saturating_sub(p.updated));
        let signal = fraction * (-age / half_life).exp2();
        let best = episodes
            .entry((p.drama.as_str(), p.episode.as_str()))
            .or_insert(0.0_f64);
        *best = best.max(signal);
    }
    let mut evidence: HashMap<&str, f64> = HashMap::new();
    for p in entries {
        if let Some(signal) = episodes.remove(&(p.drama.as_str(), p.episode.as_str())) {
            *evidence.entry(&p.drama).or_default() += signal;
        }
    }
    let mut weights: HashMap<&str, f64> = HashMap::new();
    let mut frequency: HashMap<&str, usize> = HashMap::new();
    let tags: Vec<_> = candidates
        .iter()
        .map(|c| {
            let mut tags: Vec<_> = c
                .tags
                .iter()
                .map(|t| t.trim())
                .filter(|t| !t.is_empty())
                .collect();
            tags.sort_unstable();
            tags.dedup();
            for tag in &tags {
                *frequency.entry(tag).or_default() += 1;
                if let Some(mass) = evidence.get(c.id.as_str()) {
                    *weights.entry(tag).or_default() += mass.ln_1p() / tags.len() as f64;
                }
            }
            tags
        })
        .collect();
    candidates
        .iter()
        .enumerate()
        .filter(|(_, c)| !evidence.contains_key(c.id.as_str()))
        .map(|(index, _)| {
            let score = tags[index]
                .iter()
                .map(|tag| {
                    let specificity =
                        1.0 + ((candidates.len() + 1) as f64 / (frequency[tag] + 1) as f64).ln();
                    tag_baseline + specificity * weights.get(tag).copied().unwrap_or_default()
                })
                .sum::<f64>()
                / tags[index].len().max(1) as f64;
            (score, index)
        })
        .collect()
}

pub fn discover_titles(
    candidates: Vec<Candidate>,
    entries: Vec<Progress>,
    now: u32,
    popular: Vec<String>,
    seed: u32,
) -> Vec<String> {
    let positions: HashMap<_, _> = popular
        .iter()
        .enumerate()
        .map(|(i, id)| (id.as_str(), i))
        .collect();
    let mut state = seed.max(1);
    let mut scored = recommendation_scores(&candidates, &entries, now, 0.0);
    if scored.is_empty() {
        scored.extend((0..candidates.len()).map(|i| (0.0, i)));
    }
    let mut ordered = scored
        .into_iter()
        .map(|(affinity, i)| {
            let id = &candidates[i].id;
            let popularity = positions.get(id.as_str());
            let weight = popularity.map_or(1.0, |rank| 2.0 + 16.0 / (1.0 + *rank as f64 / 12.0));
            state ^= state << 13;
            state ^= state >> 17;
            state ^= state << 5;
            let draw = (f64::from(state) + 1.0) / (f64::from(u32::MAX) + 2.0);
            (affinity, popularity.is_some(), -draw.ln() / weight, i)
        })
        .collect::<Vec<_>>();
    ordered.sort_unstable_by(|a, b| {
        b.0.total_cmp(&a.0)
            .then(b.1.cmp(&a.1))
            .then(a.2.total_cmp(&b.2))
    });
    ordered
        .into_iter()
        .map(|(_, _, _, i)| candidates[i].id.clone())
        .collect()
}
