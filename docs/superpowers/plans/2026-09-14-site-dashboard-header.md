# Site Dashboard Header Implementation Plan

> For agentic workers: use superpowers:executing-plans task-by-task.

**Goal:** Make the individual site dashboard header match the fixed, readable header style used by the primary tabs.

**Architecture:** Modify only SiteDetailView navigation-bar modifiers. The existing site title remains the source of the header text; the health card remains scrollable content.

**Tech Stack:** SwiftUI, XCTest, Xcode.

## Constraints

- Do not change site data loading, device lists, health-card layout, or navigation destinations.
- Use the existing navBackground and dark toolbar style.

## Task: Align the site header

- [ ] Change SiteDetailView from a large title to an inline title.
- [ ] Add the visible navBackground toolbar background and dark toolbar color scheme used by DashboardView.
- [ ] Build the code-signing-disabled iOS target and manually confirm the site name stays visible above the health card.
