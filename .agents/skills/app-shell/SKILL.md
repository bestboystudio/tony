---
name: app-shell
description: The native macOS app shell. Use when changing the menu bar panel and menu, stats, onboarding and permissions, settings, launch at login, updates, About, the app icon, or crash reporting.
---

# App shell

The native macOS app around everything else.

- Menu bar app (`LSUIElement`); the dock icon shows only while the onboarding window is open.
- A click on the menu bar icon opens a panel: status, the last dictation, stats, and settings and About as pages of their own.
  A right click (or a Control-click) opens a menu instead: About, Settings, updates, Quit.
  Like the HUD it is non-activating, so the user's app stays active: its fields still type, the first click in it works, and focus is back in the user's app the moment it closes.
  Its content exists only while it is on screen: a closed panel's SwiftUI still redraws on each change, and the stats redrew for 10 ms at every key up.
  A click elsewhere or Esc closes it; Esc goes through a key monitor, since a focused text field takes it first.
  A click on the icon also arrives as a click in another app, since the menu bar draws it, and takes the keyboard from the panel: both close paths skip it, or the click closes the panel and opens it again.
  Tell that click by where it went down, not by a held button: a tap is up before Tony sees it.
  The icon acts on mouse up: a menu opened on mouse down takes the mouse up from the icon's button, which then spends the next click on the icon finishing its own.
  A `nonactivatingPanel` style set after creation still activates Tony on a click: create the panel with it.
  Its controls draw as live (`controlActiveState` set to key): Tony stays inactive while the panel holds the keyboard, so an on switch would draw grey.
  Clip the glass to its shape: past its edge Liquid Glass draws its own shadow, which reads as a dark outline.
  The panel's shadow is SwiftUI's, in a clear margin that clicks pass through: a window shadow outlines the panel in a dark line.
- Stats are counts by day (words, time spoken, key up to text, fillers, the user's words, words per app) in `Application Support/Tony/stats.json`, never the text.
- Onboarding goes from install to a first dictation in a minute, without docs.
  It first asks which key to hold, then for Microphone and Accessibility, each just in time with a one-line reason and one system prompt per request.
  Status is live: Accessibility has no callback, so poll `AXIsProcessTrusted`.
  The Accessibility list adds an app dropped on it: while System Settings is in front after Tony asked, a tile under its window holds Tony to drag there.
  It follows the window by reading its frame every display frame, since without Accessibility nothing reports another app's window moving.
  The model downloads in parallel, an optional field takes the user's words (names, jargon), and a practice field ends onboarding with a first dictation.
  One step at a time: the first step left is open with its reason and action, the rest are a line each, so a user waiting on the download sees only the download.
  A step opens at once and fades in: the window takes its new height outside SwiftUI's animation, so an animated height moves the whole window's content around its center.
  The download shows its time left, and closing the window ends onboarding for now; until the model is ready, the menu bar icon is a ring filling around the mark.
- A grant can need a relaunch or a fresh event tap before it works: detect that before claiming success.
  A revoked permission is detected and explained in the HUD and the panel.
- Usage stats (ADR 0017): `Usage.count` sends one event at a time to bestboy.dev's relay, which passes it to Logdash, so Tony holds no key.
  Counts, flags, and Tony's own names only: never what was said or typed, which app, the user's words, a device's name, or a path.
  A count never waits: a failed or slow call is dropped, so it never delays a dictation.
  `Usage.journey` sends the journey markers (`tony_first_open`, `tony_setup_<step>`, `tony_setup_finished`, `tony_first_dictation`, `tony_returned_week_1`, `tony_returned_month_1`) and `tony_day`, each once: stored as sent only after the relay answers OK, retried at the next launch or dictation.
  Every call but `tony_stats_off` carries `install`, a random lowercase UUID made once per install (`Usage.install`), so the dashboard counts the days each install is used; there is no `tony_month`.
  Journey markers go only for a fresh install, one whose preferences were empty at launch; a new onboarding step needs nothing more, since `tony_setup_<step>` takes the step's name.
  On until the user turns it off in Settings (Share usage stats); `Usage.share` sends one last `tony_stats_off` before the switch flips and deletes the install ID, and turning it back on sends nothing extra, asks nothing, and starts a new ID; `DO_NOT_TRACK` turns counts off too.
  Said, not asked: the end of onboarding's "Meet Tony" description says "Tony shares usage stats, never what you say or type. Turn it off in Settings.", on every step, and whoever onboarded before sees nothing new; no page, window, button, or fine print of its own.
  A development build sends only to `TONY_EVENTS_URL`.
- Launch at login through `SMAppService`, offered in onboarding and on by default.
- Updates with Sparkle 2.
  Check at launch, every 4 hours, and on wake: a menu bar app runs for weeks, and the timer stops while the Mac sleeps.
  Nobody quits a menu bar app, so an available update puts a dot on the menu bar icon, a banner in the panel, and Restart to Update in the menu.
  Checks only find the update: Sparkle keeps a download until the app quits, ignoring newer releases, so Restart to Update checks again and installs the latest in one go, never a release in between.
  Sparkle's gentle reminders for background apps (`SPUStandardUserDriverDelegate`) replace its default alert, which steals focus.
  Installs wait until Tony is idle.
- Sparkle cannot replace an app running from the disk image or from Downloads (App Translocation): on first launch, offer to move Tony to Applications.
- Full updates only: the app is a few MB, and the model downloads separately.
- A development build (version 0.0.0) never checks: it would replace itself with the latest release.
- The app icon is `build/Tony.icon` (Icon Composer), its one source: a capsule mic head in the color sweep of Grip's dot, over a grey glass smile on a short stem, so the two read as siblings.
  `scripts/icon.ts` draws its artwork; change the numbers there, not the SVGs.
  The menu bar icon is a template image of the same mark.
  It shows no listening state: each new image costs 6-10 ms of the main thread while macOS 26 redraws the menu bar's copies of it, and the swaps at key down and key up dropped the HUD's frames.
- Crash reports stay on disk, and system error codes become plain-language messages.
- Quitting during a dictation inserts it first.

Done when a new user goes from download, through permissions, to a first dictation without reading docs, and a signed build updates itself to the latest release while focus stays in the user's app.
