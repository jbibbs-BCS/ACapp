# Client Search Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Provide fast, client-only search by username/hostname, MAC address, and IPv4, across all sites by default or the selected site when one is selected.

**Architecture:** Replace the Clients page's dependency on global device search with a dedicated `ClientSearchViewModel`. It uses a five-minute, scope-keyed in-memory client index for name/IP/partial-MAC search and uses New Central's exact-MAC detail endpoint as a fast path. A small matcher isolates normalization, match ranking, and result limits from networking and SwiftUI.

**Tech Stack:** Swift 6, SwiftUI, Combine, Foundation, XCTest, URLSession with `MockURLProtocol`.

## Global Constraints

* Do not send unsupported `clientName`, `macAddress`, or `ipv4` filters to `GET /network-monitoring/v1/clients`.
* No site selected means tenant-wide connected-client search; a selected site scopes every client search to that site.
* Use `limit=1000` for client-index pages; do not impose the old 5,000-client global-search cap on this feature.
* The client cache is memory-only, valid for five minutes, and invalidated by pull-to-refresh or a scope change.
* A full MAC accepts colon, hyphen, dot, or unseparated input. Show no more than 50 client results.
* Preserve existing iPhone navigation-path behavior and iPad `onClientSelected` behavior.
* Keep alert acknowledgement and Devices-page global search out of scope.

---

## File Structure

| File | Responsibility |
| --- | --- |
| `ArubaCentral/Core/API/CentralAPIClientProtocol.swift` | Client-list and exact-MAC-detail API contract. |
| `ArubaCentral/Core/API/CentralAPIClient.swift` | New Central requests for paginated client lists and one exact-MAC detail request. |
| `ArubaCentral/Features/Clients/ClientSearchMatcher.swift` | Pure MAC normalization, full-MAC detection, local matching, ranking, and 50-result limit. |
| `ArubaCentral/Features/Clients/ClientSearchViewModel.swift` | Debounce, cancellable requests, five-minute scope cache, and exact-MAC fallback flow. |
| `ArubaCentral/Shared/Components/ClientSearchResultsOverlay.swift` | Client-only loading, result, empty, and error presentation. |
| `ArubaCentral/Features/Clients/ClientsView.swift` | Search binding, site-scope updates, refresh invalidation, and detail navigation. |
| `ArubaCentralTests/...` | Focused API, matcher, view-model, and view regression coverage. |

### Task 1: Define and verify the client-detail API boundary

**Files:**
- Modify: `ArubaCentral/Core/API/CentralAPIClientProtocol.swift`
- Modify: `ArubaCentral/Core/API/CentralAPIClient.swift`
- Modify: `ArubaCentral/Features/Clients/ClientsViewModel.swift`
- Modify: `ArubaCentral/Features/Search/GlobalSearchViewModel.swift`
- Modify: `ArubaCentralTests/Helpers/MockCentralAPIClient.swift`
- Modify: `ArubaCentral/Shared/Preview/PreviewMockClient.swift`
- Modify: `ArubaCentralTests/Core/API/CentralAPIClientTests.swift`

**Interfaces:**
- Produces: `func fetchClients(site: String?, limit: Int, next: String?) async throws -> PaginatedResponse<CentralClient>`.
- Produces: `func fetchClientDetail(macAddress: String) async throws -> CentralClient`.
- Consumed by: `ClientSearchViewModel` in Task 3 and existing client-list/global-search call sites.

- [ ] **Step 1: Write failing API request tests**

Add to `CentralAPIClientTests` a successful client-list response fixture and these tests:

