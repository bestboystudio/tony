# Agent rules

The rules in this file apply to all code in the repository.
Domain rules live in `.agents/skills/`, as plain Markdown in the Agent Skills format that belongs to no particular tool, one folder per skill.
`.claude/skills` links to it.
Each product domain has one: `hotkey`, `audio`, `speech`, `insert`, `hud`, `app-shell`.

Read the skill for the domain you are touching before changing code there.

## Product

We are building Tony, a system-wide dictation app for macOS: hold a key, speak, let go, and the text appears where the cursor is.
Most dictation apps are closed source, lack options, or look bad.
Tony is open source, fast, and beautiful.
The domain skills in `.agents/skills/` collect what dictation apps get wrong.
Their gotchas are bugs and limits that shipped in real products; design each one out from the first commit.

Tony is a bestboyhq app, a sibling of [Grip](https://github.com/bestboyhq/grip), the screen recorder.
Grip solved Developer ID signing, notarization, release automation, and in-app updates first: port its approach instead of reinventing it.

Every domain obeys these invariants:

- **Instant.** Listening starts on key down, so the first word is captured, and the text lands about 100 ms after key up.
- **Every word survives.** Every dictation stays on the clipboard, so text that cannot be inserted (a secure field, an app that ignores paste) is one ⌘V away, and the menu keeps the last one.
- **Focus stays with the user.** The HUD and every other surface are non-activating, so the text lands in the field the user is in.
- **Idle is free.** Between dictations Tony holds no audio device, so the mic is closed (no orange dot) and a Bluetooth headset keeps full quality, the CPU is idle, and the model waits warm.
- **Private.** Audio and text stay on the Mac, and audio stays in memory.
  No account; the network is only for the one-time model downloads, update checks, and usage stats (ADR 0017).
  Usage stats go through bestboy.dev, are on until the user turns it off in Settings (Share usage stats) or sets `DO_NOT_TRACK`, and never hold what was said or typed, which app, the user's words, or a name or path.
  They carry a random install ID that names no person or Mac, and turning them off deletes it.
- **Works everywhere.** Native apps, browsers, Electron apps, and terminals, on every keyboard layout, Dvorak and Cyrillic included.
- **Beautiful.** Native look, pixel-perfect, smooth at 120 Hz, light and dark, with Reduce Motion and VoiceOver respected.
- **Options behind tuned defaults.** Tony works with zero setup.
  An option exists where people really differ (hotkey, mic, language, the user's words); everything else gets one tuned default.

## License: AGPL-3.0

Tony is `AGPL-3.0-only` (`LICENSE`), like Grip, `Copyright (C) 2026 Szymon Grącki and Tony contributors` (ADR 0014).
That line, with © in the UI, is the copyright in every license notice: About, `NSHumanReadableCopyright`, `NOTICE`, and the README.
"Best Boy" is a brand, not a legal entity, so it is never the copyright holder in a license notice.
The site's footer names the brand, like every Bestboy site's: `© 2026 Bestboy and Tony contributors`.

- Check the license before adding any dependency or copying any code: it must be AGPL-compatible (MIT, BSD, ISC, zlib, Apache-2.0, MPL-2.0, LGPL, GPL-3.0, AGPL-3.0).
  GPL-2.0-only, SSPL, "source available", non-commercial, closed SDKs, and unlicensed code are out.
  Copied code keeps its notice.
- `NOTICE` lists every third-party component Tony ships or downloads, with its license and the notices that license requires, and the app carries it in `Contents/Resources`.
  A new dependency or model adds its section there and its credit in About.
- Models are data, but their license binds us too: it must allow commercial use and redistribution.
  Parakeet Ultra and Parakeet CTC 110M are CC-BY-4.0, which requires credit; Silero VAD is MIT.
- Tony ships as a Developer ID signed, notarized download that updates itself.
  The Mac App Store is out: its terms conflict with the AGPL.
- About (a page of the menu bar panel) shows the copyright, the no-warranty notice, the license, a link to the source, and credits for Parakeet (NVIDIA, post-trained by Moondream), Parakeet CTC 110M (NVIDIA), Silero VAD, FluidAudio, fastcluster, and Sparkle: the AGPL's "Appropriate Legal Notices" plus the CC-BY credit.
- The names Tony and Best Boy and their logos are outside the license (AGPL section 7(e)): `TRADEMARKS.md` says how others may use them.
- Every contributor signs `CLA.md` once, with a comment the CLA bot (`.github/workflows/cla.yml`) asks for on their first pull request, so the owner can also ship contributions under other terms.
  The bot keeps signatures on the `cla-signatures` branch; never merge it into main.
  The `main` ruleset requires its check, `cla`, by the job's id, so renaming the job blocks every pull request.
- CI builds every release from a tagged commit, so each binary's source is public.
- A server we write for Tony (sync, cloud features) is AGPL too, lives in this repo, and offers its source to its users (AGPL section 13).

## Stack

- Native Swift 6 with SwiftUI, and AppKit where SwiftUI falls short: status item, non-activating panels, event taps.
- Swift Package Manager only: `Package.swift` and plain files diff and merge cleanly, an Xcode project's `.pbxproj` does not.
  A script assembles, signs, and notarizes the `.app`.
- Speech: NVIDIA Parakeet TDT v3, post-trained by Moondream as Parakeet Ultra, on the Neural Engine through [FluidAudio](https://github.com/FluidInference/FluidAudio) (Core ML; our fork `bestboyhq/FluidAudio` until a release keeps Parakeet to the user's letters, ADR 0010), with Silero voice activity detection, and Parakeet CTC 110M listening for the user's words.
- Swift 6 with `MainActor` as the default isolation: code that runs off the main thread (the event tap, the audio thread, speech) says `nonisolated` or is an actor.
- Updates: [Sparkle 2](https://sparkle-project.org) from GitHub Releases.
- macOS 15+, Apple silicon only: the model runs on the Neural Engine.

## Layout

- `Sources/Tony/<Domain>/`: one folder per domain skill: `Hotkey`, `Audio`, `Speech`, `Insert`, `HUD`, `Shell`.
- `build/`: `Tony.icon`, `Info.plist`, entitlements.
- `scripts/`: build and release tooling.
- `site/`: the website at [bestboy.dev/tony](https://bestboy.dev/tony), a prerendered SvelteKit site with its docs as markdown in `site/content/`, served by a Cloudflare Worker (`site/worker/`) on the route `bestboy.dev/tony*` (ADR 0012).

## Commands

- `swift build` builds, `swift test` runs the unit tests.
- `node scripts/package.ts --debug` builds `release/Tony.app`, signed with the Developer ID when the Mac has it, so permissions survive rebuilds.
  `--dmg` and `--update` add the notarized DMG, the update zip, and `appcast.xml`; CI releases with both.
- `node scripts/update-e2e.ts` proves a signed build updates itself (clicks the menu, so the terminal needs Accessibility).
- `open --env TONY_EVENTS_URL=http://127.0.0.1:8787/api/events release/Tony.app` points a development build's usage stats at a local stand-in for bestboy.dev's relay; without it, a development build sends none.
- `release/Tony.app/Contents/MacOS/Tony --transcribe <files> -realtime YES` feeds audio files as fast as the mic would and prints each draft, the text, and the key up time; `-hud YES` also draws the HUD on its drafts in a window under the desktop picture, for a window recording that shows nothing on the screen.
  There `-backdrop <png>` sets the scene the glass bends, `-landed <png>` swaps in the scene with the text typed the moment it lands, and `-appearance light` or `dark` picks the take.
- `release/Tony.app/Contents/MacOS/Tony --panel -backdrop <png> -stats <json> -last <text>` draws the panel's Home and Settings side by side the same way, with made-up stats.
- `node scripts/readme/make.ts [demo... | panel]` records the README's and the site's clips and stills from the real app with both modes, in dark and light, with nothing on the screen (Homebrew's ffmpeg and cwebp, and Screen Recording for the terminal).
- `node scripts/icon.ts` redraws the artwork in `build/Tony.icon` from the numbers at its top.
- `node --test 'scripts/*.test.ts'` tests the release tooling, when CI reruns itself, that `build/Tony.icon` matches `scripts/icon.ts`, that `docs/adr/README.md` lists every ADR, and that About, `NOTICE`, and the copyright line agree (Node 24).
- In `site/` (Node 24, pnpm through Corepack): `pnpm install`, then `pnpm dev` serves the site with hot reload, `pnpm check` type-checks it, and `pnpm test` builds it into `site/build/` and runs its tests.
  `pnpm og` renders the Open Graph image, `site/src/lib/assets/og.png`, from the hero in the Mac's Chrome (`CHROME` names another), and the tests fail while it is stale.
  `npx wrangler@4 dev` serves the built site through the Worker, as on bestboy.dev.
- `gh workflow run CI --ref main` reruns CI on `main`, its release and site deploy included, when GitHub drops a merge's push event.
- Add each new command here in the commit that adds it.

## Releases and updates

Ported from Grip, where each piece is proven.

- Releases are automatic: every merge to `main` whose commits include a `feat`, `fix`, `perf`, or breaking change ships as an in-app update.
  PR titles must be Conventional Commits (`.github/workflows/pr-title.yml`), since the squash commit takes the title and `scripts/version.ts` picks the next version from it.
- Versions live in `v*` tags.
  CI writes the version into both `CFBundleShortVersionString` and `CFBundleVersion`, since Sparkle compares `CFBundleVersion`.
- The release job (`release` in `.github/workflows/ci.yml`, ported from Grip): import the Developer ID certificate into a temporary keychain, build, sign with the hardened runtime, notarize and staple the DMG, sign the update zip with Sparkle's EdDSA key, generate `appcast.xml`, run the update end-to-end test, then `gh release create v<version>` with the DMG, the zip, and the appcast.
- When GitHub has no machine for a job within 15 minutes, `.github/workflows/rerun.yml` reruns it, up to ten attempts, while its commit is still the newest on its branch.
  A real failure stays failed.
- Sparkle reads `https://github.com/bestboyhq/tony/releases/latest/download/appcast.xml`, so the repo must be public before the first release.
- Secrets: `CSC_LINK`, `CSC_KEY_PASSWORD`, `APPLE_ID`, `APPLE_APP_SPECIFIC_PASSWORD` (the same values as Grip), and `SPARKLE_PRIVATE_KEY`, whose public half is `SUPublicEDKey` in `Info.plist`.
  Team ID `59F3NS99CS`, bundle id `com.bestboyhq.tony`.
- An update end-to-end test proves a signed build updates itself: 0.0.1 finds 0.0.2 on a local appcast, 0.0.3 ships before the user clicks Restart to Update, and it relaunches as 0.0.3, the latest, never a release in between (`scripts/update-e2e.ts`).
  It signs with a throwaway EdDSA key, so the real one never leaves CI's secrets.
  CI runs it on every PR and before every release.

## Website

`site/` leads with talking to AI agents (Claude Code, Codex, any chat box), Tony's edge, and ranks it for free, private, offline dictation for Mac.

- The site looks like bestboy.dev and Grip's site: it follows Bestboy's design (`docs/design.md` in `bestboyhq/platform`), its tokens, bar, footer, and components (ADR 0012).
  A change to the look lands in `docs/design.md` first.
- A user-visible feature change updates `site/content` in the same pull request, and the home page (`site/src/routes/(site)/+page.svelte`, its hero in `site/src/lib/Hero.svelte`) where it names the feature.
- Every page shares one Open Graph image, a render of the hero by `pnpm og`, never drawn or patched by hand: a pull request that changes what the hero shows renders it again, and the tests fail until it does (ADR 0012).
- Every fact on the site comes from the README or the code, and the site names no competing product; speech models like Whisper and Parakeet are fine.
- Each docs page has its own title, description, and H1, and links to the pages around it.
- The site counts its page views and download clicks through Logdash, first-party under `/tony/_ld/` (ADR 0015): a new site event starts with `tony_web_`, holds no personal data, and gets its own ADR.
- A pull request that changes only the site is titled `docs:`, so it ships no app release.
- Every merge to `main` deploys the site, `docs:` ones included: the `site` job in `.github/workflows/ci.yml` runs `npx wrangler@4 deploy` with the `CLOUDFLARE_API_TOKEN` secret.

## Decisions

`docs/adr/` records why Tony is built the way it is, one architecture decision per file.
A change that makes or reverses one is done only once its ADR is written with the `adr` skill.

## Code: lazy senior developer

Lazy means efficient, not careless.
The best code is the code never written.
Lazy means less code, not less effort: understanding, root cause, and verification still get full effort.

Understand the problem first.
Read the task and the code it touches, and trace the real flow end to end.
Then stop at the first rung that holds:

1. Does this need to be built at all? (YAGNI)
2. Does it already exist in this codebase? Reuse the helper, util, or pattern that is already here.
3. Does the standard library do this? Use it.
4. Does a native platform feature cover it? Use it.
5. Does an already-installed dependency solve it? Use it.
6. Can this be one line? Make it one line.
7. Only then: write the minimum code that works.

Bug fix = root cause, not symptom.
A report names a symptom.
Grep every caller of the function you touch and fix the shared function once.
One guard there is a smaller diff than one per caller, and a fix on only the path the ticket names leaves sibling callers broken.

Rules:

- No abstractions or boilerplate that nobody asked for.
- No new dependency if you can avoid it.
- Deletion over addition. Boring over clever. Fewest files possible.
- Shortest working diff wins, but only once you understand the problem.
  The smallest change in the wrong place is not lazy, it is a second bug.
- Complex request? Ship the lazy version and question it in the same response: "Did Y, it covers X. Need full X? Say so."
- Two stdlib options of the same size? Pick the one that is correct on edge cases.
- Mark deliberate simplifications that cut a real corner with a known ceiling (global lock, O(n²) scan, naive heuristic) with a `ponytail:` comment.
  Name the ceiling and the upgrade path.

Never lazy about:

- Understanding the problem. A small diff you do not understand is laziness dressed up as efficiency.
- Input validation at trust boundaries, error handling that prevents data loss, security, and accessibility.
- Calibration that real hardware needs. A clock drifts, a sensor reads off.
- Anything explicitly requested.
- Tests. Lazy code without its check is unfinished.
  Non-trivial logic leaves ONE runnable check behind: the smallest thing that fails if the logic breaks (an assert-based self-check or one small test file, no frameworks, no fixtures).
  Trivial one-liners need no test.
