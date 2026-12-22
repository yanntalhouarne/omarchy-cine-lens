#!/usr/bin/env python3
"""CineLens hardened movie & TV show search, ratings, and Where to Watch helper.

Works out-of-the-box with zero API keys using fixed read-only HTTPS origins:
  - https://v3.sg.media-imdb.com (instant title autocomplete)
  - https://v3-cinemeta.strem.io (IMDb rating, runtime, year, genres, cast, synopsis)
  - https://query.wikidata.org   (CC0 SPARQL Tomatometer, Metascore & RT slug)
  - https://apis.justwatch.com   (Where to Watch streaming/rent/buy offers & direct links)
And optionally enriches both movies and TV shows with Critics + Audience Rotten Tomatoes
scores when the user configures a free MDBList API key (https://api.mdblist.com).
"""

from __future__ import annotations

import argparse
import concurrent.futures
import http.client
import json
import os
import re
import select
import socket
import ssl
import stat
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

IMDB_SUGGEST_HOST = "v3.sg.media-imdb.com"
CINEMETA_HOST = "v3-cinemeta.strem.io"
WIKIDATA_HOST = "query.wikidata.org"
JUSTWATCH_HOST = "apis.justwatch.com"
MDBLIST_HOST = "api.mdblist.com"

USER_AGENT = "CineLens/1.1 (+https://github.com/yanntalhouarne/omarchy-cine-lens)"
MAX_RESPONSE_BYTES = 1024 * 1024
MAX_CONFIG_BYTES = 32 * 1024
MAX_PASTE_BYTES = 256
REQUEST_TIMEOUT_SEC = 7.0
WALL_DEADLINE_SEC = 10.0
DETAIL_CACHE_TTL_SEC = 3600

IMDB_ID_RE = re.compile(r"^tt[0-9]{5,12}$")
RT_SLUG_RE = re.compile(r"^(?:m|tv)/[A-Za-z0-9_.-]{1,120}$")
JW_PATH_RE = re.compile(r"^/[a-z]{2}/[a-z0-9/_-]{2,140}$")
COUNTRY_RE = re.compile(r"^[A-Z]{2}$")
MDBLIST_KEY_RE = re.compile(r"^[A-Za-z0-9_-]{8,96}$")

# Wikidata review score method Q-IDs (pq:P459)
WD_TOMATOMETER = "Q108403393"
WD_METASCORE = "Q106515043"

ALLOWED_WATCH_HOSTS: frozenset[str] = frozenset({
    "www.justwatch.com",
    "justwatch.com",
    "tv.justwatch.com",
    "www.netflix.com",
    "netflix.com",
    "play.hbomax.com",
    "www.hbomax.com",
    "play.max.com",
    "www.max.com",
    "www.disneyplus.com",
    "disneyplus.com",
    "www.hulu.com",
    "hulu.com",
    "tv.apple.com",
    "watch.amazon.com",
    "www.primevideo.com",
    "primevideo.com",
    "www.peacocktv.com",
    "peacocktv.com",
    "www.paramountplus.com",
    "paramountplus.com",
    "tv.youtube.com",
    "www.youtube.com",
    "youtube.com",
    "play.google.com",
    "watch.plex.tv",
    "www.crunchyroll.com",
    "crunchyroll.com",
    "tubitv.com",
    "www.tubitv.com",
    "pluto.tv",
    "www.pluto.tv",
    "www.mgmplus.com",
    "www.starz.com",
    "www.amcplus.com",
    "www.shudder.com",
    "www.britbox.com",
    "www.criterionchannel.com",
    "mubi.com",
    "www.mubi.com",
    "www.kanopy.com",
    "www.hoopladigital.com",
    "athome.fandango.com",
    "www.fandango.com",
    "www.tntdrama.com",
    "www.tbs.com",
    "www.trutv.com",
    "watch.sling.com",
    "www.sling.com",
    "www.fubo.tv",
    "therokuchannel.roku.com",
    "www.bbc.co.uk",
    "www.channel4.com",
    "www.itv.com",
    "www.canalplus.com",
    "www.crave.ca",
    "www.stan.com.au",
    "www.binge.com.au",
    "www.wowtv.de",
    "www.rtlplus.com",
    "www.movistarplus.es",
    "www.filmin.es",
    "www.dr.dk",
    "play.tv2.dk",
    "www.viaplay.dk",
    "www.globoplay.globo.com",
    "globoplay.globo.com",
    "video.unext.jp",
    "www.hulu.jp",
})

PHYSICAL_SKIP_SHORTS: frozenset[str] = frozenset({"adb", "bnb", "grv"})