```swift
func testFetchClientsIncludesSelectedSiteAndLimit() async throws {
    var capturedURL: URL?
    MockURLProtocol.requestHandler = { request in
        capturedURL = request.url
        return Self.jsonResponse(for: request, json: #"{"items":[],"next":null}"#)
    }

    _ = try await sut.fetchClients(site: "HQ Campus", limit: 1000, next: "2")

    let components = try XCTUnwrap(URLComponents(url: try XCTUnwrap(capturedURL), resolvingAgainstBaseURL: false))
    XCTAssertEqual(components.queryItems?.first(where: { $0.name == "site-name" })?.value, "HQ Campus")
    XCTAssertEqual(components.queryItems?.first(where: { $0.name == "limit" })?.value, "1000")
    XCTAssertEqual(components.queryItems?.first(where: { $0.name == "next" })?.value, "2")
}

func testFetchClientDetailUsesEncodedMACPath() async throws {
    var capturedURL: URL?
    MockURLProtocol.requestHandler = { request in
        capturedURL = request.url
        return Self.jsonResponse(for: request, json: Self.clientJSON(mac: "aa:bb:cc:dd:ee:ff"))
    }

    _ = try await sut.fetchClientDetail(macAddress: "aa:bb:cc:dd:ee:ff")

    XCTAssertTrue(capturedURL?.absoluteString.contains(
        "/network-monitoring/v1/clients/aa%3Abb%3Acc%3Add%3Aee%3Aff"
    ) == true)
}
```

Add private `jsonResponse(for:json:)` and `clientJSON(mac:)` helpers in the test file so fixtures are valid `CentralClient` payloads and do not duplicate HTTP response setup.

- [ ] **Step 2: Run the API tests to verify they fail**

Run:

```bash
xcodebuild test -project ArubaCentral.xcodeproj -scheme ArubaCentral \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  -only-testing:ArubaCentralTests/CentralAPIClientTests
```

Expected: compile failures because `fetchClientDetail(macAddress:)` does not exist and `fetchClients` still requires `search:`.

- [ ] **Step 3: Implement the minimal API contract**

Change the protocol and every conformance to the exact signatures:

```swift
func fetchClients(
    site: String?,
    limit: Int,
    next: String?
) async throws -> PaginatedResponse<CentralClient>

func fetchClientDetail(macAddress: String) async throws -> CentralClient
```

In `CentralAPIClient`, retain `site-name`, `limit`, and `next` construction for
the list request, remove the unused `search` argument, and implement detail
lookup with the existing safe path helper:

```swift
func fetchClientDetail(macAddress: String) async throws -> CentralClient {
    let request = try await buildRequest(
        path: "/network-monitoring/v1/clients/\(try pathSegment(macAddress))"
    )
    return try await perform(request)
}
```

Update existing calls to omit `search: nil`. In test and preview clients, add a
configurable `clientDetailResult`, a `fetchClientDetailCallCount`, and return a
representative client in preview. Do not add a server-side search query item.

- [ ] **Step 4: Run the focused API and compile checks**

Run:

```bash
xcodebuild test -project ArubaCentral.xcodeproj -scheme ArubaCentral \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  -only-testing:ArubaCentralTests/CentralAPIClientTests
xcodebuild build -project ArubaCentral.xcodeproj -scheme ArubaCentral \
  -sdk iphonesimulator CODE_SIGNING_ALLOWED=NO
```

Expected: API tests pass and the app compiles.

- [ ] **Step 5: Commit the API contract**

```bash
git add ArubaCentral/Core/API/CentralAPIClientProtocol.swift \
  ArubaCentral/Core/API/CentralAPIClient.swift \
  ArubaCentral/Features/Clients/ClientsViewModel.swift \
  ArubaCentral/Features/Search/GlobalSearchViewModel.swift \
  ArubaCentral/Shared/Preview/PreviewMockClient.swift \
  ArubaCentralTests/Helpers/MockCentralAPIClient.swift \
  ArubaCentralTests/Core/API/CentralAPIClientTests.swift
git commit -m "feat: add client detail API lookup"
```

### Task 2: Add pure client search matching and ranking

**Files:**
- Create: `ArubaCentral/Features/Clients/ClientSearchMatcher.swift`
- Create: `ArubaCentralTests/Features/Clients/ClientSearchMatcherTests.swift`

**Interfaces:**
- Consumes: `[CentralClient]`.
- Produces: `ClientSearchMatcher.normalizedMAC(_:)`, `isCompleteMAC(_:)`, and `rankedMatches(for:in:limit:)`.
- Consumed by: `ClientSearchViewModel` in Task 3.

- [ ] **Step 1: Write failing matcher tests**

Create tests using clients named `josh`, `Josh-iPhone`, and `Lobby Printer` at
two sites. Cover these examples:

```swift
func testNormalizeMACRemovesSupportedSeparators() {
    XCTAssertEqual(ClientSearchMatcher.normalizedMAC("AA-BB.CC:DD EE FF"), "aabbccddeeff")
}

func testCompleteMACRequiresExactlyTwelveHexCharacters() {
    XCTAssertTrue(ClientSearchMatcher.isCompleteMAC("aa-bb-cc-dd-ee-ff"))
    XCTAssertFalse(ClientSearchMatcher.isCompleteMAC("aa:bb:cc"))
}

func testExactMACRanksBeforeExactIPAndName() {
    let results = ClientSearchMatcher.rankedMatches(for: "aabbccddeeff", in: clients)
    XCTAssertEqual(results.first?.macAddress, "aa:bb:cc:dd:ee:ff")
}

func testNameAndIPv4MatchingAreCaseAndDiacriticInsensitive() {
    XCTAssertEqual(ClientSearchMatcher.rankedMatches(for: "JÓSH", in: clients).count, 2)
    XCTAssertEqual(ClientSearchMatcher.rankedMatches(for: "10.0.1.25", in: clients).first?.name, "Lobby Printer")
}

func testResultsDeduplicateAndCapAtFifty() {
    XCTAssertEqual(ClientSearchMatcher.rankedMatches(for: "client", in: duplicateHeavyClients).count, 50)
}
```

- [ ] **Step 2: Run matcher tests to verify they fail**

Run:

```bash
xcodebuild test -project ArubaCentral.xcodeproj -scheme ArubaCentral \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  -only-testing:ArubaCentralTests/ClientSearchMatcherTests
```

Expected: compile failures because `ClientSearchMatcher` has not been created.

- [ ] **Step 3: Implement the matcher without networking or UI dependencies**

Implement these APIs:

```swift
enum ClientSearchMatcher {
    static func normalizedMAC(_ value: String) -> String
    static func isCompleteMAC(_ value: String) -> Bool
    static func rankedMatches(
        for query: String,
        in clients: [CentralClient],
        limit: Int = 50
    ) -> [CentralClient]
}
```

`normalizedMAC` retains only hexadecimal characters and lowercases them.
For non-MAC terms, use `folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)` on query, name, and IP. Assign ranks in the exact order from the design: exact MAC, exact IP, exact name, prefix match, substring match. Deduplicate by normalized MAC, sort ties by display name then normalized MAC, and apply `prefix(limit)` only after sorting.

- [ ] **Step 4: Run matcher tests to verify they pass**

Run the Task 2 test command again.

Expected: all matcher tests pass without any URLSession, Combine, or SwiftUI usage.

- [ ] **Step 5: Commit the matcher**

```bash
git add ArubaCentral/Features/Clients/ClientSearchMatcher.swift \
  ArubaCentralTests/Features/Clients/ClientSearchMatcherTests.swift
git commit -m "feat: add client search matching"
```

### Task 3: Implement scoped cached client search

**Files:**
- Create: `ArubaCentral/Features/Clients/ClientSearchViewModel.swift`
- Create: `ArubaCentralTests/Features/Clients/ClientSearchViewModelTests.swift`
- Modify: `ArubaCentralTests/Helpers/MockCentralAPIClient.swift`

**Interfaces:**
- Consumes: `CentralAPIClientProtocol.fetchClients(site:limit:next:)`, `fetchClientDetail(macAddress:)`, and `ClientSearchMatcher`.
- Produces: `query`, `results`, `setScope(siteName:)`, `refresh()`, and `clear()` for `ClientsView`.
- Consumed by: `ClientsView` in Task 4.

- [ ] **Step 1: Write failing search-view-model tests**

Create tests around these behaviors:

```swift
func testGlobalScopeFetchesClientsWithNilSiteAndLimit1000() async
func testSelectedSiteScopesIndexFetch() async
func testSecondQueryUsesCacheWithoutAnotherListFetch() async
func testSiteChangeClearsQueryResultsAndUsesIndependentCache() async
func testRefreshInvalidatesCurrentScopeCache() async
func testCompleteMACUsesDetailLookupBeforeIndexFetch() async
func testDetailLookup404FallsBackToScopedIndex() async
func testOlderCancelledSearchCannotReplaceNewerResults() async
func testExpiredCacheRefetchesScope() async
```

