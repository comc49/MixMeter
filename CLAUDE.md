# CLAUDE.md

Context for AI-assisted work on Mix Meter. Read this before changing code. The README covers how to run and use the app; this file covers what the app is for and why it is built the way it is.

## What the owner is trying to do

Brian runs sound for a live worship band. He wants an iPhone app that listens to the room through a microphone during a set and tells him, in plain words, what is wrong with the mix and what to try at the console.

The original wish was for the app to tell instruments apart and say where they clash. That was dropped on purpose (see "Decisions"). What the app does instead: it measures the balance of the whole mix and reports the symptom of a clash, such as low-mid buildup, with a suggested fix.

## Decisions already made

Do not reopen these without being asked.

- **Whole-mix analysis only.** No separating the mix into instruments (stems). A single room microphone cannot do that live, and the models that can (Demucs and similar) are too slow and heavy to run in real time on a phone. Brian said: "I can live with whole-mix analysis."
- **No LLM, no server, no account.** Everything runs on the phone with signal processing. Nothing is recorded, saved or sent anywhere.
- **Native Swift app in its own folder.** Not added to his existing Worship Mix Assistant (an Angular PWA in `../worship-mix-assistant`, which has its own CLAUDE.md). Leave that project alone.
- **Feedback names a problem and a fix.** For example "Muddy around 310 Hz. Fix: cut about 3 dB at 310 Hz with a wide EQ band on…". The instruments named are the usual suspects for that range; the app cannot know the real cause, and the wording must not pretend it does.
- **Three charts behind one switch:** 2D bars, a 3D waterfall, and a heat map (spectrogram). The waterfall and heat map show about the last 8 seconds. All three mark −20, −40, −60 and −80 dBFS.
- **The waterfall is drawn by hand** in a SwiftUI `Canvas` with simple perspective, not with a 3D engine. It cannot be rotated, and that is accepted.
- **A measured reference beats a guessed target.** Brian asked about a genre selector. The answer was: let him save the balance of a mix he likes (the band, or a recording played through the PA) and compare later mixes with that. Presets (Full band, Acoustic set, Speech) are only the fallback for when no reference is saved.
- **Microphone menu, not a fixed toggle.** The menu lists whatever inputs iOS reports, under iOS's names. Brian plans to buy a Dayton Audio iMM-6 measurement microphone (the iMM-6C if his phone has USB-C). On a headphone adapter it shows as a headset microphone, not as "Dayton".

## Every number is a guess until tested with real music

The app has only ever heard a quiet room through a Mac's microphone in the simulator. These values were chosen by reasoning, not measured, and are expected to change:

- Preset allowances above the mids (Full band 12 / 6 / 2 dB, Acoustic set 6 / 6 / 2, Speech 0 / 8 / 0)
- Reference tolerance: 3 dB
- "Too quiet to judge" floor: −40 dBFS (from one simulator test where room hum at about −47 dBFS set off every warning)
- "Ringing" rule: one frequency more than 10 dB above its band's average
- Averaging time: about 3 seconds
- Suggested cut: the excess over the allowance, kept between 2 and 6 dB

When reporting on any of these, say they are guesses. Do not describe the feedback as accurate or calibrated.

## How the code is laid out

```
MixMeter.xcodeproj        Hand-written Xcode project (scheme MixMeter, iOS 17+)
MixMeter/                 App target: only the entry point
MixMeterKit/              Swift package with all the real code
  Sources/MixAnalysis/    Pure maths. No microphone, no UI. Unit tested.
  Sources/MixMeterUI/     Microphone capture, the screen's model, the views
  Tests/MixAnalysisTests/ Swift Testing
```

- **Analysis goes in `MixAnalysis`, with tests.** Anything that decides what the user is told (levels, warnings, targets, fix wording) must be pure and tested there. `MixMeterUI` only captures audio, holds state and draws.
- **The pipeline:** `AudioCapture` (AVAudioEngine tap) → `SpectrumAnalyzer` (FFT from Accelerate) → `SpectrumSmoother` (3 s average) → `BandLevels` (five bands, per octave) → `MixAssessment` (warnings against the target's `WarningThresholds`) → `MixProblem` (frequency, cut size, wording).
- **Targets:** `MixPreset`, `MixReference` and `MixTarget` all reduce to a `WarningThresholds`, so the warning rules have one code path.
- **State:** `MeterModel` is the one `@MainActor @Observable` model. Saved references and the chosen target are kept in `UserDefaults`.
- **`MixMeterUI` must still compile on macOS** so `swift test` works from the command line. iOS-only audio session code sits behind `#if os(iOS)`.

## How to work here

- **Run the tests after any analysis change:** `cd MixMeterKit && swift test`.
- **Check screen changes in the iOS simulator** and look at a screenshot before saying they work. The simulator uses the Mac's microphone and offers only one input.
- **Do not play test sounds through the Mac's speakers** without asking.
- **Simulator quirk:** the first tap or two on a control right after tapping Start listening is often ignored; a later tap works. It is not known whether this is the simulator or the app. It needs a try by hand on a real phone.
- **Keep the README current.** It has "Not built yet" and "Not verified yet" sections; move items in and out of them as things change, and never claim something was verified when it was only built.
- **Plain language in the app.** The user is a volunteer sound tech in the middle of a service. Say what is wrong and what to turn, in words he can act on.
- **Simple, readable code with comments that explain why.** No new dependencies without asking; so far there are none beyond Apple's frameworks.
- **Commits:** only when asked. Never add a "Co-Authored-By: Claude" trailer.

## Not verified yet

- A real iPhone (measurement-mode audio only runs on a device)
- Real music of any kind
- A second microphone: choosing between inputs, and plugging one in or out while listening
- Saving a reference since the change that captures the mix at the moment the button is tapped
- The Speech wording of the fixes on screen (unit tested only)

## Ideas discussed but not built

Ask before starting any of these.

- Loading a measurement microphone's calibration file, and a real dB SPL reading
- An input gain control, if the Dayton clips at loud services
- A sensitivity setting (strict / normal / relaxed)
- Flagging a band that is too quiet, not only too loud
- Saving a reference from a whole song instead of the last few seconds
- Feedback detection, tempo, key or tuning
- Analysing a recorded file (would make tuning the numbers much easier)
- Tracking how the mix changes over a set
- Other 3D views: a rotatable terrain, a pitch spiral
- Handling interruptions such as a phone call
- An app icon
