import json
import os
import stat
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "helpers"))
import cine_helper as ch


class CineHelperTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self._old_cfg = os.environ.get("CINE_LENS_CONFIG_DIR")
        self._old_cache = os.environ.get("CINE_LENS_CACHE_DIR")
        os.environ["CINE_LENS_CONFIG_DIR"] = os.path.join(self.tmp.name, "cfg")
        os.environ["CINE_LENS_CACHE_DIR"] = os.path.join(self.tmp.name, "cache")

    def tearDown(self) -> None:
        if self._old_cfg is None:
            os.environ.pop("CINE_LENS_CONFIG_DIR", None)
        else:
            os.environ["CINE_LENS_CONFIG_DIR"] = self._old_cfg
        if self._old_cache is None:
            os.environ.pop("CINE_LENS_CACHE_DIR", None)
        else:
            os.environ["CINE_LENS_CACHE_DIR"] = self._old_cache
        self.tmp.cleanup()

    def test_validators_and_origin_enforcement(self) -> None:
        self.assertEqual(ch.validate_imdb_id("tt15239678"), "tt15239678")
        for bad in ("", "nm0000138", "tt123", "tt1375666\" }", "../etc/passwd"):
            with self.assertRaises(ch.HelperError):
                ch.validate_imdb_id(bad)

        self.assertEqual(ch.validate_rt_slug("/m/dune_part_two"), "m/dune_part_two")
        self.assertEqual(ch.validate_rt_slug("tv/severance"), "tv/severance")
        self.assertEqual(ch.validate_rt_slug("https://evil.example/m/foo"), "")

        with self.assertRaises(ch.HelperError):
            ch._fetch_https_json("http://v3-cinemeta.strem.io/meta/movie/tt1375666.json", ch.CINEMETA_HOST)
        with self.assertRaises(ch.HelperError):
            ch._fetch_https_json("https://evil.example/meta/movie/tt1375666.json", ch.CINEMETA_HOST)

    def test_config_and_history_permissions(self) -> None:
        res = ch.save_config("test-mdblist-key-12345")
        self.assertTrue(res["ok"])
        self.assertTrue(res["hasMdblistKey"])
        self.assertNotIn("test-mdblist-key-12345", json.dumps(res))
        self.assertEqual(stat.S_IMODE(os.stat(ch._config_path()).st_mode), 0o600)

        hist = ch.record_history({
            "imdbId": "tt1375666",
            "title": "Inception",
            "year": "2010",
            "type": "movie",
            "runtimeMin": 148,
            "imdbRating": "8.8",
            "rtCritics": 87,
        })
        self.assertEqual(len(hist), 1)
        self.assertEqual(hist[0]["imdbId"], "tt1375666")
        self.assertEqual(stat.S_IMODE(os.stat(ch._history_path()).st_mode), 0o600)

    def test_parsers(self) -> None:
        suggestions = ch.parse_imdb_suggestions({
            "d": [
                {"id": "tt1375666", "l": "Inception", "qid": "movie", "q": "feature", "y": 2010, "s": "Leonardo DiCaprio"},
                {"id": "nm0000138", "l": "Leonardo DiCaprio", "s": "Actor"},
                {"id": "tt11280740", "l": "Severance", "qid": "tvSeries", "q": "TV series", "y": 2022, "s": "Adam Scott"},
            ]
        })
        self.assertEqual([s["imdbId"] for s in suggestions], ["tt1375666", "tt11280740"])
        self.assertEqual(suggestions[0]["type"], "movie")
        self.assertEqual(suggestions[1]["type"], "series")

        wd = ch.parse_wikidata_ratings({
            "results": {
                "bindings": [
                    {"rtSlug": {"value": "m/inception"}, "score": {"value": "87%"}, "method": {"value": "http://www.wikidata.org/entity/Q108403393"}},
                    {"score": {"value": "74/100"}, "method": {"value": "http://www.wikidata.org/entity/Q106515043"}},
                ]
            }
        })
        self.assertEqual(wd["rtCritics"], 87)
        self.assertEqual(wd["metascore"], 74)
        self.assertEqual(wd["rtSlug"], "m/inception")

        mb = ch.parse_mdblist_payload({
            "title": "Severance",
            "year": 2022,
            "runtime": 49,
            "ratings": [
                {"source": "imdb", "value": 8.7, "votes": 310000},
                {"source": "tomatoes", "value": 97, "url": "/tv/severance"},
                {"source": "tomatoesaudience", "value": 89},
                {"source": "metacritic", "value": 83},
            ],
        })
        self.assertEqual(mb["imdbRating"], "8.7")
        self.assertEqual(mb["rtCritics"], 97)
        self.assertEqual(mb["rtAudience"], 89)
        self.assertEqual(mb["metascore"], 83)
        self.assertEqual(mb["rtSlug"], "tv/severance")

    def test_justwatch_where_to_watch_parsing(self) -> None:
        self.assertEqual(ch.validate_country("fr"), "FR")
        self.assertEqual(ch.validate_country("bad-country"), "US")
        self.assertEqual(ch.validate_jw_path("/us/movie/dune-part-two-2023"), "/us/movie/dune-part-two-2023")
        self.assertEqual(ch.validate_jw_path("https://evil.example/x"), "")

        jw = ch.parse_justwatch_offers(
            {
                "data": {
                    "popularTitles": {
                        "edges": [
                            {
                                "node": {
                                    "content": {
                                        "title": "Dune: Part Two",
                                        "externalIds": {"imdbId": "tt15239678"},
                                        "fullPath": "/us/movie/dune-part-two-2023",
                                        "scoring": {"imdbVotes": 822346},
                                    },
                                    "offers": [
                                        # Channel add-on listed before native app -> native app must win
                                        {
                                            "monetizationType": "FLATRATE",
                                            "standardWebURL": "https://watch.amazon.com/detail?gti=chan",
                                            "package": {"clearName": "HBO Max Amazon Channel", "shortName": "aho"},
                                        },
                                        {
                                            "monetizationType": "FLATRATE",
                                            "standardWebURL": "https://play.hbomax.com/show/abc",
                                            "package": {"clearName": "HBO Max", "shortName": "mxx"},
                                        },
                                        # Affiliate tracker host -> must fall back safely to official site/JustWatch
                                        {
                                            "monetizationType": "FLATRATE",
                                            "standardWebURL": "https://crunchyroll.pxf.io/click?id=123",
                                            "package": {"clearName": "Crunchyroll", "shortName": "cru"},
                                        },
                                        # Physical DVD must be excluded
                                        {
                                            "monetizationType": "BUY",
                                            "retailPrice": "$14.99",
                                            "standardWebURL": "https://www.amazon.com/dp/B001",
                                            "package": {"clearName": "Amazon DVD / Blu-ray", "shortName": "adb"},
                                        },
                                        # Rent preferred over Buy for same brand
                                        {
                                            "monetizationType": "BUY",
                                            "retailPrice": "$14.99",
                                            "standardWebURL": "https://tv.apple.com/us/movie/buy",
                                            "package": {"clearName": "Apple TV Store", "shortName": "itu"},
                                        },
                                        {
                                            "monetizationType": "RENT",
                                            "retailPrice": "$5.99",
                                            "standardWebURL": "https://tv.apple.com/us/movie/rent",
                                            "package": {"clearName": "Apple TV Store", "shortName": "itu"},
                                        },
                                    ],
                                }
                            }
                        ]
                    }
                }
            },
            "tt15239678",
            "Dune: Part Two",
        )
        self.assertEqual(jw["imdbVotes"], 822346)
        self.assertEqual(jw["justwatchUrl"], "https://www.justwatch.com/us/movie/dune-part-two-2023")
        self.assertEqual([x["brand"] for x in jw["watchStream"]], ["max", "crunchyroll"])
        self.assertEqual(jw["watchStream"][0]["url"], "https://play.hbomax.com/show/abc")
        self.assertTrue(jw["watchStream"][1]["url"].startswith("https://www.crunchyroll.com/search?q="))
        self.assertEqual(len(jw["watchRentBuy"]), 1)
        self.assertEqual(jw["watchRentBuy"][0]["kind"], "rent")
        self.assertEqual(jw["watchRentBuy"][0]["price"], "$5.99")

    def test_streaming_clipboard_paste_bounds(self) -> None:
        # Normal bounded clipboard string succeeds
        ok_res = ch.read_clipboard_bounded([sys.executable, "-c", "import sys; sys.stdout.write('my-mdblist-key-123')"])
        self.assertEqual(ok_res, {"ok": True, "text": "my-mdblist-key-123"})

        # Oversized multi-megabyte stream aborts immediately without buffering
        big_res = ch.read_clipboard_bounded(
            [sys.executable, "-c", "import sys; sys.stdout.buffer.write(b'A' * (4 * 1024 * 1024))"],
            timeout_sec=2.0,
        )
        self.assertFalse(big_res["ok"])
        self.assertIn("too long", big_res["error"].lower())


if __name__ == "__main__":
    unittest.main()
