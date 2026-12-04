# Mix Meter

An iPhone app that listens to a live band through the phone's microphone and shows the balance of the whole mix: a live spectrum, how each frequency band compares with the mids, and warnings for too much low end, low-mid buildup ("mud") and harsh upper mids.

Everything runs on the phone. Nothing is recorded, saved or sent anywhere. There is no server, no account and no AI model.

This is the first milestone. See "Not built yet" for what is missing.

## Run it

You need Xcode 16 or newer. The project was built with Xcode 27.2.

1. Open `MixMeter.xcodeproj` in Xcode.
2. Pick where to run it:
   - **Simulator:** choose an iPhone simulator in the toolbar. If none is listed, Xcode offers to download the iOS simulator in Settings → Components. The simulator uses the Mac's microphone.
   - **Your iPhone:** plug it in, select the MixMeter target → Signing & Capabilities, choose your team, and change the bundle identifier from `com.example.MixMeter` to something of your own. A free Apple ID works, but the app then expires after 7 days and has to be installed again.
3. Press Run, tap **Start listening**, and allow the microphone.

### Using a measurement microphone

A **Microphone** menu at the top lists the phone's own microphone and any that are plugged in, under the names iOS gives them. A Dayton iMM-6 on a headphone adapter shows as a headset microphone, not as "Dayton". Plugging one in switches to it, as iOS itself does; the menu switches back. Changing microphone while listening restarts the meter and clears the chart, because levels from two microphones cannot be compared.

The app does not load a microphone's calibration file yet.

## Test it

```bash
cd MixMeterKit && swift test
```

The tests cover the analysis only: that a tone of known loudness measures correctly, that it lands in the right band, each warning rule, the presets and saved references, the quiet-room case, and the averaging.

## How it works

1. `AudioCapture` reads the microphone with `AVAudioEngine`. The audio session uses measurement mode, which turns off the automatic level control and voice filtering iOS normally applies.
2. `SpectrumAnalyzer` takes the newest 4,096 samples (about 85 ms) and runs a Fourier transform from Apple's Accelerate framework to get the energy at each frequency.
3. `SpectrumSmoother` averages the spectrum over about 3 seconds, so one loud note does not raise a problem.
4. `BandLevels` adds the averaged energy up into five bands and divides by each band's width in octaves, so bands of different widths can be compared.
5. `MixAssessment` compares each band with the mids and raises a warning when a band is further above them than its allowance. The allowances come from the chosen target (see "What the mix is compared with").
6. `MixProblem` makes each warning specific and suggests a fix (see below).

### 2D, 3D and heat map charts

A switch above the chart chooses between three views of the same data. The choice is remembered between launches.

- **2D:** bars for this moment, low frequencies on the left.
- **3D:** a waterfall of the last 8 seconds or so. Frequency still runs left to right and loudness is height, but time runs into the screen: the newest spectrum is the front ridge and older ones move back. A ridge that stays in one place is a sustained sound, and a wall that builds in one area is a buildup. Flagged ranges are orange in both views.
- **Heat map:** the same 8 seconds as a flat picture (a spectrogram). Time runs left to right with the newest sound at the right, frequency runs bottom to top, and loudness is colour, from black through blue and purple to orange and pale yellow. Nothing hides behind anything else, so a sound that stays at one frequency shows as a bright horizontal line. Flagged ranges get an orange strip on the right edge.

Each chart marks −20, −40, −60 and −80 dBFS: lines across the 2D chart, ticks on the right of the waterfall, and a colour key under the heat map. The waterfall's ticks measure the front ridge only, since rows farther back are drawn smaller and higher up.

The waterfall is drawn by hand in perspective (`WaterfallView`), not with a 3D engine, so it cannot be rotated. It updates about 12 times a second, once per block of sound from the microphone, so it moves in small steps. The frequency labels under it line up with the front ridge only.

### What the mix is compared with

The **Compare with** menu chooses the target. The choice and the saved references are remembered between launches.

**A saved reference (the better choice).** When the mix sounds right in the room, tap **Save current mix as reference** and name it. The app keeps how far each band sat above the mids at that moment, and from then on flags a band only when it rises more than 3 dB above where it was. This accounts for the room, the microphone, the style of music and your taste together.

