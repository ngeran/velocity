// theme-store.test.mjs — node checks for theme-store.mjs (S14b): the
// custom-theme store is a live file. Pins the pre-fix failure (a boot-time
// snapshot that every save rewrote from memory) right next to the sequencer
// that replaces it, then drives the sequencer through the interleavings it
// exists for: own-write echoes, a change landing mid-read, a missing or broken
// store, a failed or limited read, a failed write.
import { strict as assert } from "node:assert"
import {
    createSync, request, refresh, settle, fileChanged, readDone, loadDone, writeDone,
    fingerprint, parseStore, isStale, find, upsert, remove, nextCopyName
} from "./theme-store.mjs"

let n = 0
const ok = (name, fn) => { fn(); n++; console.log("  ok " + name) }

const A  = { name: "A",  colors: { background: "#000000" } }
const B  = { name: "B",  colors: { background: "#111111" } }
const B2 = { name: "B2", colors: {} }
const C  = { name: "C",  colors: {} }
const D  = { name: "D",  colors: {} }
const store = (...entries) => JSON.stringify(entries)
const names = list => list.map(e => e.name)
const dos = steps => (steps || []).map(s => s.do)
const count = (log, step) => log.filter(x => x === step).length

// ---------------------------------------------------------------------------
// The QML side, faked: a disk (null = no file) and completions fired by hand,
// in the order the event loop would deliver them. run() IS _storeRun, step for
// step — and it asserts the one invariant the whole design exists for.
// ---------------------------------------------------------------------------
function shell(disk) {
    const s = createSync()
    const w = { s, disk, log: [], seen: 0, pendingRead: undefined }

    w.run = steps => {
        for (const st of steps || []) {
            w.log.push(st.do)
            if (st.do === "write") {
                assert.ok(w.seen >= 1, "INVARIANT: a write needs a completed look since the previous write")
                w.seen = 0
            } else if (st.do === "read") {
                w.pendingRead = w.disk   // a read sees what is there when it starts
            } else if (st.do === "call") {
                st.fn()
            }
        }
        // as _storeRun does: a bare `then` starts nothing in flight
        if (s.phase === "idle" && s.queue.length > 0) w.run(settle(s))
    }
    w.read = () => { w.seen++; return w.run(readDone(s, w.pendingRead)) }
    w.load = () => { w.seen++; return w.run(loadDone(s, w.disk === null ? "" : w.disk, false)) }
    w.write = ok2 => { if (ok2) w.disk = s.text; return w.run(writeDone(s, ok2)) }
    // Let every in-flight op finish; the watch echoes each write back.
    w.settle = () => {
        for (let guard = 0; guard < 100; guard++) {
            if (s.phase === "read") w.read()
            else if (s.phase === "load") w.load()
            else if (s.phase === "write") { w.disk = s.text; w.run(fileChanged(s)); w.write(true) }
            else break
        }
        assert.equal(s.phase, "idle", "settle: still busy")
    }
    w.run(refresh(s))   // Component.onCompleted → loadCustomThemes()
    w.settle()
    return w
}

// ---------------------------------------------------------------------------
// The store's bytes
// ---------------------------------------------------------------------------
ok("fingerprint: one comparable form for every reader (trimmed; nothing read = \"\")", () => {
    assert.equal(fingerprint(null), "")
    assert.equal(fingerprint(undefined), "")
    assert.equal(fingerprint("  [..]\n\n"), "[..]")
    assert.equal(fingerprint('[{"name":"A"}]\n'), '[{"name":"A"}]')   // the loader's trailing newline
})

ok("parseStore: a list parses and keeps every key of an entry", () => {
    const r = parseStore('[{"name":"A","colors":{"background":"#000000"},"author":"me"}]')
    assert.equal(r.ok, true)
    assert.deepEqual(names(r.list), ["A"])
    assert.equal(r.list[0].author, "me")
    assert.deepEqual(Object.keys(r.list[0]), ["name", "colors", "author"])
})

ok("parseStore: empty, missing and blank are not a store", () => {
    assert.equal(parseStore("").ok, false)
    assert.equal(parseStore(null).ok, false)
    assert.equal(parseStore("  \n ").ok, false)
})

ok("parseStore: a truncated file (an editor mid-write) is not a store", () => {
    assert.equal(parseStore('[{"name":"A"},{"name"').ok, false)
})

