# MusicRoute

**English** · [简体中文](README.zh-Hans.md)

MusicRoute is a macOS menu bar app that follows the sample rate of the track playing in
Apple Music. It can also forward Apple Music, Spotify, or the system mix to your
speakers, wired headphones, or DAC with a ten-band equalizer.

## Choose an output mode

| | Direct output | Forwarding (audio routing) |
| --- | --- | --- |
| Physical output | The device selected in macOS Sound | The device selected in MusicRoute, or one chosen automatically |
| Audio sources | macOS continues playing all apps through the selected device | Apple Music only, Spotify only, both music apps, or the system mix |
| Equalizer | Unavailable | Ten bands and a preamp, adjustable during playback |
| Setup | Works without the MusicRoute virtual driver or audio recording permission | Requires the virtual driver and macOS system audio recording permission |
| When stopped | Keeps the last sample rate set in Audio MIDI Setup | Restores the previous system output and hides the MusicRoute device |

The modes run one at a time. Stop your current mode before starting the other.

## Install MusicRoute

MusicRoute requires **macOS 15.4 or later**. The app and driver are universal builds
for Apple silicon and Intel. On an Apple M5 Mac, v0.1.4 matched wired headphone output
to Apple Music streams at 44.1 and 48 kHz and to a local ALAC test track at 96 kHz.
Direct switching also followed the built-in speakers when they became the default
output. Other Mac models, OS versions, and DAC combinations can behave differently.

