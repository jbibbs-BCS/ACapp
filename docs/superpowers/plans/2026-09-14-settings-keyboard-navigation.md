# Settings Keyboard Navigation Implementation Plan

Goal: Let users dismiss the Settings credential keyboard and resume compact-layout navigation without saving unintentionally.

Architecture: SettingsView owns focus for the two credential fields. It clears focus from keyboard actions, form scrolling, and credential actions; SettingsViewModel remains unchanged.

## Constraints

- Change only Settings keyboard behavior.
- Done and Return dismiss the keyboard; they do not save credentials.
- Support iPhone compact navigation and iPad layouts.

## Task: Add explicit credential focus management

Files: modify ArubaCentral/Features/Settings/SettingsView.swift.

- [ ] Define a private CredentialField enum with clientID and clientSecret cases, plus a focusedCredentialField FocusState property.
- [ ] Bind Client ID and Client Secret to focus. Client ID submits next; Client Secret submits done.
- [ ] Add interactive keyboard dismissal and a keyboard-toolbar Done button that clears focus.
- [ ] Advance focus on Client ID submit, clear it on Client Secret submit, and clear it before Save Credentials and Test Connection actions.
- [ ] Build the code-signing-disabled iOS target, then verify Return, Done, scrolling, Save Credentials, and Test Connection leave compact navigation reachable.