ok("parseStore: a JSON value that is not a list is not a store", () => {
    // PRE-FIX the loader answered [] here: one stray "{}" on disk blanked every
    // saved palette in memory, and the next save persisted the blank.
    const r = parseStore('{"name":"A"}')
    assert.equal(r.ok, false)
    assert.equal(parseStore('"themes"').ok, false)
    assert.equal(parseStore("42").ok, false)
})

ok("parseStore: an entry without a string name is skipped, not passed on", () => {
    // PRE-FIX every element was kept — the next save's filter() read .name of a null.
    const r = parseStore('[null, "x", 7, {"colors":{}}, {"name":""}, {"name":"ok","colors":{}}]')
    assert.equal(r.ok, true)
    assert.deepEqual(names(r.list), ["ok"])
})

ok("isStale: unknown memory or an unknown file always counts as stale", () => {
    assert.equal(isStale("x", null), true)
    assert.equal(isStale(null, "x"), true)
    assert.equal(isStale("x", "x"), false)
    assert.equal(isStale("x", "y"), true)
})

// ---------------------------------------------------------------------------
// The list edits
// ---------------------------------------------------------------------------
ok("upsert: the entry goes first and the earlier one of that name is gone", () => {
    const list = [A, B, C]
    const next = upsert(list, { name: "B", colors: { background: "#ffffff" } })
    assert.deepEqual(names(next), ["B", "A", "C"])
    assert.equal(next[1].colors.background, "#ffffff")
    assert.deepEqual(names(list), ["A", "B", "C"])   // the input is never mutated
    assert.deepEqual(names(upsert(list, D)), ["D", "A", "B", "C"])
})

ok("remove / find: by name, a new list, the input untouched", () => {
    const list = [A, B, C]
    assert.deepEqual(names(remove(list, "B")), ["A", "C"])
    assert.deepEqual(names(remove(list, "nope")), ["A", "B", "C"])
    assert.deepEqual(names(list), ["A", "B", "C"])
    assert.equal(find(list, "C"), C)
    assert.equal(find(list, "nope"), null)
})

ok("nextCopyName: \"<name> copy\", numbered from 2 while the name is taken", () => {
    assert.equal(nextCopyName([A], "Sumi"), "Sumi copy")
    assert.equal(nextCopyName([A, { name: "Sumi copy" }], "Sumi"), "Sumi copy 2")
    assert.equal(nextCopyName([A, { name: "Sumi copy" }, { name: "Sumi copy 2" }], "Sumi"), "Sumi copy 3")
    assert.equal(nextCopyName([A], ""), "theme copy")
    assert.equal(nextCopyName([A], "constructor"), "constructor copy")
})

// ---------------------------------------------------------------------------
// The bug (PLAN S14b): a theme added to the store on disk is "unknown" until a
// restart and is dropped by the next write.
// ---------------------------------------------------------------------------
// The code this step replaces — ThemeService.qml before S14b, verbatim in spirit.
function preFixLoad(raw) {   // old customLoader.onDone: ran once, at boot
    try {
        const arr = JSON.parse(raw.trim())
        return Array.isArray(arr) ? arr : []
    } catch (e) { return null }   // "no/invalid file yet" → memory untouched
}
function preFixSave(memory, entry) {   // old saveCustomTheme: rewrite the store FROM MEMORY
    return [entry].concat(memory.filter(function(e) { return e.name !== entry.name }))
}
function preFixApply(memory, name) {   // old applyCustomTheme: in-memory lookup only
    for (const e of memory) if (e.name === name) return e
    return null
}

ok("PRE-FIX REFERENCE — the boot snapshot drops a theme added on disk (the failure itself)", () => {
    const memory = preFixLoad(store(A))
    // A theme is added to the store on disk. Nothing re-reads it.
    assert.equal(preFixApply(memory, "B"), null)                       // apply by name → unknown
    const onNextWrite = JSON.stringify(preFixSave(memory, C))          // …then the user saves another
    assert.deepEqual(names(JSON.parse(onNextWrite)), ["C", "A"])       // …and B is gone from the store
    assert.deepEqual(preFixLoad("{}"), [])                             // a non-list store blanked memory
})

ok("FIX — added on disk, applied by name, another saved: BOTH are in the store", () => {
    const w = shell(store(A))
    assert.deepEqual(names(w.s.list), ["A"])
    w.disk = store(A, B)                                  // added on disk; the watch never fired

    let applied = null
    w.run(request(w.s, { then: () => { applied = find(w.s.list, "B") } }))   // applyCustomTheme("B")
    w.settle()
    assert.ok(applied, "applied by name without a restart")

    w.run(request(w.s, { mutate: l => upsert(l, C) }))           // saveCustomTheme("C")
    w.settle()
    assert.deepEqual(names(JSON.parse(w.disk)), ["C", "A", "B"])
})

