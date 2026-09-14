# AP Client Navigation Design

## Goal

Ensure tapping a client on an AP Clients tab always opens the standard client-information view.

## Design

APDetailView retains the API client passed to its initializer. When no iPad selection callback is supplied, each AP client row uses a destination-based NavigationLink that creates ClientDetailView directly with that client and API client.

The existing iPad callback remains unchanged so the three-column Devices layout continues to show the selected client in its detail column.

## Scope

Change only APDetailView and its focused tests. Do not add global navigation destinations or alter client data loading.

## Verification

Build and run the focused AP-detail tests. Manually open an AP from Dashboard and Devices, then tap a client in the Clients tab.
