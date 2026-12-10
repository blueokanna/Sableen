use crate::api::library::*;

fn watch() -> Progress {
    Progress {
        drama: "seen".into(),
        episode: "ep1".into(),
        position_ms: 900,
        duration_ms: 1000,
        watched_ms: 120,
        updated: 1_700_000_000,
        completed: false,
    }
}

#[test]
fn history_roundtrip_and_invalid_frames() {
    let p = watch();
    let frame = pack_history(vec![p.clone()]).unwrap();
    let previous = rustbinary::options()
        .with_compact_format()
        .serialize(&vec![p.clone()])
        .unwrap();
    assert_eq!(&frame[..4], b"SW01");
    assert_eq!(&frame[4..], previous.as_slice());
    assert_eq!(unpack_history(frame.clone()).unwrap(), vec![p.clone()]);
    for n in 0..frame.len() {
        assert!(unpack_history(frame[..n].to_vec()).is_err());
    }
    let mut extended = frame;
    extended.push(0);
    assert!(unpack_history(extended).is_err());
    assert!(pack_history(vec![p.clone(), p]).is_err());
}

#[test]
fn eligibility_ties_and_genre_affinity() {
    let catalog = || {
        [
            ("seen", "A"),
            ("other", "B"),
            ("match1", "A"),
            ("match2", "A"),
        ]
        .into_iter()
        .map(|(id, tag)| Candidate {
            id: id.into(),
            tags: vec![tag.into()],
        })
        .collect()
    };
    assert_eq!(
        recommendations(catalog(), vec![], 0),
        ["seen", "other", "match1", "match2"]
    );
    assert_eq!(
        recommendations(catalog(), vec![watch()], 1_700_000_000),
        ["match1", "match2", "other"]
    );
}

#[test]
fn discovery_shuffles_popular_titles_and_ranks_matches_before_unrelated_hits() {
    let catalog = || {
        [
            ("seen", "爱情"),
            ("popular-a", "喜剧"),
            ("related", "爱情"),
            ("popular-b", "悬疑"),
        ]
        .into_iter()
        .map(|(id, tag)| Candidate {
            id: id.into(),
            tags: vec![tag.into()],
        })
        .collect()
    };
    let popular = || vec!["popular-a".into(), "popular-b".into()];
    let orders = (1..40)
        .map(|seed| {
            let results = discover_titles(catalog(), vec![], 0, popular(), seed);
            assert!(results[0].starts_with("popular-"));
            assert_eq!(results.len(), 4);
            results
        })
        .collect::<std::collections::HashSet<_>>();
    assert!(orders.len() > 1);
    let results = discover_titles(catalog(), vec![watch()], 1_700_000_000, popular(), 12);
    assert_eq!(results[0], "related");
    assert!(!results.iter().any(|id| id == "seen"));
}

