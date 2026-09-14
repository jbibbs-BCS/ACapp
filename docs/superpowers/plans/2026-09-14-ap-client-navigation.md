# AP Client Navigation Implementation Plan

> For agentic workers: use superpowers:executing-plans task-by-task.

**Goal:** Make AP client rows open ClientDetailView even when their parent navigation stack has no CentralClient destination.

**Architecture:** APDetailView keeps its API client and supplies ClientDetailView directly to destination-based client rows. The existing callback path remains the iPad three-column behavior.

**Tech Stack:** SwiftUI, XCTest, Xcode.

## Constraints

- Do not change AP client fetching or global client navigation.
- Preserve the onClientSelected callback behavior.

## Task: Make AP client navigation local

- [ ] Extend the AP view construction test for an AP detail screen without the iPad callback.
- [ ] Store the initializer API client in APDetailView and use it to create ClientDetailView in the default client-row NavigationLink.
- [ ] Build and run the focused AP detail test. Manually tap an AP client after opening an AP from Dashboard and Devices.
