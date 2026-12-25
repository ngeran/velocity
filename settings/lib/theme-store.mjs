// theme-store.mjs — the pure core of the custom-theme store sync (S14b).
// =============================================================================
// ThemeService keeps the user's saved palettes in custom-themes.json as
// [{ name, colors, … }]. That list used to be a boot-time snapshot: read once,
// then every save / delete / clone / import rewrote the FILE from the list in
// memory — so a theme added on disk stayed "unknown" until a restart, and was
// dropped by the next write.
//
// Pure (no Qt, no I/O); node-tested in theme-store.test.mjs. Three groups:
//   • the store's bytes   fingerprint / parseStore / isStale
//   • the list edits      find / upsert / remove / nextCopyName — each returns
//                         a NEW list; the old one is never mutated
//   • the sequencing      createSync() — a small reducer. QML reports what
//                         happened and gets back the steps to run; it never
//                         decides on its own.
//
// THE RULE THE SEQUENCER ENFORCES
//   No write is built from a list that is older than the file.
//   • At most ONE read / load / write is in flight.
//   • A batch of edits first takes its own look at the file (a read), whatever
//     an earlier look said — the watch may have dropped the event.
//   • If those bytes differ from the bytes memory was built from, the bounded
//     loader re-reads, and the edits are applied to THAT list.
//   • A write moves the file, so the next batch looks again.
//   • A lookup (a bare `then`) never waits for OUR write: the list being
//     written is what the file holds the moment the mv lands.
//
//   step   what QML runs                     answered by
//   read   storeWatcher.reload()             readDone(text | null)  — FileView
//          re-reads BY PATH on a thread pool (zero forks) and re-arms the watch
//   load   customLoader.run()                loadDone(out, failed) — the bounded `cat`
//   write  _atomicWrite(text)                writeDone(ok)
//   call   op.then() — nothing; runs once the op's mutation is in the list.
//          It is always the LAST step of a batch: a callback may queue more.
//
//   THREE FACTS ABOUT FileView (Quickshell 0.3.2, read from its source and
//   measured) that the QML side is written against:
//   • A read is answered by the FileView's `loaded` / `loadFailed` signals —
//     NOT by textChanged, which is emitted only when the bytes CHANGED. Most
//     looks change nothing; answering them from textChanged would park the
//     sequencer in "read" forever.
//   • Its own startup read (preload) also answers `loaded`: an answer nobody
//     asked for still counts as a look (readDone accepts it in any phase).
//   • With watchChanges on, the watch covers the file AND its parent
//     directory: an in-place edit, a tmp+mv create, a tmp+mv rename-over and
//     a deletion all raise fileChanged here.
//
// After running a batch QML calls settle() once, so an edit queued behind a
// bare `then` (which starts nothing in flight) is not left waiting.
//
// VOCABULARY (the reducer's fields)
//   list     the in-memory store; QML mirrors it to ThemeService.customThemes
//   text     the store bytes `list` was last reconciled with — our own write,
//            or what was observed when the loader ran. null until the first load.
//   disk     the bytes seen by the last completed read that is YOUNGER than the
//            file's last change. null = nobody has looked since it moved.
//   phase    idle | read | load | write — which single op is in flight
//   dirty    the file moved while a read was running: that read is already old
//   wanted   a bare refresh (loadCustomThemes) is due
// =============================================================================

// ---------------------------------------------------------------------------
// The store's bytes
// ---------------------------------------------------------------------------

// The comparable form of one read: trimmed text, "" when nothing could be
// read (no file). The same function is applied to the FileView's text, the
// loader's output and our own write, so three readers agree on "equal".
export function fingerprint(raw) {
    return (raw === null || raw === undefined) ? "" : String(raw).trim();
}

// One raw read → { ok, list } or { ok: false, reason }.
//
// Only a store that PARSES ever replaces the list in memory: empty, missing,
// truncated (mid-write by an external editor) and hand-broken JSON are all
// "not ok" and leave the list alone. The pre-fix loader took any JSON value
// and answered [] for a non-array — a store holding `{}` blanked every saved
// palette in memory, and the next save persisted that.
export function parseStore(raw) {
    const s = fingerprint(raw);
    if (s.length === 0) return { ok: false, reason: "empty" };

    let arr;
    try {
        arr = JSON.parse(s);
    } catch (e) {
        return { ok: false, reason: "unparseable" };
    }
    if (!Array.isArray(arr)) return { ok: false, reason: "not-a-list" };

    // A card, a save and a delete all read `.name`: an entry without a string
    // name (a null, a bare string, a typo) is not a theme. It is skipped here
    // instead of being passed on to throw in the next filter().
    const list = [];
    for (let i = 0; i < arr.length; i++) {
        const e = arr[i];
        if (e && typeof e === "object" && typeof e.name === "string" && e.name.length > 0) {
            list.push(e);
        }
    }
    return { ok: true, list: list };
}

// Does the observed file say something memory does not know?
// disk: a fingerprint; text: the bytes memory was reconciled with (null = none yet).
export function isStale(disk, text) {
    return text === null || disk === null || disk !== text;
}

// ---------------------------------------------------------------------------
// The list edits — pure: a new list comes back, the input is left alone
// ---------------------------------------------------------------------------

// The entry called `name`, or null.
export function find(list, name) {
    for (let i = 0; i < list.length; i++) {
        if (list[i] && list[i].name === name) return list[i];
    }
    return null;
}

