# FOLIO — a sleek LibGen eReader for iOS

Dark, minimal eReader. Search LibGen mirrors, download once, read offline in PDF / EPUB / TXT.

## Run it (needs a Mac — this machine is Windows)

```bash
# 1. Open in Xcode 16+
open FOLIO.xcodeproj
# 2. Pick a Simulator (iPhone 17, iOS 17+) or your device, set a signing Team
#    (FOLIO target → Signing & Capabilities → Team), then ⌘R.
# 3. Tests: ⌘U  (FolioTests — parser + size + EPUB text unit tests)
```

No CocoaPods: one Swift Package, **ZIPFoundation** (EPUB unzipping), resolved by Xcode on first build.

## What works

| Area | Detail |
|---|---|
| Discover | Free-text search on `libgen.li` (verified live 2026-12-28), mirror failover: `.li → .is → .rs → .st`, format chips (PDF/EPUB/TXT), language picker, cover art with typographic fallback |
| Detail | `json.php?md5=…&fields=…&object=f` enrichment (publisher, year, pages, real size) |
| Download | `ads.php?md5=` → hidden `key` → `get.php?md5=&key=`; streams to a `.part` file, atomic move, progress ring; works without a key on some mirrors |
| Library | `Documents/Library/` + `library.json` index in Application Support. Import PDF/EPUB/TXT from Files (MD5 dedupe via CryptoKit), favorites, delete, storage summary, Continue Reading shelf |
| Reader | PDF: PDFKit, page-restore from saved progress. EPUB: container.xml → OPF spine → reflowed serif text, NCX TOC, images inline in document order. MOBI: PalmDOC LZ77 → reflowed text. TXT: UTF-8 reflow. Themes: Paper / Sepia / Ink, 15–24 pt text size |
| Settings | Preferred mirror, reader theme, text size |

## LibGen API notes (from live probing, not docs)

- `json.php` does **not** do free-text — `?fulltext=dune` returns `{"error":"No Request keys"}`. It answers by `ids=` or `md5=` only.
- Free-text search is HTML: `GET /index.php?req=<query>` → parse `<table id="tablelibgen">`. Column order varies, so `LibGenService.parseSearchHTML` identifies year/pages/language/size/extension by shape.
- `search.php` 404s on `.li`; don't use it.

## Design

Ink-black chrome (`#0B0B10`), amber accent (`#D9A441`), hairline separators, serif book titles.
Warm paper inside the reader. No accounts, no sync, no cloud.

## v0.1 limits (deliberate)

- EPUB: CSS ignored, EPUB 3 nav.xhtml TOCs fall back to chapter headings.
- MOBI: unencrypted, type 0/1 only, no TOC/images.
- DJVU downloads and shows a "reader handles PDF/EPUB/MOBI/TXT for now" card.
- Verify from this Windows host with `bash scripts/verify.sh` (Docker Swift 6.1 parse + core typecheck).
- App icon generated (amber book on ink, 1024 + legacy sizes in `Assets.xcassets`); SwiftUI views still need a real Xcode build to confirm (Linux Docker check: all 15 files parse; core types typecheck, remaining diffs are Darwin-only `URLSession.bytes` / `URLError` initializers).
- LibGen is a volunteer index of shared files — check local copyright rules; public-domain / owned editions are the safe default.

## Layout

```
FOLIO/
  App/            FolioApp (TabView shell)
  Models/         RemoteBook, LibraryBook, ReaderTheme
  Design/         Theme (palette, fonts, buttons, cards)
  Services/       LibGenService, LibraryStore, EPUBReader, ReaderPreferences
  Views/          Discover, BookDetail, Library, Reader, Settings, Root
  Components/     BookCoverView, MetaChip, ProgressBar
FolioTests/       LibGenParsingTests
```