# (brand_id, stream_label, rent_label, priority_rank)
# Lower priority_rank appears earlier in the Where to Watch bar.
BRAND_RULES: list[tuple[str, str, str, int, tuple[str, ...]]] = [
    ("netflix", "Netflix", "Netflix", 1, ("nfx", "nfa")),
    ("max", "HBO Max", "HBO Max", 2, ("mxx", "max", "hbm", "aho")),
    ("disney", "Disney+", "Disney+", 3, ("dnp", "dny")),
    ("prime", "Prime Video", "Prime Video", 4, ("amp", "pva", "aim", "prv", "amz")),
    ("apple_tv", "Apple TV+", "Apple TV", 5, ("atp", "avl", "itu")),
    ("hulu", "Hulu", "Hulu", 6, ("hlu", "hux")),
    ("peacock", "Peacock", "Peacock", 7, ("pct", "pcp", "pck")),
    ("paramount", "Paramount+", "Paramount+", 8, ("ppp", "ppe", "pmp", "app", "prk")),
    ("youtube_tv", "YouTube TV", "YouTube TV", 9, ("ytt",)),
    ("crunchyroll", "Crunchyroll", "Crunchyroll", 10, ("cru", "cra")),
    ("youtube", "YouTube", "YouTube", 11, ("yot", "ytr")),
    ("google_play", "Google Play", "Google Play", 12, ("ply",)),
    ("plex", "Plex", "Plex", 13, ("plx", "plf")),
    ("fandango", "Fandango", "Fandango", 14, ("vdu",)),
    ("tubi", "Tubi", "Tubi", 15, ("tbv",)),
    ("pluto", "Pluto TV", "Pluto TV", 16, ("ptv", "plu")),
    ("mgm", "MGM+", "MGM+", 17, ("epx", "mgm")),
    ("starz", "Starz", "Starz", 18, ("stz", "sta")),
    ("amc", "AMC+", "AMC+", 19, ("amc",)),
    ("shudder", "Shudder", "Shudder", 20, ("shd",)),
    ("mubi", "MUBI", "MUBI", 21, ("mbi",)),
    ("criterion", "Criterion", "Criterion", 22, ("crc",)),
    ("kanopy", "Kanopy", "Kanopy", 23, ("knp",)),
    ("sling", "Sling", "Sling", 24, ("sli",)),
    ("canal_plus", "Canal+", "Canal+", 25, ("cpz", "cpl")),
    ("crave", "Crave", "Crave", 26, ("crv",)),
    ("bbc", "BBC iPlayer", "BBC iPlayer", 27, ("bbc",)),
]

SHORT_TO_BRAND: dict[str, tuple[str, str, str, int]] = {}
for _bid, _slabel, _rlabel, _rank, _codes in BRAND_RULES:
    for _code in _codes:
        SHORT_TO_BRAND[_code] = (_bid, _slabel, _rlabel, _rank)

# Channel add-on short codes are lower quality than native provider apps when both exist
CHANNEL_ADDON_SHORTS: frozenset[str] = frozenset({"aho", "avl", "app", "prk", "cra", "pva", "nfa", "pcp"})

JUSTWATCH_QUERY = """
query GetPopularTitles($country: Country!, $language: Language!, $filter: TitleFilter) {
  popularTitles(country: $country, first: 10, filter: $filter) {
    edges {
      node {
        objectType
        content(country: $country, language: $language) {
          title
          originalReleaseYear
          externalIds {
            imdbId
          }
          fullPath
          scoring {
            imdbVotes
          }
        }
        offers(country: $country, platform: WEB) {
          monetizationType
          retailPrice(language: $language)
          standardWebURL
          package {
            clearName
            shortName
          }
        }
      }
    }
  }
}
"""


class HelperError(RuntimeError):
    """User-facing helper error (never contains API keys)."""


def _trunc(val: Any, limit: int = 80) -> str:
    s = " ".join(str(val if val is not None else "").split())
    if len(s) > limit:
        return s[: limit - 1] + "…"
    return s


def validate_imdb_id(raw: Any) -> str:
    s = str(raw or "").strip()
    if not IMDB_ID_RE.fullmatch(s):
        raise HelperError("Invalid IMDb title ID")
    return s


def validate_rt_slug(raw: Any) -> str:
    s = str(raw or "").strip().lstrip("/")
    return s if RT_SLUG_RE.fullmatch(s) else ""


def validate_country(raw: Any) -> str:
    s = str(raw or "US").strip().upper()
    return s if COUNTRY_RE.fullmatch(s) else "US"


def validate_jw_path(raw: Any) -> str:
    s = str(raw or "").strip()
    return s if JW_PATH_RE.fullmatch(s) else ""


def validate_mdblist_key(raw: Any) -> str:
    s = str(raw or "").strip()
    if not s:
        return ""
    if not MDBLIST_KEY_RE.fullmatch(s):
        raise HelperError("MDBList API key must be 8–96 letters/numbers/hyphens")
    return s


def sanitize_watch_url(raw_url: Any, fallback_url: str = "") -> str:
    s = str(raw_url or "").strip()
    if not s or len(s) > 600:
        return fallback_url
    if re.search(r"[\x00-\x1f\x7f\s\"'<>`\\;|$]", s):
        return fallback_url
    parsed = urllib.parse.urlparse(s)
    if (
        parsed.scheme != "https"
        or parsed.username
        or parsed.password
        or (parsed.hostname or "").lower() not in ALLOWED_WATCH_HOSTS
    ):
        return fallback_url
    return s


# ==================== PRIVATE ATOMIC STORAGE ====================


def _config_dir() -> str:
    override = os.environ.get("CINE_LENS_CONFIG_DIR")
    if override:
        return os.path.abspath(override)
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, "omarchy", "cine-lens")


def _cache_dir() -> str:
    override = os.environ.get("CINE_LENS_CACHE_DIR")
    if override:
        return os.path.abspath(override)
    base = os.environ.get("XDG_CACHE_HOME") or os.path.join(os.path.expanduser("~"), ".cache")
    return os.path.join(base, "omarchy", "cine-lens")


def _config_path() -> str:
    return os.path.join(_config_dir(), "config.json")


def _history_path() -> str:
    return os.path.join(_config_dir(), "history.json")


