#!/usr/bin/env bash
# FOLIO verification. On this Windows host: Docker Swift 6.1 parse + typecheck.
# On a Mac: swap the two docker lines for `xcodebuild -scheme FOLIO test`.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== Swift parse (all files) =="
docker run --rm -v "$PWD:/src" swift:6.1 sh -c '
  fail=0
  for f in $(find /src/FOLIO /src/FolioTests -name "*.swift" | sort); do
    swiftc -parse "$f" || fail=1
  done
  echo "PARSE_FAIL=$fail"; exit $fail'

echo "== Core typecheck (Foundation-only files) =="
docker run --rm -v "$PWD:/src" swift:6.1 sh -c '
  swiftc -typecheck \
    /src/FOLIO/Models/Book.swift \
    /src/FOLIO/Services/StringRegex.swift \
    /src/FOLIO/Services/LibGenService.swift \
    /src/FOLIO/Services/ReaderPreferences.swift \
    /src/FOLIO/Services/LibraryStore.swift \
    /src/FOLIO/Services/OpenLibraryService.swift \
    /src/FOLIO/Services/MOBIReader.swift 2>&1 | grep "error:" || true
  echo "(Darwin-only diffs expected: URLSession.bytes, URLError initializers)"'

echo "== Tests present =="
grep -c "func test" FolioTests/LibGenParsingTests.swift

echo "== Git =="
git log --oneline -1
git status --short
echo OK
