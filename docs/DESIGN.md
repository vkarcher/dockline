# Dockline: design decisions

- The look and the motion follow docktor's, observed from the outside. No code or asset comes from it.
- The widgets were first written inside a private app. They became a project of their own on 2026-12-23: one repository per app, the
  shared code as a Swift package in it.
- A single library, helpers included: a second one would only add a boundary, as every app that carries the widgets needs all of it.
- The battery readers come from OmniVolt's package, `BatterySources`, so that a reader is written once.
- Settings: three toolbar tabs, Général, Widgets and Batteries.
- The content of the VPN widget comes from the host app: Dockline carries neither the engines nor their permissions, so its own
  settings never list it.
- System Integrity Protection is never touched: no code goes inside the Dock. The widgets therefore follow it with a slight delay.

## Open

- The app icon.
- Dockline has never run beside a real Dock: only its checks and its offscreen renders have.
