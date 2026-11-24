# Disco Soundboard — Bitfocus Companion module

Controls [Disco](../README.md), the macOS soundboard, from Bitfocus Companion: play/stop
buttons, pads and keys (trigger, play, stop with fade, toggle), Stop All, volume and profiles.
Keys can mirror Disco's pads (colour, icon, name), light up while playing and count down.
See [companion/HELP.md](companion/HELP.md) for the user guide shown inside Companion.

- Talks to Disco's HTTP API (`/api/...`, default port 34726) by polling `/api/status`.
  Buttons, icons and presets are re-read whenever Disco's `revision` changes.
- Finds Disco Macs via Bonjour (`_disco-remote._tcp`), or takes a manual address.
- Built on `@companion-module/base` 1.12 (Companion 4.0+), Node 22 runtime, plain JavaScript.

## Building

```bash
scripts/build-companion-module.sh   # from the Disco project root; needs Node.js 22
```

This installs the Companion libraries in a temporary folder, runs the tests, and writes
`package/disco-soundboard-<version>.tgz` — the file Companion's **Modules › Import module
package** accepts, and which Disco.app bundles for Settings › Remote › Download Module.
Bump `version` in `package.json` for each release.

## Testing

```bash
node test/run.js
```

Runs the module against Disco API responses recorded in `test/fixtures` (from Disco's own
router), with a stand-in for Companion — no Companion or network needed.