#[test]
fn catalog_rejects_ambiguous_ids_and_non_https() {
    let drama = r#"{"id":"s","title":"剧","tags":["A"],"episodes":[{"id":"e","title":"一","url":"https://cdn.example.org/v.mp4"}]}"#;
    let input = |rows: &str| format!(r#"{{"version":1,"dramas":[{rows}]}}"#).into_bytes();
    assert_eq!(parse_catalog(input(drama)).unwrap().len(), 1);
    let linked =
        |page: &str| input(&drama.replace("\"url\":", &format!("\"page\":\"{page}\",\"url\":")));
    let page = "https://hongguoduanju.com/player/s/e";
    assert_eq!(
        parse_catalog(linked(page)).unwrap()[0].episodes[0]
            .page
            .as_deref(),
        Some(page)
    );
    assert!(parse_catalog(linked("https://hongguoduanju.com/player/s/other")).is_err());
    assert!(parse_catalog(input(&format!("{drama},{drama}"))).is_err());
    let measured =
        |ms: u32| input(&drama.replace("\"url\":", &format!("\"durationMs\":{ms},\"url\":")));
    assert!(parse_catalog(measured(50)).is_ok());
    assert!(parse_catalog(measured(0)).is_err());
    let oversized = drama.replace("\"episodes\":", "\"episode_count\":2001,\"episodes\":");
    assert!(parse_catalog(input(&oversized)).is_err());
    for url in [
        "file:///etc/test",
        "https://x@example.org/v",
        "https://invalid_host/v",
        "https://example.org:0/v",
        "https://good.org\\@bad.org/v",
        "https://127.0.0.1/v",
        "https://0x7f000001/v",
        "https://127.1/v",
        "https://[::ffff:127.0.0.1]/v",
        "https://metadata.internal/v",
        "https://[cdn.example.org]/v",
    ] {
        assert!(!valid_address(url));
    }
    assert!(valid_address(
        "https://CDN.example.org:8443/v.mp4?edition=2"
    ));
}

#[test]
fn catalog_rejects_ambiguous_season_numbers() {
    let drama = r#"{"id":"1","title":"剧","tags":["A"],"series_group":"9","season_number":1,"episodes":[{"id":"e","title":"一","url":"https://cdn.example.org/v.mp4"}]}"#;
    let input = |rows: &str| format!(r#"{{"version":1,"dramas":[{rows}]}}"#).into_bytes();
    let other = drama.replace(r#""id":"1""#, r#""id":"2""#);
    assert_eq!(
        parse_catalog(input(drama)).unwrap()[0].season_number,
        Some(1)
    );
    assert!(parse_catalog(input(&format!("{drama},{other}"))).is_err());
    assert!(parse_catalog(input(&drama.replace(r#""season_number":1,"#, ""))).is_err());
}

#[test]
fn catalog_preserves_every_distinct_verified_resolution() {
    let encodings: Vec<_> = (1..=17)
        .map(|i| format!(r#"{{"width":{},"height":{},"url":"https://cdn.example.org/{i}.mp4","bytes":123,"sha256":"{i:064x}"}}"#, i * 32, i * 18))
        .collect();
    let files = encodings.join(",");
    let json = format!(
        r#"{{"version":1,"dramas":[{{"id":"s","title":"S","tags":["A"],"episodes":[{{"id":"e","title":"E","url":"https://cdn.example.org/1.mp4","bytes":123,"sha256":"{:064x}","encodings":[{files}]}}]}}]}}"#,
        1
    );
    let catalog = parse_catalog(json.clone().into_bytes()).unwrap();
    assert_eq!(catalog[0].episodes[0].encodings.as_ref().unwrap().len(), 17);
    let licensed = json.replace(
        r#""url":"https://cdn.example.org/1.mp4""#,
        r#""url":"https://cdn.example.org/1.mp4","clearKeyUrl":"https://keys.example.org/license""#,
    );
    let episode = &parse_catalog(licensed.as_bytes().into()).unwrap()[0].episodes[0];
    assert_eq!(
        episode.clear_key_url.as_deref(),
        Some("https://keys.example.org/license")
    );
    assert!(
        parse_catalog(
            licensed
                .replace("https://keys.", "http://keys.")
                .into_bytes()
        )
        .is_err()
    );
    assert!(parse_catalog(json.replace("\"width\":32,", "\"width\":0,").into_bytes()).is_err());
}

#[test]
fn empty_media_keeps_only_a_nonempty_published_inventory() {
    let catalog = r#"{"version":1,"dramas":[{"id":"s","title":"S","tags":["A"],"episode_count":2,"published_ids":["1","2"],"episodes":[]}]}"#;
    let season = parse_catalog(catalog.into()).unwrap().remove(0);
    assert!(season.episodes.is_empty());
    assert_eq!(season.published_ids.unwrap(), ["1", "2"]);
    for invalid in [
        catalog.replace(r#""published_ids":["1","2"],"#, ""),
        catalog.replace(r#"2,"published_ids":["1","2"]"#, r#"0,"published_ids":[]"#),
    ] {
        assert!(parse_catalog(invalid.into()).is_err());
    }
}

#[test]
fn full_episodes_in_a_season_need_distinct_media() {
    let file = format!(
        r#""title":"E","url":"https://cdn.example.org/e.mp4","durationMs":80000,"listedMs":80000,"bytes":200,"sha256":"{:064x}""#,
        1
    );
    let json = format!(
        r#"{{"version":1,"dramas":[{{"id":"s","title":"S","tags":["A"],"episodes":[{{"id":"1",{file}}},{{"id":"2",{file}}}]}}]}}"#
    );
    assert_eq!(
        parse_catalog(json.into_bytes()).unwrap_err(),
        "same full media for different episodes"
    );
}

#[test]
fn ranking_uses_watched_time_and_half_life() {
    let old = Progress {
        watched_ms: 1000,
        ..watch()
    };
    let now = old.updated + 21 * 86400;
    let recent = Progress {
        drama: "recent".into(),
        updated: now,
        watched_ms: 600,
        position_ms: 0,
        ..watch()
    };
    let candidates = [
        ("seen", "a"),
        ("recent", "b"),
        ("older-genre", "a"),
        ("newer-genre", "b"),
    ]
    .into_iter()
    .map(|(id, tag)| Candidate {
        id: id.into(),
        tags: vec![tag.into()],
    })
    .collect();
    assert_eq!(
        recommendations(candidates, vec![old, recent], now),
        ["newer-genre", "older-genre"]
    );
}

#[test]
fn short_previews_supply_less_evidence_than_sustained_viewing() {
    let preview = Progress {
        drama: "preview".into(),
        watched_ms: 10_000,
        duration_ms: 10_000,
        ..watch()
    };
    let episode = Progress {
        drama: "episode".into(),
        watched_ms: 120_000,
        duration_ms: 240_000,
        ..watch()
    };
    let now = episode.updated;
    let candidates = [
        ("preview", "A"),
        ("episode", "B"),
        ("more-A", "A"),
        ("more-B", "B"),
    ]
    .into_iter()
    .map(|(id, genre)| Candidate {
        id: id.into(),
        tags: vec![genre.into()],
    })
    .collect();
    assert_eq!(
        recommendations(candidates, vec![preview, episode], now),
        ["more-B", "more-A"]
    );
}

#[test]
fn bundled_catalogs_have_unique_ids_and_valid_media() {
    let mut ids = std::collections::HashSet::new();
    for data in [
        include_bytes!("../../assets/catalogs/hongguo.json").as_slice(),
        include_bytes!("../../assets/catalogs/comic.json").as_slice(),
    ] {
        let titles = parse_catalog(data.to_vec()).unwrap();
        assert!(!titles.is_empty());
        for drama in titles {
            assert!(
                drama
                    .episode_count
                    .is_some_and(|total| total >= drama.episodes.len() as u32)
            );
            let series_page = format!("https://hongguoduanju.com/player/{}", drama.id);
            assert!(ids.insert(drama.id));
            for episode in drama.episodes {
                assert!(valid_address(&episode.url));
                if let Some(page) = episode.page {
                    assert!(page.starts_with(&series_page));
                } else {
                    assert!(
                        episode
                            .duration_ms
                            .zip(episode.listed_ms)
                            .is_some_and(|(measured, listed)| measured.abs_diff(listed) <= 1000)
                    );
                }
                assert!(episode.sha256.is_some() && episode.bytes.is_some());
                assert!(episode.duration_ms.is_some_and(|ms| ms > 0));
                assert!(episode.listed_ms.is_some_and(|ms| ms > 0));
            }
        }
    }
}

#[test]
fn repeated_progress_and_seek_only_events_do_not_inflate_affinity() {
    let catalog = || {
        [
            ("a", "喜剧"),
            ("b", "家庭"),
            ("next-a", "喜剧"),
            ("next-b", "家庭"),
        ]
        .into_iter()
        .map(|(id, tag)| Candidate {
            id: id.into(),
            tags: vec![tag.into(), tag.into()],
        })
        .collect()
    };
    let first = Progress {
        drama: "a".into(),
        duration_ms: 60_000,
        watched_ms: 30_000,
        ..watch()
    };
    let second = Progress {
        drama: "b".into(),
        watched_ms: 50_000,
        ..first.clone()
    };
    let seek = Progress {
        drama: "next-b".into(),
        watched_ms: 0,
        position_ms: 60_000,
        completed: true,
        ..first.clone()
    };
    let mut history = vec![first.clone(); 510];
    history.extend([second, seek]);
    assert_eq!(
        recommendations(catalog(), history, first.updated),
        ["next-b", "next-a"]
    );
    let binge = (0..512)
        .map(|n| Progress {
            episode: n.to_string(),
            ..first.clone()
        })
        .collect();
    assert_eq!(
        recommendations(catalog(), binge, first.updated)[0],
        "next-a"
    );
}

#[test]
fn discovery_combines_evidence_from_independent_titles() {
    let watched = |id: &str, ms| Progress {
        drama: id.into(),
        watched_ms: ms,
        duration_ms: 60_000,
        ..watch()
    };
    let first = watched("family-one", 25_000);
    let second = watched("family-two", 25_000);
    let last = watched("comedy", 40_000);
    let rank = |entries| {
        let candidates = [
            ("family-one", "家庭"),
            ("family-two", "家庭"),
            ("comedy", "喜剧"),
            ("new-family", "家庭"),
            ("new-comedy", "喜剧"),
        ]
        .into_iter()
        .map(|(id, tag)| Candidate {
            id: id.into(),
            tags: vec![tag.into()],
        })
        .collect();
        discover_titles(
            candidates,
            entries,
            watch().updated,
            vec!["new-comedy".into()],
            17,
        )
    };
    assert_eq!(rank(vec![first.clone(), last.clone()])[0], "new-comedy");
    assert_eq!(
        rank(vec![first, second, last]),
        ["new-family", "new-comedy"]
    );
}

#[test]
fn bundled_publisher_editions_parse_as_full_episodes() {
    let files = include_bytes!("../../assets/publishers/flickreels.json");
    let editions = parse_catalog(files.to_vec()).unwrap();
    assert!(!editions.is_empty());
    for edition in editions {
        assert!(!edition.episodes.is_empty());
        for episode in edition.episodes {
            assert!(episode.url.starts_with("https://www.flickreels.net/"));
            assert!(episode.sha256.is_some() && episode.bytes.is_some());
            assert!(
                episode
                    .duration_ms
                    .zip(episode.listed_ms)
                    .is_some_and(|(actual, listed)| actual > 0 && actual.abs_diff(listed) <= 1000)
            );
        }
    }
}