def _open_private_read(path: str, max_bytes: int, *, secret_file: bool = False) -> bytes | None:
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0)
    try:
        fd = os.open(path, flags)
    except OSError:
        return None
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
            return None
        if secret_file and (st.st_mode & 0o077):
            try:
                os.fchmod(fd, 0o600)
            except OSError:
                return None
        if st.st_size > max_bytes:
            return None
        with os.fdopen(fd, "rb") as f:
            fd = -1
            return f.read(max_bytes + 1)[:max_bytes]
    finally:
        if fd >= 0:
            try:
                os.close(fd)
            except OSError:
                pass


def _write_private_atomic(path: str, data: bytes) -> None:
    parent = os.path.dirname(path)
    if os.path.islink(parent):
        raise HelperError("Refused symlinked configuration directory")
    os.makedirs(parent, mode=0o700, exist_ok=True)
    try:
        os.chmod(parent, 0o700)
    except OSError:
        pass
    fd, tmp_path = tempfile.mkstemp(prefix=".cl-", suffix=".tmp", dir=parent)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "wb") as f:
            fd = -1
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_path, path)
    except Exception:
        if fd >= 0:
            try:
                os.close(fd)
            except OSError:
                pass
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def load_config() -> dict[str, Any]:
    raw = _open_private_read(_config_path(), MAX_CONFIG_BYTES, secret_file=True)
    if not raw:
        return {"mdblistApiKey": ""}
    try:
        obj = json.loads(raw.decode("utf-8"))
        if isinstance(obj, dict):
            return {"mdblistApiKey": str(obj.get("mdblistApiKey") or "")}
    except Exception:
        pass
    return {"mdblistApiKey": ""}


def save_config(mdblist_key: str) -> dict[str, Any]:
    clean = validate_mdblist_key(mdblist_key)
    _write_private_atomic(_config_path(), (json.dumps({"mdblistApiKey": clean}, indent=2) + "\n").encode("utf-8"))
    return {"ok": True, "hasMdblistKey": bool(clean)}


def load_history() -> list[dict[str, Any]]:
    raw = _open_private_read(_history_path(), MAX_CONFIG_BYTES)
    if not raw:
        return []
    try:
        arr = json.loads(raw.decode("utf-8"))
        if isinstance(arr, list):
            return [x for x in arr if isinstance(x, dict) and IMDB_ID_RE.fullmatch(str(x.get("imdbId") or ""))][:20]
    except Exception:
        pass
    return []


def record_history(item: dict[str, Any], limit: int = 12) -> list[dict[str, Any]]:
    iid = str(item.get("imdbId") or "")
    if not IMDB_ID_RE.fullmatch(iid):
        return load_history()
    compact = {
        "imdbId": iid,
        "title": _trunc(item.get("title") or "", 64),
        "year": _trunc(item.get("year") or "", 12),
        "type": "series" if item.get("type") == "series" else "movie",
        "runtimeMin": int(item.get("runtimeMin") or 0),
        "imdbRating": _trunc(item.get("imdbRating") or "", 8),
        "rtCritics": item.get("rtCritics"),
        "rtAudience": item.get("rtAudience"),
    }
    prev = [x for x in load_history() if x.get("imdbId") != iid]
    updated = [compact] + prev[: max(0, limit - 1)]
    try:
        _write_private_atomic(_history_path(), (json.dumps(updated, indent=2) + "\n").encode("utf-8"))
    except OSError:
        pass
    return updated


def clear_history() -> None:
    try:
        _write_private_atomic(_history_path(), b"[]\n")
    except OSError:
        pass


# ==================== STRICT HTTPS TRANSPORT ====================


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise urllib.error.HTTPError(req.full_url, code, "Redirects refused", headers, fp)


class _DeadlineHTTPSConnection(http.client.HTTPSConnection):
    """HTTPSConnection that enforces a true wall-clock deadline across connect, headers, and body."""

    def __init__(self, host, port=None, *, deadline: float, timeout=REQUEST_TIMEOUT_SEC, context=None, **kwargs):
        remaining = max(0.05, deadline - time.monotonic())
        super().__init__(host, port=port, timeout=min(timeout, remaining), context=context, **kwargs)
        self._deadline = deadline
        self._timed_out = False
        self._abort_timer: threading.Timer | None = None

    def _start_deadline_timer(self) -> None:
        self._cancel_deadline_timer()
        remaining = self._deadline - time.monotonic()
        if remaining <= 0:
            self._timed_out = True
            self._abort_socket()
            raise HelperError("Request timed out")
        timer = threading.Timer(remaining, self._on_deadline)
        timer.daemon = True
        self._abort_timer = timer
        timer.start()

    def _cancel_deadline_timer(self) -> None:
        timer = self._abort_timer
        self._abort_timer = None
        if timer is not None:
            timer.cancel()

    def _abort_socket(self) -> None:
        sock = self.sock
        if sock is not None:
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            try:
                sock.close()
            except OSError:
                pass

    def _on_deadline(self) -> None:
        self._timed_out = True
        self._abort_socket()

    def connect(self) -> None:
        self._start_deadline_timer()
        super().connect()
        if self.sock is not None:
            rem = self._deadline - time.monotonic()
            if rem <= 0:
                self._timed_out = True
                self._abort_socket()
                raise HelperError("Request timed out")
            self.sock.settimeout(min(REQUEST_TIMEOUT_SEC, rem))

    def getresponse(self):
        if self._timed_out or time.monotonic() > self._deadline:
            self._timed_out = True
            self._abort_socket()
            raise HelperError("Request timed out")
        if self.sock is not None:
            rem = max(0.05, self._deadline - time.monotonic())
            self.sock.settimeout(min(REQUEST_TIMEOUT_SEC, rem))
        return super().getresponse()

    def close(self) -> None:
        self._cancel_deadline_timer()
        super().close()


