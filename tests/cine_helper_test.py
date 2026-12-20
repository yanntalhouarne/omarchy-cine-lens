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


if __name__ == "__main__":
    unittest.main()
