# Lyceum Mediaworks — Developer Notes

**Developer:** Michael Fluharty · **Engineered with:** Claude (Anthropic) · **Started:** 2026-10-06
**Bundle ID:** `com.lyceum.mediaworks` · **Repo:** `github.com/fluhartyml/Lyceum-Mediaworks` (public),
pull-mirrored to Nineveh's Forgejo every 10 minutes
**License:** free and open source — license file not yet chosen (workshop default is GPL v3; his call)

> **This file is living.** Decisions are captured as Michael says them, in his words where his words
> do the work. **Captured is not queued** — nothing here is started unless he says so.

---

## 📥 DROP BOX — for the next Claude

**Michael, 2026-10-06:** *"the developer notes can be living and be a drop file for you to
communicate with future claude."*

Write here what the next session needs and cannot get from the code or git log: what was in
progress, what was promised, what is waiting on him. **Newest on top. Date every entry.** Clear an
entry once it is done, and move anything that became a decision into the sections below.

### 2026-12-19 ~10:0x — 05.021: MEDIA TAB BOTTOM CLEAN; CONNECTION, LAST SYNC AND BUILD IN SETTINGS → ADVANCED → SERVER — built, simulator shakedown passed, NOT yet on any device

- Amber 05.021 (locked Dec 17): the server name, sync time and build box are gone from the bottom of the Media tab, at every text size
  (`LibraryFromMac.swift`: the pinned `LibraryFoot` and the scrolling foot are skipped when `mediaOnly`). Lyceum Library keeps its foot.
- They now live in Settings → Advanced → Server as `ServerConnectionRows` (`RestartServer.swift`): Connection, Last Sync, Build
  (Debug/TestFlight only, per the Dec 13 rule), and Changes waiting, when there are any. Shown even before a library copy is here.
  At Accessibility text sizes the name sits above the value, so nothing squeezes into a narrow column. Not on the Mac.
- Shakedown fix: the Media empty-state line "Nothing is copied to this iPhone…" was grey on white ("Contrast nearly passed"); now primary text, with `.font(.body)`.
- New `mediaworksUITests/MediaServerShakedownUITests.swift`: Standard, XXXL and AX3; checks the Media bottom is clean and the Server rows are there;
  audits contrast, element detection, hit regions and descriptions (Dynamic Type / clipped-text logged for review from screenshots).
  On MW 16e (iOS 27.0) the contrast check flags rows drawn under the glass navigation bar or tab bar; those are not counted (logged as AUDIT-GLASS).
- Builds: macOS, iOS Simulator and tvOS Simulator all BUILD SUCCEEDED. Shakedown: MW Duo (iOS 27.1) and MW 16e (iOS 27.0) both
  `TEST EXECUTE SUCCEEDED` at Standard, XXXL and AX3. Screenshots checked: Media bottom clean, Server rows readable, AX3 really scales.
- Build number stays the commit count (398 before this commit). No TestFlight upload, no device install.

### 2026-10-21 ~08:3x — iPHONE SYNC MOVED TO SETTINGS + THUMBS UP SYNC + LYCEUM MEDIA SUMMARY (build 225) — NOT yet on any device
- From his 11 Pro shakedown of 224. Settings → Sync to This iPhone: **Sync Everything** (= Automatic, top switched on) and
  **Sync Only Checked Media** (= Manual, top switched on) — one on turns the other off; both off = Off (his rulings).
  The Library's top Sync Everything toggle and its Sync menu are gone; per-folder switches stay.
- Thumbs Up lists: **Sync to This Device** on each list's page (`DeviceSync.listChoices`); greyed when Sync Everything covers all.
- Lyceum Media top: mode, counts/sizes/free, status, and folder → `On My iPhone › Lyceum Mediaworks › Synced/<path>` lines.
- Welcome-screen hang (minutes on first install): reading the Mac's answer had no time limit. Connection now cancelled on
  waiting/failed or not ready in 20 s. **Cause not proven on the phone** — test on a fresh install.
- Compiles iOS/macOS/tvOS. Tests not run; not run in a simulator or on a device.

### 2026-10-19 ~13:5x — HE IS USING IT DAILY · NEXT: THE iOS APP ON THE iPHONE DUO (captured, NOT started)
- His words: *"this is so cool! i have actually been using the app on lab b and my apple tv. we will need to optimize the
  ios abb for an iphone duo"* (his order W1402305332 delivers Nov 20–30). Nothing designed or built yet; ask what he wants first.
- 222 sent to TestFlight at his word (*"upload to testflight please!"*).

### 2026-10-19 ~12:4x — EVERY FILE REMEMBERS WHERE IT WAS LEFT, ON EVERY DEVICE (build 222) — NOT yet seen on his devices
- His words: *"make it remember position for every file on all devices"* — after *"can it remember play position like itunes
  does?"* iTunes keeps its bookmark in its library database, not in the file (forum sources, not Apple docs), so nothing is
  read from iTunes; Mediaworks keeps its own.
- `PlayPositions.swift`: a mark per file, named by its path inside the library (same on Mac, iPhone, iPad, TV); files outside
  the library = full path, that Mac only. Each device keeps its own (UserDefaults, newest 2,000) + one encrypted iCloud record
  per file (`PlayPosition`, private DB, name = SHA-256 of the path). Newer wins; iCloud gets 2 s, then the device's own mark.
  Under 5 s in or within 10 s of the end = from the top, and that is saved too. Moves/renames carry the mark (`filesMoved`).
- `PositionKeeper` on each player: every 1 s while playing, at once on pause / stop / change of file. Wired into the TV
  (`TVTheater`), iPhone/iPad (`PhonePlayer`), Mac mini player and Mac Theater (replaces its old one-file `theaterPosition`).
- Mini player resumes music too — his "every file". Repeat One still starts the same one from the top.
- ⚠️ **iCloud on TestFlight builds needs the `PlayPosition` record type in the PRODUCTION schema** (CloudKit Console → Deploy
  Schema Changes). Xcode-run builds use Development, where the type is made on first save. Whether the earlier types
  (`LibraryManifest`, `MasterChoice`) were ever deployed is unknown. Without it, each device still remembers its own.
- Built for macOS, iOS, tvOS (scratch build folder). Not run; tests not run.

### 2026-10-14 ~09:4x — SHUFFLE, REPEAT, SAVE FOLDER AS PLAYLIST — built, NOT yet seen on his devices
- His words: *"folders are one step away from being a playlist. i want to be able to save a folder as a playlist and i
  want to be able to play them at random shuffle repeat one or all"* → his "yes build it".
- `PlayModes.swift`: Shuffle + Repeat Off/All/One per device (UserDefaults `playShuffle` / `playRepeat`), and `PlayOrder`,
  the shared queue the TV (`TVTheater`) and iPhone (`PhonePlayer`) now use. Repeat One replays only when a video ENDS —
  Next still moves on. Repeat All goes round again (a fresh shuffle each round). Unchecked files are still skipped (PL9).
- Mac mini player: Shuffle / Repeat buttons beside Continuous. Shuffle = each one in the pane once before any repeat. With
  Shuffle or Repeat All on, Continuous Off still plays on in the same pane.
- TV: the dark bar SHOWS Shuffle / Repeat (display only, N15); they are SET in Settings → "Playing a folder or playlist".
- TV + iPhone folder screens: Play All · Shuffle All (folder + subfolders) · Save Folder as Playlist (needs the serving Mac
  on 184+). Playlist screens: Play All · Shuffle All. Mac Library view: right-click a folder → Make Playlist from Folder.
- Tests not run (they launch the app — warn him first).

### 2026-10-13 ~11:5x — MAC UPDATES GO THROUGH TESTFLIGHT, ON A SCHEDULE (his rule)
*"the mac os app will need to be updated on a schedule to shake down because it has to go over testflight the ios and tvos apps dont depend on testflight so they dont have to wait on a schedule"*
- **macOS:** reaches his Macs (and the minis) by TestFlight → Mac changes are batched and shaken down on a schedule. Builds 158–171 are mostly Mac-side and wait for that round.
- **iOS / tvOS:** run from Xcode — try them as soon as they build.
- The schedule is his to set; never upload or submit without his word.
- He *can* run the Mac app from Xcode on his MacBook "if needed", but not as a habit: *"using teest flight forses a steady page and rolling out a steady build roll back point"* — a steady pace, and a steady build to roll back to.

### 2026-10-13 ~11:10–11:50 — TWO MACS, ONE LIBRARY (N16–N19) + IMPORT DRIVE TO THE PARTNER (I01a), builds 169–170
His design, in his words on the sheet (N16–N19), then *"add it and code anything waiting to be coded"*. **Not on any device; the minis have never run 163+.**
- **169** `LibraryPartner.swift` — Settings → General → Two Macs, One Library. `getOwn` (own listing) fetched every 30 s; `PartnerMerge` (own wins a clash; partner files carry `host`); per-file edits forwarded to the owner, playlist renames / Check All to both. `PartnerBuffer` on the internal drive (`…/Lyceum Mediaworks/Buffer`), served as it fills, `RangeRelay` for jumps ahead or no room. `BufferGuard`: slider 25 GB … (free + held) − 25 GB; 25 GB always free; oldest-played out first; nil = stream straight.
- **170** I01a — intake hands a file to the partner when this Mac lacks the trunk folder and the partner has it (`takeIn` + `/outbox/<token>`; accepted only from the partner's own address; drop copy trashed only after the partner's listing shows it).
- Tests: 42/42 (PartnerTests added). Two minis actually talking: NOT tried.
- Still waiting on him: 029 spin-offs ("later") · older LOCKED+BUILT lines → DONE (he asked what the answer should be; I said yes + legend "built").

