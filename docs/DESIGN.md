# Dockline: design decisions

- The look and the motion follow docktor's, observed from the outside. No code or asset comes from it.
- The widgets were first written inside a private app. They became a project of their own on 2026-12-23: one repository per app, the
  shared code as a Swift package in it.
- A single library, helpers included: a second one would only add a boundary, as every app that carries the widgets needs all of it.
- The battery readers come from OmniVolt's package, `BatterySources`, so that a reader is written once.
- Each device has its own pace (Victor, 2026-12-27): 1, 5, 15, 30 or 60 minutes, 5 by default for a phone, 15 for an accessory. The Mac's
  own battery tells its changes. macOS gives all Bluetooth accessories in one report, so the shortest pace among those present counts.
- Settings: three toolbar tabs, Général, Widgets and Batteries.
- Power page (Victor, 2027-01-02: « reste dans le même thème que les autres widgets »): the second level of the batteries drawer, made of the
  same parts as a page of the metrics. A list, ribbons and a curve of their own were drawn first and dropped. macOS measures the watts of the
  Mac about once a minute and hides the energy of its own processes: « Système » is what no app answers for, screen included. Checked while
  charging: cable minus load is the battery's amperage times its voltage.
- The content of the VPN widget comes from the host app: Dockline carries neither the engines nor their permissions, so its own
  settings never list it. The same goes for the IPA installer, the scenes and Atelier (2027-01-02). A new one joins the side with fewer widgets,
  and stays hidden when it would cost another its size.
- System Integrity Protection is never touched: no code goes inside the Dock. The widgets therefore follow it with a slight delay.

- Asking for an access (2026-12-23): every button goes through `PrivacySettings.open()`, which opens the list and shows the guide's
  card. The card follows the window through the window list, which needs no access, and never takes the keyboard. No system
  prompt for Accessibility: it covers the list it leads to. Since macOS 27.3 the lists take no dropped app (tried live on
  both, 2026-12-23: no copy badge, where a Finder window shows one), but the window of their + button does: the card offers the
  app to drag once that window is open, and the drop selects it (tried live, 2026-12-24). The Accessibility list has no switch left, and the address of Full
  Disk Access stops at the page above: the card names the list instead. Each list has its own text
  (Victor), written from its page as macOS 27.3 draws it: check the nine again when System Settings changes.
- App icon (Victor, 2026-12-24, picked among nine): « Rangée », a widget, the Dock with its three apps, a widget, on one line. Vector layers in
  `DocklineApp/AppIcon.icon`, clear glass for the Dock, blue and orange for the widgets, a night version of its own.
- Activity window (2026-12-25): `ActivityView` lives here because the measures, the history and the curves do; the host owns the window and
  opens it through `openActivity`. Without it the drawer keeps leading to Apple's Activity Monitor, as Dockline alone does.
- Pages for a host's window (2026-12-26): `ActivityView` carries its own toolbar, `ActivityOverview` sums it up, `DockWidgetsStage` sets the
  widgets on a picture of the Dock. Dockline alone keeps its form.
- Stage (Victor, 2026-12-26: a drag that shows where it lands, a selection the size of the widget, more motion): the widgets stand in their
  own form, at the proportions of the bar. A dragged one follows the pointer, the others make way and a dashed slot marks its place; the
  order is saved at the drop only, and a drop outside the picture changes nothing. One outline slides from a widget to the next. The height
  depends on the window alone: following the forms, it redrew every widget at each frame of a size change.
- Room beside the Dock (Victor, 2026-12-26): a full widget taken to a side without room for it turns compact under the pointer, and a label over
  the stage says why; when even that does not fit, it stays where it was. The same rule holds for its size, its side and its return. On the
  real Dock, a full widget turns compact on its own side before any goes to the other.
  The Dock of the picture never moves, as the real one: each side fills up from it.
- Removal (Victor, 2026-12-26, as the Dock does it): held 0.6 s above the Dock, a widget shows « Supprimer » and a drop switches it off. It
  stays on the stage in grey, with its place and choices, to be put back.
- An hour of history is an hour of use (2026-12-25): sleeps are cut out and marked, longer ranges go by the clock.
- Metrics drawer (2026-12-25): the first click opens it in full, as the calendar and the music do; a choice made before is kept.
- Network page (2026-12-25): only apps that exchanged data since it opened, a search reaches the others. A row that goes quiet stays in place.
- Legends and bars take their curve's own colour, and a chart with two curves names them (2026-12-25).
- What following the Dock costs (2026-12-27): between two moves, two questions to it (its list, its first tile) replace the six of a full
  reading. The Dock closes up about 0.1 s after an app quits, but announces the tile's end only once closed up: relying on that notice alone
  left the widgets 0.46 s late. macOS's own notice that an ordinary app has ended comes 0.3 s ahead and starts the watch; other processes,
  hundreds in a build, cost two questions each. Compared with the older observer on the same movements of the real Dock: no difference.
- A window nobody can see stops following the figures; phones are read every 10 minutes, each reading being an encrypted session (2026-12-27).
- The sliding graphs (2026-12-27): still without a stop, but at 15 frames a second instead of 30, up to 30 for the wide one of the activity window.
  WindowServer, on a calm screen: 3.8 % of a core with nothing moving, 10.8 at 30, 7 at 15, 7.8 at 8, 6.6 with a rest between two values.

## Open

- Dockline has never run beside a real Dock: only its checks and its offscreen renders have.
