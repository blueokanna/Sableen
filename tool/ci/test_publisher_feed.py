from contextlib import nullcontext
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from publisher_feed import check_inventory, parse_feed
from check_streams import check
from refresh_catalogs import (
    HONGGUO,
    Publication,
    episode_sources,
    hongguo_title,
    public_season,
    published_series,
    refresh_title_from_feed,
)


class PublisherFeedTests(unittest.TestCase):
    def setUp(self):
        self.url = "https://media.example.org/second.mp4"
        self.digest = "a" * 64
        self.record = {
            "seriesId": "11",
            "episodeId": "22",
            "episodeNumber": 2,
            "durationMs": 171000,
            "files": [{"url": self.url, "sha256": self.digest}],
        }
        self.series = {
            "name": "Test series",
            "numberOfEpisodes": 2,
            "episode": [],
            "published_ids": ["21", "22"],
        }

    def feed(self, *records):
        return parse_feed(json.dumps({"version": 1, "episodes": records}))

    def test_accepts_public_query_urls_and_rejects_duplicate_episodes_or_credentials(
        self,
    ):
        with self.assertRaises(ValueError):
            self.feed(self.record, self.record)
        versioned = self.url + "?edition=2"
        delivery = self.feed(
            dict(self.record, files=[{"url": versioned, "sha256": self.digest}])
        )
        self.assertIn(versioned, delivery["11"]["22"].hashes)
        for url in [
            "http://media.example.org/2.mp4",
            "https://user@media.example.org/2.mp4",
            "https://media.example.org:0/2.mp4",
            "https://media.example.org:invalid/2.mp4",
            "https://127.1/2.mp4",
            "https://[::ffff:127.0.0.1]/2.mp4",
            "https://metadata.internal/2.mp4",
            "https://169.254.169.254/2.mp4",
        ]:
            with self.subTest(url=url), self.assertRaises(ValueError):
                self.feed(
                    dict(self.record, files=[{"url": url, "sha256": self.digest}])
                )

    def test_feed_rejects_ambiguous_records_before_downloads(self):
        with self.assertRaisesRegex(ValueError, "Duplicate JSON field"):
            parse_feed('{"version": 1, "version": 1, "episodes": []}')
        with self.assertRaisesRegex(ValueError, "Duplicate episode number"):
            self.feed(self.record, dict(self.record, episodeId="29"))
        with self.assertRaisesRegex(ValueError, "Invalid publisher media record"):
            self.feed(dict(self.record, files=[{"url": self.url, "sha256": None}]))

    def test_feed_preflight_compares_inventory_ids_and_order(self):
        inventory = [{"seriesId": "11", "episodeIds": ["21", "22"]}]
        first = dict(self.record, episodeId="21", episodeNumber=1)
        self.assertEqual(check_inventory(self.feed(self.record, first), inventory), 2)
        added = dict(self.record, episodeId="23", episodeNumber=3)
        self.assertEqual(
            check_inventory(self.feed(first, self.record, added), inventory), 3
        )
        with self.assertRaisesRegex(
            ValueError, "episode numbers must cover 1 through 3"
        ):
            check_inventory(
                self.feed(first, self.record, dict(added, episodeNumber=4)), inventory
            )
        with self.assertRaisesRegex(
            ValueError, "1 missing, 1 outside the catalog, 1 out of order"
        ):
            check_inventory(
                self.feed(
                    dict(first, episodeId="29"), dict(self.record, episodeNumber=3)
                ),
                inventory,
            )
        with self.assertRaisesRegex(ValueError, "1 series outside the catalog"):
            check_inventory(
                self.feed(self.record, first, dict(first, seriesId="12")), inventory
            )

    def test_listing_and_publisher_must_agree(self):
        delivery = self.feed(self.record)["11"]["22"]
        with self.assertRaises(ValueError):
            episode_sources(("22", 2, {"duration": "PT10S"}), "22", 2, delivery)
        with self.assertRaises(ValueError):
            episode_sources(None, "22", 1, delivery)

    def test_incomplete_public_listing_requires_complete_consistent_feed(self):
        detail = HONGGUO + "/detail?series_id=11"
        node = {"@type": "TVSeason", "url": detail, "numberOfEpisodes": 2}
        first = dict(self.record, episodeId="21", episodeNumber=1)
        for ids in [["opaque-public-id"], ["21"]]:
            metadata = {
                "loaderData": {
                    "detail_page": {
                        "seriesDetail": {"series_id": "11", "vid_list": ids}
                    }
                }
            }
            doc = Publication(
                f'<script type="application/ld+json">{json.dumps(node)}</script>'
                f"<script>_ROUTER_DATA = {json.dumps(metadata)};</script>"
                '<a href="/player/11"></a><a href="/player/11/opaque-public-id"></a>'
            )
            with (
                self.subTest(ids=ids),
                patch("refresh_catalogs.publication", return_value=doc),
            ):
                with self.assertRaisesRegex(
                    ValueError, "a complete publisher feed is required"
                ):
                    published_series(detail, self.feed(self.record))
                with self.assertRaisesRegex(
                    ValueError, "a complete publisher feed is required"
                ):
                    published_series(
                        detail, self.feed(first, dict(self.record, episodeNumber=3))
                    )
                series = published_series(detail, self.feed(self.record, first))
                self.assertEqual(series["published_ids"], ["21", "22"])
                self.assertEqual(series["episode"], [])
                if ids == ["21"]:
                    with self.assertRaisesRegex(
                        ValueError, "disagrees with visible episode IDs"
                    ):
                        published_series(
                            detail, self.feed(self.record, dict(first, episodeId="29"))
                        )

    def import_episode(self, duration=171000, digest=None):
        with (
            patch("refresh_catalogs.published_series", return_value=self.series),
            patch("refresh_catalogs.media_snapshot"),
            patch("refresh_catalogs.decode_end") as decode,
            patch(
                "refresh_catalogs.fingerprint",
                return_value={"sha256": digest or self.digest, "bytes": 1000},
            ),
            patch(
                "refresh_catalogs.video_track",
                return_value=(duration, 1280, 720, "avc1"),
            ),
        ):
            show = hongguo_title(
                {"url": HONGGUO + "/detail?series_id=11"}, self.feed(self.record)
            )
            decode.assert_called_once()
            return show

    def test_delivery_for_unlinked_episode_uses_published_order(self):
        show = self.import_episode()
        self.assertEqual(show["published_ids"], ["21", "22"])
        (episode,) = show["episodes"]
        self.assertEqual(
            (episode["id"], episode["title"], episode["url"]), ("22", "第2集", self.url)
        )
        self.assertEqual(episode["durationMs"], episode["listedMs"])
        self.assertNotIn("page", episode)
        self.series["published_ids"].reverse()
        with self.assertRaises(ValueError):
            self.import_episode()

    def test_preview_or_wrong_bytes_cannot_replace_full_episode(self):
        with self.assertRaises(ValueError):
            self.import_episode(duration=10000)
        with self.assertRaises(ValueError):
            self.import_episode(digest="b" * 64)

    def test_import_one_title_preserves_other_titles_and_rejects_duplicate_media(self):
        first_url = "https://media.example.org/first.mp4"
        first_hash = "b" * 64
        first = dict(
            self.record,
            episodeId="21",
            episodeNumber=1,
            files=[{"url": first_url, "sha256": first_hash}],
        )
        target = {
            "id": "11",
            "title": "Original",
            "tags": ["Story"],
            "season_number": 3,
            "series_group": "9",
            "episode_count": 2,
            "published_ids": ["21", "22"],
            "episodes": [],
        }
        other_episode = {"id": "31", "sha256": "c" * 64}
        other = {
            "id": "12",
            "title": "Other",
            "published_ids": ["31"],
            "episodes": [other_episode],
        }
        with TemporaryDirectory() as work:
            root = Path(work) / "catalogs"
            root.mkdir()
            live, comic = root / "hongguo.json", root / "comic.json"
            for path, titles in [(live, [target]), (comic, [other])]:
                path.write_text(
                    json.dumps({"version": 1, "dramas": titles}), encoding="utf8"
                )
            original_live, original_comic = live.read_bytes(), comic.read_bytes()
            with (
                patch("refresh_catalogs.ROOT", root),
                patch("refresh_catalogs.published_series", return_value=self.series),
                patch("refresh_catalogs.media_snapshot", side_effect=nullcontext),
                patch("refresh_catalogs.decode_end"),
                patch(
                    "refresh_catalogs.video_track",
                    return_value=(171000, 1920, 1080, "avc1"),
                ),
                patch(
                    "refresh_catalogs.fingerprint",
                    side_effect=lambda url: {
                        "sha256": first_hash if url == first_url else self.digest,
                        "bytes": 1000,
                    },
                ),
            ):
                with self.assertRaisesRegex(ValueError, "1 missing"):
                    refresh_title_from_feed("11", self.feed(first))
                duplicate = dict(first, files=self.record["files"])
                with self.assertRaisesRegex(ValueError, "share media"):
                    refresh_title_from_feed("11", self.feed(duplicate, self.record))
                self.assertEqual(live.read_bytes(), original_live)
                refresh_title_from_feed("11", self.feed(first, self.record))
            (imported,) = json.loads(live.read_bytes())["dramas"]
            episodes = imported.pop("episodes")
            self.assertEqual(
                imported,
                {key: value for key, value in target.items() if key != "episodes"},
            )
            self.assertEqual(
                [episode["sha256"] for episode in episodes], [first_hash, self.digest]
            )
            self.assertEqual(comic.read_bytes(), original_comic)

    def test_episode_page_duration_is_checked_even_without_a_media_link(self):
        (episode,) = self.import_episode()["episodes"]
        page = f"{HONGGUO}/player/11/22"
        episode["page"] = page
        graph = [
            {
                "@type": "TVEpisode",
                "@id": page + "#episode",
                "url": page,
                "episodeNumber": 2,
                "partOfSeason": {"@id": HONGGUO + "/detail?series_id=11#season"},
                "video": {"@id": page + "#video"},
            },
            {
                "@type": "VideoObject",
                "@id": page + "#video",
                "url": page,
                "duration": "PT3M",
                "about": {"@id": page + "#episode"},
            },
        ]
        doc = Publication(
            f'<script type="application/ld+json">{json.dumps(graph)}</script>'
        )
        self.series["episode"] = [graph[0]]
        feed = self.feed(self.record)
        with (
            patch("refresh_catalogs.published_series", return_value=self.series),
            patch("refresh_catalogs.publication", return_value=doc),
            self.assertRaisesRegex(ValueError, "disagrees with the episode listing"),
        ):
            hongguo_title({"url": HONGGUO + "/detail?series_id=11"}, feed)
        with (
            patch("check_streams.publication", return_value=doc),
            self.assertRaisesRegex(ValueError, "disagrees with the episode listing"),
        ):
            check(("11", episode), feed, {"11": {"22": graph[0]}})

    def test_public_alias_checks_episode_number_and_duration_without_changing_catalog_id(
        self,
    ):
        alias = "v1_secondEpisode"
        page = f"{HONGGUO}/player/11/{alias}"
        duration = "PT2M51S"
        video_url = f"{HONGGUO}/video/public/{alias}/360p.mp4"
        self.series["episode"] = [{"url": page, "episodeNumber": 2, "publicId": alias}]
        resolved = (alias, 2, {"duration": duration, "contentUrl": video_url})
        with (
            patch("refresh_catalogs.publication") as importer_lookup,
            patch("refresh_catalogs.published_video", return_value=resolved),
        ):
            (episode,) = self.import_episode()["episodes"]
            importer_lookup.assert_called_once_with(page)
        self.assertEqual((episode["id"], episode["url"]), ("22", self.url))
        self.assertNotIn("page", episode)
        feed = self.feed(self.record)
        with (
            patch("check_streams.publication") as page_lookup,
            patch("check_streams.published_video", return_value=resolved),
            patch("check_streams.media_snapshot") as snapshot,
            patch("check_streams.check_file", return_value=(171000, 1280, 720, "avc1")),
            patch(
                "check_streams.fingerprint",
                return_value={"bytes": 1000, "sha256": self.digest},
            ),
        ):
            source = {"url": page, "episodeNumber": 2, "publicId": alias}
            result = check(("11", episode), feed, {"11": {"22": source}})
            self.assertEqual(
                (result["episode_id"], result["episode_number"]), ("22", 2)
            )
            page_lookup.assert_called_once_with(page)
            snapshot.assert_called_once_with(self.url)
            with self.assertRaisesRegex(
                ValueError, "Published episode identity changed"
            ):
                episode_sources(
                    (alias, 3, {"duration": duration}),
                    "22",
                    2,
                    feed["11"]["22"],
                    public_id=alias,
                )
            with self.assertRaisesRegex(
                ValueError, "disagrees with the episode listing"
            ):
                episode_sources(
                    (alias, 2, {"duration": "PT10S"}),
                    "22",
                    2,
                    feed["11"]["22"],
                    public_id=alias,
                )

    def test_public_season_uses_ordinal_evidence_for_aliases_and_rejects_swaps(self):
        detail = f"{HONGGUO}/detail?series_id=11"
        alias1, alias2 = "v1_firstEpisode", "v1_secondEpisode"
        base = f"{HONGGUO}/player/11"
        node = {
            "@type": "TVSeason",
            "url": detail,
            "numberOfEpisodes": 2,
            "episode": [
                {"url": base, "@id": base + "#episode", "episodeNumber": 1},
                {
                    "url": f"{base}/{alias2}",
                    "@id": f"{base}/{alias2}#episode",
                    "episodeNumber": 2,
                },
            ],
        }

        def document(*ids):
            metadata = {
                "loaderData": {
                    "detail_page": {
                        "seriesDetail": {"series_id": "11", "vid_list": ids}
                    }
                }
            }
            return Publication(
                f'<script type="application/ld+json">{json.dumps(node)}</script>'
                f"<script>_ROUTER_DATA = {json.dumps(metadata)};</script>"
            )

        first = dict(self.record, episodeId="21", episodeNumber=1)
        with patch(
            "refresh_catalogs.publication", return_value=document(alias1, alias2)
        ):
            listing = public_season(detail)
            self.assertEqual(
                [e["publicId"] for e in listing["episode"]], [alias1, alias2]
            )
            self.assertEqual(listing["numeric_ids"], {})
            with self.assertRaisesRegex(
                ValueError, "a complete publisher feed is required"
            ):
                published_series(detail)
            series = published_series(detail, self.feed(self.record, first))
            self.assertEqual(series["published_ids"], ["21", "22"])
        with (
            patch(
                "refresh_catalogs.publication", return_value=document(alias2, alias1)
            ),
            self.assertRaisesRegex(
                ValueError, "Conflicting public episode identifiers"
            ),
        ):
            public_season(detail)

    def test_release_check_independently_checks_the_delivery(self):
        (episode,) = self.import_episode()["episodes"]
        feed = self.feed(self.record)
        evidence = {"bytes": episode["bytes"], "sha256": self.digest}
        with (
            patch("check_streams.media_snapshot"),
            patch("check_streams.check_file", return_value=(171000, 1280, 720, "avc1")),
            patch("check_streams.fingerprint", return_value=evidence),
            patch("check_streams.publication") as lookup,
        ):
            result = check(("11", episode), feed, {"11": {}})
            self.assertTrue(result["full"])
            self.assertFalse(result["full_hd"])
            lookup.assert_not_called()
            changed = self.feed(
                dict(self.record, files=[{"url": self.url, "sha256": "b" * 64}])
            )
            with self.assertRaises(ValueError):
                check(("11", episode), changed, {"11": {}})
