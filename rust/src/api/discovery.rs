use super::library::valid_address;
use nextjson::{NsonDeserialize, NsonSerialize};
use std::collections::HashSet;

const MAX_RESPONSE: usize = 2 << 20;
const MAX_TITLES: usize = 200;
const MAX_CAST: usize = 50;
const MAX_EPISODES: u32 = 2000;

#[derive(Clone, Debug, NsonDeserialize, NsonSerialize)]
pub struct PublicTitle {
    pub id: String,
    pub title: String,
    pub tags: Vec<String>,
    pub cover: Option<String>,
    #[nextjson(default)]
    pub description: Option<String>,
    pub episode_count: Option<u32>,
    pub guest_keys: Vec<String>,
    pub comic: bool,
}

#[derive(Clone, Debug, NsonDeserialize, NsonSerialize)]
pub struct PublicCharts {
    pub updated: u32,
    pub titles: Vec<PublicTitle>,
}

#[derive(NsonDeserialize, NsonSerialize)]
pub struct PublicCastMember {
    pub id: String,
    pub name: String,
    pub role: String,
}

fn valid_credit(member: &PublicCastMember) -> bool {
    valid_id(&member.id)
        && !member.name.trim().is_empty()
        && member.name.len() <= 144
        && member.role.len() <= 240
        && !member
            .name
            .chars()
            .chain(member.role.chars())
            .any(char::is_control)
}

pub fn decode_public_cast(json: String) -> Result<Vec<PublicCastMember>, String> {
    if json.len() > 32 << 10 {
        return Err("public cast size".into());
    }
    let cast: Vec<PublicCastMember> = nextjson::from_str(&json).map_err(|_| "public cast JSON")?;
    let mut ids = HashSet::new();
    if cast.len() > MAX_CAST
        || !cast
            .iter()
            .all(|entry| valid_credit(entry) && ids.insert(entry.id.as_str()))
    {
        return Err("public cast entries".into());
    }
    Ok(cast)
}

fn valid_id(value: &str) -> bool {
    !value.is_empty() && value.len() <= 30 && value.bytes().all(|b| b.is_ascii_digit())
}

fn valid_key(value: &str) -> bool {
    value == "first"
        || valid_id(value)
        || value.strip_prefix("v1_").is_some_and(|suffix| {
            (8..=128).contains(&suffix.len())
                && suffix
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
        })
}

fn valid_title(title: &PublicTitle) -> bool {
    let mut episode_keys = HashSet::new();
    valid_id(&title.id)
        && !title.title.trim().is_empty()
        && title.title.len() <= 384
        && !title.title.chars().any(char::is_control)
        && title.tags.len() <= 12
        && title.tags.iter().all(|tag| {
            !tag.trim().is_empty() && tag.len() <= 72 && !tag.chars().any(char::is_control)
        })
        && title.cover.as_deref().is_none_or(valid_address)
        && title
            .description
            .as_deref()
            .is_none_or(|text| text.len() <= 2400 && !text.chars().any(char::is_control))
        && title
            .episode_count
            .is_none_or(|n| (1..=MAX_EPISODES).contains(&n))
        && title.guest_keys.len() <= title.episode_count.unwrap_or(MAX_EPISODES) as usize
        && title.guest_keys.iter().enumerate().all(|(i, key)| {
            valid_key(key) && (key != "first" || i == 0) && episode_keys.insert(key.as_str())
        })
}

pub fn decode_public_charts(json: String) -> Result<PublicCharts, String> {
    if json.len() > MAX_RESPONSE {
        return Err("chart size".into());
    }
    let charts: PublicCharts = nextjson::from_str(&json).map_err(|_| "chart JSON")?;
    let mut ids = HashSet::new();
    if charts.updated == 0
        || charts.titles.is_empty()
        || charts.titles.len() > MAX_TITLES
        || !charts
            .titles
            .iter()
            .all(|title| valid_title(title) && ids.insert(title.id.as_str()))
    {
        return Err("chart titles".into());
    }
    Ok(charts)
}

#[cfg(not(target_arch = "wasm32"))]
mod official {
    use super::*;
    use courierust::courierust_client::Client;
    use nextjson::{Decoder, Value};
    use std::sync::Mutex;
    use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