Use an injected clock closure in the initializer so expiration can be tested
without sleeping:

```swift
init(
    apiClient: CentralAPIClientProtocol,
    now: @escaping () -> Date = Date.init
)
```

Add a queued paginated response capability to `MockCentralAPIClient` so the
tests can model `next` values and assert each call's `site`, `limit`, and
cursor. Configure `clientDetailResult = .failure(.serverError(404))` for the
fallback test.

- [ ] **Step 2: Run the view-model tests to verify they fail**

Run:

```bash
xcodebuild test -project ArubaCentral.xcodeproj -scheme ArubaCentral \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  -only-testing:ArubaCentralTests/ClientSearchViewModelTests
```

Expected: compile failures because `ClientSearchViewModel` is absent.

- [ ] **Step 3: Implement the cancellable scope cache**

Implement an `@MainActor` observable object with these public members:

```swift
@Published var query = ""
@Published private(set) var results: LoadState<[CentralClient]> = .idle

func setScope(siteName: String?)
func refresh() async
func clear()
```

Use an internal scope key (`global` or `site(String)`) and cache entry:

```swift
private struct CacheEntry {
    let clients: [CentralClient]
    let fetchedAt: Date
}
```

Subscribe to `query` with `removeDuplicates()` and the existing 400 ms debounce.
Ignore whitespace-only or fewer-than-two-character input. Cancel the previous
task before starting a new search. A full normalized MAC attempts
`fetchClientDetail` first; on `.serverError(404)` it proceeds to the scoped
index. Other API errors become `.error`; a valid cache remains searchable when
a refresh fails.

Fetch every list page with `limit: 1000`, record `next`, and check
`Task.isCancelled` between pages and before publishing. Cache only a complete,
successful fetch. Delegate all local matching to `ClientSearchMatcher`. When an
exact-MAC detail lookup succeeds while a site is selected, publish it only if
its `siteName` matches that scope; otherwise continue with the scoped index so
a client from another site cannot appear.

- [ ] **Step 4: Run the focused view-model tests**

Run the Task 3 test command again.

Expected: all listed cache, scope, direct-lookup, fallback, and stale-task tests pass.

- [ ] **Step 5: Commit the scoped search model**

```bash
git add ArubaCentral/Features/Clients/ClientSearchViewModel.swift \
  ArubaCentralTests/Features/Clients/ClientSearchViewModelTests.swift \
  ArubaCentralTests/Helpers/MockCentralAPIClient.swift
git commit -m "feat: cache scoped client search"
```

### Task 4: Replace the Clients-page global overlay with client-only search

**Files:**
- Create: `ArubaCentral/Shared/Components/ClientSearchResultsOverlay.swift`
- Modify: `ArubaCentral/Features/Clients/ClientsView.swift`
- Modify: `ArubaCentralTests/Features/Clients/ClientsViewTests.swift`

**Interfaces:**
- Consumes: `ClientSearchViewModel.query`, `results`, `setScope(siteName:)`, `refresh()`, and `clear()`.
- Produces: client-only selection into existing `onClientSelected`/`searchPath` navigation.
- Consumed by: the Clients tab on compact and regular-width layouts.

- [ ] **Step 1: Write failing view tests**

Extend `ClientsViewTests` with source-level/behavioral assertions suitable for
the existing SwiftUI test style:

```swift
func testClientsViewUsesClientSearchViewModel() {
    let view = ClientsView(apiClient: MockCentralAPIClient())
    XCTAssertNotNil(view)
}

func testClientSearchSelectionIsDeliveredToIPadHandler() {
    var selected: CentralClient?
    let client = Self.client(mac: "aa:bb:cc:dd:ee:ff")
    let view = ClientsView(apiClient: MockCentralAPIClient(), onClientSelected: { selected = $0 })
    view.testSelectSearchResult(client)
    XCTAssertEqual(selected?.macAddress, client.macAddress)
}
```

If the view does not already expose a testable selection seam, add an internal
`handleClientSearchSelection(_ client: CentralClient)` helper and test it via
`@testable import`; do not route search through `SearchResult`.

- [ ] **Step 2: Run view tests to verify they fail**