// ---------------------------------------------------------------------------
// The sequencing
// ---------------------------------------------------------------------------
ok("a batch takes its own look at the file first — the last read may be old", () => {
    const w = shell(store(A))
    w.disk = store(A, B)                                  // added on disk; NO watch event
    const steps = w.run(request(w.s, { mutate: l => upsert(l, C) }))
    assert.deepEqual(dos(steps), ["read"])                 // not a write from memory
    w.settle()
    const log = w.log.slice(2)                            // after the boot's [load, read]
    assert.deepEqual(log.slice(0, 3), ["read", "load", "write"])   // look → level → write
    assert.deepEqual(names(JSON.parse(w.disk)), ["C", "A", "B"])
})

ok("the service's own write is not an external change: one look, no reload", () => {
    const w = shell(store(A))
    const from = w.log.length
    w.run(request(w.s, { mutate: l => upsert(l, C) }))
    w.settle()
    assert.deepEqual(w.log.slice(from), ["read", "write", "read"])
    assert.deepEqual(names(w.s.list), ["C", "A"])
})

ok("a second edit waits until the first write has been looked at again", () => {
    const w = shell(store(A))
    w.run(request(w.s, { mutate: l => upsert(l, C) }))      // the batch's look…
    w.read()                                               // …then C is written (in flight)
    assert.equal(w.s.phase, "write")
    w.run(fileChanged(w.s))                                // the mv landed: the watch fires first
    assert.equal(w.run(request(w.s, { mutate: l => upsert(l, D) })), null)   // queued, NOT written
    w.write(true)                                          // then the process exits
    assert.equal(w.s.phase, "read", "a fresh look comes first")
    w.read()
    assert.equal(w.s.phase, "write", "then the second write")
    w.settle()
    assert.deepEqual(names(JSON.parse(w.disk)), ["D", "C", "A"])
})

ok("a change that lands WHILE a read is running is not lost", () => {
    const w = shell(store(A))
    w.run(request(w.s, { mutate: l => upsert(l, C) }))      // the look starts: file still == memory
    assert.equal(w.s.phase, "read")
    w.disk = store(A, B)                                   // …and NOW a theme lands on disk
    w.run(fileChanged(w.s))                                // the watch fires; FileView folds it into the running read
    assert.equal(w.s.phase, "read")
    w.read()                                               // that read answers with the OLD bytes
    assert.equal(w.s.phase, "read", "an answer older than the event is not trusted")
    w.settle()
    assert.deepEqual(names(JSON.parse(w.disk)), ["C", "A", "B"])
})

ok("a burst of changes costs two reads and one load — not one fork per event", () => {
    const w = shell(store(A))
    const from = w.log.length
    w.disk = store(A, B);     w.run(fileChanged(w.s))
    w.disk = store(A, B, B2); w.run(fileChanged(w.s))
    w.run(fileChanged(w.s))
    w.settle()
    const log = w.log.slice(from)
    assert.equal(count(log, "read"), 2)
    assert.equal(count(log, "load"), 1)
    assert.equal(count(log, "write"), 0)
    assert.deepEqual(names(w.s.list), ["A", "B", "B2"])
})

ok("a name that is nowhere costs one look, runs once, never loops", () => {
    const w = shell(store(A))
    const from = w.log.length
    let called = 0
    w.run(request(w.s, { then: () => { called++ } }))
    w.settle()
    assert.deepEqual(w.log.slice(from), ["read", "call"])
    assert.equal(called, 1)
    assert.equal(find(w.s.list, "nope"), null)
})

ok("no store yet: boot does not loop, and the first save creates the file", () => {
    const s = createSync()
    assert.deepEqual(dos(refresh(s)), ["load"])
    assert.deepEqual(dos(loadDone(s, "", false)), ["read"])   // the cat failed; nothing is re-read forever
    assert.equal(readDone(s, null), null)                     // the FileView agrees: no file
    assert.deepEqual(s.list, [])

    const w = { s, disk: null, log: [], seen: 1, pendingRead: undefined }
    w.run = steps => { for (const st of steps || []) { w.log.push(st.do) } }
    assert.deepEqual(dos(request(s, { mutate: l => upsert(l, C) })), ["read"])
    assert.deepEqual(dos(readDone(s, null)), ["write"])
    assert.deepEqual(s.list, [C])
    assert.equal(writeDone(s, true)[0].do, "read")
})

