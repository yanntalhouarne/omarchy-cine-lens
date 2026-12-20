# CineLens

Instant movie & TV show lookup right from the Omarchy top bar. Click the clapperboard icon, start typing any title, and immediately see **IMDb** and **Rotten Tomatoes** ratings, **movie length**, **release year**, and clickable **Where to Watch** streaming links — **with zero API keys required out of the box**.

![CineLens preview](preview.png)

## Features

- **Keyboard-first instant search** — Opening the panel auto-focuses the search bar with live IMDb autocomplete (`Up`/`Down` to navigate, `Enter` to select, `Esc` to dismiss).
- **IMDb & Rotten Tomatoes cards** — Large, clickable rating cards displaying the IMDb score (`/10` + vote count), Rotten Tomatoes Tomatometer (`Fresh` red tomato / `Rotten` green splat + Audience score when available), and optional Metascore badge.
- **Where to Watch streaming & rent/buy links** — Shows crisp vector brand badges for streaming, free, and rent/buy providers (Netflix, HBO Max, Disney+, Prime Video, Apple TV+, Hulu, Peacock, Paramount+, YouTube TV, Crunchyroll, Plex, Fandango, and more) with 1-click links that open the title directly in your browser.
- **Release year & length at a glance** — Clearly displays the release year and movie runtime (e.g. `2h 47m (167 min)`) or TV series seasons & episode length (`2 seasons · 49m/ep`).
- **Zero API keys required by default** — Uses fixed read-only HTTPS JSON endpoints from IMDb Suggestions, Cinemeta, Wikidata SPARQL, and JustWatch.
- **Optional free MDBList key** — Add a free [MDBList](https://mdblist.com/preferences/) API key (1,000 requests/day) inside the Settings drawer for full Rotten Tomatoes Critics & Audience scores on TV shows as well as movies.
- **Quick Recent lookups** — Revisit recently searched movies and shows in one click, with a 1-click Clear button and configurable history size.
- **Theme-aware & multilingual** — Follows the active Omarchy theme palette and ships with 7 built-in translations (`en`, `da`, `de`, `es`, `fr`, `ja`, `pt-BR`).

## Installation

Install from the Omarchy Plugin Marketplace or directly from this repository:

```bash
omarchy plugin install https://github.com/yanntalhouarne/omarchy-cine-lens
omarchy bar put io.github.yanntalhouarne.cine-lens --section right
```

To remove:

```bash
omarchy plugin remove io.github.yanntalhouarne.cine-lens
```

## Configuration

| Setting | Default | Description |
| --- | --- | --- |
| `country` | `"US"` | Country catalog used for Where to Watch availability (`US`, `CA`, `GB`, `FR`, `DE`, `ES`, `DK`, `AU`, `JP`, `BR`). Also switchable in the Settings drawer. |
| `maxHistory` | `8` | Number of recently viewed titles to keep in the quick-access strip (`0` to hide). |

## Dependencies

- `python3` (standard library only — zero pip packages required)
- `xdg-open` (for opening IMDb, Rotten Tomatoes, streaming service, and MDBList links in your browser)
- `wl-paste` (optional, for the Settings drawer Paste button)

## Security & Privacy

- **Fixed HTTPS origins only** — The helper only connects to `v3.sg.media-imdb.com`, `v3-cinemeta.strem.io`, `query.wikidata.org`, `apis.justwatch.com`, and (only if configured) `api.mdblist.com`, with redirects refused, strict TLS verification, size caps, and strict `^tt[0-9]{5,12}$` title ID validation.
- **Private local storage** — Optional API key (`~/.config/omarchy/cine-lens/config.json`), recent history (`history.json`), and short-lived detail cache (`~/.cache/omarchy/cine-lens/`) are written atomically with `0600` file permissions and `0700` directory permissions.
- **Safe QML rendering** — All external metadata renders through `Text.PlainText`, tooltips neutralize markup, and external browser URLs are restricted to an explicit HTTPS allowlist of official movie databases and streaming services (affiliate redirect links safely fall back to official sites or JustWatch).

## License

MIT — see [LICENSE](LICENSE).
