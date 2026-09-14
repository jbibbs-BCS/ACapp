# Switch Neighbour Resolution Design

## Goal

Let a MAC-address neighbour in Switch > Ports open the matching managed client or access point.

## Resolution

Only a value that normalizes to exactly twelve hexadecimal characters is actionable. The resolver fetches client details first. If Central returns 404, it loads managed APs and compares normalized AP MAC addresses. A matching client opens ClientDetailView; a matching AP opens APDetailView.

If the neighbour is a hostname, malformed MAC, or no managed client or AP matches, the value remains informational and no navigation is offered. A lookup failure after an actionable MAC shows an in-sheet error instead of an empty detail screen.

## Scope

Pass the existing API client from SwitchDetailView through PortDiagramView to PortDetailSheet. Add a dedicated resolver view model or equivalent testable resolver. Do not change LLDP data decoding or use hostname matching.

## Verification

Unit-test MAC validation and client-first/AP-fallback resolution. Build the iOS target and manually test a client MAC, AP MAC, hostname, and unknown MAC.