class _DeadlineHTTPSHandler(urllib.request.HTTPSHandler):
    def __init__(self, *, context: ssl.SSLContext, deadline: float):
        super().__init__(context=context)
        self._deadline = deadline
        self.last_conn: _DeadlineHTTPSConnection | None = None

    def https_open(self, req):
        def _factory(host, **kwargs):
            conn = _DeadlineHTTPSConnection(host, deadline=self._deadline, context=self._context, **kwargs)
            self.last_conn = conn
            return conn
        return self.do_open(_factory, req)


def _fetch_https_json(
    url: str,
    allowed_host: str,
    *,
    extra_headers: dict[str, str] | None = None,
    post_body: bytes | None = None,
    ssl_ctx: ssl.SSLContext | None = None,
) -> dict[str, Any]:
    parsed = urllib.parse.urlparse(url)
    if (
        parsed.scheme != "https"
        or parsed.username
        or parsed.password
        or (parsed.hostname or "").lower() != allowed_host.lower()
    ):
        raise HelperError("Refused request outside fixed HTTPS origin")

    deadline = time.monotonic() + WALL_DEADLINE_SEC
    ctx = ssl_ctx if ssl_ctx is not None else ssl.create_default_context()
    https_handler = _DeadlineHTTPSHandler(context=ctx, deadline=deadline)
    opener = urllib.request.build_opener(
        https_handler,
        _NoRedirectHandler(),
    )
    headers = {"User-Agent": USER_AGENT, "Accept": "application/json"}
    if post_body is not None:
        headers["Content-Type"] = "application/json"
    if extra_headers:
        headers.update(extra_headers)
    req = urllib.request.Request(
        url,
        data=post_body,
        headers=headers,
        method="POST" if post_body is not None else "GET",
    )

    buf = bytearray()
    try:
        with opener.open(req, timeout=REQUEST_TIMEOUT_SEC) as resp:
            while True:
                if time.monotonic() > deadline:
                    raise HelperError("Request timed out")
                remaining = MAX_RESPONSE_BYTES - len(buf)
                if remaining <= 0:
                    raise HelperError("Response exceeded size cap")
                chunk = resp.read1(min(65536, remaining + 1)) if hasattr(resp, "read1") else resp.read(min(65536, remaining + 1))
                if not chunk:
                    break
                buf.extend(chunk)
                if len(buf) > MAX_RESPONSE_BYTES:
                    raise HelperError("Response exceeded size cap")
    except HelperError:
        raise
    except Exception:
        if https_handler.last_conn is not None and https_handler.last_conn._timed_out:
            raise HelperError("Request timed out") from None
        raise
    finally:
        if https_handler.last_conn is not None:
            https_handler.last_conn._cancel_deadline_timer()
    obj = json.loads(buf.decode("utf-8"))
    if not isinstance(obj, dict):
        raise HelperError("Unexpected JSON response")
    return obj


# ==================== SEARCH, RATINGS & WATCH PARSERS ====================


def _parse_runtime_minutes(raw: Any) -> int:
    if isinstance(raw, (int, float)) and not isinstance(raw, bool):
        n = int(round(raw))
        return n if 1 <= n <= 1200 else 0
    s = str(raw or "").strip().lower()
    if not s:
        return 0
    hm = re.search(r"(\d+)\s*h(?:\s*(\d+)\s*m)?", s)
    if hm:
        mins = int(hm.group(1)) * 60 + (int(hm.group(2)) if hm.group(2) else 0)
        return mins if 1 <= mins <= 1200 else 0
    m = re.search(r"(\d+)", s)
    if m:
        n = int(m.group(1))
        return n if 1 <= n <= 1200 else 0
    return 0


def _classify_imdb_kind(qid: str, q_label: str) -> str | None:
    low_id = qid.lower()
    low_q = q_label.lower()
    if low_id in ("movie", "tvmovie", "short") or low_q in ("feature", "tv movie"):
        return "movie"
    if low_id in ("tvseries", "tvminiseries") or "tv series" in low_q or "mini-series" in low_q or "mini series" in low_q:
        return "series"
    return None


def parse_imdb_suggestions(raw: dict[str, Any]) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    seen: set[str] = set()
    for item in raw.get("d") or []:
        if not isinstance(item, dict):
            continue
        iid = str(item.get("id") or "").strip()
        if not IMDB_ID_RE.fullmatch(iid) or iid in seen:
            continue
        kind = _classify_imdb_kind(str(item.get("qid") or ""), str(item.get("q") or ""))
        if not kind:
            continue
        title = _trunc(item.get("l") or "", 64)
        if not title:
            continue
        y = item.get("y")
        yr = str(y) if isinstance(y, int) and 1880 <= y <= 2100 else ""
        yr_range = _trunc(item.get("yr") or yr, 14)
        seen.add(iid)
        out.append({
            "imdbId": iid,
            "title": title,
            "type": kind,
            "year": yr_range or yr,
            "cast": _trunc(item.get("s") or "", 64),
        })
        if len(out) >= 8:
            break
    return out


