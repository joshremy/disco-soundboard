## Disco Soundboard

Control **Disco**, the soundboard app for macOS: play and stop sounds, see what's playing (with the time left), change the volume and switch profiles. Stream Deck keys can mirror Disco's pads — name, colour and icon — and light up while they play.

### Setup

1. In Disco, open **Settings › Remote** and turn on **Allow remote control over the network**.
2. In this connection's settings, pick your Mac under **Disco on the network**.
   - Not listed (some networks block discovery)? Choose **Manual** and type the Mac's address and port, shown in Disco's Settings › Remote (port **34726** unless you changed it).
   - Companion on the same Mac as Disco: use `127.0.0.1`.
3. The connection turns green once it reaches Disco.

### Presets (the quickest start)

Open the **Presets** tab and drag buttons onto your pages:

- **Pads** — one key for each pad in Disco's grid. It shows that pad's name, colour and icon, lights up while it plays and counts down the time left. It follows the pad, so changes you make in Disco appear on the Stream Deck.
- **Keys** — the same for sounds on Disco's keyboard keys.
- **Control** — Stop all (lights up while anything plays), Cut all, a slow 5-second fade, Now playing, volume up/down, and a connection light (green **DISCO ONLINE**, red **DISCO OFFLINE**).
- **Profiles** — one key per profile (lit when it's open), Next / Previous, and the open profile's name.

Presets are made from the profile that's open in Disco when you add them.

### Actions

| Action | What it does |
|---|---|
| Play / stop a button | Pick a button from the open profile (or type a name or pad number). |
| Play / stop a pad | Whatever is on that grid pad number. |
| Play / stop a key's sound | The sound on a Disco keyboard key (Q, F1, Space, Num 5…). |
| Play / stop a button by name | Matches the name; variables work. |
| Stop all sounds | With Disco's Stop All fade, a custom fade, or cut instantly. |
| Master volume: set / up / down | |
| Profile: open / next / previous | Sounds already playing keep playing. |

Each play action can **Trigger** (exactly like pressing the key in Disco, so it follows the button's Restart / Play-Stop / Overlap setting), **Play from the start**, **Stop** (with the button's fade-out, or a fade you choose) or **Toggle**.

### Feedbacks

- **Pad / Key / Button: look like Disco** — the button's colour, name and icon; lit while playing, with the time left.
- **Pad / Key / Button is playing**, **Anything is playing**
- **Profile is open**
- **Disco is online** / **Disco is offline**

### Variables

`$(disco:profile)`, `$(disco:volume)`, `$(disco:playing_count)`, `$(disco:now_playing)`, `$(disco:now_playing_last)`, `$(disco:now_playing_remaining)`, `$(disco:now_playing_elapsed)`, `$(disco:connected)`, `$(disco:profile_number)`, `$(disco:profile_count)` — plus, for every pad, `$(disco:pad_1_name)`, `pad_1_key`, `pad_1_playing`, `pad_1_remaining`, and for every key with a sound, `$(disco:key_q_name)`, `key_q_playing`, `key_q_remaining` (`f1`, `space`, `num_5`…).

(Replace `disco` with this connection's label if you renamed it.)

### Troubleshooting

- **"Nothing is listening"** — Disco isn't open, or remote control is off, or the port differs.
- **"Can't be reached"** — check both computers are on the same network, and that the Mac's firewall allows Disco.
- Test the connection from any browser: `http://<mac-address>:34726/api/status`.