- A reference can also come from a recording: play a track you want to sound like through the PA and save that.
- Save several, one per kind of set, and switch between them in the menu.
- It saves the average of the last 3 seconds or so, so tap during a full section of a song, not a quiet intro.
- Only the balance is kept, not the loudness, so a quieter mix with the same balance still matches.
- A reference belongs to the microphone and phone position it was saved with. Change either and save it again.
- Only "too much" is flagged. A band that has dropped below the reference raises nothing.
- The 3 dB margin is a guess.

**Presets**, for when there is no reference yet. Each is a set of allowances above the mids:

| Preset | Low end | Low mids | Presence | Meant for |
| --- | --- | --- | --- | --- |
| Full band | 12 dB | 6 dB | 2 dB | Drums, bass and a subwoofer |
| Acoustic set | 6 dB | 6 dB | 2 dB | Acoustic guitar, piano, voices |
| Speech | 0 dB | 8 dB | 0 dB | One person talking |

With Speech chosen, the fixes talk about the speaking microphone and not about band instruments. **All the preset numbers are guesses.**

### Problems and fixes

For each flagged band the app finds the loudest frequency inside it and shows a line such as:

> **Muddy around 310 Hz.** Fix: Cut about 3 dB at 310 Hz with a wide EQ band on whichever of keys, acoustic guitar or vocals sounds fullest. If you cannot tell which, make the cut on the main mix EQ.

- **The frequency** is the loudest point in the band, rounded to a value you can dial in.
- **The size of the cut** is how far the band is over its allowance, kept between 2 and 6 dB. It is a starting point, not a measurement of what the room needs.
- **Ringing:** when one frequency is more than 10 dB above its band's average, the app says "Ringing at…" and suggests a narrow cut, since that points at a room resonance or feedback and not at several instruments piling up. The 10 dB figure is a guess.
- **The instruments named are the usual suspects for that range.** The app hears the whole room and cannot know which instrument is the cause.

| Band | Range |
| --- | --- |
| Low end | 40–120 Hz |
| Low mids | 200–500 Hz |
| Mids | 500–2,000 Hz (what the others are compared with) |
| Presence | 2,000–5,000 Hz |
| Air | 5,000–12,000 Hz (no warning yet) |

Below −40 dBFS overall the app says "too quiet to judge" and gives no warnings. That floor comes from one test in the simulator, where a quiet office measured about −47 dBFS on a Mac's microphone and room hum alone set off every warning. An iPhone's microphone will read differently, so check it in the real room.

## Layout

```
MixMeter.xcodeproj        The Xcode project
MixMeter/                 The app target: only the entry point
MixMeterKit/              A Swift package holding all the real code
  Sources/MixAnalysis/    Pure maths, no microphone or UI (unit tested)
  Sources/MixMeterUI/     Microphone capture, the screen's model, the views
  Tests/MixAnalysisTests/
```

The code is in a package so the analysis can be tested from the command line with `swift test`, without a simulator.

## Limits

- **Whole mix only.** The app can say "low mids are building up", not which instrument is causing it.
- **It hears the room, not the console.** Where the phone sits changes the result. Near the sound desk is the sensible place.
- **Levels are relative.** dBFS is measured against the loudest sound the phone can record. It is not a dB SPL reading.
- **The phone's own microphone colours the sound**, mostly at the very low and very high ends.

## Not built yet

- Feedback detection, tempo, and key or tuning.
- A sensitivity setting, and flagging a band that is too quiet.
- Saving a reference from a whole song instead of the last few seconds.
- Handling interruptions (a phone call) while listening.
- Loading a measurement microphone's calibration file, and a real dB SPL reading.
- Analysing a recorded file, which would make tuning the thresholds much easier.
- An app icon.

## Not verified yet

The app has been run in the iOS simulator (iPhone 17e, iOS 27.2), where it listens through the Mac's microphone: the permission prompt, the live spectrum, the band levels, the warnings and Stop all work. Still unchecked:

- **A real iPhone.** The measurement-mode microphone setup only runs on a device, and the phone's microphone reads differently from a Mac's.
- **A second microphone.** The simulator offers only one, so choosing between microphones, and plugging one in or out while listening, have never been run. The menu itself and listening through the one listed microphone work.
- **Real music.** It has only heard a quiet room. The warning rules and fixes are covered by unit tests with synthetic tones, not by a band.
- **Background hum near the quiet floor.** In the simulator, room noise that drifted just above −40 dBFS produced "Boomy around 60 Hz", which was hum and not a mix. A band playing should be far louder than the floor, but this needs checking in the real room.

## Licence

MIT. See [LICENSE](LICENSE).