def search_titles(
    query: str,
    *,
    suggest_base: str = f"https://{IMDB_SUGGEST_HOST}/suggestion/x",
    allow_test_host: str | None = None,
    ssl_ctx: ssl.SSLContext | None = None,
) -> dict[str, Any]:
    q = " ".join(str(query or "").split())[:64]
    if len(q) < 2:
        return {"ok": True, "query": q, "results": []}
    slug = urllib.parse.quote(q.lower(), safe="")
    url = f"{suggest_base.rstrip('/')}/{slug}.json"
    raw = _fetch_https_json(url, allow_test_host or IMDB_SUGGEST_HOST, ssl_ctx=ssl_ctx)
    return {"ok": True, "query": q, "results": parse_imdb_suggestions(raw)}


def parse_wikidata_ratings(raw: dict[str, Any]) -> dict[str, Any]:
    rt_critics: int | None = None
    metascore: int | None = None
    rt_slug = ""
    imdb_fallback = ""
    bindings = ((raw.get("results") or {}).get("bindings")) or []
    for b in bindings:
        if not isinstance(b, dict):
            continue
        slug_val = validate_rt_slug((b.get("rtSlug") or {}).get("value"))
        if slug_val and not rt_slug:
            rt_slug = slug_val
        score_str = str((b.get("score") or {}).get("value") or "").strip()
        method_uri = str((b.get("method") or {}).get("value") or "")
        method_qid = method_uri.rsplit("/", 1)[-1]
        if not score_str:
            continue
        if method_qid == WD_TOMATOMETER and rt_critics is None:
            m = re.match(r"^(\d{1,3})\s*%$", score_str)
            if m:
                val = int(m.group(1))
                if 0 <= val <= 100:
                    rt_critics = val
        elif method_qid == WD_METASCORE and metascore is None:
            m = re.match(r"^(\d{1,3})(?:/100)?$", score_str)
            if m:
                val = int(m.group(1))
                if 0 <= val <= 100:
                    metascore = val
        elif not imdb_fallback and re.match(r"^\d(?:\.\d)?/10$", score_str) and method_qid in ("Q107218751", ""):
            imdb_fallback = score_str.split("/", 1)[0]
    return {
        "rtCritics": rt_critics,
        "metascore": metascore,
        "rtSlug": rt_slug,
        "imdbFallback": imdb_fallback,
    }


def parse_mdblist_payload(raw: dict[str, Any]) -> dict[str, Any]:
    out: dict[str, Any] = {
        "title": _trunc(raw.get("title") or "", 64),
        "year": str(raw.get("year") or ""),
        "runtimeMin": _parse_runtime_minutes(raw.get("runtime")),
        "plot": _trunc(raw.get("description") or "", 260),
        "imdbRating": "",
        "imdbVotes": 0,
        "rtCritics": None,
        "rtAudience": None,
        "metascore": None,
        "rtSlug": "",
    }
    for r in raw.get("ratings") or []:
        if not isinstance(r, dict):
            continue
        src = str(r.get("source") or "").lower()
        val = r.get("value")
        if src == "imdb" and val not in (None, "", 0):
            try:
                out["imdbRating"] = f"{float(val):.1f}"
            except (TypeError, ValueError):
                pass
            if isinstance(r.get("votes"), int):
                out["imdbVotes"] = r["votes"]
        elif src == "tomatoes":
            if isinstance(val, (int, float)) and 0 <= val <= 100:
                out["rtCritics"] = int(round(val))
            slug = validate_rt_slug(r.get("url"))
            if slug:
                out["rtSlug"] = slug
        elif src == "tomatoesaudience":
            if isinstance(val, (int, float)) and 0 <= val <= 100:
                out["rtAudience"] = int(round(val))
        elif src == "metacritic":
            if isinstance(val, (int, float)) and 0 <= val <= 100:
                out["metascore"] = int(round(val))
    return out


def _normalize_provider(short_name: str, clear_name: str, is_rent_buy: bool) -> tuple[str, str, int]:
    sn = short_name.lower().strip()
    if sn in SHORT_TO_BRAND:
        bid, slabel, rlabel, rank = SHORT_TO_BRAND[sn]
        return bid, (rlabel if is_rent_buy else slabel), rank
    low = clear_name.lower()
    if "netflix" in low:
        return "netflix", "Netflix", 1
    if "hbo max" in low or low == "max":
        return "max", "HBO Max", 2
    if "disney" in low:
        return "disney", "Disney+", 3
    if "prime video" in low or "amazon" in low:
        return "prime", "Prime Video", 4
    if "apple tv" in low:
        return "apple_tv", ("Apple TV" if is_rent_buy else "Apple TV+"), 5
    if "hulu" in low:
        return "hulu", "Hulu", 6
    if "peacock" in low:
        return "peacock", "Peacock", 7
    if "paramount" in low:
        return "paramount", "Paramount+", 8
    if "youtube tv" in low:
        return "youtube_tv", "YouTube TV", 9
    if "crunchyroll" in low:
        return "crunchyroll", "Crunchyroll", 10
    if "youtube" in low:
        return "youtube", "YouTube", 11
    if "plex" in low:
        return "plex", "Plex", 13
    if "fandango" in low:
        return "fandango", "Fandango", 14
    if "tubi" in low:
        return "tubi", "Tubi", 15
    if "pluto" in low:
        return "pluto", "Pluto TV", 16
    return ("other_" + (sn or "web")), _trunc(clear_name, 18), 50


