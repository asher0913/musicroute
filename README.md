# MusicRoute

**English** · [简体中文](README.zh-Hans.md)

MusicRoute is a macOS menu bar app that forwards Apple Music to your built-in speakers,
wired headphones, or USB audio device. It can match the output sample rate to the
track being played. Turn on **Play Apple Music Only** to keep other apps’ audio out
of the selected output.

## Install and use

1. [Download the ZIP from GitHub Releases](https://github.com/asher0913/musicroute/releases),
   unzip it, and drag `MusicRoute.app` to Applications.
2. Open MusicRoute and click its waveform icon in the menu bar. The app starts
   in English. To switch at any time, choose **Language → 简体中文**.
3. Choose **Install Virtual Audio Driver**, or **Update Virtual Audio Driver**
   if the menu offers an update. Approve the system prompt. Audio may briefly stop.
4. Choose **Start Apple Music Forwarding**. When you start for the first time, allow
   system audio recording when macOS asks.
5. Choose a device or automatic switching under **Output Device**. Use **Menu Bar
   Display** to show the output sample rate, PCM bitrate, both, or just the icon.
6. While forwarding is on, **MusicRoute** appears in the macOS sound output list.
   Stopping forwarding or quitting restores your previous output and hides MusicRoute.
   To uninstall the driver, stop forwarding and choose **Remove Virtual Audio Driver**.

MusicRoute requires macOS 15.4 or later. The download includes builds for Apple
silicon and Intel Macs. The preview uses an Apple Development signature and lacks Apple notarization.
The default macOS security settings may block it on another Mac.

## Sample rate, bitrate, and audio routing

- The **Apple Music** row shows the detected track sample rate. **Actual output**
  shows the rate reported by the output device. MusicRoute matches the track rate
  when the device supports it and picks a nearby supported rate otherwise.
- The PCM bitrate uses the output sample rate, bit depth, and channel count
  reported by Core Audio. This figure describes the device’s PCM output. It does not measure compressed
  ALAC bitrate or Apple Music network traffic.
- MusicRoute uses Apple Music playback events and audio-format logs. If the
  format arrives late, the device keeps its current rate until detection completes.
  A sample-rate change can cause a brief pause in audio.
- MusicRoute processes audio in real time on your Mac and never saves audio files.

## Build from source

Install Xcode and configure a macOS signing certificate, then run `Tools/build.sh`.
The script uses a local Apple Development signing identity by default. To use a
specific certificate, set `MUSICROUTE_SIGNING_IDENTITY`. The app is built at
`.build/MusicRoute.app`. Run `Tools/package.sh` to build the release ZIP.

The virtual output is based on Apple’s NullAudio sample and uses the
[Apple sample license](Driver/LICENSE.txt). The rest of the project is available
under the [MIT License](LICENSE).