// Put an entry first and drop any earlier entry of the same name — the one
// rule behind save, clone and import (save dedupes by name).
export function upsert(list, entry) {
    const out = [entry];
    for (let i = 0; i < list.length; i++) {
        if (!list[i] || list[i].name !== entry.name) out.push(list[i]);
    }
    return out;
}

// Every entry but the one called `name`.
export function remove(list, name) {
    return list.filter(function(e) { return !e || e.name !== name; });
}

// "<name> copy", numbered from 2 while the name is taken.
export function nextCopyName(list, name) {
    const base = (name || "theme") + " copy";
    const taken = Object.create(null);
    for (let i = 0; i < list.length; i++) taken[list[i].name] = true;

    let n = base;
    let k = 2;
    while (taken[n]) {
        n = base + " " + k;
        k++;
    }
    return n;
}

// ---------------------------------------------------------------------------
// The sequencing — a reducer: every call returns the next batch of steps
// (an array, or null when there is nothing to do)
// ---------------------------------------------------------------------------

export function createSync() {
    return {
        list: [],
        text: null,
        disk: null,
        phase: "idle",
        dirty: false,
        wanted: false,
        prevText: null,   // what `text` was before the write in flight
        queue: []         // [{ mutate?(list) → list, then?() }]
    };
}

function startLoad(s) {
    s.phase = "load";
    return [{ do: "load" }];
}

// One turn: start the single op that may run now, or apply the next edit.
function pump(s) {
    // A read / load / write is in flight: its completion pumps again. Nothing
    // may overtake it — that is the whole sequencing rule. One exception:
    // a lookup may run behind OUR write. That list is what the file holds the
    // moment the mv lands, so it is never older than the file; an edit (a
    // mutate) still waits, behind the write and the next look.
    if (s.phase !== "idle") {
        if (s.phase === "write") {
            const op = s.queue[0];
            if (op && !op.mutate && op.then) {
                s.queue.shift();
                return [{ do: "call", fn: op.then }];
            }
        }
        return null;
    }

    if (s.wanted) {
        s.wanted = false;
        return startLoad(s);
    }

    // The file moved and nobody has looked since.
    if (s.disk === null) {
        s.phase = "read";
        s.dirty = false;   // the read that starts now covers every event so far
        return [{ do: "read" }];
    }

    // The file says something memory does not know: level with it first — also
    // when nothing is queued (the Themes page and apply-by-name read the list).
    if (isStale(s.disk, s.text)) return startLoad(s);

    const steps = [];
    const op = s.queue.shift();
    if (!op) return null;

    if (op.mutate) {
        s.list = op.mutate(s.list);
        s.prevText = s.text;
        // Our own bytes. The watcher echoes this write back as a change: with
        // `text` set here, that echo reads as "equal" and costs no reload.
        s.text = JSON.stringify(s.list);
        s.phase = "write";
        s.disk = null;   // the file is about to move: the next batch looks again
        steps.push({ do: "write", text: s.text });
    }
    if (op.then) steps.push({ do: "call", fn: op.then });
    return steps.length > 0 ? steps : null;
}

// Queue an edit (or a bare `then` — "run this once the store has been looked
// at") and run what can run now.
//
// A batch that starts here gets its own look: the last read may be arbitrarily
// old, because the watch can have dropped the change. The one lookup that
// does not is a bare `then` arriving behind our own write (see pump).
export function request(s, op) {
    if (op) s.queue.push(op);
    if (s.phase === "idle" && s.queue.length === 1) s.disk = null;
    return pump(s);
}

// loadCustomThemes(): re-read the list through the bounded loader.
export function refresh(s) {
    s.wanted = true;
    return pump(s);
}

// Run what can run now — no new request. QML calls this after a batch that
// started nothing in flight (a bare `then`), so the edit queued behind it
// does not wait for an unrelated event.
export function settle(s) {
    return pump(s);
}

// The FileView reported a change on disk. A read that is running right now
// started before this event, so its bytes may already be old. The same call
// is how QML asks for a look on its own (the card opening): "the file moved
// since anybody looked" is exactly what it says.
export function fileChanged(s) {
    s.disk = null;
    s.dirty = true;
    return pump(s);
}

// A FileView read completed: `raw` is its text, or null when nothing could be
// read (no file yet, deleted, unreadable). Also the answer to the FileView's
// own startup read, which arrives while no read is running.
export function readDone(s, raw) {
    if (s.phase === "read") s.phase = "idle";
    if (s.dirty) return pump(s);   // already old: pump issues a fresh read
    s.disk = fingerprint(raw);
    return pump(s);
}

// The bounded loader completed (or hit its limit: failed — then `raw` is
// whatever there is, and nothing is parsed).
export function loadDone(s, raw, failed) {
    const r = failed ? null : parseStore(raw);
    if (r && r.ok) s.list = r.list;
    // Memory now stands level with the observation that asked for this read —
    // also when nothing could be parsed: the list is KEPT, never blanked, and
    // the next write replaces the bad bytes. Levelling with the observation
    // (not with the loader's own output) is what makes this terminate: the
    // next pump finds disk === text.
    s.text = (s.disk !== null) ? s.disk : fingerprint(raw);
    s.phase = "idle";
    return pump(s);
}

// Our write finished. On failure the file kept its bytes, so memory is level
// with those again (the edit stays in memory, as it always did).
export function writeDone(s, ok) {
    if (!ok) s.text = s.prevText;
    s.phase = "idle";
    return pump(s);
}