def parse_justwatch_offers(raw: dict[str, Any], imdb_id: str, title_hint: str = "") -> dict[str, Any]:
    edges = (((raw.get("data") or {}).get("popularTitles") or {}).get("edges")) or []
    matched_node: dict[str, Any] | None = None
    for edge in edges:
        if not isinstance(edge, dict):
            continue
        node = edge.get("node") or {}
        content = node.get("content") or {}
        ext = content.get("externalIds") or {}
        if str(ext.get("imdbId") or "").strip() == imdb_id:
            matched_node = node
            break

    if not matched_node:
        return {"watchStream": [], "watchRentBuy": [], "justwatchUrl": "", "imdbVotes": 0}

    content = matched_node.get("content") or {}
    jw_path = validate_jw_path(content.get("fullPath"))
    jw_url = f"https://www.justwatch.com{jw_path}" if jw_path else ""
    scoring = content.get("scoring") or {}
    jw_votes = 0
    if isinstance(scoring.get("imdbVotes"), (int, float)) and scoring["imdbVotes"] > 0:
        jw_votes = int(round(scoring["imdbVotes"]))

    resolved_title = _trunc(content.get("title") or title_hint or "", 64)

    # Deduplicate by brandId with quality scoring (native app > add-on channel, FLATRATE > FREE/ADS, RENT > BUY)
    stream_best: dict[str, tuple[tuple[int, int, int], dict[str, Any]]] = {}
    rent_best: dict[str, tuple[tuple[int, int, int], dict[str, Any]]] = {}

    for offer in matched_node.get("offers") or []:
        if not isinstance(offer, dict):
            continue
        mtype = str(offer.get("monetizationType") or "").upper()
        if mtype not in ("FLATRATE", "FREE", "ADS", "FAST", "RENT", "BUY"):
            continue
        pkg = offer.get("package") or {}
        sn = str(pkg.get("shortName") or "").lower().strip()
        clear_name = str(pkg.get("clearName") or "").strip()
        low_name = clear_name.lower()
        if not clear_name or sn in PHYSICAL_SKIP_SHORTS or "dvd" in low_name or "blu-ray" in low_name or "barnes" in low_name:
            continue

        is_rent_buy = mtype in ("RENT", "BUY")
        brand, label, rank = _normalize_provider(sn, clear_name, is_rent_buy)
        is_addon = 1 if (sn in CHANNEL_ADDON_SHORTS or "channel" in low_name) else 0

        fallback = jw_url
        if brand == "crunchyroll" and resolved_title:
            fallback = f"https://www.crunchyroll.com/search?q={urllib.parse.quote(resolved_title)}"
        url = sanitize_watch_url(offer.get("standardWebURL"), fallback)
        if not url:
            continue

        price = _trunc(offer.get("retailPrice") or "", 12) if is_rent_buy else ""
        if is_rent_buy:
            kind = "rent" if mtype == "RENT" else "buy"
            tier = 0 if mtype == "RENT" else 1
            quality = (tier, is_addon, rank)
            entry = {
                "brand": brand if not brand.startswith("other_") else "generic",
                "name": label,
                "kind": kind,
                "price": price,
                "url": url,
            }
            prev = rent_best.get(brand)
            if prev is None or quality < prev[0]:
                rent_best[brand] = (quality, entry)
        else:
            kind = "stream" if mtype == "FLATRATE" else "free"
            tier = 0 if mtype == "FLATRATE" else 1
            quality = (is_addon, tier, rank)
            entry = {
                "brand": brand if not brand.startswith("other_") else "generic",
                "name": label,
                "kind": kind,
                "price": "",
                "url": url,
            }
            prev = stream_best.get(brand)
            if prev is None or quality < prev[0]:
                stream_best[brand] = (quality, entry)

    stream_items = [
        v[1] for v in sorted(stream_best.values(), key=lambda kv: (kv[0][1], kv[0][2], kv[0][0]))
    ][:6]
    rent_items = [
        v[1] for v in sorted(rent_best.values(), key=lambda kv: (kv[0][0], kv[0][2], kv[0][1]))
    ][:4]

    return {
        "watchStream": stream_items,
        "watchRentBuy": rent_items,
        "justwatchUrl": jw_url,
        "imdbVotes": jw_votes,
    }