ok("a store that does not parse is replaced — never used to blank the list", () => {
    const w = shell(store(A))
    w.disk = '[{"name":"A"},{"name"'                        // truncated by an external editor
    w.run(request(w.s, { mutate: l => upsert(l, C) }))
    w.settle()
    assert.deepEqual(names(w.s.list), ["C", "A"])           // A survived the bad read
    assert.deepEqual(names(JSON.parse(w.disk)), ["C", "A"])
})

ok("a loader that hit its limit does not hang the queue: memory stands, the write runs", () => {
    const w = shell(store(A))
    w.disk = store(A, B)
    w.run(request(w.s, { mutate: l => upsert(l, C) }))
    w.read()                                               // stale → the loader starts
    assert.equal(w.s.phase, "load")
    const steps = w.run(loadDone(w.s, "", true))            // …and gives up
    assert.deepEqual(dos(steps), ["write"])
    assert.deepEqual(names(w.s.list), ["C", "A"])           // B unknown: the read said nothing
    w.settle()
})

ok("a failed write levels memory with the bytes the file kept; the edit stays", () => {
    const w = shell(store(A))
    const before = w.s.text
    w.run(request(w.s, { mutate: l => upsert(l, C) }))
    w.read()                                               // → the write is in flight
    assert.equal(w.s.text, JSON.stringify([C, A]))
    const steps = w.write(false)
    assert.equal(w.s.text, before)                         // the file still holds these
    assert.deepEqual(names(w.s.list), ["C", "A"])
    assert.deepEqual(dos(steps), ["read"])                 // …and the next batch still looks first
})

ok("loadCustomThemes() during a write runs after it, never under it", () => {
    const w = shell(store(A))
    w.run(request(w.s, { mutate: l => upsert(l, C) }))
    w.read()                                               // → the write is in flight
    assert.equal(w.run(refresh(w.s)), null)
    assert.deepEqual(dos(w.write(true)), ["load"])          // first thing after the write
    w.load()
    assert.deepEqual(names(w.s.list), ["C", "A"])
    w.settle()
})

ok("a load levels memory with what was OBSERVED — odd whitespace cannot loop", () => {
    const w = shell(store(A))
    w.disk = "\n" + store(A, B) + "\n\n"                    // odd bytes on disk
    w.run(request(w.s, { then: () => {} }))
    w.read()                                               // observed → differs → load
    assert.equal(w.s.phase, "load")
    assert.deepEqual(dos(w.load()), ["call"])              // level now: the edit runs, nothing re-reads
    assert.deepEqual(names(w.s.list), ["A", "B"])
})

ok("a bare `then` ahead of an edit does not leave that edit waiting", () => {
    const w = shell(store(A))
    w.run(request(w.s, { then: () => {} }))                // apply-by-name (miss) while…
    w.run(request(w.s, { mutate: l => upsert(l, C) }))     // …a save queues behind it
    w.settle()
    assert.deepEqual(names(JSON.parse(w.disk)), ["C", "A"])
    assert.equal(w.s.queue.length, 0)
})

ok("a long mixed run keeps the invariant and lands every edit in order", () => {
    const w = shell(store(A))
    w.run(request(w.s, { mutate: l => upsert(l, C) }))     // 1. save C (look in flight)
    w.disk = store(B, A); w.run(fileChanged(w.s))           // 2. the file moves under that look
    w.run(request(w.s, { mutate: l => remove(l, "A") }))   // 3. delete A
    w.run(request(w.s, { then: () => {} }))                // 4. apply by name
    w.run(refresh(w.s))                                     // 5. loadCustomThemes()
    w.read(); w.load()
    w.run(request(w.s, { mutate: l => upsert(l, D) }))     // 6. save D
    w.settle()
    assert.equal(w.s.phase, "idle")
    assert.equal(w.s.queue.length, 0)
    assert.deepEqual(names(w.s.list), ["D", "C", "B"])     // the reload brought B; A is gone
    assert.deepEqual(names(JSON.parse(w.disk)), names(w.s.list))
    // no two writes without a completed look between them (also asserted per step)
    const log = w.log.slice(2)
    for (let i = 1; i < log.length; i++) assert.ok(!(log[i] === "write" && log[i - 1] === "write"), "write,write at " + i)
})

console.log(`theme-store.test: ${n} passed`)