    const ORIGIN: &str = "https://hongguoduanju.com";
    const MAX_PAGES: u32 = 5;
    static CACHE: Mutex<Option<(Instant, String)>> = Mutex::new(None);
    fn slug(comic: bool) -> &'static str {
        if comic {
            "hot-comic-drama"
        } else {
            "hot-real-drama"
        }
    }

    fn member<'a>(value: &'a Value, key: &str) -> &'a Value {
        value.get(key).unwrap_or(&Value::Null)
    }

    pub(super) fn parse_page(
        html: &str,
        comic: bool,
        page: u32,
    ) -> Option<(Vec<PublicTitle>, u32)> {
        let json = router_data(html)?;
        let route = json
            .get("loaderData")?
            .get(&format!("rank_{}/page", slug(comic)))?;
        let content = route.get("content")?;
        let pagination = content.get("pagination")?;
        if member(content, "isSuccess").as_bool() != Some(true)
            || member(pagination, "pageNum").as_u64() != Some(u64::from(page))
        {
            return None;
        }
        let mut rows = member(content, "rankList")
            .as_array()?
            .iter()
            .collect::<Vec<_>>();
        rows.sort_by_key(|row| member(row, "rank").as_u64().unwrap_or(u64::MAX));
        let titles: Vec<_> = rows
            .into_iter()
            .filter_map(|row| parse_title(row, comic))
            .collect();
        let pages = member(pagination, "totalPages")
            .as_u64()?
            .min(u64::from(MAX_PAGES)) as u32;
        (!titles.is_empty() && pages >= page).then_some((titles, pages))
    }

    fn router_data(html: &str) -> Option<Value> {
        html.split("<script").skip(1).find_map(|script| {
            let contents = script.split_once('>')?.1.split_once("</script>")?.0;
            let json = contents.trim_start().strip_prefix("_ROUTER_DATA")?;
            let json = json.trim_start().strip_prefix('=')?.trim_start();
            Value::nextdecode(&mut Decoder::new(json.as_bytes())).ok()
        })
    }

    fn parse_title(row: &Value, comic: bool) -> Option<PublicTitle> {
        let id = member(row, "seriesId").as_str()?;
        if !valid_id(id) || member(row, "href").as_str()? != format!("/detail?series_id={id}") {
            return None;
        }
        let episode_count = member(row, "episodeCount")
            .as_u64()
            .filter(|n| (1..=u64::from(MAX_EPISODES)).contains(n))
            .map(|n| n as u32);
        let mut guest_keys = Vec::new();
        let open = member(row, "openEpisodeCount")
            .as_u64()
            .unwrap_or(0)
            .min(u64::from(episode_count.unwrap_or(MAX_EPISODES))) as usize;
        if open > 0
            && member(row, "reservationOnly").as_bool() == Some(false)
            && member(row, "playHref").as_str() == Some(&format!("/player/{id}"))
        {
            if let Some(keys) = member(row, "episodeVids").as_array() {
                let mut seen = HashSet::new();
                for key in keys.iter().take(open) {
                    let Some(key) = key.as_str().filter(|k| *k != "first" && valid_key(k)) else {
                        break;
                    };
                    if !seen.insert(key) {
                        break;
                    }
                    guest_keys.push(key.to_owned());
                }
            }
            if guest_keys.is_empty() {
                guest_keys.push("first".to_owned());
            }
        }
        let mut tags = Vec::new();
        for tag in member(row, "tags")
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
        {
            let tag = tag.trim();
            if !tag.is_empty()
                && tag.len() <= 72
                && !tag.chars().any(char::is_control)
                && !tags.iter().any(|previous| previous == tag)
            {
                tags.push(tag.to_owned());
            }
            if tags.len() == 12 {
                break;
            }
        }
        let title = PublicTitle {
            id: id.to_owned(),
            title: member(row, "title").as_str()?.trim().to_owned(),
            tags,
            cover: member(row, "cover")
                .as_str()
                .filter(|url| valid_address(url))
                .map(str::to_owned),
            description: member(row, "description")
                .as_str()
                .map(|text| text.split_whitespace().collect::<Vec<_>>().join(" "))
                .filter(|text| !text.is_empty() && text.len() <= 2400),
            episode_count,
            guest_keys,
            comic,
        };
        valid_title(&title).then_some(title)
    }

    fn fetch_page(client: &Client, comic: bool, page: u32) -> Option<(Vec<PublicTitle>, u32)> {
        let mut url = format!("{ORIGIN}/rank/{}", slug(comic));
        if page > 1 {
            url.push_str(&format!("?page={page}"));
        }
        let html = match crate::http::read_text(client, &url, MAX_RESPONSE) {
            Ok(html) => html,
            Err(error) => {
                eprintln!("Hongguo chart {} page {page}: {error}", slug(comic));
                return None;
            }
        };
        let parsed = parse_page(&html, comic, page);
        if parsed.is_none() {
            eprintln!(
                "Hongguo chart {} page {page}: invalid public catalog",
                slug(comic)
            );
        }
        parsed
    }

    fn fetch_category(client: &Client, comic: bool) -> Vec<PublicTitle> {
        let Some((mut titles, pages)) = fetch_page(client, comic, 1) else {
            return Vec::new();
        };
        for page in 2..=pages {
            if let Some((later, _)) = fetch_page(client, comic, page) {
                titles.extend(later);
            }
        }
        titles
    }

    pub(super) fn fetch() -> Result<String, String> {
        let mut cache = CACHE.lock().map_err(|_| "chart cache")?;
        if let Some((_, json)) = cache
            .as_ref()
            .filter(|(time, _)| time.elapsed() < Duration::from_secs(240))
        {
            return Ok(json.clone());
        }
        let client = crate::http::public_client();
        let (short, comics) = std::thread::scope(|scope| {
            let comics = scope.spawn(|| fetch_category(&client, true));
            let short = fetch_category(&client, false);
            (short, comics.join().unwrap_or_default())
        });
        let mut seen = HashSet::new();
        let mut titles = Vec::new();
        let mut short = short.into_iter();
        let mut comics = comics.into_iter();
        while short.len() + comics.len() > 0 && titles.len() < MAX_TITLES {
            for title in short.next().into_iter().chain(comics.next()) {
                if seen.insert(title.id.clone()) && titles.len() < MAX_TITLES {
                    titles.push(title);
                }
            }
        }
        if titles.is_empty() {
            return Err("official charts are unavailable".into());
        }
        let updated = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| "system time")?
            .as_secs() as u32;
        let json =
            nextjson::to_string(&PublicCharts { updated, titles }).map_err(|_| "chart encoding")?;
        *cache = Some((Instant::now(), json.clone()));
        Ok(json)
    }

    pub(super) fn fetch_cast(id: &str) -> Result<String, String> {
        let html = crate::http::read_text(
            &crate::http::public_client(),
            &format!("{ORIGIN}/detail?series_id={id}"),
            MAX_RESPONSE,
        )?;
        let cast = parse_cast(&html, id).ok_or("public series identity")?;
        nextjson::to_string(&cast).map_err(|_| "public cast encoding".into())
    }

    pub(super) fn parse_cast(html: &str, id: &str) -> Option<Vec<PublicCastMember>> {
        let json = router_data(html)?;
        let series = json
            .get("loaderData")?
            .get("detail_page")?
            .get("seriesDetail")?;
        if member(series, "series_id").as_str() != Some(id) {
            return None;
        }
        let mut ids = HashSet::new();
        Some(
            member(series, "celebrities")
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|row| {
                    if member(row, "is_label").as_bool() == Some(true) {
                        return None;
                    }
                    let entry = PublicCastMember {
                        id: member(row, "celebrity_id").as_str()?.to_owned(),
                        name: member(row, "nickname").as_str()?.trim().to_owned(),
                        role: member(row, "sub_title")
                            .as_str()
                            .unwrap_or_default()
                            .trim()
                            .to_owned(),
                    };
                    (valid_credit(&entry) && ids.insert(entry.id.clone())).then_some(entry)
                })
                .take(MAX_CAST)
                .collect(),
        )
    }
}

