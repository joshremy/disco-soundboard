<p align="center"><img src="Resources/AppIcon.png" width="160" alt="Disco app icon"></p>

# Disco

A native macOS soundboard. Trigger sounds from the keyboard, by clicking pads, or over the
network from Bitfocus Companion, a Stream Deck, or any phone or tablet.

- **Two layouts:** a full-size Mac keyboard where each key can hold a sound, and a grid of
  numbered pads like a Stream Deck page.
- **Any audio format:** MP3, WAV, AIFF, AAC, FLAC and more through macOS, plus OGG, Opus, WMA,
  WavPack, AC3, DTS and the audio in most video files through the bundled ffmpeg.
- **Per-button editing:** trim, fades, volume, reverb, loop, and play/stop behaviour, with
  colours and icons.
- **Profiles:** separate sets of buttons for different events, all sharing one sound Library.
- **Remote control:** a touch remote for iPad or phone in any web browser, and a Bitfocus
  Companion module for Stream Deck.

> **About this project:** Disco is an independent project. It is not affiliated with, endorsed
> by, or sponsored by Bitfocus AS or the Bitfocus Companion project. Companion and Stream Deck
> are named only to describe compatibility, and all product names are trademarks of their
> respective owners. Disco was built with AI assistance (Anthropic's Claude).

<p align="center"><img src="docs/screenshots/keyboard-view.png" alt="Disco's main window in Keyboard view, with the Library on the left, sounds on the 1 and 2 keys, and the Editor on the right"></p>

## Requirements

- **To run Disco:** a Mac with **macOS 14 (Sonoma) or later**, Apple Silicon or Intel.
  [Download a release](#download-a-release), or build it from source.
- **To build it:** Apple's **Command Line Tools** with Swift 6 (the tools for Xcode 16 or later).
  Xcode itself works too, but isn't required.
- **For remote control (optional):** a phone, tablet or computer with a web browser on the same
  network as the Mac.
- **For the Companion module (optional):** Bitfocus Companion **4.0 or later**.

## Download a release

1. Download `Disco-<version>-macOS.zip` from the
   [Releases page](https://github.com/joshremy/disco-soundboard/releases). It runs on Apple
   Silicon and Intel Macs. To check the download, compare it with the `.sha256` file published
   next to it:
   ```bash
   shasum -a 256 -c Disco-<version>-macOS.zip.sha256
   ```
2. Double-click the zip to unpack it, then drag **Disco.app** into your **Applications** folder.
3. Open Disco. The first time, macOS will block it; see below.

### The first-launch warning (Gatekeeper)

Disco isn't signed with an Apple Developer ID and isn't notarized by Apple. Releases are only
*ad-hoc* signed: the signature shows the app hasn't been changed since it was built, but it
doesn't identify who built it, and Apple hasn't checked it. So the first time you open a
downloaded copy, macOS stops it with a message such as "Apple could not verify 'Disco' is free
of malware". Click **Done** (not Move to Trash), then:

- **macOS 15 Sequoia or later:** open **System Settings › Privacy & Security**, scroll down to
  **Security**, and click **Open Anyway** next to the message about Disco. Confirm in the
  dialogs that follow: click **Open Anyway** again, and enter your password or use Touch ID.
- **macOS 14 Sonoma:** in Finder, Control-click (or right-click) **Disco.app**, choose
  **Open**, then click **Open** in the dialog.

macOS remembers your choice, so Disco opens normally after that. Only do this for a copy you
downloaded from this repository's Releases page. If you'd rather not, build Disco yourself
(below): macOS doesn't block an app you built on your own Mac.

If Disco opens but files that need ffmpeg (OGG, Opus, WMA…) won't import, macOS may still be
blocking the ffmpeg program inside the app. This command removes the "downloaded from the
internet" flag from the copy of Disco you just approved:

```bash
xattr -dr com.apple.quarantine /Applications/Disco.app
```

### Updating

Disco checks this repository's Releases page for a new version when it opens (at most once a
day) and asks before installing anything. If you choose **Install and Relaunch**, it downloads
the new zip, checks it against its `.sha256` file and its code signature, replaces itself and
reopens. Your sounds, profiles and settings are kept. You can also choose **Disco › Check for
Updates…**, or turn automatic checks off in **Settings › Updates**.

If Disco can't replace itself (for example, it's running straight from the Downloads folder),
it puts the new copy in Downloads for you to drag into Applications.

## Building from source

Install Apple's Command Line Tools if you haven't already:

```bash
xcode-select --install
```

Then clone the repository and build:

```bash
git clone https://github.com/joshremy/disco-soundboard.git Disco
cd Disco
scripts/build.sh
open build/Disco.app
```

`scripts/build.sh --install` also copies Disco to /Applications, and
`ARCHS="arm64 x86_64" scripts/build.sh` builds a universal app. The build only uses files in
this repository: no downloads, accounts or keys. The ffmpeg decoder, the Material Symbols font,
the emoji list and the prebuilt Companion module are all included.

- **Apple Silicon and Intel:** the bundled ffmpeg is a universal binary, so every format works
  on both. To rebuild it from the included source, run `scripts/build-ffmpeg.sh`.
- **Companion module:** the built package is already in `CompanionModule/package/`. Rebuilding
  it needs Node.js 22 (see [Development](#development)).
- **Your sounds and profiles** live in `~/Library/Application Support/Disco/`, outside the
  repository, so they're never committed.

**First launch:** remote control is on by default, so macOS may ask whether Disco can accept
incoming network connections and find devices on your local network. Allow both, or phones,
tablets and Companion won't be able to reach it. (You can change this later in System
Settings › Privacy & Security › Local Network, and turn remote control off in Disco's
Settings › Remote.)

## Using Disco

- **Add sounds**: drag audio files or whole folders into the window, drop them on a specific
  pad or key, click an empty pad, or press ⌘O. Dropping files on Disco's Dock icon works too.
- **Two layouts** (⌘1 / ⌘2):
  - **Keyboard**: a full-size Mac keyboard, including function keys, the navigation keys and
    the numeric keypad. Drag a sound onto a key to give it that shortcut; drag between keys to
    swap. Sounds without a key wait in the tray below.
  - **Grid**: numbered pads, like a Stream Deck / Companion page. Click to play, drag to
    rearrange, set columns and rows at the top. Sounds added on the keyboard get a pad too.
- **Play**: press the sound's key, or click its pad/key. **esc** or **delete** fades everything out (press
  twice to cut instantly). While the Editor panel is open, a click selects a sound for editing
  instead of playing it; its key still plays it.

<p align="center"><img src="docs/screenshots/grid-view.png" alt="Disco's Grid view: numbered pads, two of them holding sounds with their colour, icon, waveform and length"></p>

- **Library** (left panel, Show Library / ⌃⌘S): every audio file you've added. Drag a Library sound
  onto a key or pad to make a **button** for it — the same sound can be on as many keys and pads
  as you like, and each button has its own name, colour, trim, fades, volume and behaviour.
  Select a Library sound to see every button that uses it.
- **Profiles** (the profile button at the top right, or the Profile menu): each profile is its
  own set of buttons — which keys and pads they're on, plus every button's name, colour, icon,
  trim, fades, level, effects and behaviour, and the grid size. The Library is shared, so
  every profile can use any sound. Changes save automatically to the open profile.
  - Switch from the list, or with ⌥⌘1…⌥⌘9. Sounds already playing keep playing through a switch.
  - **New Profile…** starts empty; **Save Profile As…** (⇧⌘S) copies the open one under a new name.
  - Copy a button in one profile and paste it into another.
  - **Export Profile…** saves a `.discoprofile` file with the profile's buttons and settings
    *and the audio of every sound they play*, so you can hand a whole soundboard to someone
    else. Untick **Include sounds** in the save panel for a small buttons-only file.
  - **Import Profile…** (or double-clicking a `.discoprofile` in Finder) adds it as a new
    profile. Sounds that come with it are added to your Library; sounds you already have
    (e.g. re-importing your own export) are reused rather than duplicated. Buttons-only files
    from older versions still import, using sounds already in your Library.
  - Profiles are files in `~/Library/Application Support/Disco/Profiles/`; deleting one moves it
    to the Trash. Opening another profile starts a fresh undo history.

<p align="center"><img src="docs/screenshots/profiles.png" width="446" alt="The profile menu opened from the top bar, with the open profile ticked and the New, Save As, Rename, Delete, Import, Export and Show in Finder commands"></p>

- **Undo / Redo** (⌘Z / ⇧⌘Z, Edit menu): adding, removing, moving, pasting, editing — nearly
  everything. Removed sounds' audio is kept until you quit, so even removals can be undone.
- **Copy & paste buttons**: right-click a key or pad › Copy, then right-click an empty pad or key ›
  Paste (or Paste Over This Button on an existing one). ⌘C / ⌘V work on the selected button too.
- **Edit** in the Editor panel on the right (Show Editor / ⌘E). It follows the
  selection — click any pad, key or list item — and changes apply and save immediately:
  - Trim start/end by dragging the IN/OUT handles or typing exact times; click the waveform to
    listen from any point; the Start / End buttons play the first / last 3 seconds.
  - Volume (−40 to +12 dB), fade in, fade out (also used when you stop a sound early).
  - Effects: reverb with a choice of space (rooms, halls, plate, cathedral) and a wet/dry mix.
    The reverb tail rings out naturally after a sound stops.
  - When triggered: **Restart**, **Play / Stop** (toggle), or **Overlap** (layer copies).
  - Loop until stopped; stop other sounds when this plays.
  - Keyboard shortcut, colour, name, and Replace File.
  - Icon: click the square next to the name to pick a Google Material Symbol (3,800+, searchable)
    or any of ~1,900 Apple emoji (all shown by category; one search box covers both tabs).
    Icons show on pads, keys and the web remote.

<p align="center"><img src="docs/screenshots/editor.png" width="434" alt="The Editor panel: colour, the waveform with its IN and OUT trim handles, start and end times, the When Triggered options, and volume and fades"></p>

- **Settings** (⌘,): output device (send Disco to a specific interface), master volume,
  Stop All fade time, remote control, background hotkeys, ffmpeg.

### Background hotkeys
Settings › Shortcuts › *Enable background hotkeys* lets you fire sounds while another app
(e.g. ProPresenter) is in front by holding a modifier combo, e.g. **⌃⌥Q**. Plain keys still
type normally in other apps.

## Formats

Every sound is decoded once when added, so triggers are instant and trims are sample-accurate.
Disco tries, in order:

1. **macOS (Core Audio)**: MP3, WAV, AIFF, M4A/AAC, ALAC, FLAC, CAF, AMR…
2. **AVFoundation**: the audio track of MP4/MOV/M4V video, multichannel files (downmixed to stereo)
3. **ffmpeg** (bundled): OGG Vorbis, Opus, WebM/MKA, WMA, APE, WavPack, TTA, AC3/E-AC3, DTS,
   DSD, MP2, the audio in MKV/AVI/MPEG/TS video, and many more audio formats

Your original files are never modified. Disco keeps its own copy in
`~/Library/Application Support/Disco/` (the Library is `Library.json`, each profile's buttons
are in `Profiles/`), so moving or deleting the originals doesn't break the board.

## Remote control

Disco runs a small web server on your local network (on by default, port **34726**, "DISCO" on a
phone keypad). Settings › Remote shows this Mac's address, the server's status and a QR code.
Anyone who can reach the Mac on that network can control Disco; see
[Known limitations](#known-limitations).

### iPad and phone remote

<p align="center"><img src="docs/screenshots/ipad-remote.png" alt="Disco's web remote on an iPad in Grid view, with Anime WOW playing and a Stop All button"></p>

1. Make sure Disco is open and the iPad (or phone) is on the same network as the Mac.
2. Scan the QR code in Disco's **Settings › Remote** with the iPad's Camera, or type the address
   shown there into Safari, e.g. `http://192.168.1.20:34726/` (yours will differ).
3. Tap a pad or key to play it, exactly like pressing its key in Disco (each button's Restart,
   Play / Stop or Overlap setting applies). **Stop All** at the top right fades everything out.

- **Grid / Keyboard** at the top switches between Disco's two layouts; the remote remembers
  your choice.
- Pads and keys show each button's colour, icon and name, and light up with a progress bar
  while they play.
- The line under the Disco name shows the open profile. With more than one profile, tap it to
  switch.
- The status pill shows what's playing (or the number of sounds and the volume), and turns red
  if the remote loses touch with Disco.
- Changes made in Disco (new sounds, renamed buttons, another profile) appear on the remote
  within a second.
- Works in any modern browser. On iPad, **Share › Add to Home Screen** opens it full-screen
  like an app, with the Disco icon. Quick taps never zoom the page.

### Bitfocus Companion

<p align="center"><img src="docs/screenshots/companion.png" width="718" alt="A Stream Deck page in Bitfocus Companion built from the Disco module's presets: sound pads with icons, Stop All, Cut All, Fade All, profile buttons and a Disco Online status key"></p>

Disco comes with its own Companion module. With it, Stream Deck keys look like Disco's pads —
colour, icon and name — light up while they play and count down the time left. It also has
Stop All (with Disco's fade, a custom fade, or cut), volume, profiles, variables and ready-made
presets. Needs Companion 4.0 or later.

1. In Disco, open **Settings › Remote** and make sure remote control is on. Click
   **Download Module** to save `disco-soundboard-<version>.tgz` to your Downloads folder. (If
   Companion runs on another computer, open `http://<mac-ip>:34726/companion-module` in its
   browser instead.)
2. In Companion: **Modules › Import module package**, and choose the file.
3. **Connections**: add **Disco Soundboard**, and pick the Mac under *Disco on the network*.
   If it isn't listed (some networks block discovery), choose **Manual** and enter the Mac's
   address and port, or `127.0.0.1` if Companion runs on the same Mac.
4. **Presets**: drag Pads, Keys, Control and Profiles buttons onto your Stream Deck.

Settings › Remote in Disco shows these same steps, filled in with your Mac's address. Disco
announces itself on the network (Bonjour, as `_disco-remote._tcp`), which is how the module
finds it.

Prefer not to install a module? Companion's built-in **Generic: HTTP Requests** module works
too: use base URL `http://<mac-ip>:34726` and **GET** actions such as `/api/pads/1`, from the
API below.

### HTTP API

Every endpoint accepts GET or POST and returns JSON.

| Endpoint | What it does |
|---|---|
| `/api/pads/{n}[/{action}]` | Pad number as shown on the grid (1-based) |
| `/api/grid/{row}/{column}[/{action}]` | Same, by row/column |
| `/api/keys/{key}[/{action}]` | By keyboard shortcut: `Q`, `F1`, `Space`, `Num5`… |
| `/api/sounds/{pad / name / id}[/{action}]` | By pad number, exact name (URL-encoded), or id |
| `/api/sounds` | List every button with pad, row, column (null for keyboard-only), key, colour, state |
| `/api/library` | List Library sounds and the buttons that use each (in the open profile) |
| `/api/profiles` | List profiles (numbered from 1) and which is open |
| `/api/profiles/{n or name}` | Open a profile — e.g. a Companion button per profile |
| `/api/profiles/next`, `/api/profiles/previous` | Step through profiles (wraps around) |
| `/api/status` | What's playing (with elapsed/remaining), the open profile, volume, output device |
| `/api/stop-all[?fade=seconds]` | Fade everything out (Settings' fade, or `fade`; `0` cuts) |
| `/api/volume[/{0-100}]`, `/api/volume/up[/{step}]`, `/api/volume/down[/{step}]` | Read, set or nudge master volume |
| `/api/sounds/{ref}/icon.png?size=72[&color=FFFFFF][&layout=top]` | A button's icon as a transparent PNG (`layout=top`: in the top part, for a key with a name below) |
| `/companion-module` | Download the Companion module (.tgz) |

Actions: `trigger` (default — exactly like pressing the key, honouring the sound's mode),
`play` (start from the top), `stop` (with the sound's fade-out, or `?fade=seconds`), `toggle`, `status`.

```bash
curl http://192.168.1.20:34726/api/pads/3
curl http://192.168.1.20:34726/api/sounds/Applause/stop
curl http://192.168.1.20:34726/api/stop-all
curl http://192.168.1.20:34726/api/profiles/Main
```

Replace `192.168.1.20` with your Mac's address from Settings › Remote. For button feedback (lit
while playing), poll `/api/status` or `/api/sounds/{ref}/status` and read `playing`, which is
what the Companion module does.

## Known limitations

- **Mac only.** Disco needs macOS 14 or later. There's no Windows or Linux version, and no
  native iPhone or iPad app: phones and tablets use the web remote.
- **Remote control is open on your network.** There's no password and no encryption (plain
  HTTP): anyone who can reach the Mac on the network can play and stop sounds, change the volume
  and switch profiles. Use it on a network you trust, turn it off in Settings › Remote when you
  don't need it, and don't expose port 34726 to the internet.
- **Not signed with a Developer ID or notarized.** Releases are only ad-hoc signed, so macOS
  blocks the first launch of a downloaded copy until you approve it; see
  [The first-launch warning](#the-first-launch-warning-gatekeeper). A copy you build yourself
  isn't blocked on the Mac that built it.
- **The Mac must stay awake,** with Disco open, for remotes and Companion to work.
- **Companion module:** needs Companion 4.0 or later, and isn't in Companion's built-in module
  list: you install it (and each update) by importing the package. It checks Disco about four
  times a second rather than receiving instant updates (adjustable in the connection's
  settings). Some networks block discovery; enter the Mac's address manually there.
- **Disk space:** Disco keeps its own copy of every sound. Files macOS can read are copied as
  they are, but sounds taken from video files or from formats only ffmpeg reads are stored
  uncompressed: about 23 MB per minute of stereo audio at 48 kHz.
- **Audio:** multichannel files are mixed down to stereo.
- **Undo:** opening another profile clears the undo history, and the audio of removed sounds is
  deleted the next time Disco starts, so removals can only be undone until you quit.
- **Background hotkeys** need a modifier combination (e.g. ⌃⌥Q). Plain keys only play sounds
  while Disco is the active app.

## Development

### Project layout

```
Sources/Disco/
  App/      DiscoApp (entry, menus), DiscoController (hub), RemoteAPI, WebRemote, AppSettings
  Audio/    AudioEngine (playback, fades, devices), AudioImporter (decoding, ffmpeg, waveforms)
  Model/    Sound & settings, SoundLibrary (persistence, undo, profiles), Profiles (profile files), KeyboardLayout
  Input/    GlobalHotkeys (background hotkeys)
  Remote/   HTTP parsing, RemoteServer (Network.framework listener), BonjourAdvertiser
  Views/    Keyboard & grid boards, sound editor, waveform, transport bar, settings
CompanionModule/  Bitfocus Companion module (src/, companion/manifest.json + HELP.md, test/, package/*.tgz)
scripts/    build.sh, package-release.sh, build-ffmpeg.sh, build-companion-module.sh, make_icon.sh,
            make_emoji_list.sh, make-test-tones.sh, selftest.sh (decoding), routertest.sh (end-to-end)
Vendor/ffmpeg/  LGPL ffmpeg (universal), its official source archive and licence (see SOURCE.txt)
Vendor/material-symbols/, Vendor/unicode-emoji/  icon font and emoji data, with their licences
Tests/      RouterTest and SelfTest (run by the scripts above)
```

The HTTP router in `Sources/Disco/App/RemoteAPI.swift` doesn't depend on the network layer, so
other front-ends (OSC, TCP or WebSocket, say) could reuse it.

### Tests

The tests check exact lengths, so run them on the 2-second test tones from
`scripts/make-test-tones.sh` rather than on your own audio:

```bash
TONES=$(scripts/make-test-tones.sh)
scripts/selftest.sh "$TONES"            # decoding, HTTP parsing and key names
scripts/routertest.sh "$TONES"/*.wav    # import → library → remote API → profiles → saving
node CompanionModule/test/run.js        # Companion module against recorded Disco responses
```

The last one needs Node.js 18 or later; the others only need the Command Line Tools.

### Making a release

GitHub builds releases for you: every push to `main` builds the universal app on a GitHub Mac
and runs the tests (`.github/workflows/release.yml`). If the version in `Resources/Info.plist`
hasn't been released yet, it then publishes a release `v<version>` with the zip and checksum.

1. Set the version in `Resources/Info.plist`: `CFBundleShortVersionString` (e.g. `1.2.0`) and
   `CFBundleVersion` (a build number that goes up with every release).
2. Optionally write the release notes in `release-notes/<version>.md`.
3. Commit and push to `main`. The release appears on the Releases page once the build and tests
   pass (about 10 minutes); follow it on the Actions tab.

To build a release zip on your own Mac instead, run `scripts/package-release.sh`. It writes
`build/release/Disco-<version>-macOS.zip` with a `.sha256` checksum (add `--dmg` for a disk image).

Releases are ad-hoc signed. Signing with an Apple Developer ID and notarizing, which removes
the Gatekeeper warning, needs a paid Apple Developer Program membership.

### Rebuilding the bundled parts

Everything Disco needs is already built and included; you only need these after changing them.

- **ffmpeg:** `scripts/build-ffmpeg.sh` rebuilds `Vendor/ffmpeg/ffmpeg` from the source archive
  next to it. It needs only the Command Line Tools and takes a few minutes.
- **Companion module:** `scripts/build-companion-module.sh` needs Node.js 22, and downloads
  Companion's build tools from npm the first time. It runs the module's tests and writes
  `CompanionModule/package/disco-soundboard-<version>.tgz`, which `scripts/build.sh` then puts
  inside Disco.app. Bump `version` in `CompanionModule/package.json` for each release.
- **App icon:** `scripts/make_icon.sh` redraws `Resources/AppIcon.icns` and `AppIcon.png` from
  `scripts/make_icon.swift`.
- **Emoji list:** `scripts/make_emoji_list.sh` regenerates `Vendor/unicode-emoji/emoji-list.txt`
  from Unicode's `emoji-test.txt`.

## License

Disco is released under the [MIT License](LICENSE) — Copyright (c) 2026 North Coast Church.

It bundles third-party components that keep their own licenses — listed, with credits, in
[NOTICE](NOTICE):

- **FFmpeg** (LGPL v2.1 or later). An audio-only build made from the official source, which
  is included in `Vendor/ffmpeg/` with the build script `scripts/build-ffmpeg.sh`. Disco runs
  it as a separate program.
- **Material Symbols** by Google (Apache 2.0)
- **Unicode emoji data** (Unicode License V3)
- **Bitfocus Companion module libraries** bundled in the Companion module package
  (`@companion-module/base` and its dependencies; MIT, BSD-3-Clause and 0BSD)

Built copies of Disco include these in `Disco.app/Contents/Resources/Licenses/`.
