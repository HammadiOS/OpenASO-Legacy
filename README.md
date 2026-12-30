# OpenASO Legacy

A lightweight native SwiftUI ASO research tool targeting **Intel macOS 13 Ventura or newer**. Inspired by [OpenASO](https://github.com/hubab1/OpenASO) and its MIT-licensed ASO research methodology. This is a compatibility-focused implementation, not a drop-in port of all original features. No Xcode, Python runtime, Node.js, or Electron is needed to run the packaged app.

## Installation

Open the [Intel build workflow](https://github.com/HammadiOS/OpenASO-Legacy/actions/workflows/build.yml), choose the latest successful run, and download the **OpenASO-Legacy-Intel-DMG** artifact. Unzip it, open the DMG, and drag OpenASO Legacy into Applications. This is an ad-hoc-signed personal-use build, not Apple-notarized; macOS may show a verification warning. Verify the artifact SHA-256 checksum and review the source before opening. Do not disable Gatekeeper system-wide.

## Version 0.1

- Search Mac, iPhone and iPad app listings across storefronts. Attempt the public App Store web organic sample first; fall back to Apple's iTunes public catalog search with explicit provenance.
- See sample position, app ratings, title, seller, pricing, screenshots, and limited recent public reviews (where Apple exposes them). Review keyword frequencies highlight areas for further investigation.
- Scan up to eight candidate keywords. Estimate competition from available **native** rating-count/metadata evidence; no fallback difficulty scores and no zero-demand assumptions. Import or manually enter Apple Ads popularity observations (1–100). The priority score is a simple heuristic, not income or rank prediction.
- Track keywords or target apps in dated search snapshots; refresh manually, and export result, review, watchlist, popularity and opportunity CSVs. Only native visible target positions are shown as ranks.
- Validate user-entered metadata (title/subtitle 30 characters, conservative keyword field 100 UTF-8 bytes), repeated terms, and candidate word coverage.
- Local read-only MCP stdio server for a compatible desktop client (`--mcp-stdio`); tools for app search, reviews, metadata leads and local evidence reads.
- No telemetry; local JSON workspace at `~/Library/Application Support/OpenASO Legacy/workspace.json`. Latest 500 search snapshots retained. No account credentials stored.

## Not implemented in this release

Live Apple Ads login/API credentials, App Store Connect private field reads, full ranking pagination, automatic background refresh, app listing publishing, exact downloads/revenue, Apple developer signing/notarization. Imported popularity data has its own date/source and does not establish Mac-specific search volume. Local MCP cannot automatically connect to a cloud ChatGPT session. Apple endpoints may rate-limit or change: failures are displayed, not fabricated. The web result sample can differ from personalized device rankings.

## Build

The GitHub Actions workflow runs on an Intel macOS runner and compiles with an explicit macOS 13.0 deployment target. It runs core parser, CSV, competition and persistence tests and a JSON-RPC MCP smoke test, checks the binary and signatures, creates a compressed drag-and-drop DMG, and uploads it with a checksum. Actual Ventura launch testing is still required.

On a Mac with Xcode command line tools, run `bash scripts/build.sh`.

## License

MIT. See LICENSE. Original upstream OpenASO contributors retain their copyright and attribution. The native web parser follows its documented public search-page structure; the interface and storage are separately implemented for Ventura.