pub fn fetch_public_charts() -> Result<String, String> {
    #[cfg(not(target_arch = "wasm32"))]
    {
        official::fetch()
    }
    #[cfg(target_arch = "wasm32")]
    {
        Err("use the Web discovery server".into())
    }
}

pub fn fetch_public_cast(id: String) -> Result<String, String> {
    if !valid_id(&id) {
        return Err("invalid series ID".into());
    }
    #[cfg(not(target_arch = "wasm32"))]
    {
        official::fetch_cast(&id)
    }
    #[cfg(target_arch = "wasm32")]
    {
        Err("use the Web discovery server".into())
    }
}

#[cfg(all(test, not(target_arch = "wasm32")))]
mod tests {
    use super::official::{parse_cast, parse_page};
    use super::{PublicCharts, decode_public_charts};

    #[test]
    fn credits_use_the_requested_series_and_deduplicate_actor_ids() {
        let html = r#"<script>_ROUTER_DATA = {"loaderData":{"detail_page":{
                 "seriesDetail":{"series_id":"702","celebrities":[
                    {"is_label":false,"celebrity_id":"123","nickname":"主演","sub_title":"饰 角色"},
                    {"is_label":false,"celebrity_id":"123","nickname":"重复"},
                    {"is_label":true,"celebrity_id":"124","nickname":"标签"}
                 ]}}}};</script>"#;
        let cast = parse_cast(html, "702").unwrap();
        assert_eq!(cast.len(), 1);
        assert_eq!(cast[0].name, "主演");
        assert_eq!(cast[0].role, "饰 角色");
        assert!(parse_cast(html, "703").is_none());
    }

    #[test]
    fn public_chart_binds_episodes_to_the_current_title_and_paginated_route() {
        let html = r#"<script type="text/javascript">_ROUTER_DATA = {"loaderData":{
            "rank_hot-real-drama/page":{"content":{"isSuccess":true,
                "pagination":{"pageNum":2,"totalPages":5}, "rankList":[
                {"seriesId":"701","title":"第二部","href":"/detail?series_id=701","rank":22,
                 "episodeCount":20,"openEpisodeCount":1,"reservationOnly":true,
                 "playHref":"/player/701","episodeVids":["v1_firstkey"]},
                {"seriesId":"702","title":"第一部","href":"/detail?series_id=702","rank":21,
                 "tags":["家庭","家庭"],"episodeCount":88,"openEpisodeCount":2,"reservationOnly":false,
                 "playHref":"/player/702","episodeVids":["v1_firstkey","v1_secondkey","v1_thirdkey"]},
                {"seriesId":"703","title":"其他作品","href":"/detail?series_id=999","rank":23}
            ]}}}};</script>"#;
        let (titles, pages) = parse_page(html, false, 2).unwrap();
        assert_eq!(pages, 5);
        assert_eq!(titles.len(), 2);
        assert_eq!(titles[0].id, "702");
        assert_eq!(titles[0].tags, ["家庭"]);
        assert_eq!(titles[0].guest_keys, ["v1_firstkey", "v1_secondkey"]);
        assert!(titles[1].guest_keys.is_empty());
        assert!(parse_page(html, true, 2).is_none());
        assert!(parse_page(html, false, 1).is_none());
    }

    #[test]
    fn public_charts_keep_every_explicitly_open_episode() {
        let keys =
            nextjson::to_string(&(1..=42).map(|id| id.to_string()).collect::<Vec<_>>()).unwrap();
        let html = format!(
            r#"<script>_ROUTER_DATA = {{"loaderData":{{"rank_hot-real-drama/page":{{"content":{{
            "isSuccess":true,"pagination":{{"pageNum":1,"totalPages":1}},"rankList":[{{
                "seriesId":"702","href":"/detail?series_id=702","playHref":"/player/702","title":"剧目",
                "episodeCount":42,"openEpisodeCount":41,"reservationOnly":false,"episodeVids":{keys}
            }}]}}}}}}}}; window.ready = true;</script>"#
        );
        let (titles, _) = parse_page(&html, false, 1).unwrap();
        let json = nextjson::to_string(&PublicCharts { updated: 1, titles }).unwrap();
        let decoded = decode_public_charts(json).unwrap();
        assert_eq!(decoded.titles[0].guest_keys.len(), 41);
        assert_eq!(decoded.titles[0].guest_keys.last().unwrap(), "41");
    }
}
