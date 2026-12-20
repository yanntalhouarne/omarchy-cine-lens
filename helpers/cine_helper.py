#!/usr/bin/env python3
"""CineLens hardened movie & TV show search and ratings helper.

Works out-of-the-box with zero API keys using fixed read-only HTTPS origins:
  - https://v3.sg.media-imdb.com (instant title autocomplete)
  - https://v3-cinemeta.strem.io (IMDb rating, runtime, year, genres, cast, synopsis)
  - https://query.wikidata.org   (CC0 SPARQL Tomatometer, Metascore & RT slug)
And optionally enriches both movies and TV shows with Critics + Audience Rotten Tomatoes
scores when the user configures a free MDBList API key (https://api.mdblist.com).
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import re
import ssl
import stat
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

IMDB_SUGGEST_HOST = "v3.sg.media-imdb.com"
CINEMETA_HOST = "v3-cinemeta.strem.io"
WIKIDATA_HOST = "query.wikidata.org"
MDBLIST_HOST = "api.mdblist.com"

USER_AGENT = "CineLens/1.0 (+https://github.com/yanntalhouarne/omarchy-cine-lens)"
MAX_RESPONSE_BYTES = 1024 * 1024
MAX_CONFIG_BYTES = 32 * 1024
MAX_PASTE_BYTES = 256
REQUEST_TIMEOUT_SEC = 7.0
WALL_DEADLINE_SEC = 10.0
DETAIL_CACHE_TTL_SEC = 3600

IMDB_ID_RE = re.compile(r"^tt[0-9]{5,12}$")
RT_SLUG_RE = re.compile(r"^(?:m|tv)/[A-Za-z0-9_.-]{1,120}$")
MDBLIST_KEY_RE = re.compile(r"^[A-Za-z0-9_-]{8,96}$")

# Wikidata review score method Q-IDs (pq:P459)
WD_TOMATOMETER = "Q108403393"
WD_METASCORE = "Q106515043"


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


def validate_mdblist_key(raw: Any) -> str:
    s = str(raw or "").strip()
    if not s:
        return ""
    if not MDBLIST_KEY_RE.fullmatch(s):
        raise HelperError("MDBList API key must be 8–96 letters/numbers/hyphens")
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


def _fetch_https_json(
    url: str,
    allowed_host: str,
    *,
    extra_headers: dict[str, str] | None = None,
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

    ctx = ssl_ctx if ssl_ctx is not None else ssl.create_default_context()
    opener = urllib.request.build_opener(
        urllib.request.HTTPSHandler(context=ctx),
        _NoRedirectHandler(),
    )
    headers = {"User-Agent": USER_AGENT, "Accept": "application/json"}
    if extra_headers:
        headers.update(extra_headers)
    req = urllib.request.Request(url, headers=headers, method="GET")

    deadline = time.monotonic() + WALL_DEADLINE_SEC
    buf = bytearray()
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
    obj = json.loads(buf.decode("utf-8"))
    if not isinstance(obj, dict):
        raise HelperError("Unexpected JSON response")
    return obj


# ==================== SEARCH & DETAILS PARSERS ====================


def _parse_runtime_minutes(raw: Any) -> int:
    if isinstance(raw, (int, float)) and not isinstance(raw, bool):
        n = int(round(raw))
        return n if 1 <= n <= 1200 else 0
    s = str(raw or "").strip().lower()
    if not s:
        return 0
    # Match "2h 28m" or "148 min" or "148"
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


def fetch_title_details(
    imdb_id: str,
    title_type: str = "movie",
    *,
    force: bool = False,
    cinemeta_base: str = f"https://{CINEMETA_HOST}/meta",
    wikidata_url: str = f"https://{WIKIDATA_HOST}/sparql",
    mdblist_base: str = f"https://{MDBLIST_HOST}/imdb",
    allow_test_host: str | None = None,
    ssl_ctx: ssl.SSLContext | None = None,
) -> dict[str, Any]:
    iid = validate_imdb_id(imdb_id)
    kind = "series" if str(title_type or "").lower() in ("series", "tv", "show") else "movie"
    cfg = load_config()
    mdb_key = validate_mdblist_key(cfg.get("mdblistApiKey") or "")

    cache_path = os.path.join(_cache_dir(), f"detail_{iid}_{'m' if mdb_key else 'f'}.json")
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
        # iid is strictly validated against ^tt[0-9]{5,12}$ so interpolation is safe.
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

    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        f_cm = pool.submit(_get_cinemeta)
        f_wd = pool.submit(_get_wikidata)
        f_mb = pool.submit(_get_mdblist)
        cm = f_cm.result()
        wd = f_wd.result()
        mb = f_mb.result()

    if not cm and not mb:
        raise HelperError("Could not load details for this title right now")

    resolved_type = "series" if str(cm.get("type") or kind).lower() == "series" else "movie"
    title = _trunc(cm.get("name") or mb.get("title") or iid, 64)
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

    result = {
        "ok": True,
        "imdbId": iid,
        "title": title,
        "type": resolved_type,
        "year": year,
        "runtimeMin": runtime_min,
        "seasons": seasons,
        "imdbRating": imdb_rating,
        "imdbVotes": int(mb.get("imdbVotes") or 0),
        "rtCritics": rt_critics,
        "rtAudience": rt_audience,
        "metascore": metascore,
        "genres": genres,
        "directors": directors,
        "cast": cast,
        "plot": plot,
        "imdbUrl": f"https://www.imdb.com/title/{iid}/",
        "rtUrl": rt_url,
        "hasMdblistKey": bool(mdb_key),
    }

    try:
        _write_private_atomic(cache_path, json.dumps(result).encode("utf-8"))
    except OSError:
        pass
    record_history(result)
    return result


# ==================== BOUNDED CLIPBOARD PASTE ====================


def read_clipboard_bounded() -> dict[str, Any]:
    try:
        proc = subprocess.run(["wl-paste", "--no-newline"], capture_output=True, timeout=1.5, check=False)
    except Exception:
        return {"ok": False, "error": "Clipboard helper unavailable"}
    if proc.returncode != 0:
        return {"ok": False, "error": "Clipboard is empty"}
    raw = proc.stdout[: MAX_PASTE_BYTES + 1]
    if len(raw) > MAX_PASTE_BYTES:
        return {"ok": False, "error": "Clipboard text too long"}
    txt = re.sub(r"[\x00-\x1f\x7f]", "", raw.decode("utf-8", errors="ignore").strip())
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
            res = fetch_title_details(args.imdb_id, args.type, force=bool(args.force))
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
