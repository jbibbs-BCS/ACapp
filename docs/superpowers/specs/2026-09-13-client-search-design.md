# Client Search Design

## Goal

Make the search bar on the Clients page find connected clients by username or
hostname, MAC address, or IPv4 address. Searches cover every site when no site
is selected and only the selected site when the site selector has a value.

## Constraints and API findings

The New Central `GET /network-monitoring/v1/clients` endpoint supports site
scoping and pagination up to 1,000 items per request. Its documented OData
filters do not support `clientName`, `macAddress`, or `ipv4`, so those searches
must not be sent as unsupported server-side filters. The endpoint applies its
default connected-client status.

New Central does provide `GET /network-monitoring/v1/clients/{mac-address}` for
an exact MAC-address lookup. This is the fast path for a full MAC address.

The existing Clients page incorrectly uses global device search. Each query
downloads APs, switches, and clients and then filters locally. It can issue up
to 150 page requests per search and can display AP or switch results that cannot
be opened from the Clients page. `fetchClients` also exposes a `search`
argument that is not used by the API request.

## User experience

The page search prompt reads **"Username, MAC, or IP"**. Search begins after
two non-whitespace characters and retains the current 400 ms debounce.

* With no selected site, results span all connected clients available to the
  tenant.
* With a selected site, results are limited to that site's connected clients.
* A complete MAC address searches directly against Central before the local
  index. A direct result opens the same `ClientDetailView` used by the list.
* Username/hostname, IPv4, partial MAC, and unmatched full MAC searches use the
  local index for the current scope.
* Only client rows appear. Selecting any result uses the existing iPhone/iPad
  client-detail navigation path.
* Results show client display name, IP address, MAC address, and site when it
  adds useful context. At most 50 ranked results are shown.

`clientName` is the searchable identity supplied by the REST list response. It
may represent a resolved username or hostname; the API's documented list schema
does not promise a separate username field. If a future live response confirms
a distinct username field, it can be added as another local match field without
changing the search architecture.

## Architecture

### ClientSearchViewModel

Add a client-specific `ClientSearchViewModel` in
`ArubaCentral/Features/Clients/`. It owns the query, result state, debounced
task, and an in-memory cache keyed by search scope:

* global scope: no site selected;
* site scope: the selected site's name.

An index record is a `CentralClient`; no new persisted store is needed. The
view model fetches all pages for a scope using `limit=1000`, caches the complete
result, and filters the cache in memory. A cache is valid for five minutes.
Pull-to-refresh or a site change invalidates the affected scope. Cancellation
prevents an old request from replacing results for a newer query or scope.

The cache is intentionally session-only. Client presence changes frequently,
and persisting it would risk showing stale network information after relaunch.

### Matching and ranking

Normalize a MAC query by removing non-hex separators and lowercasing it. Match
the normalized input against a similarly normalized client MAC. This accepts
colon, hyphen, dot, or unseparated input.

IPv4 and name matching are case- and diacritic-insensitive. Results rank as:

1. exact normalized MAC;
2. exact IPv4;
3. exact `clientName`;
4. prefix MAC, IP, or name;
5. substring MAC, IP, or name.

Ties are stable and sorted by display name, then MAC address. Deduplicate by
MAC address before applying the 50-result presentation limit.

### API boundary

Extend `CentralAPIClientProtocol` with `fetchClientDetail(macAddress:)` and
implement it in `CentralAPIClient` using the documented detail endpoint. The
MAC is path-segment encoded. Add equivalent behavior to the test and preview
clients.

Retire the unused `search` parameter from `fetchClients`; no API query parameter
will be invented for it. The client list request retains its site-name, next,
and limit parameters.

### View integration

`ClientsView` creates `ClientSearchViewModel` instead of
`GlobalSearchViewModel` and presents a client-specific results overlay. Existing
site-picker selection notifies the search view model of its new scope and clears
the visible query/results. The view continues to use the existing
`onClientSelected` closure on iPad and navigation-path behavior on iPhone.

The existing global search remains available on the Devices page and is outside
this change.

## Failure handling

For exact-MAC lookup, a `404` falls back to the scoped index because the MAC may
be stale or no longer connected. Authentication, authorization, rate-limit, and
network errors display the existing `APIError.userMessage` in the overlay.

If a cache refresh fails but a still-valid cache exists, retain and search that
cache while exposing a non-blocking refresh failure on the next explicit reload.
If no cache exists, show the error state. Do not show partial results from a
cancelled or failed paginated fetch as complete results.

## Files expected to change

* `ArubaCentral/Features/Clients/ClientsView.swift`
* `ArubaCentral/Features/Clients/ClientSearchViewModel.swift` (new)
* `ArubaCentral/Shared/Components/ClientSearchResultsOverlay.swift` (new, or a
  narrow generic-overlay extension if duplication is demonstrably unnecessary)
* `ArubaCentral/Core/API/CentralAPIClient.swift`
* `ArubaCentral/Core/API/CentralAPIClientProtocol.swift`
* `ArubaCentral/Shared/Preview/PreviewMockClient.swift`
* `ArubaCentralTests/Helpers/MockCentralAPIClient.swift`
* focused API, view-model, and view tests under `ArubaCentralTests/`

## Verification

Tests cover:

* MAC normalization across colon, hyphen, dot, and unseparated formats;
* exact and partial username/hostname, IPv4, and MAC matching and result order;
* global versus selected-site result scope;
* a complete MAC using the direct lookup endpoint, with 404 fallback to the
  index;
* cache reuse across keystrokes, five-minute expiration, explicit refresh, and
  site changes;
* cancellation and prevention of stale result replacement;
* client-only presentation and existing detail navigation on compact and
  regular-width layouts;
* request construction for the direct MAC detail endpoint and `limit=1000`
  pagination.

Build the iOS scheme and run the focused tests, followed by the full test suite
when a simulator destination is available.

## Out of scope

* Changes to alert acknowledgement/clear behavior.
* Changes to the Devices-page global search.
* Searching disconnected clients or historical client sessions.
* Persisting client search data across app launches.
