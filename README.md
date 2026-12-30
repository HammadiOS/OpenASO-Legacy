# OpenASO Legacy 0.2 — free ASO research for Intel Macs

A lightweight native SwiftUI tool targeting **Intel macOS 13 Ventura or newer**. Inspired by [OpenASO](https://github.com/hubab1/OpenASO) and its MIT-licensed ASO methodology. No local Xcode, Python runtime, Node.js, Electron or subscription is required.

## Installation / upgrade

Open the [Intel build workflow](https://github.com/HammadiOS/OpenASO-Legacy/actions/workflows/build.yml), choose the latest successful run, and download the versioned **OpenASO-Legacy-0.2.0-Intel-DMG** artifact. Unzip it, open the DMG and drag OpenASO Legacy into Applications. Quit the old app first and choose Replace. Your local workspace and app bundle ID remain unchanged. Consider copying your workspace before upgrading. The ad-hoc-signed personal-use build is not Apple-notarized. Verify its SHA-256 and review source; never disable Gatekeeper system-wide.

## Research modules

- **Keyword Explorer:** search Mac, iPhone and iPad listings by storefront. Prefer the native App Store web organic sample; extend verified ordered continuation IDs with catalog hydration when available. Catalog search fallback is clearly labelled and never receives a native difficulty estimate.
- **Keyword Discovery:** expand a seed using related public competitor metadata and explicitly labelled feature hypotheses; select and verify up to eight candidates, see median rating counts, title saturation, native-only difficulty, saved demand and CSV export.
- **Opportunity Scanner:** batch-test app ideas and combine saved demand and native competition only when both exist.
- **Market Comparison:** compare up to five country storefronts; inspect keyword overlap, ranking provenance, competitors, and export results.
- **Competitor Gap Lab:** sample up to eight apps, public pricing and recent reviews, find recurring problem signals with a review count, number of affected apps and example excerpts. Categories use transparent keyword matching, not AI sentiment.
- **Research Library / Rank Watchlist:** revisit dated snapshots, track market samples or target apps, see cumulative rating-count deltas for comparable sources, refresh manually, export CSV.
- **Metadata Lab:** validate user-entered title/subtitle/keyword field, repeated words and coverage. No publishing.
- **Apple Ads Popularity (optional):** generate a P-256 key locally or import your existing private PEM. Upload the public key through your Apple Ads account's API settings, enter the returned IDs, verify available ad accounts, and fetch up to 30 terms across completed weeks through Apple's official read-only insights endpoint. Store optional credentials in macOS Keychain only, never in workspace/CSV. No campaign creation, bids or spending functions. Requires an eligible account/API role; do not pay just to enable it. User CSV import remains available. This integration is not end-to-end account-tested without eligible credentials. Apple Ads scores are relative indices, not exact volume or Mac-specific demand.
- **Read-only MCP server:** 10 tools for app searches, local evidence, keyword expansion, competitor gaps and comparisons. Runs via the existing app executable with `--mcp-stdio`. It does not use Apple Ads credentials or alter the research workspace.

No telemetry. Public requests go straight to Apple. The local workspace is `~/Library/Application Support/OpenASO Legacy/workspace.json`, retaining the latest 500 search snapshots. Existing 0.1 data remains compatible.

## Apple Ads setup reference

[OAuth configuration](https://developer.apple.com/documentation/apple-ads-platform-api/implementing-oauth-for-the-apple-ads-platform-api), [account access](https://developer.apple.com/documentation/apple-ads-platform-api/access-overview), and [read-only search term popularity](https://developer.apple.com/documentation/apple-ads-platform-api/query-app-search-term-popularity-data).

## Limitations

Missing demand/difficulty stays unknown, never zero. Competition is a heuristic based on native sample ratings and metadata, not an Apple difficulty metric. Keyword leads are not verified autocomplete, and review gap labels are not semantic AI analysis. No exact competitor downloads, revenue or conversion, App Store Connect private fields, paid campaign analytics, notarization, or scheduled background refresh. Apple endpoints may change, rate-limit, or be unavailable. Live data access to Apple Ads has not been validated against a real account. Live public diagnostic is nonblocking. Some countries may lack results.

## Build

GitHub Actions on an Intel macOS runner targets macOS 13.0, runs core fixtures including parser, continuation validation, review gap categories, JWT signature, global popularity extraction, CSV and MCP smoke tests, verifies the compressed DMG and uploads a checksum. Actual operation on macOS Ventura must be tested on the user's computer.

On a compatible Mac with Xcode tools, `bash scripts/build.sh`.

## License

MIT. See LICENSE. Original upstream OpenASO contributors retain their copyright and attribution. This separately implemented Ventura UI/storage and public search parser follow the upstream documented public page structure.
