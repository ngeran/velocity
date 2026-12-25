// =============================================================================
// SearchIndex.qml — settings search registry (rows self-register)
// =============================================================================
// The settings dashboard has no central search manifest to keep in sync: every
// searchable ROW registers ITSELF here at creation (Component.onCompleted in
// the shared row components) and unregisters on destruction. A row appears in
// search the moment it exists — reorganizing panes or adding rows needs no
// index edits, which is the whole point of the shape.
//
//   entry = { title, tab, section, keywords, item, key, numeral }
//     title     row label ("LOCK AFTER")
//     tab       nav key: "settings" | "control" | "logs" | "dashboard" | …
//     section   sub-nav key within that tab ("" = tab-level)
//     keywords  extra match terms (hyprctl key paths, synonyms)
//     item      the row Item (highlight target; null for section-level rows)
//     key       dedupe key (seeds only). A pane's own section entry (no
//               key, no item) merges its keywords into the seed of the same
//               place, so every place is listed once
//     numeral   index numeral ("04.3"): a numeral query lands on it
//
// Consumers: the palette in SettingsWindowShell (input + results) and the
// "search" IPC target in shell.qml (scripting/truth probes). The ORDER of the
// hits is search-rank.mjs's business (literal classes first, then guesses).
// =============================================================================

pragma Singleton

import QtQuick

import "../lib/search-rank.mjs" as SearchRank

Item {
    id: root

    // Registry — plain array; reassignments are fine at ~30-entry scale.
    property var entries: []

    // Emitted when the user picks a result; SettingsWindowShell performs the
    // navigation (tab switch + sub-section + highlight flash) — this service
    // stays UI-free.
    signal activated(var entry)

    // Two entries name the same place when tab and section agree.
    function samePlace(a, b) {
        return a.tab === b.tab && a.section === b.section
    }

    // An entry with no Item to highlight names a place: a seed from the
    // shell (_seedSearchCatalog) or a pane's own section entry.
    function isPlaceEntry(e) {
        return e.item === null || e.item === undefined
    }

    function hasKey(e) {
        return e.key !== undefined && e.key !== null && e.key !== ""
    }

    // Adds `from`'s keywords to `into` — a word at a time, never one twice —
    // and refreshes the cached haystack.
    function absorb(into, from) {
        var known = " " + into.hay + " "
        var add = SearchRank.normalize(from.keywords).split(" ").filter(function(w) {
            return w !== "" && known.indexOf(" " + w + " ") === -1
        })
        if (add.length === 0) return
        into.keywords = (into.keywords || "") + " " + add.join(" ")
        SearchRank.cache(into)
    }

    function register(entry) {
        SearchRank.cache(entry)
        if (!isPlaceEntry(entry)) {
            unregister(entry.item)
        } else {
            // One entry per place, whichever order the two arrive in: the
            // keyed one (a seed) is kept and takes the other's keywords; two
            // key-less entries (a pane rebuilt) keep the older one. The
            // numeral stays with the place.
            var incumbent = null
            root.entries = root.entries.filter(function(e) {
                if (!isPlaceEntry(e) || !samePlace(e, entry)) return true
                if (incumbent === null) {
                    incumbent = e
                    return true
                }
                return false
            })
            if (incumbent !== null) {
                if (hasKey(entry) && !hasKey(incumbent)) {
                    absorb(entry, incumbent)
                    root.entries = root.entries.filter(function(e) { return e !== incumbent })
                } else {
                    absorb(incumbent, entry)
                    return
                }
            }
        }
        root.entries = root.entries.concat([entry])
        return
    }

    function unregister(item) {
        if (item === undefined || item === null) return
        root.entries = root.entries.filter(function(e) { return e.item !== item })
    }

    // Ranked matches, best first — search-rank.mjs: every literal class
    // outranks every guess, and an index numeral ("04.3") lands on its own
    // sub-page. Empty query → no results (the palette shows nothing until
    // you type).
    function search(query) {
        return SearchRank.rank(root.entries, query)
    }

    function activate(entry) { root.activated(entry) }
}
