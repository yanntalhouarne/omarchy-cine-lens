.pragma library

var SUPPORTED_COUNTRIES = ["US", "CA", "GB", "FR", "DE", "ES", "DK", "AU", "JP", "BR"]

var ALLOWED_WEB_HOSTS = {
  "www.imdb.com": true,
  "imdb.com": true,
  "www.rottentomatoes.com": true,
  "rottentomatoes.com": true,
  "mdblist.com": true,
  "www.mdblist.com": true,
  "www.justwatch.com": true,
  "justwatch.com": true,
  "tv.justwatch.com": true,
  "www.netflix.com": true,
  "netflix.com": true,
  "play.hbomax.com": true,
  "www.hbomax.com": true,
  "play.max.com": true,
  "www.max.com": true,
  "www.disneyplus.com": true,
  "disneyplus.com": true,
  "www.hulu.com": true,
  "hulu.com": true,
  "tv.apple.com": true,
  "watch.amazon.com": true,
  "www.primevideo.com": true,
  "primevideo.com": true,
  "www.peacocktv.com": true,
  "peacocktv.com": true,
  "www.paramountplus.com": true,
  "paramountplus.com": true,
  "tv.youtube.com": true,
  "www.youtube.com": true,
  "youtube.com": true,
  "play.google.com": true,
  "watch.plex.tv": true,
  "www.crunchyroll.com": true,
  "crunchyroll.com": true,
  "tubitv.com": true,
  "www.tubitv.com": true,
  "pluto.tv": true,
  "www.pluto.tv": true,
  "www.mgmplus.com": true,
  "www.starz.com": true,
  "www.amcplus.com": true,
  "www.shudder.com": true,
  "www.britbox.com": true,
  "www.criterionchannel.com": true,
  "mubi.com": true,
  "www.mubi.com": true,
  "www.kanopy.com": true,
  "www.hoopladigital.com": true,
  "athome.fandango.com": true,
  "www.fandango.com": true,
  "www.tntdrama.com": true,
  "www.tbs.com": true,
  "www.trutv.com": true,
  "watch.sling.com": true,
  "www.sling.com": true,
  "www.fubo.tv": true,
  "therokuchannel.roku.com": true,
  "www.bbc.co.uk": true,
  "www.channel4.com": true,
  "www.itv.com": true,
  "www.canalplus.com": true,
  "www.crave.ca": true,
  "www.stan.com.au": true,
  "www.binge.com.au": true,
  "www.wowtv.de": true,
  "www.rtlplus.com": true,
  "www.movistarplus.es": true,
  "www.filmin.es": true,
  "www.dr.dk": true,
  "play.tv2.dk": true,
  "www.viaplay.dk": true,
  "www.globoplay.globo.com": true,
  "globoplay.globo.com": true,
  "video.unext.jp": true,
  "www.hulu.jp": true
}

var MDBLIST_PREFS_URL = "https://mdblist.com/preferences/"

function toArray(val) {
  if (!val) return []
  if (Array.isArray(val)) return val
  if (typeof val.length === "number") {
    var out = []
    for (var i = 0; i < val.length; i++) out.push(val[i])
    return out
  }
  return []
}

function mergeInlineSettings(current, patch) {
  var next = {}
  if (current && typeof current === "object") {
    var ks = Object.keys(current)
    for (var i = 0; i < ks.length; i++) next[ks[i]] = current[ks[i]]
  }
  if (patch && typeof patch === "object") {
    var pk = Object.keys(patch)
    for (var j = 0; j < pk.length; j++) next[pk[j]] = patch[pk[j]]
  }
  return next
}

function normalizeCountry(raw) {
  var c = String(raw || "US").trim().toUpperCase()
  for (var i = 0; i < SUPPORTED_COUNTRIES.length; i++) {
    if (SUPPORTED_COUNTRIES[i] === c) return c
  }
  return "US"
}

function truncateText(text, maxLen) {
  var s = String(text === undefined || text === null ? "" : text).replace(/\s+/g, " ").trim()
  var lim = Math.max(8, Number(maxLen) || 80)
  if (s.length > lim) return s.slice(0, lim - 1) + "…"
  return s
}

function neutralizeMarkup(text) {
  return String(text === undefined || text === null ? "" : text)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
}

