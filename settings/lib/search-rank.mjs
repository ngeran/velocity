// search-rank.mjs — ranks SearchIndex entries for the settings palette.
// Pure (no QML, no I/O) so the ranking is pinned by a plain node test.
//
// The old rank was literal: a query had to be a title prefix, a title
// substring or a keyword substring, so the palette only answered exact
// spelling. Everything LITERAL keeps its class and outranks every GUESS;
// the guesses follow, each scaled by its evidence:
//
//   0   exact title
//   10  title prefix
//   20  title substring (−2 at a word start)
//   30  haystack substring (−2 at a word start)   title + section + keywords
//   --  guesses below --
//   40  synonym — a typed word that an entry's own word stands for
//   50  title fuzzy    (− 9 × the share of the word kept in one streak)
//   60  haystack fuzzy (− 9 × the same)
//
// Lower is better. "Fuzzy" means the query is a subsequence of the text; its
// "streak" is the longest run of adjacent query characters that stays
// adjacent in the text, so a mistyped word ranks by how much of it survived
// intact. A streak of THREE is the least that counts — as the head of the
// word; anywhere else it takes FOUR — and three letters the shortest word
// that goes fuzzy: a d, an n and another d somewhere match nothing, neither
// does the "wi" of "wifi" inside "switcher", nor its "ifi" inside
// "notifications". Because a guess never outranks a literal hit, "cycling"
// lands on WALLPAPERS (its keyword) and not on SETTINGS, whose title merely
// ends in the same "ing". Abbreviations ("kbd") are not guessed — they
// belong in SYNONYMS below.
//
// A query of several words must match them all: its WORST word sets the
// class, the sum of the words breaks ties, then the shorter title, then
// alphabetical.
//
// A numeral is a place, not a search: "04.3" or "4.3" resolves to the one
// sub-page whose registry numeral is 04.3 (CONTROL › AUDIO) and to nothing
// else. Entries carry `numeral` only when seeded from the nav registry.
//
// SearchIndex caches an entry's haystack at register() time (cache());
// rank() builds it on the fly for an uncached entry, so it is safe on any
// array of { title, tab, section, keywords }.

// ---------------------------------------------------------------------------
// Vocabulary
// ---------------------------------------------------------------------------

// Words as the UI writes them → what a user types instead. Keyed on the UI
// word because that is the one an entry's haystack holds; the typed word is
// the one nobody registered. "wifi" and "hdr" are two the palette used to
// answer with nothing. The key is the word a SEED holds ("theme", as in
// "theme color palette"), never the tab key ("themes").
export const SYNONYMS = {
    network:       ["wifi", "wireless", "ethernet"],
    bluetooth:     ["bt"],
    audio:         ["sound", "volume"],
    display:       ["screen", "monitor", "hdr", "brightness", "vrr"],
    plugins:       ["extensions", "widgets"],
    theme:         ["themes", "colors", "dark", "light"],
    wallpapers:    ["background", "backgrounds"],
    keybinds:      ["shortcuts", "hotkeys", "keys"],
    notifications: ["dnd", "alerts"],
    about:         ["health", "diagnostics"],
    bar:           ["dock", "taskbar", "panel"],
    desktop:       ["hyprland", "gaps", "animations"],
    telemetry:     ["lcd", "sensors"],
    logs:          ["journal", "errors"]
}

// The shortest word that goes past the literal classes, the least a fuzzy
// match must keep intact when the streak is the head of the word (three
// adjacent characters), and the least it must keep anywhere else.
const MIN_FUZZY = 3
const MIN_STREAK = 3
const MIN_INNER_STREAK = 4

// ---------------------------------------------------------------------------
// Text helpers
// ---------------------------------------------------------------------------

