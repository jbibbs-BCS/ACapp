# Settings Keyboard Navigation Design

## Purpose

Keep compact-layout navigation reachable while users edit Aruba Central
credentials in Settings.

## Interaction Design

`SettingsView` owns a two-case focus state: Client ID and Client Secret.

- Tapping either credential field makes it the focused field.
- Return in Client ID advances focus to Client Secret.
- Return in Client Secret clears focus and dismisses the keyboard.
- A keyboard-accessory **Done** button clears focus from either field.
- Dragging the form dismisses the keyboard interactively.
- **Save Credentials** and **Test Connection** clear focus before their
  existing actions run.

Done only dismisses the keyboard; it does not save credentials. This preserves
the existing explicit-save behavior and avoids storing incomplete credentials.

## Scope

The change is localized to `ArubaCentral/Features/Settings/SettingsView.swift`.
It does not alter credential storage, authentication, API behavior, or the
Settings view model.

## Verification

Build the iOS target without code signing. Manual verification on a device or
simulator should confirm each dismissal path and that compact tab navigation is
reachable once focus is cleared.
