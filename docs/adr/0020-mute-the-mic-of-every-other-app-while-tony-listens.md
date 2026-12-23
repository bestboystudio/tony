# 0020 - Mute the mic of every other app while Tony listens

Status: accepted

## Context

The user dictates while in a Discord call, and had to mute themself there before each dictation.
They asked that it "happen automatically", so their voice "goes exclusively to tony".
Muting the mic itself (`kAudioDevicePropertyMute`) silences Tony too, and hog mode takes the device away from the call, and with a USB headset its sound as well.
A virtual microphone that Tony feeds would need a driver installed with a password, a pick in every app, and a mic held open while Tony idles.
Discord's own API and its mute shortcut cover one app, need its approval or setup, and a shortcut only toggles.
Core Audio keeps an input mute for each process: `kAudioHardwarePropertyProcessInputMute` in Apple's headers, which a process sets on itself.
The same flag is on every process object as `'pimt'`, which is not in the headers, and any process may set it, with no permission.

## Decision

- `Gate` (`Sources/Tony/Audio/Gate.swift`) sets `'pimt'` to 1 on every other process with a mic open when Tony starts to listen, and back to 0 when it stops, is cancelled, or quits.
- It looks again every 250 ms while Tony listens, for an app that opens a mic mid-dictation.
- An app whose flag is already 1 muted itself, so `Gate` leaves it alone and never unmutes it.
- The flag outlives the process that set it, so `Gate` saves the pid and launch time of each app before it mutes it, and the next launch unmutes what a crash left muted.
- It looks once at launch: the first look takes about 300 ms, the next ones about 4.
- An app that is not muted after that, because macOS lacks the flag or refuses it, heard the user.
  Once the text lands, the HUD says so once for each app: "macOS can't mute Discord: mute yourself there first."
  `Gate.app` names the app macOS holds responsible for the process (`responsibility_get_pid_responsible_for_pid`, not in the headers either), so a call in "Discord Helper" reads "Discord", and it skips a process that holds no mic.
- There is no setting.

## Consequences

- A call, a meeting, or a recorder gets digital silence while the user dictates, and keeps its connection, its device, and its own mute button as they were.
  A screen recording with narration misses what the user dictates too.
- On macOS 27.2 the mute is set 5 to 40 ms after key down, and the app is silent within about 100 ms, both for a plain Core Audio client and one with voice processing.
  An app that joins a call in the same moment can hear up to about 0.4 s, since Core Audio is busy with the mic.
- An app that mutes itself through this same flag mid-dictation is unmuted after, since macOS doesn't say who set it.
- Tony depends on a property Apple doesn't document: where macOS lacks it, Tony mutes nothing, and the notice says so after the first dictation an app heard.
  Nobody has checked macOS 15.
  A part of macOS other than FaceTime that listens unmuted is not named.
- `GateTests` runs on the real flag and fails when macOS stops taking it, on the developer's Mac and on CI's macOS 26, and, on a Mac with a mic that hears something, which CI's doesn't, when a muted process hears anything but zeros.
  Nothing automatic checks a real call app; the audio skill's done check names it.