// Lowercase; every run of non-alphanumerics is one space; trimmed. Titles,
// sections and keywords are ASCII by contract (nav-registry.mjs), so this is
// the one spelling of a word everywhere below.
export function normalize(text) {
    return String(text ?? "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim()
}

// "04.3" | "4.3" | "4.03" → "04.3"; "06" → "06"; anything else → "".
// The major is zero-padded to the registry's two digits, the sub is not.
// Reads the RAW query — normalize() would turn the dot into a space. "04."
// (typed on the way to "04.3") already names the tab.
export function numeralKey(query) {
    const raw = String(query ?? "").replace(/\s+/g, "")
    const m = /^(\d{1,2})(?:\.(\d{1,2})?)?$/.exec(raw)
    if (!m) return ""
    const major = m[1].padStart(2, "0")
    return m[2] === undefined ? major : major + "." + Number(m[2])
}

function haystackOf(entry) {
    return normalize([entry.title, entry.section, entry.keywords]
        .filter(part => part !== undefined && part !== null && part !== "")
        .join(" "))
}

// Stores the lowercase title and haystack on the entry, so register() pays
// for them once and every keystroke ranks on plain strings.
export function cache(entry) {
    if (!entry) return entry
    entry.hayTitle = normalize(entry.title)
    entry.hay = haystackOf(entry)
    return entry
}

// Longest common substring of the two (classic O(k·n) table, one row kept).
function streak(word, text) {
    let best = 0
    let prev = new Array(text.length + 1).fill(0)
    for (let i = 1; i <= word.length; i++) {
        const cur = [0]
        for (let j = 1; j <= text.length; j++) {
            cur[j] = word[i - 1] === text[j - 1] ? prev[j - 1] + 1 : 0
            if (cur[j] > best) best = cur[j]
        }
        prev = cur
    }
    return best
}

// Length of the longest HEAD of the word that the text contains as-is: a
// mistyped word keeps its first letters ("relx" keeps "rel"); "xloa" and the
// "ifi" of "wifi" inside "notifications" keep none.
function headOf(word, text) {
    for (let k = word.length; k > 0; k--)
        if (text.includes(word.slice(0, k))) return k
    return 0
}

function hasWord(text, word) {
    return (" " + text + " ").indexOf(" " + word + " ") !== -1
}

// 40 when the typed word names one of the haystack's words: the exact
// synonym, or (three characters or more) its prefix ("wire" → wireless).
function synonymScore(word, hay) {
    if (!hay) return null
    const groups = Object.keys(SYNONYMS)
    for (let i = 0; i < groups.length; i++) {
        const alts = SYNONYMS[groups[i]]
        const typed = alts.includes(word) ||
            (word.length >= MIN_FUZZY && alts.some(alt => alt.startsWith(word)))
        if (typed && hasWord(hay, groups[i])) return 40
    }
    return null
}

// ---------------------------------------------------------------------------
// Scoring
// ---------------------------------------------------------------------------

// A fuzzy hit scores its class less the share of the word that survived:
// "keybnds" against "keybinds" keeps 4 of 7 letters in one streak. Three in
// a row count only as the head of the word; further in, it takes four.
function fuzzyScore(base, word, text) {
    const st = streak(word, text)
    if (st < MIN_STREAK) return null
    if (st < MIN_INNER_STREAK && headOf(word, text) < MIN_STREAK) return null
    return base - Math.round(9 * st / word.length)
}

// Best class of one query word against one entry; null = no match. Literal
// classes first and one of them ends the search: no guess outranks a hit.
function wordScore(word, title, hay) {
    if (word === "") return null
    if (title === word) return 0
    const at = title.indexOf(word)
    if (at === 0) return 10
    if (at !== -1) return 20 - (title[at - 1] === " " ? 2 : 0)

    const inHay = hay.indexOf(word)
    if (inHay !== -1)
        return 30 - (inHay === 0 || hay[inHay - 1] === " " ? 2 : 0)

    // A short word ("bt") skips the guesses but keeps an exact synonym.
    if (word.length < MIN_FUZZY) return synonymScore(word, hay)
    const syn = synonymScore(word, hay)
    if (syn !== null) return syn
    return bestOf(fuzzyScore(50, word, title), fuzzyScore(60, word, hay))
}

function bestOf(a, b) {
    if (a === null) return b
    if (b === null) return a
    return Math.min(a, b)
}

// Best-first array of the SAME entry objects ([] for a blank query). Never
// mutates the input array.
export function rank(entries, query) {
    const q = normalize(query)
    if (q === "") return []
    const list = Array.from(entries || [])

    const numeral = numeralKey(query)
    if (numeral !== "") {
        const placed = list.filter(e => e && e.numeral === numeral)
        if (placed.length > 0) return placed
    }

    const words = q.split(" ")
    const scored = []
    for (let n = 0; n < list.length; n++) {
        const e = list[n]
        if (!e) continue
        const title = e.hayTitle ?? normalize(e.title)
        const hay = e.hay ?? haystackOf(e)
        let worst = -1
        let sum = 0
        let matched = true
        for (let w = 0; w < words.length; w++) {
            const s = wordScore(words[w], title, hay)
            if (s === null) { matched = false; break }
            if (s > worst) worst = s
            sum += s
        }
        if (matched) scored.push({ entry: e, score: worst, sum, title })
    }
    scored.sort((a, b) =>
        a.score - b.score || a.sum - b.sum ||
        a.title.length - b.title.length ||
        String(a.entry.title).localeCompare(String(b.entry.title)))
    return scored.map(s => s.entry)
}
