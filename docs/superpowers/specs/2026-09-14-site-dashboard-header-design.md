# Site Dashboard Header Design

## Goal

Make individual site dashboards use the same fixed, dark inline header style as Dashboard, Devices, Clients, Alerts, and Settings.

## Design

SiteDetailView keeps the site name as its navigation title. It switches from a large title to an inline title and configures the navigation bar with the existing navBackground color, visible toolbar background, and dark toolbar color scheme.

The health card remains the first scrollable row. No data loading, device lists, site navigation, or health-card layout changes.

## Verification

Build the iOS target without code signing. On a device or simulator, open a site from Dashboard and confirm its name remains readable above the health card while scrolling.
