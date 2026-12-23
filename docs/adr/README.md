# Architecture decision records

Why Tony is built the way it is, one decision per file: `NNNN-kebab-title.md`, with status `accepted`, `superseded by NNNN` or `deprecated`.
A change that makes or reverses a decision writes a new record with the `adr` skill (`.agents/skills/adr`), and an accepted record is never rewritten, only superseded.

| #                                                                          | Decision                                                                                               |
| -------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| [0001](0001-local-only-and-private.md)                                     | Superseded by 0013: no backend, account, or telemetry; audio in memory; online for downloads, updates  |
| [0002](0002-native-swift-and-swiftpm-only.md)                              | Swift 6, SwiftUI and AppKit, `MainActor` by default; `Package.swift` is the only project file          |
| [0003](0003-on-device-speech-with-parakeet.md)                             | Parakeet Ultra, Silero VAD, and Parakeet CTC 110M through FluidAudio on the Neural Engine              |
| [0004](0004-agpl-and-a-developer-id-download.md)                           | `AGPL-3.0-only`, shipped as a signed, notarized download, never through the Mac App Store              |
| [0005](0005-releases-from-conventional-commits-and-sparkle-updates.md)     | Conventional Commit titles pick the version; CI signs, notarizes, publishes; Sparkle updates           |
| [0006](0006-paste-through-the-clipboard-then-restore-it.md)                | Superseded by 0007: paste through the clipboard, then restore it                                       |
| [0007](0007-the-dictation-stays-on-the-clipboard.md)                       | Paste through the clipboard and leave the dictation there, so a failed paste is one ⌘V away            |
| [0008](0008-pause-now-playing-through-osascript.md)                        | Fade other audio out, then pause Now Playing through MediaRemote in `osascript`; play what it paused   |
| [0009](0009-a-prerendered-website-at-bestboy-dev-tony.md)                  | Superseded by 0012: a prerendered SvelteKit site in `site/`, served by a Worker on `bestboy.dev/tony*` |
| [0010](0010-fluidaudio-from-our-fork-for-per-language-letters.md)          | FluidAudio from `bestboyhq/FluidAudio`, which keeps Parakeet to the letters of the user's languages    |
| [0011](0011-trademarks-apart-from-the-agpl-and-a-cla-for-contributions.md) | Superseded by 0014: copyright with Szymon Grącki and contributors; trademarks and the CLA apart        |
| [0012](0012-the-sites-open-graph-image-is-a-render-of-its-hero.md)         | 0009's site; its Open Graph image is a render of the hero, checked by a test, at a content-named URL   |
| [0013](0013-usage-counts-through-bestboy-dev.md)                           | Superseded by 0016: 0001's privacy, plus usage counts through bestboy.dev, on unless turned off        |
| [0014](0014-the-site-footer-names-bestboy.md)                              | Superseded by 0021: 0011, but the site footer names Bestboy; license notices name Szymon Grącki        |
| [0015](0015-the-site-counts-download-clicks-through-logdash.md)            | Site loads Logdash first-party; each download click sends `tony_web_download_started` and its place    |
| [0016](0016-usage-journey-active-days-and-do-not-track.md)                 | Superseded by 0017: 0013, plus journey, day, and month events, sent once; `DO_NOT_TRACK` honored       |
| [0017](0017-usage-counts-carry-a-random-install-id.md)                     | 0016, plus a random install ID that turning stats off deletes; `tony_month` goes                       |
| [0018](0018-capture-through-an-ioproc-on-the-one-mic.md)                   | Capture through an IOProc on the one mic Tony records; no `AVAudioEngine`, so idle holds no device     |
| [0019](0019-show-the-words-while-the-user-speaks.md)                       | Parakeet Ultra drafts every ~0.45 s; a caption above the pill shows each word as it lands              |
| [0020](0020-mute-the-mic-of-every-other-app-while-tony-listens.md)         | Mute other apps' mics while Tony listens, through Core Audio's per-process `'pimt'`; undo it after     |
| [0021](0021-no-outside-pull-requests-so-no-cla.md)                         | 0014 without the CLA: only collaborators open pull requests, everyone else opens an issue              |