function sanitizeWebUrl(rawUrl) {
  var s = String(rawUrl || "").trim()
  if (!s || s.length > 600) return ""
  if (/[\x00-\x1f\x7f\s"'<>`\\;|$]/.test(s)) return ""
  var m = /^https:\/\/([^\/:?#@]+)(?:[:\/?#]|$)/i.exec(s)
  if (!m) return ""
  var host = m[1].toLowerCase()
  if (!ALLOWED_WEB_HOSTS[host]) return ""
  var authEnd = s.indexOf("/", 8)
  var authority = authEnd === -1 ? s.slice(8) : s.slice(8, authEnd)
  if (authority.indexOf("@") !== -1) return ""
  return s
}

function formatRuntime(minutes) {
  var m = Math.round(Number(minutes) || 0)
  if (m <= 0) return ""
  if (m < 60) return String(m) + "m"
  var h = Math.floor(m / 60)
  var rem = m % 60
  return rem > 0 ? (String(h) + "h " + String(rem) + "m") : (String(h) + "h")
}

function formatVotes(votes) {
  var n = Number(votes) || 0
  if (n <= 0) return ""
  if (n >= 1000000) return (Math.round(n / 100000) / 10).toFixed(1) + "M"
  if (n >= 1000) return Math.round(n / 1000) + "K"
  return String(n)
}

function rtBadgeKind(rtCritics) {
  if (rtCritics === null || rtCritics === undefined || rtCritics === "") return "rt_none"
  var n = Number(rtCritics)
  if (isNaN(n)) return "rt_none"
  return n >= 60 ? "rt_fresh" : "rt_rotten"
}

function rtScoreColor(rtCritics, fallbackColor) {
  var k = rtBadgeKind(rtCritics)
  if (k === "rt_fresh") return "#fa320a"
  if (k === "rt_rotten") return "#84cc16"
  return fallbackColor || "#7c89a1"
}

function metascoreColor(score) {
  var n = Number(score)
  if (isNaN(n) || score === null || score === undefined) return "#64748b"
  if (n >= 61) return "#22c55e"
  if (n >= 40) return "#eab308"
  return "#ef4444"
}

function buildDemoState() {
  return {
    hasMdblistKey: false,
    country: "US",
    searchQuery: "dune",
    searchResults: [
      { imdbId: "tt15239678", title: "Dune: Part Two", type: "movie", year: "2024", cast: "Timothée Chalamet, Zendaya" },
      { imdbId: "tt1160419", title: "Dune", type: "movie", year: "2021", cast: "Timothée Chalamet, Rebecca Ferguson" },
      { imdbId: "tt10466872", title: "Dune: Prophecy", type: "series", year: "2024–", cast: "Emily Watson, Olivia Williams" }
    ],
    selected: {
      ok: true,
      imdbId: "tt15239678",
      title: "Dune: Part Two",
      type: "movie",
      year: "2024",
      runtimeMin: 167,
      seasons: 0,
      imdbRating: "8.4",
      imdbVotes: 612000,
      rtCritics: 92,
      rtAudience: 95,
      metascore: 79,
      genres: ["Action", "Adventure", "Drama"],
      directors: ["Denis Villeneuve"],
      cast: ["Timothée Chalamet", "Zendaya", "Rebecca Ferguson", "Javier Bardem"],
      plot: "Paul Atreides unites with Chani and the Fremen while seeking revenge against the conspirators who destroyed his family.",
      imdbUrl: "https://www.imdb.com/title/tt15239678/",
      rtUrl: "https://www.rottentomatoes.com/m/dune_part_two",
      justwatchUrl: "https://www.justwatch.com/us/movie/dune-part-two-2023",
      country: "US",
      watchStream: [
        { brand: "max", name: "HBO Max", kind: "stream", price: "", url: "https://play.hbomax.com/show/f0a4f239-0b57-47e2-a39a-54fb96925e61" },
        { brand: "youtube_tv", name: "YouTube TV", kind: "stream", price: "", url: "https://tv.youtube.com/browse/UCaA-mkSqDa03ajlTEJzHa5w" }
      ],
      watchRentBuy: [
        { brand: "prime", name: "Prime Video", kind: "rent", price: "$4.99", url: "https://watch.amazon.com/detail?gti=amzn1.dv.gti.9392c069-96f9-421b-ac7a-275308e1327a" },
        { brand: "apple_tv", name: "Apple TV", kind: "rent", price: "$5.99", url: "https://tv.apple.com/us/movie/dune-part-two/umc.cmc.363aycnv6vy9qgekvew6fveb9" },
        { brand: "plex", name: "Plex", kind: "rent", price: "$4.99", url: "https://watch.plex.tv/movie/dune-part-two-2024" }
      ],
      hasMdblistKey: true
    },
    history: [
      { imdbId: "tt15239678", title: "Dune: Part Two", type: "movie", year: "2024", runtimeMin: 167, imdbRating: "8.4", rtCritics: 92 },
      { imdbId: "tt1375666", title: "Inception", type: "movie", year: "2010", runtimeMin: 148, imdbRating: "8.8", rtCritics: 87 },
      { imdbId: "tt11280740", title: "Severance", type: "series", year: "2022–", runtimeMin: 49, imdbRating: "8.6", rtCritics: 97 },
      { imdbId: "tt6751668", title: "Parasite", type: "movie", year: "2019", runtimeMin: 132, imdbRating: "8.5", rtCritics: 99 }
    ]
  }
}
