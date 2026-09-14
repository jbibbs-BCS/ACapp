# AP Neighbour Navigation Design

## Purpose

Let a user open an access point's detail screen from a switch port when Aruba
Central reports that port's neighbour as an AP name rather than a MAC address.

## Scope

- Preserve the existing MAC-address flow: resolve a client first, then fall
  back to an AP matched by MAC address.
- Treat a neighbour as an AP-name candidate only when `neighbourRole` is
  `Access Point`, using case- and whitespace-insensitive comparison.
- Search the existing device data using the reported neighbour name and keep
  only AP results whose name is an exact case-insensitive match.
- Navigate to `APDetailView` only when exactly one AP matches.
- For no match or duplicate AP names, show the existing unavailable state
  rather than navigating to an arbitrary device.

## Design

`NeighbourDestinationResolver` will accept both the neighbour value and its
optional role. It will first recognize complete MAC addresses and retain the
current client-first/AP-fallback behavior. For a non-MAC value with the AP
role, it will invoke the existing `searchDevices(query:)` API, filter the
results to exact AP-name matches, and return an AP destination only for a
single match. Other neighbour roles and unrecognized names do not cause a
network lookup.

`PortDetailSheet` will make a Neighbour row a navigation link when the value
is either a complete MAC address or an AP-role name. The resolution screen
will pass both the neighbour and role to the resolver and render the existing
client or AP detail destinations. Its unavailable copy will describe both MAC
and AP-name cases.

## Error Handling

Network and server failures continue to use the existing resolution error
state. A successful lookup that has zero or more than one exact AP-name match
is a non-error and displays the unavailable state. This makes duplicate names
safe and predictable.

## Testing

Add resolver tests that verify a uniquely named AP resolves, a partial name
does not resolve, a duplicate exact name does not resolve, and a non-AP role
does not trigger a search. Keep the existing tests proving MAC client priority
and AP-MAC fallback. Run the focused resolver tests and build the iOS target.

## Non-Goals

- Resolving neighbours identified as switches, phones, printers, or unknown
  hostnames.
- Selecting among duplicate AP names.
- Adding a new Aruba Central endpoint solely for this navigation.