Run:

```bash
xcodebuild test -project ArubaCentral.xcodeproj -scheme ArubaCentral \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  -only-testing:ArubaCentralTests/ClientsViewTests
```

Expected: the new test seam or client-specific view model is not present.

- [ ] **Step 3: Implement client-only overlay and integration**

Build `ClientSearchResultsOverlay` from the existing material, loading, empty,
and `APIError.userMessage` presentation conventions, but accept only
`CentralClient` values:

```swift
struct ClientSearchResultsOverlay: View {
    @ObservedObject var viewModel: ClientSearchViewModel
    let onSelect: (CentralClient) -> Void
}
```

In `ClientsView`:

* replace `GlobalSearchViewModel` with `ClientSearchViewModel`;
* change `.searchable` prompt to `"Username, MAC, or IP"`;
* use `ClientSearchResultsOverlay` whenever the trimmed query is non-empty;
* send the selected `CentralClient` directly to existing navigation logic;
* call `searchViewModel.setScope(siteName: site)` when the picker changes;
* call `await searchViewModel.refresh()` from pull-to-refresh along with the
  existing list refresh, without requiring a site to be selected.

Do not modify `SearchResultsOverlay` or global Device search.

- [ ] **Step 4: Run focused UI and navigation regression tests**

Run:

```bash
xcodebuild test -project ArubaCentral.xcodeproj -scheme ArubaCentral \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  -only-testing:ArubaCentralTests/ClientsViewTests \
  -only-testing:ArubaCentralTests/APDetailViewTests \
  -only-testing:ArubaCentralTests/ThreeColumnDevicesViewTests
```

Expected: client search selection works on iPad and compact navigation remains intact.

- [ ] **Step 5: Commit the Clients-page integration**

```bash
git add ArubaCentral/Shared/Components/ClientSearchResultsOverlay.swift \
  ArubaCentral/Features/Clients/ClientsView.swift \
  ArubaCentralTests/Features/Clients/ClientsViewTests.swift
git commit -m "feat: add client-only search UI"
```

### Task 5: Run end-to-end verification and document the API constraint

**Files:**
- Modify: `docs/superpowers/specs/2026-09-13-client-search-design.md`
- Modify: `docs/superpowers/plans/2026-09-13-client-search.md`

**Interfaces:**
- Consumes: all prior tasks.
- Produces: verified behavior and a concise record that name/IP/MAC list searching is intentionally local because the New Central list API does not support those filters.

- [ ] **Step 1: Add a verification checklist to the design document**

Append these manual checks to the design document:

```markdown
## Manual acceptance checks

1. With All Sites selected, find the same connected client by username/hostname, IPv4, and colon-form MAC.
2. Repeat the MAC search using hyphenated and unseparated forms; verify the same client detail opens.
3. Select a site, confirm a client from another site is absent, then return to All Sites and confirm it returns.
4. Enter an unknown full MAC and verify a clear no-results state rather than an error.
5. Pull to refresh, then repeat a search and verify data is reloaded.
```

- [ ] **Step 2: Run the full automated test suite**

Run:

```bash
xcodebuild test -project ArubaCentral.xcodeproj -scheme ArubaCentral \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

Expected: all tests pass. If the named simulator is unavailable, select a booted iOS simulator with `xcrun simctl list devices available` and rerun using its UDID.

- [ ] **Step 3: Run a clean build**

Run:

```bash
xcodebuild build -project ArubaCentral.xcodeproj -scheme ArubaCentral \
  -sdk iphonesimulator CODE_SIGNING_ALLOWED=NO
```

Expected: `BUILD SUCCEEDED`; record any pre-existing warnings separately from this feature.

- [ ] **Step 4: Perform the manual acceptance checks**

Run the application against a New Central tenant containing clients at more than
one site. Complete all five checks added in Step 1. Capture the exact API error
and request context if a direct MAC lookup fails unexpectedly; do not fall back
to unsupported list filters.

- [ ] **Step 5: Commit verification documentation**

```bash
git add docs/superpowers/specs/2026-09-13-client-search-design.md \
  docs/superpowers/plans/2026-09-13-client-search.md
git commit -m "docs: verify client search behavior"
```