def fetch_title_details(
    imdb_id: str,
    title_type: str = "movie",
    *,
    title_hint: str = "",
    country: str = "US",
    force: bool = False,
    cinemeta_base: str = f"https://{CINEMETA_HOST}/meta",
    wikidata_url: str = f"https://{WIKIDATA_HOST}/sparql",
    justwatch_url: str = f"https://{JUSTWATCH_HOST}/graphql",
    mdblist_base: str = f"https://{MDBLIST_HOST}/imdb",
    allow_test_host: str | None = None,
    ssl_ctx: ssl.SSLContext | None = None,
) -> dict[str, Any]:
    iid = validate_imdb_id(imdb_id)
    kind = "series" if str(title_type or "").lower() in ("series", "tv", "show") else "movie"
    region = validate_country(country)
    clean_hint = _trunc(title_hint, 64)
    cfg = load_config()
    mdb_key = validate_mdblist_key(cfg.get("mdblistApiKey") or "")

    cache_path = os.path.join(_cache_dir(), f"detail_{iid}_{region}_{'m' if mdb_key else 'f'}_v2.json")
    if not force:
        try:
            st = os.lstat(cache_path)
            if (
                stat.S_ISREG(st.st_mode)
                and st.st_uid == os.getuid()
                and (time.time() - st.st_mtime) < DETAIL_CACHE_TTL_SEC
            ):
                raw_c = _open_private_read(cache_path, MAX_RESPONSE_BYTES)
                if raw_c:
                    cached = json.loads(raw_c.decode("utf-8"))
                    if isinstance(cached, dict) and cached.get("ok"):
                        record_history(cached)
                        return cached
        except Exception:
            pass

    def _get_cinemeta() -> dict[str, Any]:
        for try_kind in (kind, "series" if kind == "movie" else "movie"):
            try:
                url = f"{cinemeta_base.rstrip('/')}/{try_kind}/{iid}.json"
                data = _fetch_https_json(url, allow_test_host or CINEMETA_HOST, ssl_ctx=ssl_ctx)
                meta = data.get("meta")
                if isinstance(meta, dict) and meta.get("name"):
                    return meta
            except Exception:
                continue
        return {}

    def _get_wikidata() -> dict[str, Any]:
        sparql = (
            "SELECT ?score ?method ?rtSlug WHERE { "
            f'?item wdt:P345 "{iid}" . '
            "OPTIONAL { ?item wdt:P1258 ?rtSlug . } "
            "OPTIONAL { ?item p:P444 ?stmt . ?stmt ps:P444 ?score . OPTIONAL { ?stmt pq:P459 ?method . } } "
            "}"
        )
        url = f"{wikidata_url}?format=json&query={urllib.parse.quote(sparql)}"
        try:
            data = _fetch_https_json(
                url,
                allow_test_host or WIKIDATA_HOST,
                extra_headers={"Accept": "application/sparql-results+json"},
                ssl_ctx=ssl_ctx,
            )
            return parse_wikidata_ratings(data)
        except Exception:
            return {}

    def _get_mdblist() -> dict[str, Any]:
        if not mdb_key:
            return {}
        mdb_kind = "show" if kind == "series" else "movie"
        url = f"{mdblist_base.rstrip('/')}/{mdb_kind}/{iid}?apikey={urllib.parse.quote(mdb_key, safe='')}"
        try:
            data = _fetch_https_json(url, allow_test_host or MDBLIST_HOST, ssl_ctx=ssl_ctx)
            if data.get("title") or data.get("ratings"):
                return parse_mdblist_payload(data)
        except Exception:
            pass
        return {}

    def _get_justwatch(search_title: str) -> dict[str, Any]:
        q = _trunc(search_title, 64)
        if not q:
            return {}
        body = json.dumps({
            "operationName": "GetPopularTitles",
            "variables": {
                "country": region,
                "language": "en",
                "filter": {"searchQuery": q},
            },
            "query": JUSTWATCH_QUERY,
        }).encode("utf-8")
        try:
            data = _fetch_https_json(
                justwatch_url,
                allow_test_host or JUSTWATCH_HOST,
                post_body=body,
                ssl_ctx=ssl_ctx,
            )
            return parse_justwatch_offers(data, iid, q)
        except Exception:
            return {}

    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        f_cm = pool.submit(_get_cinemeta)
        f_wd = pool.submit(_get_wikidata)
        f_mb = pool.submit(_get_mdblist)
        f_jw = pool.submit(_get_justwatch, clean_hint) if clean_hint else None
        cm = f_cm.result()
        wd = f_wd.result()
        mb = f_mb.result()
        jw = f_jw.result() if f_jw is not None else {}

    if not cm and not mb:
        raise HelperError("Could not load details for this title right now")

    resolved_type = "series" if str(cm.get("type") or kind).lower() == "series" else "movie"
    title = _trunc(cm.get("name") or mb.get("title") or clean_hint or iid, 64)

    # If no title hint was passed (or hint didn't match IMDb ID on JustWatch), retry once with resolved title
    if not jw.get("justwatchUrl") and title and title.lower() != clean_hint.lower():
        jw = _get_justwatch(title)

    year = _trunc(cm.get("releaseInfo") or cm.get("year") or mb.get("year") or "", 14)
    runtime_min = _parse_runtime_minutes(cm.get("runtime")) or int(mb.get("runtimeMin") or 0)

    seasons = 0
    if resolved_type == "series":
        season_nums = set()
        for v in cm.get("videos") or []:
            if isinstance(v, dict):
                sn = v.get("season")
                if isinstance(sn, int) and 1 <= sn <= 99:
                    season_nums.add(sn)
        seasons = len(season_nums)

    imdb_rating = _trunc(mb.get("imdbRating") or cm.get("imdbRating") or wd.get("imdbFallback") or "", 8)
    imdb_votes = int(mb.get("imdbVotes") or jw.get("imdbVotes") or 0)
    rt_critics = mb.get("rtCritics") if mb.get("rtCritics") is not None else wd.get("rtCritics")
    rt_audience = mb.get("rtAudience")
    metascore = mb.get("metascore") if mb.get("metascore") is not None else wd.get("metascore")
    rt_slug = mb.get("rtSlug") or wd.get("rtSlug") or ""

    genres = [_trunc(g, 20) for g in (cm.get("genres") or []) if isinstance(g, str)][:4]
    directors = [_trunc(d, 28) for d in (cm.get("director") or []) if isinstance(d, str)][:2]
    cast = [_trunc(c, 28) for c in (cm.get("cast") or []) if isinstance(c, str)][:4]
    plot = _trunc(cm.get("description") or mb.get("plot") or "", 260)

    rt_url = (
        f"https://www.rottentomatoes.com/{rt_slug}"
        if rt_slug
        else f"https://www.rottentomatoes.com/search?search={urllib.parse.quote(title)}"
    )
    jw_url = jw.get("justwatchUrl") or f"https://www.justwatch.com/{region.lower()}/search?q={urllib.parse.quote(title)}"

    result = {
        "ok": True,
        "imdbId": iid,
        "title": title,
        "type": resolved_type,
        "year": year,
        "runtimeMin": runtime_min,
        "seasons": seasons,
        "imdbRating": imdb_rating,
        "imdbVotes": imdb_votes,
        "rtCritics": rt_critics,
        "rtAudience": rt_audience,
        "metascore": metascore,
        "genres": genres,
        "directors": directors,
        "cast": cast,
        "plot": plot,
        "imdbUrl": f"https://www.imdb.com/title/{iid}/",
        "rtUrl": rt_url,
        "justwatchUrl": jw_url,
        "country": region,
        "watchStream": jw.get("watchStream") or [],
        "watchRentBuy": jw.get("watchRentBuy") or [],
        "hasMdblistKey": bool(mdb_key),
    }

    try:
        _write_private_atomic(cache_path, json.dumps(result).encode("utf-8"))
    except OSError:
        pass
    record_history(result)
    return result


