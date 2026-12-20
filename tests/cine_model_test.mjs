import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"

const src = fs
  .readFileSync(new URL("../CineModel.js", import.meta.url), "utf8")
  .replace(/^\.pragma library\s*/m, "")

const ctx = {}
vm.runInNewContext(src, ctx)

// 1. Runtime formatting
assert.equal(ctx.formatRuntime(167), "2h 47m")
assert.equal(ctx.formatRuntime(120), "2h")
assert.equal(ctx.formatRuntime(49), "49m")
assert.equal(ctx.formatRuntime(0), "")

// 2. Vote count formatting
assert.equal(ctx.formatVotes(1450000), "1.5M")
assert.equal(ctx.formatVotes(612000), "612K")
assert.equal(ctx.formatVotes(0), "")

// 3. Rotten Tomatoes Fresh / Rotten / None classification
assert.equal(ctx.rtBadgeKind(92), "rt_fresh")
assert.equal(ctx.rtBadgeKind(60), "rt_fresh")
assert.equal(ctx.rtBadgeKind(59), "rt_rotten")
assert.equal(ctx.rtBadgeKind(null), "rt_none")
assert.equal(ctx.rtBadgeKind(undefined), "rt_none")

// 4. Metascore traffic-light colors
assert.equal(ctx.metascoreColor(79), "#22c55e")
assert.equal(ctx.metascoreColor(52), "#eab308")
assert.equal(ctx.metascoreColor(28), "#ef4444")

// 5. Strict web URL allowlist & markup neutralization
assert.equal(ctx.sanitizeWebUrl("https://www.imdb.com/title/tt15239678/"), "https://www.imdb.com/title/tt15239678/")
assert.equal(ctx.sanitizeWebUrl("https://www.rottentomatoes.com/m/dune_part_two"), "https://www.rottentomatoes.com/m/dune_part_two")
assert.equal(ctx.sanitizeWebUrl("https://play.hbomax.com/show/f0a4f239"), "https://play.hbomax.com/show/f0a4f239")
assert.equal(ctx.sanitizeWebUrl("https://www.netflix.com/title/70143836"), "https://www.netflix.com/title/70143836")
assert.equal(ctx.sanitizeWebUrl("https://tv.apple.com/us/movie/dune"), "https://tv.apple.com/us/movie/dune")
assert.equal(ctx.sanitizeWebUrl("https://mdblist.com/preferences/"), "https://mdblist.com/preferences/")
assert.equal(ctx.sanitizeWebUrl("http://www.imdb.com/title/tt15239678/"), "")
assert.equal(ctx.sanitizeWebUrl("https://evil.example/imdb"), "")
assert.equal(ctx.sanitizeWebUrl("https://crunchyroll.pxf.io/click"), "")
assert.equal(ctx.sanitizeWebUrl("https://user:pass@www.imdb.com/"), "")
assert.equal(ctx.neutralizeMarkup("<script>alert(1)</script> & <b>hi</b>"), "&lt;script&gt;alert(1)&lt;/script&gt; &amp; &lt;b&gt;hi&lt;/b&gt;")
assert.equal(ctx.normalizeCountry("fr"), "FR")
assert.equal(ctx.normalizeCountry("zz"), "US")

// 6. Demo state sanity
const demo = ctx.buildDemoState()
assert.equal(demo.selected.title, "Dune: Part Two")
assert.equal(demo.selected.rtCritics, 92)
assert.equal(demo.selected.watchStream.length, 2)
assert.equal(demo.selected.watchRentBuy.length, 3)
assert.equal(demo.history.length, 4)

console.log("cine_model_test.mjs: ALL TESTS PASSED")