### 2026-10-13 ~10:00–11:00 — THE ROADMAP SHEET BUILT START TO FINISH, builds 158–167 (his "build the amber sheet from start to finish")
His words: *"build the amber sheet from start to finish announce tts each build number progression"* · mid-run: *"update locked to done as you go"*. **None of 158–167 has run on any of his devices.**
- **158** N06 — TV: add to / take out of ANY playlist (new ops `addToPlaylist` / `removeFromPlaylist`, Undo on the Mac). The other TV edit buttons were already wired since 153.
- **159** I01 · 026b — `LibraryIntake.swift`: Settings → General → Import Drive; Window → Import Drive. Moves (never copies) by tags + Sorting tree; byte-identical / smaller same-name → 30-day Trash; numbered folders merge into one playlist only when a sibling or playlist of the base name exists ("Top 40" stays).
- **160** 019 — `Identify.swift`: Inspector → Identify… iTunes first (video uses `media=all` — `entity=movie` returns 0, measured), Shazam last. ⚠️ Shazam's catalog needs ShazamKit enabled on the App ID — his to do.
- **161** 014 — `HistoryView.swift`: Window → History, Undo per journal line (journal-undone.json).
- **162** 013 — `CloneSync.swift`: Window → Clone & Sync. Clone never deletes from the backup; sync remembers the last run; conflicts left alone.
- **163** N12 · N13 — `RemoteJobs.swift` / `RemoteJobsView.swift`: Window → Remote Jobs. OFF by default; allowed folders + 6-digit pairing code. Bonjour `_lyceum-jobs._tcp` (in Info.plist). Two Macs talking NOT yet tried — needs 163 on a mini (his word first).
- **164 · 165** 017 — `Transcoder.swift` (Window → Transcode) + `MKVRemux.swift` (own MKV reader: VP9 via VideoToolbox's supplemental decoder, AAC passthrough). Tested on a COPY of one of his MKVs: 4K VP9 → 1080p H.264, 125 s, same length, picture and sound checked.
- **166** 017 · 018 — `DLNAServer.swift`: Settings → General → Smart TVs (off by default). SSDP + UPnP MediaServer:1 on port 8200. Probed like a TV on the MacBook; no real TV yet.
- **167** 015 — iPhone player controls on Liquid Glass; no opt-out anywhere else. TV dark bar kept (his design).
- **Waiting on him:** 029 spin-offs (the line says "later") · the remote half of I01a (audio trunk on Lab A's SSD — how one library view spans two Macs is his design call) · may tests be run (they open the app) · switch the older LOCKED-but-BUILT lines to DONE?
- The Lyceum on Lab B moved to `/Volumes/Samsung SSD 900 PRO 4TB B/Library B/Lyceum` (07:52 today).

### 2026-10-12 ~20:30 — SORTING SETTINGS + ORGANIZE LIBRARY, WIRED (his "go forth code" · "we dont make fake mocup apps")
- Spec = `Workshop/Lyceum-Mediaworks-Sorting-Settings-MOCKUP-2026-10-12.html` in the apartment, every line locked by him. REMs cite its line numbers.
- `SortingSettings.swift` — Settings → **Sorting** tab (Mac) / Sorting page (iPhone, iPad): Audio | Video, every tag ▲ ▼ + checkbox (sort order), folder tree with ▲ ▼ ✕ + Add, Video splits at Media kind into Movie / TV Show / Music Video / Home Video branches. Onboarding suggestion: Audio sort Artist, Title, Mood, Genre, Year, Star rating · folders Genre → Artist; Video = his tab at 18:52. **"Use This Folder Tree" must be pressed per trunk before anything is filed (026b).** Tags the app cannot read yet say "not read yet" (Star rating, Cast, Director…).
- `SortingEngine.swift` — reads sort tags (TagReader slots + extra ID3/iTunes keys), TagSort (numbers as numbers, empty tag skipped), FilingRules.
- `LibraryOrganizer.swift` — Window → **Organize Library**: plan first (every row untickable, grouped by source folder), asks about untagged files and half-solo duets, never overwrites, copies first then moves, journal, checkmarks + playlists follow (`LibraryCatalog.filesMoved`), each touched folder saved in tag order (ManualOrder), **Undo Last Organize** (copies → Lyceum Trash).
- Playlists window: **Sort by Sorting Settings** (016).
- Tests: `mediaworksTests/SortingTests.swift` — 15 rule checks, compiled, **not yet run** (running opens the app as test host — ask him first).
- ⬜ Open with him: on Music Video with Album artist → Artist levels, "Santana feat. Rob Thomas" (AA Santana) files as `Santana/Santana feat. Rob Thomas/` — right, or should it sit directly in `Santana/`?
- 🟡 TV edit buttons (N06/N09), build 153: the code WAS connected — the Mac answered Genre/Kind/Title/Trash only after re-walking the whole library (minutes over SMB), and the TV showed nothing until then; Rename/Check All showed nothing until the Mac answered. Now `LibrarySnapshot.applying` shows the change at once on the device AND in the Mac's answer; the full walk follows in the background. **Unverified on his TV.** If something still does nothing there, find WHICH control first.
- 🟡 TV player (N07/N08), build 155: tap ◀︎ ▶︎ = 5 s back / ahead; hold past ½ s = previous / next file, once (replaces D004e). The dark bar now holds |◀ ⟲5 ▶/❚❚ ⟳5 ▶| — they are the remote's keys, lit on each press, not focusable (focus would steal the arrows) — and a time bar: elapsed, progress, −remaining. Build 154: Santana feat. Rob Thomas → Santana/ (021e). **Unverified on his TV.**

### 2026-10-12 07:14 — REMOTE DOWNLOADER (his idea — NOT coded, home undecided)
- His words: *"can we make a downloader that takes a file download web address but does the actual download on another computer?"* — after Safari kept dying on two large Internet Archive downloads and its retry never recovered.
- Same shape as the 10-11 Commander-as-remote plan: the MacBook queues, a Mac mini does the work, so the MacBook can power down.
- Done by hand that day on Lab B (`~/archive-downloads/fetch.sh`: resumable `curl -f -C -`, md5 check per file, one list per job). **Archive rule: no more than 2–3 downloads at once** (his).
- ⬜ Asked, unanswered: part of Commander, or its own tool?

### 2026-10-12 ~11:3x — APPLE TV THEATER: ◀︎ ▶︎ TAP vs LONG PRESS (his idea — NOT coded)
- His words: *"fast forward is or should be right button and long press right button is next file and left button is rewind and previous file if long pressed"*
- So on the Siri Remote in the TV Theater: **▶︎ tap = fast forward · ▶︎ long press = next file · ◀︎ tap = rewind · ◀︎ long press = previous file.** Today ◀︎ ▶︎ are prev/next file; ▲ 👍 / ▼ 👎 unchanged.
- Goes with the 10-11 TV list: controls + progress bar inside the existing dark bottom bar with the file name (his design).
- **One tap skips 5 seconds** (his answer: *"5"*). **iPhone player stays at ±10 s** (his: *"keep the iphone at 10"*).

### 2026-10-10 ~13:00 — THE PLATFORMS SHEET IS FULLY CODED (builds 123–132) — almost none of it seen on his devices yet
- 123 Changes from Devices + Undo (Mac, Window menu) · 124 sync copies (Off/Automatic/Manual per device; Mac sends 1 MB pieces; tested 138 MB byte-identical) · 125 iPhone player (two pages, full screen, tap overlay, long-press landscape, ±10 s) · 126 iPad Edit Tags / Scraper / Trash via the Mac · 127–128 Apple TV target (he added the destination; TV = listing only, no copies) · 130 streaming: the Mac answers `GET /media/<path>` with Range on the library port (AVFoundation opened a real video over it) · 131 iCloud copy (he added iCloud + `iCloud.com.lyceum.mediaworks`; private DB, encryptedValues, zlib pieces ≤700 KB, every ≤10 min) · 132 iPhone remote for the TV (`_lyceum-tv._tcp`, framed RemoteCommand/RemoteState; TV answered in the simulator) + TV upkeep (Genre/Kind pick lists, title fix, Thumbs Up on/off).
- Mac and iPhone/iPad/TV must run the SAME build — the library exchange changed shape at 116 and again since.
- ⬜ Watch on first real run: iCloud's first save may fail until CloudKit creates the record types (status bar says) · the stream's "outside the library" refusal closes the connection instead of a clean 404 · visionOS build fails on `navigationSubtitle` (pre-existing, bonus platform).

### 2026-10-10 ~10:0x — PLATFORMS, CODING STARTED (his "code the amber sheet please")
- **109 `651f5bc`:** iPhone/iPad never ask for a folder — `FromYourMacView` until a cache arrives. Seen in the iPhone 18 Pro simulator (text wraps after a fix).
- **110 `c812f09`:** `LibraryCache.swift` (the cache format) · `LibraryCatalog.swift` (Mac: walks the library every 5 min, reads tags 4 at a time into `TagCache.json` so each file is read once, writes `LibraryCache.json`, serves it on Bonjour `_lyceum._tcp` as 8-byte length + JSON) · `LibraryFromMac.swift` (iPhone/iPad: browse for the Mac every minute, keep the last copy, browse folders → files → tags). New `mediaworks-Info.plist` (local-network text + `NSBonjourServices`) and `ENABLE_INCOMING_NETWORK_CONNECTIONS` on the Mac.
- **Tested:** the browse-and-read code found and read a stand-in server when run on the Mac. **NOT working in the iOS simulator** — its browser saw no results (most likely the Mac's Local Network privacy blocking the simulator; unconfirmed). **Untested:** the Mac app serving (he is in 107; not relaunched), and a real iPhone.
- ⬜ Next, in order: iCloud copy (HE adds the iCloud capability + CloudKit container in Xcode) · iPad Library + Theater from the cache, tag edits and Trash-only delete sent to the Mac · iPhone remote (six buttons + thumbs up) and Apple TV (HE adds the tvOS destination/target) — both need the Mac serving the media (Phase 4).

### 2026-10-10 — WEB METADATA SCRAPER BUILT (106–107) · PLATFORMS DECIDED (see PLATFORMS below)
- **Answered from the 10-09 offers** (amber page `Open-Questions-DRAFT-2026-10-10.html`, his Desktop, every line LOCKED): permission warning before the Open panel (103) · Apply-to-many saves 3 files at a time (104) · IMDb drag selects, never follows a link (105) · Wikipedia retry — **no**, he edits the search himself · Web tab — folded into the scraper.
- **Web Metadata Scraper** (106 `226e35d`): `WebScraper.swift` — address bar on every web page, Select Text on ANY site with five submenus (Names · Dates & Numbers · TV Show · Words · Sorting & Category), DuckDuckGo no longer walls off the web (a picture click collects it AND opens its site), right-click a picture (Mac): Use as Poster / Album Art, Open Image in New Window (a window, not a tab). 107 `ab44c21`: all three Inspector buttons renamed **Web Metadata Scraper…**. Mac + iOS build; `Scraper.clean` and the address logic tested on 13 samples. **Not yet tried on real pages** (he is running 107 — seen on his screen 09:27).
- **Nineveh:** 18 decomposed-accent names fixed, then every accent made a plain letter at his word ("i dont care about accents im american"); 3 BTS videos deleted at his word. Undo list: multitronic5 `~/accent-rename-undo-2026-10-10.tsv`. ⬜ Not coded: 006b (tell the user when a stuck-accent file can't open) · 006c (names Mediaworks writes use the standard spelling).
- ⬜ **Not coded yet, from PLATFORMS:** remove the iPhone/iPad "select a folder for your media library" prompt (he hit it on his iPhone this morning) · the library cache · the Apple TV target.

### 2026-10-09 ~13:1x — FIND SEARCHES FROM THE FILE NAME, ALWAYS (his: "the transformers alone is too vague")
- `Inspector.searchWords` no longer prefers the TV Show / Title tag. Dropping season/episode numbers was tried in build 100 and REVERTED at his word ("that exclusion makes the search not as effective") — S/E numbers stay in the search words.
- File-name advice given: `Show (Year) - S02E46-E49 - Story Title.mp4` — show, year and story title are what web searches match. He is normalising names himself.
- ⬜ Offered, unanswered: a **Web** tab (any address, e.g. fan wikis) with Select Text into the tray.

### 2026-10-09 ~12:0x — BUILD 97 USED FOR REAL (walked through G.I. Joe Arise, Serpentor, Arise!) — "it works within reason"
- Confirmed: tray kept his DuckDuckGo poster while Wikipedia facts were added; IMDb Storyline → 018 via Select Text. He did The Revenge of Cobra alone "very easily" (poster + title saved 12:07).
- ⬜ IMDb: dragging across a LINK (release date) opens it on mouse-up — he gave up on the date. Workaround told: Option-drag. Offered fix (ignore a link click when text was just highlighted) — he called these "DRM speedbumps"; told him it is ordinary link behaviour. Unanswered.
- ✅ Fixed at his "yes fix those" (build 98+): Source label hidden (was wrapping "So/ur/ce"); tray compact (60×80 picture, list capped 120 pt, scrolls); results grid stays after a pick with the note above it. Built Mac + iOS sim, not run yet.

### 2026-10-09 ~11:4x — FIND WINDOW COLLECTS ACROSS TABS · DUCKDUCKGO CLICK TAKES THE PICTURE (his "yes fix both")
- His: switching tabs "breaks the chain of custody" (info OR picture, never both) — every pick closed the window. Now picks GATHER in a tray at the bottom: facts from Wikipedia (merged) or IMDb Select Text, ONE picture from any tab (Wikipedia's poster only if none chosen yet). ✕ removes any item. **Use All** delivers picture + facts together and closes; Cancel/new file empties it. Replaces the 10-08 "every pick closes" rule for this window.
- His: clicking a DuckDuckGo picture sometimes opened a blank viewer — the click followed the link to the source WEBSITE and the page address went to the picture viewer. Now a non-picture address is swapped for the clicked picture (`largestShownImage`).
- Built Mac + iOS sim. Not run yet. ⬜ Offered, unanswered: save 3–4 files at once when applying a picture to many (each ~2–4 s, fast path verified on Nineveh mtimes).

### 2026-10-09 10:23 — CONFIRMED ON HIS SCREEN (build 95): "it work as invisioned"
- Rename shows the extension gray and locked (Things to Come … .mp4). Pane edges dragged (left wider, Inspector narrower). Documentary deleted after the old build quit (10:16:34).

### 2026-10-09 ~10:2x — FOLDER WOULD NOT DELETE: THE PLAYER HELD THE DELETED FILE OPEN
- His screen (build 92): empty "Documentary" → "couldn't be removed because you don't have permission". On multitronic5 the folder held `.smbdeleteAAA17264.4` (122 MB) — Samba's rename of a file deleted while still OPEN; the mini player had the deleted video cued (cueing loads it into AVPlayer). Fix: `MiniPlayer.letGo(of:)` before Commander Delete and Move — unloads the current item (even if playing) and clears the cue when it is one of the files or inside one of the folders.
- The leftover `.smbdelete…` file should go when build 92 quits (its handle closes); then Documentary deletes normally. Not deleted by me.

### 2026-10-09 ~10:1x — RENAME: EXTENSION UNLOCKS ONLY BY A MOUSE CLICK ON IT (his correction)
- His: one → at the end of the name unlocked the extension too easily ("i dont want to inadvertantly change or remove the file extention"). Now → never unlocks; the extension is drawn gray while locked; a click on the extension (past the dot) unlocks it and turns it normal. ⌘1 Help has the row. Built Mac + iOS sim, not run yet.

### 2026-10-09 ~10:0x — DRAGGABLE PANE EDGES (his "yes make the edges draggable")
- The edges between Left | Inspector | Right show the ↔ pointer and drag. Widths saved PER LAYOUT as window shares (`splitOffLeft`, `splitSmallLeft/Right`, `splitLargeLeft/Right`); defaults = his 10-08 design (halves / thirds / quarter-half-quarter). Double-click an edge = back to those. Mins: pane 240 pt, Inspector 300 pt. Built Mac + iOS sim, not run yet.
- Build 92 seen on his screen: no name overlap, next-file highlight after a move worked. Both panes' Name columns came up very wide (Size/Date scrolled off) — cause unknown (asked if he double-clicked; unanswered).

### 2026-10-09 ~09:5x — BEACH BALLS: THE SORT (measured), build 92
- His question: indexing, network copying, or the Trash? A 60 s `sample` (build 90, Debug under Xcode) put ~10 s of the main thread in `ColumnSort.sorted` ← `PaneState.listed` (every refresh): each comparison called `MediaInfoCache.info(for:)`, which rebuilds the path+date+size key string — twice per comparison, even for a Name-only sort. Fixed: tags looked up once per file, and only when a tag column has an arrow.
- NOT the Trash: his `instantDelete` = 1 (Delete Immediately), so ⌘8 is `removeItem`, off the main thread. Moves within Nineveh are server-side renames, off the main thread. Tag reading is off the main thread, 4 at a time.
- Build 91 also fixed names drawing over the Size column (`minWidth: 0` so `.clipped()` cuts at the column).
- ⬜ Re-sample after he runs it to confirm the beach balls are gone.

### 2026-10-09 ~09:4x — COLUMN WIDTHS SAVED · DOUBLE-CLICK EDGE TO FIT · NO "…" IN NAMES
- **Widths persist** per pane (`PaneState.columnWidths`, a `TableColumnCustomization`, key `commander<Side>ColumnWidths`). Width only — reorder/visibility customization disabled; his column list keeps order (= sort priority).
- **Double-click a header edge = fit** (`ColumnFit.swift`, Mac): a local mouse monitor finds the header divider; `CommanderView.fitWidth` measures the column's text (18 pt) incl. indent/chevron/icon for Name. ⚠️ Reaches the NSTableView under SwiftUI's Table — UNVERIFIED that a width set this way is also saved by the customization.
- **No middle "…"** (his: *"should just continue off the screen or line return"*): list names run on and are clipped at the column edge (not while renaming); preview caption, Library preview caption and player line wrap.
- Built Mac + iOS sim. Not run by him or me.

### 2026-10-09 ~09:3x — ⌘6 MOVE / ⌘8 DELETE: HIGHLIGHT GOES TO THE NEXT FILE (his "i have to try and find where i left off at")
- `nextRow(after:in:)` in CommanderView: next FILE below in the same folder, else the one above, else nothing. **Never a folder** — his 09-28 no-auto-highlight rule (a highlighted folder is a copy/move destination). Copy (⌘5) unchanged. Built, not run by him yet. His screen showed build 87 running; the IMDb tab itself not yet seen used.

### 2026-10-09 ~09:1x — IMDb TAB in Find Picture (his "yes build the imdb tab the user can highlight and press a select text button")
- `IMDbPicker.swift`: IMDb's real page (private session), Back/Forward/zoom, **Select Text** menu → field (Title, Director→002, Genre, Year — first 4-digit year in the highlight, Short/Long Description, Comment). Picks listed with ✕ to remove; **Use Selected Text** → Inspector waiting changes, closes + resets like every pick. Builds Mac + iOS sim. **Not run by him or me yet** — unverified: IMDb loading in the web view, selection reading.

### 2026-10-09 ~08:50 — HE SAYS MEDIAWORKS IS NON-COMMERCIAL ("this is non commercial")
- Said while discussing IMDb's free data files (personal/non-commercial license). He finds movie years on IMDb by going writer → filmography → title; IMDb had more than the web search parsed. Offered: IMDb datasets in Find Info & Picture (re-check license first) — unanswered.

### 2026-10-09 08:33 — NEW APP ICON, build 86 `38337c8` (his word: "lets use these icons")
- Made by him in Image Producer (Mac App Store 1.0): media folder on an Image Playground tile, blue glow on black. Exported to `~/Desktop/Mediaworks/AppIcon.appiconset`. iOS light + dark slots filled; Mac 16–1024 resized from the light one. Tinted left empty (his rule). Built for Mac, not run by him yet.

### 2026-10-08 ~11:00–14:05 — POSTERS + INFO: builds 64–81 (he walked through it live; "i like it")
- **Hover help** is Lyceum's own 18-pt tip (`HoverHelp.swift`, `.lyceumHelp`), Settings → Buttons & Help (labels under pane buttons, small — his 18-pt exemption; hover on/off). The Mac shows no hover for a background app. ViewThatFits answered hover with the hidden row → pane tool row is ONE icon row.
- **Saving tags** is quiet ("Saving…" / "Saved"); a cued-but-stopped file is released then re-cued; refused only while playing. Pictures capped at **2000 px** long side (JPEG 0.9). First real saves verified frame-for-frame (The Sleeping Giant, Assignment Outer Space).
- **Apply one picture to many** highlighted files (seasons/albums).
- **Find Picture…** = its own window (Mac; double-click title bar zooms). Tabs: **DuckDuckGo** (real DDG Images page in a WKWebView, private session; double-click or click + Use This Picture; takes exactly the clicked picture by pairing the large view with its thumbnail — 6/6 verified) · Wikipedia · Internet Archive · iTunes. **View File** opens Lyceum's full-size viewer (zoom/Fit/Actual Size, Use This Picture, Back). Every pick/Cancel resets and closes the window. Open in Browser… = DuckDuckGo (he uses neither Google nor Bing).
- **Find Info & Picture…** (Tags header): Wikipedia + Wikidata, free → title (page name), year (release, else first-aired), genre (first, readable), director → 002, short + long description, Media Kind (+ TV Show for series), poster — as WAITING changes. His rule: *"if it finds both on wikimedia it would both probably be correct."* Tested 6 titles.
- Research behind it: Bing image API retired (Aug 2025); Google Custom Search closed to new users, ends Jan 1 2027; Brave = paid key; DuckDuckGo has no official image API (hence the real page).
- Copy/Move go into the folder HIGHLIGHTED in the other pane (else its open folder). Right-click **New Folder with Selection**. In-row rename locks the extension until → at the end of the name. Key bar: ⌘1 Help · ⌘2 Menu · ⌘Y Quick Look · ⌘I Inspector · ⌘5–⌘9 (Edit = ⌘4, menu only). Delete Immediately glyph = trash.slash (banker's box = archive).
- ⬜ Open: Archive/quarantine (entry below) · MP3 tag writing (needs an ID3 writer) · chapters can't survive a save (refused).

### 2026-10-08 ~10:2x — ARCHIVE / QUARANTINE (banker's box) — his idea, TALKED, NOT built
- Grew out of his glyph catch (build 59): *"the bankers box is used to archive and preserve records for future discovery requiring preserved records"* → *"do you think a preserve records bankers box with an a meant to archive to a quarantine folder would ever need practical use?"* → *"yes i believe so"*.
- **Trash vs Archive (Claude's framing, he agreed):** Trash = "I want this gone", empties after 30 days. Archive = "out of my library, but kept" — never empties by itself; every item remembers its original path so it can be restored.
- Uses named: suspected duplicates (the 10-05 "same movie, two names" pairs) · the original of a tag save (today → Trash) · unidentified files kept out of Jellyfin/Infuse.
- **His retention idea:** *"maybe the quarantine delete could be adjusted by the user to preserve for 5 7 or 15 years? legal statutes of limits lifetimes?"* → then fixed: ***"5 7 25 or forever lengths"*** — **choices are 5 / 7 / 25 years / Forever.** Claude proposed Forever as the default and that expiry **lists what is due and asks — never deletes on its own** (⬜ those two not yet confirmed by him). Which period fits which record is his call, not Claude's.
- Glyph: banker's box (`archivebox`) — his meaning for it. ⬜ Not decided: where the archive folder lives (inside the library share like `.Lyceum Trash`?), per-item retention vs one setting.

### 2026-10-08 ~09:1x — amber-page columns — build 49
- His: *"for 027 to 032 are those file attributes? are thet able to be colums"* → *"i would like 027 001 002 005 010 012 (as the icon if possible) 017 019 020 021 024"* + *"these numbers would also be useful to be able to edit to help the user curate their library"*.
- Built: new columns Title · Comment · Picture (row icon, 96 px, from the embedded art) · Description · TV Show · Season · Episode · Media Kind (027 Length, 002 Artist, 005 Genre already existed). Read only while shown, like every tag column; read through the inspector's slot table. Columns… lists each with its amber number.
- ✅ ANSWERED: *"i woult think editing in the center pane Command I"* → editing stays in the inspector; its key is now **⌘I** (build 50, was ⌥⌘I).

### 2026-10-08 ~08:5x — Inspector fields = the amber page's 001–026, numbered — build 47
- His: *"for the amber page 001 through 026 i want displayed and editable inline in the center inspector"* (page: `Workshop/Media-Metadata-Compare-DRAFT-2026-10-08.html` in Claude's apartment) · then corrected: ***"the smaller showes all the fields, you just have to scroll to see them off the panel"*** → **Small = all 26 in one scrolling column; Large = 001–016 | 017–026 side by side.** Picture (012) in both, bigger in Large.
- Editable: everything but **016 Chapters** (read-only list — passthrough cannot rebuild Apple's chapter track). Track/Disc typed `3/12`; Media Kind + HD are pickers; Rating typed `PG-13` / `TV-14` (written in iTunes' `mpaa|PG-13|300|` form — the scores are from memory, unchecked). 012: Choose Picture… (PNG/JPEG kept, other images → JPEG) / Remove Picture. All read-back verified on a generated file with ffprobe.
- ⬜ **FUTURE, his: *"i want to be able to eventually add movie posters to the classic movies videos or television shows"*.** Today = 012 by hand. Later idea (not offered yet, not built): look posters up by title/year (TMDB-style) — ties into the 2026-10-02 plan "Mr. Wizard → TMDB episode names".

### 2026-10-08 ~08:3x — WORK PANE: center Inspector (small / large) + floating PiP — his design, "build iit please"
- His layout: *"the main app window would be devided by either three or fou sections three if the third pane needs to be in a small state or four sections if the third pane needs to be in a large state"* · small = **Left | Inspector | Right** (thirds) · large = **Left | Inspector Inspector | Right** (quarters, inspector takes the middle two). Off = the two panes as before.
- The inspector is *"a new file info inspector so the user can edit the audio or videos meta data"*.
- His split: *"the controlers or the play pause forward reverse jogger and what nots stay in the left or right panels as does the previews like photos or documents BUT the moving video or document text previres are in a PiP floating and adjustable my the user."*
- Context (same morning): he asked what the shrink/expand circle on the in-pane video does; the "NightGard rule" Claude quoted for it was, in his reading, *"more or less probably of me talking about a PiP movie keeps playing while moving around the files"*.
- **BUILT — build 46 `a529440` (not yet run by him).** Toolbar Inspector Off/Small/Large + Commander menu ⌥⌘I. Inspector = active pane's one highlighted item: picture, kind, size, dates, length, resolution, folder + 13 tag fields; Save Tags (⌘S) / Revert. PiP window (Mac): opens when a pane's video plays (keyboard handed back to Commander), shows a highlighted document's live pages when no video is in it; pane shows the still + "Show Video" if PiP was closed. iPhone/iPad keep the in-pane video. Save refused while that file is loaded in the player. ⬜ Unclicked: everything on screen.
- **Tag-writing facts, measured 2026-10-08 on generated test files (never his):** AVFoundation passthrough export writes iTunes tags into MP4 / M4V / MOV / M4A — title, artist, show, description, year, genre, season, episode all read back with ffprobe. **MP3 cannot be written** (not an export type) → MP3 tags are read-only until an ID3 writer exists. **Passthrough DROPS Apple's chapter track** (4 tracks → 3; Nero chapters + subtitles survived) → a save that loses a track or chapters is REFUSED and the original is untouched. A .mov keeps its old title in a second (QuickTime `udta`) slot unless every slot for that field is cleared.

### 2026-10-07 ~19:5x — No Sort toggle, the DEFAULT — build 45
- His: *"this was at one time our DJ or VJ mode"* · *"there probanly should be a no sort button or option? do you think?"* → *"yes build it no sort is defalt"*. Prior ruling (Sep 19, NightGard Commander): ***"no we did the no sort on purpose for 'dj mode'"*** — never make Name the default.
- **No Sort** toggle on each pane's tools row (+ Columns… panel), saved per pane, **default ON**. On = Your Order; the arrows are KEPT, not used, and not drawn. Off = arrows back as left. A header click while No Sort is on turns it off (clicked column gets ▲ if it had none).
- ⬜ Carried, NOT built (offered, not re-confirmed): the Sep 27 DJ rule — while PLAYING a move lets the next one play; while PAUSED it waits.

### 2026-10-07 ~19:4x — Continuous: highlight follows, highlight plays, skip non-media — build 44
- His rules: *"when the video or audio finishes it needs to move to the next in line and the next in line becomes highlighted, if the continuous is on and the file becomes highlighted it needs to be either a video or audio file and start to play"* · *"if it is not a video or audio it needs to skip to the next video or audio file"*.
- Built: the highlight follows playback (does NOT change the active pane) · Continuous ON → a media highlight plays at once (OFF keeps highlight = cue) · play order = rows on screen incl. revealed folders, media only (build 43 used top level only — found on his screen).
- ⬜ Not built: scrolling the list to the newly highlighted row.

### 2026-10-07 ~19:3x — still picture until Play — build 43
- Build 42 on his screen: a cued, never-played video showed a BLACK preview (AVPlayer has no frame before playing). Now the still (poster art → frame ~3 s in) shows until Play; the live player takes over once it has played.

### 2026-10-07 ~19:1x — preview starts ON; length read on cue — build 42
- His: *"i have a video highlighted and all i see is play ff and the video name with a scrubber 0:00/0:00 continuous off shouldnt i see a stopped video screen?"* → preview defaults ON (his saved choice still wins); the cued item's length is read from its header at once.

### 2026-10-07 ~19:0x — preview height is his to drag; rename field rebuilt — build 41 (not yet run by him)
- His design: *"the video pane should be as close to full width as we can without going to high, maybe full width where the height is adjustable after the fact and the video scales to fit a smaller area when you move the top down"* → *"yes build it"*. Preview = full pane width; starts at 16:9-for-the-width + name lines, capped at half the pane; **drag bar** above it (resize cursor), saved per pane (`PreviewHeight`), double-click = automatic. List keeps ≥160 pt, preview ≥120 pt.
- His report: *"editing the file names is not going easy if the file neme is long i get beach balls and arrows dont move the cursor"*. Mac rename field is now an **AppKit NSTextField** (owns caret/arrows/long text; stem selected; Return/click-away save, Esc cancels). **The 10-second re-read pauses while a name is open.** Cause of the beach balls NOT confirmed — a 3 s sample at 18:5x found the app idle.

### 2026-10-07 ~18:5x — Midnight Commander key bar + player inside the pane — build 40 (not yet run by him)
- His: *"i still dont see the midnight commander butttond for the command keys with lables as to what they do"* and *"what is at the bottom of the window, its supposed to be nside the pane"*, *"thinking along the lines of"* NightGard / Library Commander.
- **Key bar** along Commander's bottom (Library Commander's place): ⌘1 Help (key list popover) · ⌘2 Menu (pops the Commander menu at the pointer) · ⌘3 View (Quick Look) · ⌘4 Edit (open in its app; Mac) · ⌘5 Copy · ⌘6 Move · ⌘7 New Folder · ⌘8 Delete · ⌘9 Rename. **The Commander menu = the same nine, numbered**; old ⌥⌘C/⌥⌘M/⌥⌘R/⇧⌘N/⌘⌫ shortcuts REPLACED. ⌘Y Quick Look kept. All off while a name is being typed.
- **Player** moved off the window bottom into the pane its item came from (NightGard), two lines under the preview; crosses panes with Continuous → Other Pane. Library view keeps its window-wide bar.
- ⬜ Still step 2: target marker + ⌘-arrow move/copy with one-step undo.

### 2026-10-07 ~18:4x — rename in the row, tools row never wraps, path box guarded — build 39 (not yet run by him)
- His correction after build 37's slow click popped the Rename sheet: ***"in finder you rename inlighn and dont open a popup."*** Commander now renames IN THE ROW for every way in (slow click, right-click, ⌥⌘R, New Folder): name highlighted without extension, Return/click-away saves, Esc cancels, unchanged/empty = nothing. **All file commands are disabled while a name is being typed** (⌘⌫ would otherwise trash the FILE). Library view still uses the sheet.
- His catch on build 38: the tools row wrapped one word per line → `ViewThatFits`: full labels when they fit, icons only (tooltips kept) when not. "Sorted by…" text removed from the row (now in the Columns… tooltip + status bar).
- His message to Claude landed in the left pane's path box (it held the keyboard at launch) and Return raised a permission panel for a "folder" named after his sentence. Now: the active pane's LIST takes the keyboard at launch, and path-box text not starting with `/` is reported and put back, never asked about.

### 2026-10-07 ~18:3x — METADATA DATABASE: talked, NOT built (filed at the 10-08 00:05 wake)
- His: *"how about a initial media scan that is cached into a central database that has all meta data for every file within the declared mediaworks library and the data in the caxhe followd the media file wherever it moves within the mediaworks library untill the media file is deleted or removed"* · *"mediaworks imbeds a UUID into each media file tat is benign and only read by media works so id the file is moved out and back into mediaworks by outside means it knows the file and then can repair the database"*.
- Shape agreed in talk: one first scan → saved database; afterwards only new/changed files (size or date) are re-read. Moves made in Lyceum carry their record directly.
- **UUID goes in an extended attribute, NOT inside the file** (Claude's change, he went on to the test): writing into the file changes its bytes — breaks byte-identical dedupe, makes Infuse/Jellyfin rescan, and a 1 GB network rewrite can corrupt on interruption. Fallback when the xattr is lost (re-encodes, downloads, some copy tools): **size + byte-sample fingerprint**.
- His: *"if its reincoded then its rescanned and treated as a new media file?"* → yes: new bytes, no tag → new UUID; the original's record goes when it is deleted. Nothing lost while every field is read from the file itself (changes if Lyceum ever stores user-typed notes/ratings).
- **Tested on Nineveh at his word (*"yes run the test on nineveh"*), test files deleted:** xattr written from the Mac reads back and is stored on the server; survived server `mv`, Mac move, Mac copy, same UUID; an untagged control read back empty. ⚠️ Server-side `rsync`/`cp` drop it unless run with attribute-preserving options.
- ⬜ Open: database on this Mac now, move to the mini with Phase 4 (Claude's recommendation, he did not answer).

### 2026-10-07 ~18:xx — columns: choose, move, and sort left to right — build 38 (not yet run by him)
- His ask: choose/rearrange columns incl. metadata; per-column sort arrow ▲ / ▼ / off. **His rule:** *"the arrange by goes in order from left most colum to right most colum … if sort by name was sort up then size was no sort toggle so it was skipped then date modified was toggles so it would sort by name and then sort be date modified"* → *"yes build it"*.
- `Columns.swift`: 11 columns (Name · Size · Date Modified · Type · Date Created · Length · Resolution · Artist · Album · Year · Genre), per pane, saved. **Screen order = sort priority**; no-arrow columns skipped; hidden columns don't sort; **no arrows = Your Order**. Folders first in arrow sorts. Empty values last both ways. Name always shown.
- **The Sort menu is GONE** (replaced by the arrows); old Sort choice migrated once. Tools row: **Columns…** popover (show/hide, arrow, Move left/right by buttons — one-handed) + a "Sorted by Name ▲, then …" line.
- Header click cycles ▲ → ▼ → none: the Table gets an always-empty sortOrder; a click's report is read, the arrow cycled, the report emptied. ⚠️ **Untested by clicks** — if a header click does nothing, this is where to look.
- Tag columns read file headers 4 at a time, only while a tag column shows (`MediaInfoCache`, keyed path+date).
- ⬜ Not built: dragging header columns to reorder (buttons instead) · saved column widths.

### 2026-10-07 ~17:5x — pane preview + ⌘Y Quick Look, build 35 (not yet run by him)
- His ask: *"how about the media player and media (picture and album art) previewer that takes up the bottom portion of the pane"* → *"yes build it now please"*. Then: *"i think at the lastp few builds we modified it instead of a preview section it was a quickview PiP?"* (true — Library Commander builds 64–65) → ruling: ***"i like an option of viewing it in the pane or a command y for PiP"*** — **BOTH.**
- **Show Preview** (tools row, per pane, saved): lower 40% of the pane. Video = poster art from metadata, else a frame ~3 s in — **never auto-plays** (NightGard rule). Music = album art + title/artist/album. Pictures/other = Quick Look thumbnail. Folder = folder/file count + first 4 pictures (one level only — network cost). A video playing from this pane shows IN the preview (the mini player's own AVPlayer); shrink button brings the still back.
- **⌘Y** (Commander menu "Quick Look"): Finder's floating Quick Look window; opens and closes; follows the active pane's highlight; arrows step through highlighted files.
- NightGard's player toggles were ▶ Next · ⇄ Switch · ✕ Fade (5 s crossfade). Next/Switch = Lyceum's Continuous Same/Other Pane. **Fade NOT built** — not asked.

### 2026-10-07 ~14:xx — reveal chevrons, build 34 (not yet run by him)
- His: *"the folders need  >reveal ceveron"*. Commander rows show a ▸ on real folders; it reveals the contents underneath, indented (flat rows with a depth, so every command works on a revealed file). Revealed folders persist per pane and refresh every 10 s with the folder. Hiding a folder that holds the highlight moves the highlight to that folder. Your Order reorders only the folder on show (depth 0).

### 2026-10-07 ~14:xx — SORT IS CRITICAL FOR A FUTURE WORKFLOW + PLAYLIST EXPORT (his words, not built)
- *"the sort options will be critical for a future workpatch, unsorted(manual reposition), sort by name type date time will be important for a future workflow. and it is supposed to be able to be exported as a playlist"*
- Wanted: **Unsorted = manual reposition** (he drags rows into his own order, and it is kept) · **Name · Type · Date · Time** · the pane's order **exports as a playlist**.
- His go: *"tou can add it now if you are able to it will set us up to move forward in the future"*. **BUILT in build 33** (not yet run by him): Sort = **Unsorted — Your Order** · Name · **Type** · **Date & Time** · Size. Your Order: drag rows (text token, never the files) or **Move Up / Move Down** buttons; saved per folder in Application Support `manual-order.json` (never in his media folders); new arrivals go to the end; renames keep their place. **Export Playlist…** (Mac) = `.m3u8`, media only, order on screen, paths relative to where it is saved.
- ⬜ Asked him: did "time" mean a media file's LENGTH? Read as Date & Time for now.

### 2026-10-07 ~14:xx — Commander, step 1 of 4 BUILT (not yet run by him)
- His instruction: *"bring over the ideas, not xerox copy the code but generate fresh code in this app"* (Library Commander build 68 = the reference) · *"use rem statements to document all of your descisions and reasons why"* — **every decision gets a `// REM` line with its reason.**
- Step 1 = `PaneState.swift` (place, highlight, sort, Show Hidden — all saved; drives; Grants = saved security-scoped bookmarks) + a fresh `CommanderView.swift`: accent border on the active pane, **Tab** swaps (window key monitor, not on the list), header **drive picker · path box · (^)..** (drive list at the top, Mac only), tools row **Sort · New Folder · Refresh · Show Hidden** (hidden in red), item count. Trash now: inside library → Lyceum Trash; outside → Mac Trash; no-Trash drive refuses.
- ⬜ Step 2: ⌘1–⌘9 key row + numbered Commander menu (⌘2 opens it) + target marker + ⌘-arrow move/copy with one-step undo. ⬜ Step 3: copy/move engine — clash sheet, live bytes, safe replace. ⬜ Step 4: Quick Look ⌘Y, media row (Name Format · iTunes · Shazam), folder reveal triangles, pane preview toggle (NightGard Commander idea).

### 2026-10-07 ~13:4x — Commander works like Midnight Commander (rulings)
- His ask: take inspiration from Midnight Commander so Commander functions almost identically. Rulings carried over from the Library Commander session of 2026-09-28 (raw `2026 Sep 28 1732`, L894–1000) — ideas, never code (roadmap 011):
  - Active pane = **source**; Tab switches. The ⌘-arrow pointing at the **destination** copies, ⇧⌘-arrow moves; the arrow pointing back at the source undoes. Worded as source/destination, never left/right.
  - Copies land in the destination's highlighted folder, else its open folder. At a drive's top, going up shows the drive list (local, then network).
  - Key row: ⌘1 Help · ⌘2 Menu · ⌘3 View · ⌘4 Edit · ⌘5 Copy · ⌘6 Move · ⌘7 New Folder · ⌘8 Delete · ⌘9 Rename.
- **New for Lyceum (his point: this app has a Commander menu the old one did not):** the Commander menu holds the numbered commands in that order with those shortcuts; the bottom bar mirrors it. **⌘2 opens the Commander menu** — his *"yes ⌘2 opens the commander menu"*.
- Step one proposed, awaiting his go: active-pane border + Tab + menu/bottom bar.

### 2026-10-06 ~22:1x — mini player
- His design: *"you highlight and the mini player is cued up but you have to press play to start the player and toggle on continuous for it to play the next song same pane or toggled to switch to the other pane"* · *"AND if you double click it opens in the theater"* · double-click is **not advertised** in the UI.
- `MiniPlayer.swift`: bar at the bottom of Library and Commander. Highlight = cue (never interrupts what is playing). Play/Pause · Next · scrubber · **Continuous: Off / Same Pane / Other Pane** (Other Pane only in Commander; alternates the two panes like two decks) · Open in Theater. Continuous choice persists.
- No space-bar shortcut (it would swallow spaces typed while renaming).
- Untested by clicks.

### 2026-10-06 ~21:5x — right-click menus
- His report: *"i cant right click to rename a file or folder"* + *"or make new or delete on right click too"*.
- **Right-click menu in Library (list + icons) and both Commander panes:** Open/Play · Rename… · New Folder · Show in Finder · Move to Trash. Right-click on empty space → New Folder.
- Rename/New Folder/Trash now shared in `FileOperations.swift`, so both views behave the same (never overwrite; journaled; Trash honors the instant-delete setting, no confirm).
- Onboarding + Settings buttons: title font set on the label itself (18 pt) — the modifier on the button did not reach the title on the Mac.
- Claude cannot click — right-click behavior untested by Claude.

### 2026-10-06 ~21:4x — three views: Library · Commander · Theater
- His design: Library = browse (and onboarding) · **Commander = its own view with its own menu** · Theater view. *"yes please"* to build all three.
- **Read-write sandbox** (`ENABLE_USER_SELECTED_FILES = readwrite`) — at his yes. Old read-only bookmarks are detected (`libraryBookmarkAccess` ≠ readwrite) and onboarding asks for the folder once more.
- **Commander:** two panes (paths persisted), Copy/Move to Other Pane (⌥⌘C / ⌥⌘M), Rename (⌥⌘R), New Folder (⇧⌘N), Move to Trash (⌘⌫). **Never overwrites** — a clash stops the operation and names the files. Every operation → `journal.tsv` (Application Support/Lyceum Mediaworks). Undo is NOT built yet.
- **Trash per locked line 031:** hidden `.Lyceum Trash/<date>/<original path>` at the library root (a same-share rename); days older than 30 are purged at launch; Settings → "Delete instantly" skips it — NO confirm dialog (his ruling: requiring it is being a "hover mom"). No restore UI yet.
- **Theater:** double-click media in Library → plays (AVKit), resumes position per file. **Open… picker** (empty state + toolbar, ⌘O) for any video/audio — his: *"it should offer a picker/open"*.
- Settings button text forced to 18 pt (was smaller — seen on his screen).
- ⚠️ Click-level behavior is untested by Claude (cannot click). Needs his hands.

### 2026-10-06 ~21:3x — Settings
- **Settings** (his: *"it needs a settings drop down menu and you should be able to set the library parent folder"*): Mac = app menu → Settings… (⌘,); iOS = gear button. Shows the library folder + **Change Library Folder…**.
- ⬜ **Open question to him:** a setting for *other players you use* (Infuse, Jellyfin, Plex, smart TV) so Commander names/arranges files the way those apps expect. **He agreed ("yes"): it comes with Commander (Phase 2).**
- ⬜ His follow-on: *"we need to format my currrent media so it complies"* — proposed: read-only compliance check (Infuse + Jellyfin naming) → his review → rename with undo record. Awaiting his go on the check.

### 2026-10-06 ~21:2x — sidebar remembers + stays current
- Seen on his screen: the sidebar came back collapsed, and a moved folder (Media → Library/Media) still showed. Both fixed at his *"yes fix both"*.
- **Sidebar open/closed state persists** (`expandedFolderPaths`), and the folders above the current one open automatically so you always see where you are.
- **Changes on disk show up:** a network share does not announce server-side changes, so the open tree and the current folder are re-read every 10 s and on returning to the app; redraw only on a difference. If the current folder vanishes, it steps back to the library root.
- Not run by him yet. **Columns view is next.**

### 2026-10-06 ~21:0x — list view + onboarding
- **List view is the default** (his: *"im not a fan of icon view i usually choose list view or colum view in finder"*); Icons kept as an option. **Columns view is next** (agreed order: List, then Columns).
- **Persistent settings** (his: *"i want persistant settings"*): view mode, sort column + direction, column widths/order, tile size, library, current folder.
- **The folder picker lives ONLY in onboarding** — first launch asks for *"a parent folder that houses my media library."* The toolbar "Choose Library…" button was removed.
  ⬜ There is now no way to change the library after onboarding — a Settings item will be needed; ask him.
- Concurrency warnings fixed (folder reader types are `nonisolated`). Mac + iOS: 0 warnings, BUILD SUCCEEDED. Not run by him yet.

### 2026-10-06 ~20:3x — first code
- **Phase 0 finished and Phase 1 built** at his word *"the amber sheet is locked now load it and code it."*
  Mac + iOS Simulator BUILD SUCCEEDED. **Not run by Michael yet** — he decides when it runs.
- Files: `LibraryStore.swift` (root bookmark + current folder, persisted) · `FolderListing.swift`
  (reads a folder off the main thread) · `FolderView.swift` (tiles: thumbnail, length, size) ·
  `AboutView.swift` · `Typography.swift` (18 pt floor).
- Sandbox is **read-only** for user-picked folders (Phase 1 only browses). **Phase 2 (Commander)
  will need `ENABLE_USER_SELECTED_FILES = readwrite`** — that is a permission change; say so to him first.
- Unit tests not written/run — the test host launches the app; ask first.

### 2026-10-06 ~20:00 — first entry
- The project exists and is on the App Store Connect record, but **has no features yet.** It shows
  its name and build line only.
- **The plan is settled** (sections below), drafted on the amber page
  `CLI Claude.Apartment/Workshop/Lyceum-Mediaworks-Roadmap-DRAFT-2026-10-06.html`.
- **Next is Phase 0** (below). Ask him before starting it — the plan being settled is not a go.
- Mac 1.0 (4) is uploaded to App Store Connect, **not submitted.** Do not submit without his word.

---

## MISSION

**Your folders, playlists, tags and file metadata are the front door of your media library.**

Infuse, Jellyfin and Plex flatten the folders a person has organized into a poster wall, and put
folder view in the "back office" where you have to know it exists. Forums show the same request
on every platform for years (survey: `Workshop/Media-Platform-Surveys-DRAFT-2026-10-06.html`).
Lyceum Mediaworks keeps the folder tree on top and still gives the library features.

**Three jobs in one app** — *"so media works will be library commander plex and player"*:
1. **File manager** — organize, move, rename, de-duplicate (what Library Commander does).
2. **Media server** — serve the library to other devices (what Plex does).
3. **Player** — watch and listen.

**Audio and video, equally** — *"i want lyceum to be audio as well and not limited to video only."*

**Free and open source** — *"but you treat it with the respect of being sold for a 99 dollar per
month subscription fee."* Free to the user; built to the bar of a premium paid product.

---

## RELATIONSHIP TO OTHER PROJECTS

- **Lyceum Mediaworks is every app first; spin-offs come later.** Under the same trunk and IDs:
  `commander/` (`.commander`) organizes · `library/` (`.library`) serves · `theater/` (`.theater`)
  plays on the Apple TV. **No shared package** — *"no it will end up like cryokit"*: CryoKit was shared by several apps, a change for one broke another, and it was retired on 2026-07-12, its code folded back into each app. Each spin-off is self-contained.
- **Library Commander** (`~/Developer.complex/Library Commander`, build 68) is **deprecated** for this
  app. It stays on disk untouched, as the reference for *what* works.
- **NightGard Librarian** (idea draft, Sept 25–26) — its decisions carry over: *"yes they carry over
  but are written by scratch and not photocopied."* **Ideas come across; code is written new.**
- ⛔ The Swift Bible is not connected to this project.

---

## PROJECT ROADMAP

### Phase 0 — Foundation · LOCKED by Michael 2026-10-06
- [x] Xcode project · Multiplatform · Storage None · Swift Testing
- [x] Build-number kit installed (`Scripts/install-hooks.sh`) — build number = commit count, shown in the app
- [x] Display name "Lyceum Mediaworks" · category Video · temporary knight icon
- [x] GitHub repo (public) + Forgejo pull mirror
- [x] App Store Connect record — name reserved; Mac 1.0 (4) uploaded, not submitted
- [x] About panel with the build line (Mac: app menu → About; iOS: info button)
- [x] 18 pt minimum text everywhere (`Typography.swift`); every setting persists across launches (library, current folder, tile size)

### Phase 1 — Folders as the front door · LOCKED · built on the Mac first
*"create mac first the folder structure and then the commander to populate and coriograph and manipulate media as we go."* Mac first is the build order; the first release is still Mac, iPad and iPhone.
- [x] Point it at a library root (Nineveh, a mini, a drive); the folder tree is the main view — **built, not yet run by Michael**
- [x] Posters and file details *inside* each folder, not a flat wall — thumbnails, length, size — **built, not yet run by Michael**

### Phase 2 — Lyceum Mediaworks Commander, written new · LOCKED
*"yes we will make lyceum mediaworks commander."* Library Commander (build 68) is the reference for what works, never a source to copy.
- [ ] Two panes · move/copy with progress · clash and merge rules · Quick Look · keyboard and Sticky Keys stepping
- [ ] Name Format · identification: **iTunes first, Shazam as a last resort**
- [ ] Every move, rename and delete recorded and undoable, like git

### Phase 3 — Playlists and tags · LOCKED
*"the media lives in one folder but is referenced in multiple playlists."* His downloader makes numbered folder copies per YouTube playlist and downloads a video once per playlist it is in — intake keeps ONE copy (byte-identical only) and turns each YouTube playlist into a playlist that references it.
- [ ] Each video stored once, in one folder; playlists reference it
- [ ] Tags · playlists follow a file by fingerprint, not path · M3U export

### Phase 4 — The server · LOCKED
The server runs on the **Mac mini** (the MacBook during development); the **TerraMaster (Debian Linux) is storage only** — an App Store app cannot run on it. The mini reads Nineveh over the network; one App Store product. **An Apple walled-garden app** — *"this is an apple walled garden app."* Everything runs on Apple devices; storage can be any drive or share. **Intake runs in the app on the Mac.** His TerraMaster Drop watcher (`nineveh-drop.service`) is his personal setup, not part of the product.
- [ ] Runs on a Mac mini · the Drop-folder intake · transcoding · DLNA for smart TVs

### Phase 5 — The Theater · LOCKED
- [ ] Apple TV app with folders, playlists and tags on the top level

### Phase 6 — Spin-offs · LOCKED
- [ ] Commander, Library and Theater as their own self-contained apps (no shared package)

---

## ARCHITECTURE DECISIONS

- **Platforms, first release: Mac, iPad and iPhone.** The **Mac mini runs the media server**; the
  **iPad runs the controlling app — and so can an iPhone and the Apple silicon MacBook.**
- **During development the MacBook stands in for the server**; a Mac mini takes over after the App Store release — *"i will most likely use the macbook to be the simulator and use a mini after it gets published in the app store."*
- **The iPhone app is also a remote control** — *"i am invisioning the ios app being a remote control as well."*
- **Apple TV:** a Theater app on the box reads from the mini. **Smart TVs:** DLNA.
- **Deleting:** *"trash by default but can be toggled delete instantly by user"* — 30-day Trash by
  default; a setting switches to instant delete. (Deleting in Infuse removes files from the server
  with no way back — that is the case this guards.)
- **Duplicates:** delete only byte-for-byte copies — *"if in doubt leave it."* Same exact name → merge, keep the bigger.
- **Clone for backups (one-way), sync for working folders (two-way).**
- **Transcodes** — to standardize the library and to serve smart TVs.
- **Look:** Liquid Glass and Apple's design language. The BBS-style library structure underneath
  stays internal and is never visible to the user.
- **Content:** curates what the user owns; ships no content of its own.
- **Folder tree mirrors the IDs** — trunk `Lyceum.mediaworks/`, one folder per app.
- **Storage:** none yet. The files are the data; add SwiftData only if the library needs its own index.

---

## PLATFORMS — Mac · iPad · iPhone · Apple TV · LOCKED by Michael 2026-10-10

Every line agreed on the amber page `CLI Claude.Apartment/Workshop/Lyceum-Mediaworks-iOS-AppleTV-DRAFT-2026-10-10.html`.

- **The Mac app is the source of truth for the library.** Only the Mac app asks for the library folder. It keeps a **cached copy** of the library (folder tree, names, tags, pictures); the iPhone, iPad and Apple TV apps read that cache and never pick folders themselves. *"i dont want any other app besides the mac app to ask that, i want the mac app to be the source of truth for the library."*
- **EXCEPTION — VIDEOS YOU PUT ON THE iPHONE/iPAD YOURSELF (his word 2026-11-09 ~08:1x, amber 004.1):** *"videos i put on my self should play and be copied to the lyceum"*. Bends the line above: the phone/iPad still never picks the LIBRARY folder, but it plays its own videos (not only synced copies) and sends each one up to the Lyceum (through the master, like any import). Setup asks Find your Mac / Only this device (iPhone + iPad only, not TV); changeable in Settings.
- **The cache travels both ways — a hybrid.** Straight from the Mac over the home network when it is reachable (freshest); otherwise the last copy the Mac saved to iCloud, in **end-to-end encrypted CloudKit fields**. *"icloud can be considered as secure if not more secure than the users home network."* The cache is only the listing — playing still needs the Mac or mini serving.
- **The Mac is the gatekeeper.** A change from any iPhone or iPad goes to the Mac; the Mac writes it, then updates every device (cache and synced copies). Devices never sync with each other; a change made away waits on the device. *"if one ios device changes a file the mac updates all nodes."*
- **Sync toggle on each iPhone — a physical copy of the files**, so the phone (and the iPhone Duo) plays on its own. **Two modes, as iTunes had them: Automatic** (the whole library) **or Manual** (only CHECKED media files). **One checkmark per file, shared by all devices (the Mac keeps it):** Automatic devices hold everything, checked or not; Manual devices hold only checked files — uncheck anywhere → off every Manual device; recheck anywhere → back on. Only the device's copy is removed, never the library's. **The toggle is PER DEVICE** — *"the toggle to manual or automatic synch is per device."* *"i think itunes used to call it autommatic synchronization or manual synchronization."*
- **Folder switches for sync, PER DEVICE (2026-10-17):** *"he doesnt want to uncheck them because unchecking will remove from other devices he only wants to toggle folders to synch"* · *"all folders probably should get a toggle on or off"* · *"first synch off"*. Every folder page on iPhone/iPad has **Sync to This Device** (top of the library: **Sync Everything to This Device**). A folder never switched follows the folder above; the top starts **OFF**, so a new device copies nothing until a folder is switched on. Automatic = every media file in the switched-on folders; Manual = the checked ones there. Checkmarks are untouched. Folder rows show an iPhone mark when they sync. Switching a folder off removes this device's copies of it.
- **Sync status line (2026-10-17):** *"a total number of media files slash how many files are on your device with a how many are left to synchronize"* + *"120 GB copieed of 428 GB total 40 GB free"* → `37 / 120 on this device · 83 left to sync · 120 GB copied of 428 GB total 40 GB free — copying <file>`.
- ⬜ **Fill as much as fits, with a priority order** — his ask 2026-10-17 (*"synch as much as it can … a priority method to weigh media files"*). Today a sync that does not fit copies nothing. Priority order NOT chosen yet (offered: 👍 · in a playlist · recently played · newest added · smallest first).
- **Every change from another device can be reversed from the Mac.** The Mac applies it at once and lists it under **"Changes from devices"** (device · what · when · before → after) with **Undo** on each; Undo is passed to every device. Covers checkmarks, 👍/👎, iPad tag edits and Trash deletes. *"the change should need to be able to be reversed if the mac (user) disaproves."*
- **iPhone player (Theater):** Library ↔ Theater swipe (off while a video is full screen; swipe down to leave) · full screen · **long press = landscape while the iPhone stays rotation-locked in portrait** (*"i may only watch one or two videos a week"*) · quick tap = the remote's six buttons + a thin scrubber, hiding after ~3 s · 👍/👎 in a top corner of that overlay, flashing large when tapped · double-tap left/right = 10 s back/ahead. · **swipe right = 👍, swipe left = 👎** in full screen — since 211 the video follows the finger and slides off; 👍 = rate + uncheck + next, 👎 = rate (unchecks) + next (his 2026-10-17: *"after accepting thumbs up or thumbs down it is upposed to uncheck and move to the next song"*; = TV ▲/▼ with Media File Processing on) (2026-10-17: *"that is too intense i just want to swipr right or swipe left"*); the corner buttons stay. · **one tap = controls; with them up, a tap anywhere = pause / play** (2026-10-17: *"tap once to bring up controls and tap anywhere to pause or play"*); paused keeps them up, playing hides them after ~3 s.
- **STATUS TAB ON EVERY MAC = THE WFC PAGE (2026-10-18, build 221):** *"it needs a simpler way to see it"* · *"WFC is our term but it is called Status in the tab"*. WFC = "waiting for caller". `AppMode.status` (antenna icon) next to Library · Commander · Theater shows `NetworkView(embedded: true)`; the empty-Library page and menu-bar Show Network… stay. Not made the default tab (offered for servers, not answered).
- **iPHONE: FOUR PAGES — LYCEUM MEDIA · LYCEUM LIBRARY · LYCEUM THEATER · SETTINGS (2026-10-18, build 220):** *"lyceum media and lyceum library? where library is the checkbox and playlist management"* → *"yes"*. Media (`MacLibraryView(mediaOnly: true)`) = only media files with a copy on this phone and folders holding one (count = copies), Play All/Shuffle, no checkboxes, playlists, sync switches or Sync menu; empty → points to Library. Library = everything (the 216 filter moved off it), checkboxes, playlists, folder sync switches, Sync menu. Page numbers are constants (`PhonePlayer.mediaPage…settingsPage`); Play still jumps to Theater. ⚠️ Media counts stat every file per redraw (`copies(in:)`) — watch for lag on a big library. Not yet run.
- **iPHONE: SETTINGS IS THE THIRD PAGE; RELAY IMPORTS MOVED INTO IT (2026-10-18, build 218):** *"add a third sheet for settings"* (after the iPhone was found to have no way into Settings) · *"menus cant have an (i) means two things either use a sheet instead of a menu or that menue option does not match … the other menu options"*. PhoneHome = Library · Theater · Settings, three dots, swipe either way (direction-aware slide). Settings page = the same SettingsView (Your Mac, Sorting, new Imports section with Relay Imports + (i), Deleting, Buttons & Help, Library). Sync menu = sync choices only. ⚠️ Not yet run — the 10-10/10-15 notes say pagers drew the Library blank on iOS 27; this keeps the one-page-at-a-time ZStack, untested with a Form page.
- **CHECK FOR NEW VIDEOS (052, 2026-12-08, relayed by Grok):** Subscriptions' Refresh has a name that says what it does, on every device, and the result is in words: "3 new videos", "No new videos", or that the last check had a problem (`SubscriptionFeed.result`). A status line in any other shape is shown as it is. The downloading tool's own scheduled runs show up by the five-minute library walk.
- **MOVE TO TRASH ON THE iPHONE'S FILE PAGE (051, 2026-12-08, TestFlight feedback on 312):** *"Where is delete?"* Only the iPad and Apple TV had it. Asks first unless Instant Delete is on. The page closes after, on iPad too.
- **STREAMING NEEDS NO SYNC, AND LYCEUM MEDIA SAYS SO (050, 2026-12-08, TestFlight feedback on 312):** *"What if i dont want to sync to my phone and only want to stream to it?"* It already streamed with sync off; the page only said to turn syncing on. New Streaming section opens Lyceum Library. The foot of the page shows the server's build only when it differs from the device's.
- **INSTANT DELETE (2026-12-07, relayed by Grok):** *"Instant if instant delete is toggled on."* A switch in Settings on Apple TV, iPhone and iPad (`InstantDelete.swift`), off by default. Off: every Delete and Move to Trash there asks first. On: none ask. Always the 30-day Lyceum Trash. It replaces the 2026-10-28 "remove the are you sure" on Apple TV. ⚠️ Not the Mac's "Delete instantly", which skips the Trash; the Mac's Library and Commander are unchanged.
- **NOW PLAYING IS AT THE FOOT OF THE PAGE (2026-12-07, relayed by Grok):** it was a row above the list, outside the NavigationStack: scrolling up landed on it and Back there left the app. Now a button beside Settings, inside each page, with the same press-and-hold controls. Not on the top page, like Settings (his 2026-10-28 "dont put settings button on the top").
- **MEDIA FILE PROCESSING SAYS WHAT IT DOES, ON SCREEN (2026-12-07, relayed by Grok):** the description sits in the switch's own row on Apple TV instead of under "What these do", and says Thumbs Down creates a playlist, the same as Thumbs Up. A section footer was tried first: it can't take focus, so it ran off the bottom of the Settings panel.
- **THE WAITING SCREEN IS NOT A DEAD END (2026-12-07, relayed by Grok):** "Your Library Comes From Your Mac" names the Mac it is waiting for, says to open Mediaworks there, and has Check Now. With no library yet the device looks every 10 seconds (was 60); with one, once a minute as before.
- **APPLE MUSIC SAYS WHY IT DIDN'T PLAY (2026-12-07, relayed by Grok):** nothing played on the Apple TV and no reason was seen. A failed play wrote its reason at the top of the page, off screen. Now an alert, a spinner on the picked row, and a check of `MusicSubscription.current` (no subscription, or the Music app never opened on that device). ⚠️ The cause on that Apple TV is not known yet.
- **SYNC MENU TITLED "Lyceum Syncing" (2026-10-18, build 217):** *"the con is ambiguous so it should have a title or something when the popup is revealed that says Lyceum Synching"* · *"does this need an (i)"* — a menu cannot hold an (i), so Relay Imports has a grey second line. Mode titles were already "Automatic — every media file" / "Manual — checked files only". ⚠️ Found 2026-10-18: **the iPhone (PhoneHome) has NO way into Settings** — the gear lives only in `ContentView.modeSwitch`, used by the Mac's own-library views. Proposed: "Settings…" in this menu — unanswered.
- **iPHONE FOLDERS LIST ONLY WHAT IS ON THE PHONE (2026-10-18, build 216):** *"it showed hundreads of unchecked media files you had to scroll past before seeing the first checked songs. can you have it not show media files that are not on the phone?"* With Sync Automatic/Manual, a folder lists only media files with a copy on this phone (`DeviceSync.hasCopy`); non-media files and folders stay; Sync Off lists everything (nothing is on the phone by design). Playlists and Play All unchanged. ⚠️ Not yet seen on his phone.
- **AN (i) AFTER EVERY SWITCH IN SETTINGS (2026-10-18, build 215, `InfoButton.swift`):** *"i never looked in setings before … it is like ive never seen it before"* · *"under an (i)"* · *"dont want too much text to make it look messy"* · *"if needed put an (i) under every switch to put the more info text"*. `.info("…")` puts the (i) right after a switch (popover on Mac/iPhone; on the TV a "What these do" row with an alert, since a heading can't take focus). The grey explanation paragraphs (section footers, on/off descriptions) moved into the (i)s; live status lines stay. A section with no switch (Devices That May Send Files) keeps one (i) by its heading (`InfoHeader`). Mac Settings, Sorting, Machines, Import Drive, Smart TVs; iPhone Your Mac; TV Settings. ⚠️ Not yet seen on screen.
- **ONE MASTER TICK FOR EVERY MAC, THROUGH iCLOUD (2026-10-18, build 214):** *"is there a way to toggle on one computer and the change take effect on all computers? can we somehow use icloud preferences to know which computer name was chosen to be leader? and automatically tell the group of macs to listen to the master?"* · *"every mac is on my apple id"*. Why: songs he unchecked on the TV came back — no master was ticked, so Lab B and the MacBook each kept their own checkmarks and the TV got whichever Mac answered (both announce `_lyceum._tcp`, seen 07:40). Ticking/unticking Master writes a `MasterChoice` record (name + fresh id, encrypted) to the private database (`LibraryCloud.saveMaster`); every Mac reads it every 30 s (`LibraryPartner.takeCloudChoice`): the named Mac ticks itself (only if it is a server), any other unticks itself and adds the master to its servers so the existing follow starts. No master chosen → followers keep the last orders (going back to their own older marks would bring back unchecked songs). A Mac ticked before 214 publishes itself when iCloud has no record. Machines window shows the iCloud master. ⚠️ Every Mac needs 214. Not yet run on real Macs.
- **IMPORT ON ANY MAC — DROP FOLDER + FILE → IMPORT… (2026-10-17, build 213):** *"a hybrid of both because you could drop them to a drop folder and mediaworks can process a finder file > import can zero in on a local drive or folder"*. Settings → General → Import Drive works on a Mac with NO library too: each file that has finished arriving (size+date unchanged, >20 s) becomes an import job for the master (filed by tags there); never sent twice (outbox remembers the path); the original goes on DONE. **File → Import…** (⇧⌘U) = the former Send to Server window.
- **EVERY MAC: THREE TABS + THE NETWORK AS THE START PAGE (2026-10-17, build 212):** *"this would be the perfect location of the 'waiting for caller' page but it should also list the tabs library commander and theater. on all servers and clients. not all macs will be servers. the screen says this mac is a server and asks for a folder or playlist."* A Mac with no library folder now has Library · Commander · Theater (Commander opens on the Lyceum). Nothing chosen = the Mediaworks Network map (both library views, Mac). Role in plain words: "<Mac> is a client of …" / "is a server (and the master)". Library Play → the Theater tab (no more pop-up player); the Theater streams Lyceum files, checking an unchecked one first (his 10-15 play rule), and resumes by file.
- **THE LYCEUM IN COMMANDER (2026-10-17, build 210, `LyceumPlace.swift`):** *"the user selects within the users natural choice of panes to use the drive dropdown to choose a network location or local drive"* · *"you are not supposed to do coming soon placeholders"* · *"when in the commander mode its not supposed to be in theater mode … commander panes have mini players and quicklooks"*. **Lyceum** is the first entry in EITHER pane's drive list (virtual `/Lyceum Network`, listed from the library). Copy/Move local → Lyceum folder = import job into EXACTLY that folder (master lands it there, or hands it to the server holding the trunk); Copy keeps the original, Move lets it go on DONE. Lyceum → local = download (Move out = copy, size-checked, then the holder trashes its copy). Within the Lyceum: move (same server, or handed across file by file, source trashed only after it shows there) and copy. Rename / New Folder / Delete in the Lyceum = requests to the holding server(s) (`renameFile`, `newFolder`, `moveItem`, `renameFolder`, `trash`); checkmarks + playlists follow. **Double-click in Commander now plays in the pane's mini player** (was: jump to Theater). Lyceum files stream via the new **`/preview/`** route — any checkmark, only for ticked servers and approved devices; `/media/` keeps PL9. A Mac with no library now deletes to the Mac Trash (it silently did nothing before). ⚠️ Not yet run on real Macs.
- **MEDIAWORKS NETWORK window (2026-10-17, build 209, `NetworkView.swift`):** *"it could show the mediaworks network topology and include something like the lyceup llocation as it relates to the servers and shows the clients and import activity"*. Menu-bar status → **Show Network…** (also Window menu). Servers on top (master first, crown) with their Lyceum folders + file counts; devices that called THIS Mac below, by the name they send (servers now remember callers: `LibraryCatalog.clients`, streams by address); lines move (dash phase) while streaming or importing, orange when stuck; Imports list underneath. Device icons are guessed from names. ⚠️ Not yet seen on screen.
- **IMPORTS THROUGH THE MASTER, iPHONE AS RELAY (2026-10-17, build 208, `ImportJobs.swift`):** *"it uses the iphone as the 'media file cloud'"* · *"if the iphone locks it reverts to the macbook if both are lost then an error is presented to the user"* · *"if the macbook is asleep and the iphone locked then the master server displays the error and since both are offline neither will get the goahear to delete the unimported originals. all being 'tie broken' by the master server"* · *"master is recommended to be online 24x7 with UPS backup"* (said under the Master checkbox). Send to Server registers each new/Keep-Both file as a JOB with the master (`importRegister`; other servers forward to the master). Every holder runs a tiny file server announced as `_lyceum-src._tcp` (name = device). iPhone **Sync menu → Relay Imports From Your Mac** copies waiting files off the Mac (keeps 10 GB free) and tells the master (`importHold`). The master pulls each job iPhone-first, then the origin Mac, **resuming with Range** (tested), stages in `<Import Drive>/.Lyceum Incoming/`, lands it in `Sent from <Mac>/` for intake. Neither reachable → error on the master (Import Drive window + status) and on the Mac. **Originals deleted ONLY when the master's list says DONE** (Mac: per Delete-instantly; iPhone: its relay copy). Done jobs kept 7 days so a sleeping sender still hears. The Mac's outbox survives relaunch (security-scoped bookmarks). Senders + relays approved in **Devices That May Send Files**. Replace still goes direct to the holder (206 path). ⚠️ Not yet run on real devices. iPhone relay works only while Mediaworks is open (locked → the master falls back to the Mac, by design).
- **THE MASTER — A CEREMONIAL TIE-BREAKER, PEER TO PEER (2026-10-17, build 207, `LibraryPartner` + `LibraryCatalog` MARK: The master):** *"there probably should be a supervisor or master server and then subservers or workers that could house parts of the library"* · *"if the master is toggled off or a leader cant be decided then the mediworks uses the most recent playlist the leader server buffers all playlists and file lications among all devices via the cloud"* · *"mediaworks should 'fail safe'"* · *"metephorically the icloud carries the leading servers standing orders"* · *"the master is a title and is a formality to be a tie breaker more tham a keysyone. it is cerimonial"*. Settings → General → Mediaworks Machines → **Master** (servers only). Once any Mac is master, every server keeps the WHOLE library's checkmarks + playlists and changes them at once; each change goes to every other server as a `MarksPatch` (adds/removes only — tested: a change made away never wipes what the master did meanwhile). The master's copy settles disagreements: followers adopt its orders each refresh, with their not-yet-taken changes laid back on top. Changes for the master wait in `MasterWaiting.json`, never dropped. Followers NEVER write their own Marks.json/.m3u8 while following (backed up as `Marks.before-following-…json`); the master backs up its own (`Marks.before-master-…`) then merges each server's marks once (adds only). No master / two claiming → each keeps the last orders (`MasterOrders.json`, else the iCloud copy); **only the master writes iCloud**. Paths stay the key (*"file locations"*). ⚠️ **Not yet run on the real Macs.** Known gap: a file moved on a follower re-points marks through the patch only as remove+add.
- **SEND TO SERVER (Mac → server Mac), 2026-10-17, build 206 — `SendToServer.swift`:** *"i want the app to take the queued media files i select on my macbook and have media works transfer them to the designated servers remote library so all the imported songs get processed and filed away"*. File → **Send to Server…** (⇧⌘U): pick files/folders → queue (files / left / GB sent of total). The Mac offers each file on a PRIVATE listener (not announced — it does not become a server); the server downloads it into its **Import Drive** under `Sent from <Mac>/` (`.partial` until whole) and intake files it by tags. **Duplicates:** *"by name first and byte for bite after"* — a name anywhere in the library → the holding server hashes its copy (SHA-256), the Mac hashes its own → prompt **Keep Both / Replace / Skip** (+ "do the same for the rest"). Replace goes straight to the holder, old file to its Lyceum Trash. **The Mac's copy** after a safe arrival follows Settings → Delete instantly (Mac's own Trash otherwise) — *"trash if trash is selected delete emediately if selected"*. **Who may send:** the server asks once per Mac — Settings → General → **Macs That May Send Files** (Approve/Deny/Remove); a server downloads only from the sending Mac's own address. ⚠️ **Not yet run end to end** — needs build 206 on the server AND the sending Mac, and an Import Drive chosen on the server.
- ⛔ **NO CLUTTER ON THE SMALL iPHONE SCREEN — his rule, 2026-10-17:** *"we must remember we cant clutter the small iphone screen with settings all over the place"*. Before adding a button or switch to an iPhone screen, look for a gesture or an existing control that can carry it.
- **Which views where:** **Mac — Library · Commander · Theater.** **iPad — Library · Theater** (no Commander). **Apple TV — one combined Library-Theater screen, not tabbed like the Mac.**
- **iPhone = a companion remote, modelled on the Squeezebox remote** (*"what i liked about it and miss was the remote control"*). It does not play or show the video (no picture-in-picture, no scrubber bar — *"the user can see on the tv"*). It shows the poster or album art and the file's tags, jumps chapters, manages Next Up, and has six real-time buttons: **|< previous · << rewind · ■ stop · ▶︎/❚❚ play-pause · >> fast-forward · >| next**. **👍 Thumbs up** checks the file (sync checkmark) and adds it to a "Thumbs Up" playlist that only points to it; **👎 thumbs down** unchecks it — out of Manual sync rotation, never deleted. *"thats the point of thumbs downing it to take it out of synch rotation."*
- **iPad = a quasi-full app** — more screen room, but **no persistent presence: never the media server or transcoder.** It **edits tags and uses the Web Metadata Scraper**, each change sent to the Mac to write. **It can delete, but only into the 30-day Trash**; deleting instantly is Mac only. Moving and renaming files is Mac only.
- **Apple TV:** the Theater, **definitely no Commander**, and **not a primary writer**: light upkeep only — an occasional edit or spelling fix, and moving a file from one playlist to another, each sent to the Mac. **Fields like Genre or Media Kind are pick lists** — no typing with the remote.
- **Apple TV syncs the LISTING only — never copies of the files.** *"apple tv is synch only with no physical copies."* No Sync menu on tvOS; it plays by streaming from the Mac. Ordinary streaming buffer/cache is fine — *"it can buffer or cache the files or what ever is normal."*
- **The Apple TV app starts inside this project, for now** — *"keep it in this project for now"*; the Theater spin-off (Phase 6) comes later.

---

## ROLES & SERVERS — PLAN, NOT CODED (talked through 2026-10-11)

*His word: "no coding yet". Captured as decided so far; open items marked ⬜.*

- **Why:** Mediaworks now runs on **Lab B and the MacBook**. Devices took whichever Mac Bonjour found first (build 144 added Settings ▸ Your Mac to pick one). He wants each machine to have a **role**.
- **Roles, per machine, chosen in Settings** (his: *"a toggle in settings to turn on media server or turn on system operator per mediaworks machine"*):
  - **Theater** (watch) → the **Theater tab**. Apple TV is Theater only, always. iPhone, iPad and Mac may turn it on.
  - **System Operator** (manage) → the **Commander tab**. Mac, iPhone, iPad.
  - **Media Server** (serve) → the **Library tab + the "waiting for caller" status**. **Mac only.**
  - Roles combine (checkboxes); an iOS device can be **Theater + System Operator** (his words).
- **Every non-server device reads the server's CACHED LIBRARY** — Theater browses it to play, System Operator browses it to edit. Never the "waiting for caller" screen (*"it should also need to be able to see the cached library, but not the waiting for caller"*).
- **Lab B = Media Server** for video, library at **Nineveh ▸ Library ▸ Lyceum**. **MacBook = System Operator**, opening the same Nineveh folder directly, serving nothing.
- **iOS System Operator = remote administrator** (his: *"they can edit the library but NOT serve the files they have to copy their media files to the mac server"*): edits (tags, checkmarks, rename, move, delete) are sent to the Media Server to carry out. ⚠️ Supersedes the older line above that moving and renaming are Mac only — to be confirmed when built.
- **NEW ARRIVALS** — his name (*"New Arrivals? it has a video rental store vibe"*; considered Inbox, Quarantine, Staging, Processing). A folder in the library where new media lands: videos copied up from an iPhone/iPad, and batches downloaded on Lab B (e.g. Internet Archive). The System Operator processes it in Commander — Web Metadata Scraper for tags, then moves each file to its subfolder.
  - **New Arrivals is a PLAYLIST of its own until each file is filed** — his answer, 2026-10-11: *"maybe they are a playlist all on their own untill integrated elsewhere in the lyceum, that way if the user wants to preview them in the theater they can."* Filing a file takes it off the playlist.
- **WATCH FOLDER: SSD → Nineveh New Arrivals** — his ask, 2026-10-11 (*"a synchronizing utility that 'moves' or copies media files from the ssd new arrivals folder to merge in the nineveh new arrivals folder"*; he wants it in the code, later — *"not now because we are talking"*). Downloads (Internet Archive, YouTube) land on an **external SSD on Lab B**; each **finished** file is **moved** into **Nineveh ▸ New Arrivals**, so there is only ever one copy and New Arrivals lives where every Mac and the Apple TV reach it.
  - **Built into Mediaworks** as a Media Server setting ("Watch folder"), Apple frameworks only, its activity in the menu-bar status. (Hazel exists but is another paid app with its own rules.)
  - **Only finished files move:** size unchanged for a minute, and never `.part` / `.ytdl` / `.crdownload` / other in-progress names.
  - **Copy → verify identical → then delete the SSD copy** (a move across drives is really a copy).
  - **Same name already on Nineveh: compare, never add "(2)"** (Skills Lab: compare on collision, never suffix). Identical → drop the extra; different → hold it back and report.
- **Upload to server** (iOS → Mac over the home network) into New Arrivals — big files need progress and must survive a dropped connection.
- **Must move onto Nineveh** so every machine sees the same: per-file **checkmarks** and the **change history** (today kept on each Mac; playlists already live in the library as .m3u8).
- **System Operator edits → tell the Media Server to re-read at once** (today it re-walks every 5 minutes).
- **ASK "WHICH MAC?" when more than one is serving and none is chosen** — his catch, 2026-10-11: he opened the Apple TV app with Mediaworks running on two Macs *"and the apple tv didnt ask"*. Build 144 put the choice only in Settings ▸ Your Mac (default "Any Mac"); instead, the Apple TV, iPhone and iPad ask the first time, listing Macs by computer name, and remember the answer — Settings is just where to change it. **With the roles work** (his word).
- **One library per server on each device** — separate cached copy, synced files, iCloud copy and offline changes per Mac (the iCloud copy is one shared record today — two servers would overwrite each other).
- **PARKED — audio:** Lab A as an audio server beside Lab B for video. *"weve only worked video, im not ready to work on audio yet."*

---

## ATTRIBUTION

- Original work by Michael Fluharty, engineered with Claude.
- No third-party packages yet. Any added later are credited here with author and license, with the
  standard no-ownership disclaimer.

---

## APP STORE CONNECT

*Claude: Update this section as information becomes available.*

- **Name:** Lyceum Mediaworks (reserved 2026-10-06; "USA" suffix held in reserve, not needed)
- **Bundle ID:** `com.lyceum.mediaworks` · **Category:** Entertainment (changed from Video 2026-10-06 — audio and video)
- **Uploaded:** macOS 1.0 (4), 2026-10-06 19:08 — validation passed, **not submitted for review**
- **TestFlight:** macOS 1.0 (142), uploaded by him 2026-10-11 13:11, internal group **Lab B** (him) — Testing; build 4 expired by him. iOS and tvOS are **not** on the App Store Connect record (macOS only) — he runs iOS/tvOS from Xcode instead.
- **Icon:** temporary (glowing knight); final icon pending
