## What's Changed in v1.2.13 🚀

This release synchronizes core streaming providers with upstream **`MovieBox-TUI` (`v0.1.28` → `v0.1.32`)**, adds **4KHDHub domain failover**, improves **MovieBox preview & signed-cookie handling**, and fixes a build-breaking import in the Idlix service.

---

### ✨ Highlights & Upstream Sync (`MovieBox-TUI` v0.1.28–v0.1.32)

#### 🎬 MovieBox API Improvements
* **`X-Client-Build` Header & `x-client-info` Mirror**: Added official APK certificate stamp generation (`oneroom` salt) on signed requests to restore TV series streaming and avoid placeholder responses.
* **`resourceDetectors` Signed File Extraction**: Fetches subject details alongside `play-info/v2` and `resource/v2` to recover real signed MP4 files (both `resolutionList[]` and single-file `downloadUrl` + `firstSize`) with `User-Agent`-only headers to prevent HTTP 429 throttling.
* **Sticky `cloudfront-viewer-address` Fallback**: Tries standard requests first and automatically falls back to `0.0.0.0:443` on HTTP 403, remembering the fallback per client instance before refreshing the session token.
* **Signed Cookie Preservation on Duplicates**: Processes `play-info/v2` before detector and resource entries via `pushUniqueRelease` so `Edge-Cache-Cookie` and `Referer` headers are never dropped on duplicate URLs.
* **VIP-Gated Preview DASH Support**: Allows playable `/preview/.../index.mpd` streams returned by MovieBox (while continuing to strictly reject unhosted `/hls/` manifests) and clearly labels them with `[Preview 15m]`.
* **Clearer Placeholder Diagnostics**: Tracks skipped placeholder clips and surfaces explicit `play-info` error messages instead of silently returning empty results.

#### 🌐 4KHDHub Provider Upgrades
* **Ordered Domain Failover Pool**: Updated default domain from `4khdhub.one` to **`4khdhub.lol`** with automatic fallback across `4khdhub.lol`, `4khdhub.fans`, `4khdhub.dad`, and `4khdhub.one`.
* **`play4u` Watch Online Unwrapper**: Extended `unwrapWatchOnlineUrl` to decode `hubcloud.*/play4u?u=<base64>` (standard and URL-safe no-pad base64) in addition to `pages.dev`.
* **Noise & Archive Filtering**: Added `isNoiseResolverLink` to strip UI/promo/Telegram/asset links and expanded archive detection (`.zip`, `.rar`, `.7z`, `.tar`, `.tgz`, `.gz`, `.iso`, `.apk`, `.exe`).

---

### 🐛 Bug Fixes & Build Upgrades
* **Idlix Build Fix**: Added missing `import 'package:http/http.dart' as http;` in `IdlixApiService` to resolve compilation failure during Android builds.
* **Android Build Tooling**: Upgraded Gradle, AGP, and Kotlin (from prior workspace changes).
* **Duplicate Token Guard**: Skips redundant session re-saves when `x-user` returns the same runtime token.

---

### 🧪 Testing
* Added `test/moviebox_v32_test.dart` covering upstream `X-Client-Build` vectors, `cloudfront-viewer-address` fallback, `resourceDetectors` parsing, `pushUniqueRelease` cookie priority, 4KHDHub host pool, `play4u` unwrapping, and noise filtering.
* Updated `test/remote_config_test.dart` for the new `4khdhub.lol` default host.
* All MovieBox, 4KHDHub, and Remote Config unit tests pass (**41 / 41**).

---

**Full Changelog**: https://github.com/kokosip/stream-tv/compare/v1.2.12...v1.2.13