The [GitHub releases](https://github.com/asher0913/musicroute/releases) contain
Apple Development–signed previews without Apple notarization. Gatekeeper can block them on
another Mac. [Apple’s signing and notarization documentation](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

1. Download the ZIP, unzip it, and drag `MusicRoute.app` into **Applications**. If upgrading, first quit the old app.
2. Open MusicRoute and click the waveform icon in the menu bar. The app starts in English.
   To change the language, choose **Language → 简体中文**. MusicRoute remembers your choice.
3. To request lossless playback from Apple Music, open **Music → Settings → Playback**,
   turn on **Lossless audio**, and choose the streaming quality. Apple Music controls
   the music format it plays. [Apple’s lossless playback guide](https://support.apple.com/en-mide/guide/music/mus90b573cbb/mac)

## Use direct output

1. In **System Settings → Sound → Output**, select your speakers, wired headphones, or DAC.
2. From the MusicRoute menu, choose **Start Direct Sample Rate Switching**.
3. Play a song in Apple Music. Compare **Apple Music** (detected track sample rate) with
   **Actual output** (the device name and rate read back from Core Audio). You can also
   use **Open Audio MIDI Setup** and check the physical device’s **Format** field.
4. To stop following the track rate, choose **Stop Direct Sample Rate Switching**.
   The device keeps its last rate, which you can change manually in Audio MIDI Setup.

MusicRoute follows changes to the default output selected by macOS in this mode.
System sounds and other apps can still use that output. To hear Apple Music alone,
stop direct switching and choose **Forward Audio From → Apple Music Only** in forwarding mode.

## Use forwarding and choose the audio source

1. While MusicRoute is idle, choose **Install Virtual Audio Driver…** or
   **Update Virtual Audio Driver…** if the latter appears. Approve the macOS administrator
   prompt. Installing, updating, or removing the driver briefly restarts Core Audio.
2. Under **Output Device**, select your physical output or choose
   **Automatic (Follow Headphone Connections)**. Automatic starts with the current
   system output when it is supported and can follow a newly connected wired headset or USB device.
3. Choose **Forward Audio From → Apple Music Only**, **Spotify Only**,
   **Apple Music and Spotify**, or **System Mix**. Choose **Start Audio Forwarding**
   and allow system audio recording when macOS prompts. Play a song in the selected app and
   check **Actual output** for the endpoint and its sample rate.
4. While forwarding is active, macOS Sound lists **MusicRoute** as a virtual output.
   Select a different physical destination in MusicRoute’s **Output Device** menu.
   Choose **System Mix** to include other apps and system sounds sent to the virtual output.
5. Choose **Stop and Restore System Audio** or quit MusicRoute to end the session.
   After stopping, you can choose **Remove Virtual Audio Driver…** if you no longer need it.

The source restriction applies to the selected hardware output during forwarding.
For Spotify, use the desktop app and play on this Mac so its audio can reach MusicRoute.
**Spotify Only** requests 44.1 kHz. **Apple Music and Spotify** shares one device rate
and follows Apple Music when its track rate is detected.

## Use the equalizer

1. Select your wired headphones or USB DAC in **Output Device**, then start forwarding.
2. Open **Equalizer…** in the menu bar and check **Enable Equalizer**.
3. Adjust the ten bands from 31 Hz to 16 kHz, each from −12 to +12 dB.
   Lower **Preamp** if you boost several bands. A peak warning appears when
   the forwarded PCM goes above 0 dBFS. Lower the preamp until the warning clears.
4. Use **Reset to Flat** to return all gains to 0 dB. Uncheck **Enable Equalizer**
   to bypass the effect while keeping your curve. MusicRoute saves your settings.

The same curve applies to all audio included in the selected forwarding source.
With **System Mix**, this also includes notifications and other apps.

### Preserve the output PCM format

The **Output PCM** readout shows the selected device’s reported sample rate,
bit depth, and integer or floating-point format. The EQ controls change gain
and filter coefficients, so the selected device format stays in place while
you adjust them. For a 24-bit/48 kHz output, select that format in Audio MIDI
Setup if the device offers it and check the readout while playing a 48 kHz track.
[Apple’s Audio MIDI Setup guide](https://support.apple.com/en-tm/guide/audio-midi-setup/ams59f301fda/mac)

Some devices expose 32-bit float PCM or only 16-bit integer PCM to macOS. The
readout reflects the device’s physical stream format. A 24-bit source can be
represented exactly as 32-bit float PCM before processing. Active EQ changes
the sample values by design, while bypass and flat settings leave the EQ stage’s
input samples untouched at unity output gain. These checks apply to the EQ
stage. The rest of the forwarding path can still involve Core Audio clock
compensation and device conversion.

## What the sample rate and bitrate mean

- **Apple Music** shows the source sample rate inferred from playback logs. The detector
  recognizes 44.1, 48, 88.2, 96, 176.4, and 192 kHz.
- **Actual output** shows the device’s nominal sample rate as read back from Core Audio.
  Both modes use the track rate when the output supports it. For tracks above 96 kHz,
  both modes look for the highest supported integer divisor if the exact rate is
  unavailable. For example, 192 kHz can fall back to 96 kHz and 176.4 kHz to 88.2 kHz.
  Forwarding must also use a rate supported by the virtual driver. If neither the
  exact rate nor a high-resolution integer fallback is available, direct mode keeps
  the current rate. Forwarding chooses the nearest supported rate in the same
  44.1 or 48 kHz family when possible.
- **PCM bitrate** describes the physical output. MusicRoute multiplies the nominal sample
  rate by the Core Audio–reported bits per frame for the selected stereo channels.
  A 48 kHz output with two 32-bit channels displays **3,072 kb/s**. The compressed
  ALAC stream bitrate varies with the encoded data and is unavailable to MusicRoute’s
  PCM output meter.
- **Menu Bar Display** can show the icon alone, the output sample rate, PCM bitrate,
  or both values. The full menu shows the detected source and the device readback separately.

## How it works

### Track detection

Direct output and Apple Music forwarding use the same detector. MusicRoute observes Apple Music playback notifications
and filters macOS unified logs for playback and decoder format events. It correlates
nearby log entries with a track change and prioritizes playback-format evidence to
reduce the chance of using a preloaded track’s format. When usable format
information is late or missing, the output stays at its current rate until a new
measurement can be applied. [Detection source](Sources/RateMonitor.m)

### Direct audio path

Apple Music → macOS audio output → physical device.

MusicRoute checks which device is the default system output and sets its nominal sample
rate using Core Audio’s `kAudioDevicePropertyNominalSampleRate`. It checks that the
device accepted the change. MusicRoute stays outside the PCM path, so there is no
MusicRoute capture, buffer copy, volume adjustment, or drift correction in this mode.
[Direct switching source](Sources/App.m) · [Core Audio sample-rate property](https://developer.apple.com/documentation/coreaudio/kaudiodevicepropertynominalsamplerate)

### Forwarding audio path

Apple Music, Spotify, or system mix → MusicRoute virtual output → Core Audio process tap →
private aggregate audio device → physical device.

- The virtual Core Audio HAL driver becomes the system’s default output while
  forwarding. MusicRoute sets the virtual and physical devices to the selected nominal rate
  and checks their formats before starting the bridge.
- A private process tap captures the selected apps’ outgoing PCM or the mix sent to the
  virtual output. When restricting the source by app, a second tap mutes streams on the selected
  hardware stream that would otherwise bypass MusicRoute. It excludes MusicRoute’s own
  forwarded output.
- The aggregate pairs the tap with the physical device and uses the physical device
  as its main device. The bridge reads 32-bit floating-point PCM, maps it to the
  device’s stereo channels, and uses Core Audio drift compensation to keep the audio
  clocks aligned. The audio is processed on the Mac in real time and never saved to files.
- With EQ enabled, the bridge applies a preamp and a bank of peaking biquad filters to
  each channel of the forwarded PCM. The control queue calculates coefficients,
  and the audio callback filters in double precision and crossfades updates over
  20 ms to reduce clicks. EQ processing adds no lossy encoding stage or independent
  sample-rate conversion. The forwarding mode still determines the device’s sample rate.
- At the end of a session, MusicRoute tears down the taps and restores the previous
  system output if it still controls it. It restores a device’s original sample rate
  when the device is still available and the rate is still what MusicRoute last set.
  A watchdog and an expiring driver lease help restore normal output and hide the
  virtual device after an unexpected quit.

[Forwarding source](Sources/Route.m) · [Equalizer source](Sources/Equalizer.c) · [Audio EQ Cookbook](https://www.w3.org/TR/audio-eq-cookbook/) · [Virtual driver source](Driver/MusicRouteOutput.c) · [Apple’s Core Audio taps documentation](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)

## Potential differences in sound quality

Matching the track rate and the device rate can avoid a conversion caused by a
nominal sample-rate mismatch. A match alone does not prove that the samples reach the
device bit for bit. The player, macOS, and the audio device can still apply their own
mixing, volume changes, or format conversions.

**Direct output** uses the same macOS audio path as choosing the correct rate manually
in Audio MIDI Setup. **Forwarding** adds a PCM capture and playback stage. It does not
re-encode the stream as AAC, MP3, or another lossy format. Core Audio’s drift compensation
may resample to align the virtual and physical clocks even when both show the same
nominal rate. Forwarding can also apply software gain or mute if hardware volume
controls are unavailable. [Apple’s explanation of aggregate-device clock synchronization](https://support.apple.com/en-ie/guide/audio-midi-setup/ams094c7edb4/mac)

Either mode can briefly interrupt audio when the device changes rate. Forwarding may
also need to rebuild its audio route at that point. The project has verified sample-rate
matching on the test Mac. It has not documented a sample-by-sample comparison or a
level-matched listening test that establishes equivalence between the two modes.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| **Waiting for sample rate** | Play or change a track in Apple Music to generate a new format event. Detection depends on which logs the current macOS and Music versions emit. |
| The track and device rates differ | Check the rates that the physical device advertises in Audio MIDI Setup. If the rate is supported, give the format event and the device switch time to complete. |
| No audio in forwarding mode | Check **Output Device** and **Forward Audio From**. MusicRoute offers **Open System Audio Recording Permissions** when it reports an error. |
| The MusicRoute output is missing in macOS Sound | Start forwarding to show the virtual device. Choose **Install Virtual Audio Driver…** or **Update Virtual Audio Driver…** if offered. |
| A device cannot be selected | MusicRoute supports eligible Core Audio built-in, USB, Thunderbolt, and PCI outputs. Bluetooth and AirPlay outputs are unavailable in this version. |

## Build from source

Install Xcode and configure a macOS signing certificate. The scripts use a local
Apple Development identity by default. Set `MUSICROUTE_SIGNING_IDENTITY` to select
another identity when needed. For forwarding, the driver and app must be signed by the
same Apple development team.

```sh
./Tools/build.sh
./Tools/package.sh
```

The app is built at `.build/MusicRoute.app`. The ZIP is written to `.build/releases/`.
The virtual output is based on Apple’s NullAudio sample and uses the
[Apple sample license](Driver/LICENSE.txt). The rest of the project uses the [MIT License](LICENSE).