# ==================== BOUNDED CLIPBOARD PASTE ====================


def read_clipboard_bounded(
    cmd: list[str] | None = None,
    *,
    timeout_sec: float = 1.5,
) -> dict[str, Any]:
    """Stream clipboard stdout up to MAX_PASTE_BYTES + 1 without unbounded buffering."""
    argv = cmd if cmd is not None else ["wl-paste", "--no-newline"]
    try:
        proc = subprocess.Popen(
            argv,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
    except Exception:
        return {"ok": False, "error": "Clipboard helper unavailable"}

    deadline = time.monotonic() + max(0.1, float(timeout_sec))
    buf = bytearray()
    too_long = False
    timed_out = False
    try:
        stdout = proc.stdout
        if stdout is None:
            return {"ok": False, "error": "Clipboard helper unavailable"}
        fd = stdout.fileno()
        cap = MAX_PASTE_BYTES + 1
        while len(buf) < cap:
            rem = deadline - time.monotonic()
            if rem <= 0:
                timed_out = True
                break
            ready, _, _ = select.select([fd], [], [], rem)
            if not ready:
                timed_out = True
                break
            chunk = os.read(fd, cap - len(buf))
            if not chunk:
                break
            buf.extend(chunk)
        if len(buf) > MAX_PASTE_BYTES:
            too_long = True
    finally:
        if proc.stdout is not None:
            try:
                proc.stdout.close()
            except OSError:
                pass
        if too_long or timed_out:
            try:
                proc.kill()
            except OSError:
                pass
            try:
                proc.wait(timeout=0.5)
            except Exception:
                pass
        else:
            rem_wait = max(0.05, deadline - time.monotonic())
            try:
                proc.wait(timeout=rem_wait)
            except subprocess.TimeoutExpired:
                timed_out = True
                try:
                    proc.kill()
                    proc.wait(timeout=0.5)
                except Exception:
                    pass

    if timed_out:
        return {"ok": False, "error": "Clipboard helper timed out"}
    if too_long:
        return {"ok": False, "error": "Clipboard text too long"}
    if proc.returncode != 0:
        return {"ok": False, "error": "Clipboard is empty"}
    txt = re.sub(r"[\x00-\x1f\x7f]", "", buf.decode("utf-8", errors="ignore").strip())
    if not txt:
        return {"ok": False, "error": "Clipboard is empty"}
    return {"ok": True, "text": txt}


# ==================== CLI ENTRYPOINT ====================


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="CineLens movie & TV ratings helper")
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("status")
    sp = sub.add_parser("search")
    sp.add_argument("query")
    dp = sub.add_parser("details")
    dp.add_argument("imdb_id")
    dp.add_argument("--type", default="movie")
    dp.add_argument("--title", default="")
    dp.add_argument("--country", default="US")
    dp.add_argument("--force", action="store_true")
    sub.add_parser("save-config")
    sub.add_parser("clear-history")
    sub.add_parser("paste")

    args = parser.parse_args(argv)
    try:
        if args.cmd == "status":
            cfg = load_config()
            print(json.dumps({
                "ok": True,
                "hasMdblistKey": bool(cfg.get("mdblistApiKey")),
                "history": load_history(),
            }))
            return 0
        if args.cmd == "search":
            print(json.dumps(search_titles(args.query)))
            return 0
        if args.cmd == "details":
            res = fetch_title_details(
                args.imdb_id,
                args.type,
                title_hint=args.title,
                country=args.country,
                force=bool(args.force),
            )
            res["history"] = load_history()
            print(json.dumps(res))
            return 0
        if args.cmd == "save-config":
            raw = sys.stdin.read(MAX_CONFIG_BYTES + 1)
            if len(raw) > MAX_CONFIG_BYTES:
                raise HelperError("Input payload too large")
            p = json.loads(raw or "{}")
            if not isinstance(p, dict):
                raise HelperError("Invalid config payload")
            print(json.dumps(save_config(str(p.get("mdblistApiKey") or ""))))
            return 0
        if args.cmd == "clear-history":
            clear_history()
            print(json.dumps({"ok": True, "history": []}))
            return 0
        if args.cmd == "paste":
            print(json.dumps(read_clipboard_bounded()))
            return 0
    except HelperError as exc:
        print(json.dumps({"ok": False, "error": _trunc(str(exc), 140)}))
        return 1
    except Exception:
        print(json.dumps({"ok": False, "error": "Could not fetch movie or show data right now."}))
        return 1
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
