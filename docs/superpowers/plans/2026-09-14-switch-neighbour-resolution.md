# Switch Neighbour Resolution Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox syntax for tracking.

**Goal:** Route actionable switch-port neighbours to client or access-point detail screens.

**Architecture:** `NeighbourDestinationResolver` keeps client-first and AP-MAC fallback for complete MAC addresses. It treats a name as an AP candidate only when `neighbourRole` normalizes to `access point`; that flow returns only a unique exact case-insensitive AP-name match. `PortDetailSheet` offers navigation only for these actionable values.

**Tech Stack:** Swift, SwiftUI, async/await, XCTest, Xcode.

## Global Constraints

- Client lookup takes priority for a complete MAC address.
- AP-name matching is exact and case-insensitive; zero or multiple matches do not select an AP.
- Other roles must not initiate a lookup. No API endpoint is added.

## File Structure

- `ArubaCentral/Features/Devices/NeighbourDestinationResolver.swift` — validation and lookup rules.
- `ArubaCentral/Shared/Components/PortDiagramView.swift` — port-sheet navigation wiring.
- `ArubaCentralTests/Features/Devices/NeighbourDestinationResolverTests.swift` — resolver behavior tests.

### Task 1: Specify AP-name behavior with tests

**Files:**
- Modify: `ArubaCentralTests/Features/Devices/NeighbourDestinationResolverTests.swift`

- [ ] **Step 1: Add a unique AP test**

```swift
func testUniqueAccessPointNameResolvesToAccessPoint() async throws {
    let ap = makeAP()
    apiClient.searchDevicesResult = .success([.ap(ap)])
    let result = try await NeighbourDestinationResolver(apiClient: apiClient)
        .resolve(neighbour: ap.name, role: "Access Point")
    XCTAssertEqual(result, .accessPoint(ap))
}
```

- [ ] **Step 2: Add safety tests**

```swift
func testPartialAccessPointNameDoesNotResolve() async throws {
    apiClient.searchDevicesResult = .success([.ap(makeAP())])
    let result = try await NeighbourDestinationResolver(apiClient: apiClient)
        .resolve(neighbour: "AP", role: "Access Point")
    XCTAssertNil(result)
}

func testNonAccessPointRoleDoesNotSearch() async throws {
    let result = try await NeighbourDestinationResolver(apiClient: apiClient)
        .resolve(neighbour: "AP-Lobby", role: "Switch")
    XCTAssertNil(result)
    XCTAssertEqual(apiClient.searchDevicesCallCount, 0)
}
```

- [ ] **Step 3: Verify the tests fail**

```bash
xcodebuild test -project ArubaCentral.xcodeproj -scheme ArubaCentral -destination 'id=FE57F77C-3821-4C4C-AA32-7155B179B0B7' -only-testing:ArubaCentralTests/NeighbourDestinationResolverTests
```

Expected: compilation failure because `resolve(neighbour:role:)` is absent.

### Task 2: Implement role-gated AP-name resolution

**Files:**
- Modify: `ArubaCentral/Features/Devices/NeighbourDestinationResolver.swift`
- Test: `ArubaCentralTests/Features/Devices/NeighbourDestinationResolverTests.swift`

**Produces:**

```swift
static func isActionable(neighbour: String, role: String?) -> Bool
func resolve(neighbour: String, role: String?) async throws -> NeighbourDestination?
```

- [ ] **Step 1: Add the minimal resolver logic**

```swift
static func isActionable(neighbour: String, role: String?) -> Bool {
    ClientSearchMatcher.isCompleteMAC(neighbour) || isAccessPointRole(role)
}

func resolve(neighbour: String, role: String?) async throws -> NeighbourDestination? {
    if ClientSearchMatcher.isCompleteMAC(neighbour) {
        return try await resolveMAC(neighbour: neighbour)
    }
    guard Self.isAccessPointRole(role) else { return nil }
    let matches = try await apiClient.searchDevices(query: neighbour).compactMap { result -> AccessPoint? in
        if case .ap(let accessPoint) = result { return accessPoint }
        return nil
    }.filter { $0.name.caseInsensitiveCompare(neighbour) == .orderedSame }
    guard matches.count == 1, let accessPoint = matches.first else { return nil }
    return .accessPoint(accessPoint)
}
```

Move existing MAC logic into `resolveMAC(neighbour:)` without changing its client-first, 404-only fallback.

- [ ] **Step 2: Run the focused test command**

Expected: all resolver tests pass.

### Task 3: Wire navigation into the port sheet

**Files:**
- Modify: `ArubaCentral/Shared/Components/PortDiagramView.swift`

- [ ] **Step 1: Use the resolver actionability check**

```swift
if NeighbourDestinationResolver.isActionable(neighbour: neighbour, role: port.neighbourRole) {
    NavigationLink {
        NeighbourResolutionView(neighbour: neighbour, role: port.neighbourRole, apiClient: apiClient)
    } label: {
        LabeledContent("Neighbour", value: neighbour)
    }
} else {
    LabeledContent("Neighbour", value: neighbour)
}
```

Add `role` to `NeighbourResolutionView`, pass it to the resolver, and change unavailable copy to `This neighbour is not a managed client or access point.`

- [ ] **Step 2: Verify tests and iOS build**

```bash
xcodebuild test -project ArubaCentral.xcodeproj -scheme ArubaCentral -destination 'id=FE57F77C-3821-4C4C-AA32-7155B179B0B7' -only-testing:ArubaCentralTests/NeighbourDestinationResolverTests
xcodebuild build -project ArubaCentral.xcodeproj -scheme ArubaCentral -sdk iphoneos CODE_SIGNING_ALLOWED=NO -quiet
```

### Task 4: Commit verified work

- [ ] **Step 1: Inspect scope and whitespace**

```bash
git diff --check
git status --short
```

- [ ] **Step 2: Commit the feature and existing MAC canonicalization correction**

```bash
git add ArubaCentral/Core/API/CentralAPIClient.swift ArubaCentral/Features/Devices/NeighbourDestinationResolver.swift ArubaCentral/Features/Devices/SwitchDetail/SwitchDetailView.swift ArubaCentral/Shared/Components/PortDiagramView.swift ArubaCentralTests/Core/API/CentralAPIClientTests.swift ArubaCentralTests/Features/Devices/NeighbourDestinationResolverTests.swift docs/superpowers/plans/2026-09-14-switch-neighbour-resolution.md
git commit -m "feat: resolve switch port neighbours"
```
