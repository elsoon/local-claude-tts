# local-claude-tts

Read Claude Code replies aloud **on demand**, with a **local** voice. Offline, per agent, works over SSH.

- **Nothing is spoken automatically.** Type `/speak` in a Claude Code session when you want to hear
  that agent's reply. Handy when you run several agents at once or step away from the screen.
- **Nothing leaves your machine.** Speech is generated on your own CPU or GPU with the open
  [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) voice model. After a one-time model
  download it runs fully offline, so it's fine for company code and private data.

  | | Disk space | Starts talking after | Generates speech | Load on your computer while reading |
  |---|---|---|---|---|
  | CPU install (default) | ~1.1 GB | ~5 s | ~4× faster than spoken* | **~5 CPU cores busy** until the whole reply is generated |
  | GPU install (`--gpu`) | ~6 GB | ~5 s | ~50× faster than spoken* | **CPU almost idle**; ~1 GB of GPU memory, freed afterwards |

  \*On the tested hardware (16-thread CPU, RTX 3070). Choose `--gpu` only if you have an NVIDIA
  card. More details in [Performance](#performance).
- **Six voices.** US and UK, female and male. `/speak voice list` shows them,
  `/speak voice set bm_george` changes your default, `--voice` picks one for a single reading.
  The speaking speed works the same way: `/speak voice speed set 1.2`.
- **Doesn't disturb the agent.** `/speak` runs without starting an agent turn, and its output never
  enters the agent's context.
- **Per agent.** `/speak` reads exactly the agent you typed it in, even when several agents work in
  the same folder.
- **Over SSH (experimental).** Working on a remote machine? The audio can come out of the computer
  you're sitting at, through your existing SSH connection.

> **Status: a personal tool, shared as is.** Linux only. Tested with Claude Code 2.1.332 on Ubuntu.
> It relies on two things Claude Code could change without notice: the layout of its transcript
> files (`~/.claude/projects/…/*.jsonl`) and its plugin hooks API. An update may break it; see
> [How it works](#how-it-works) for where to fix it.

## Usage

Inside any Claude Code session:

| Command | What it does |
|---|---|
| `/speak` | Read this agent's latest reply |
| `/speak-full` (or `/speak --full`) | Read this agent's **whole last turn**: its messages and progress updates (the lines marked "· summary") between steps, then the final reply. Tool calls, commands, diffs and tool output are skipped |
| `/speak list` | All replies of this conversation: oldest at the top, newest at the bottom as #1. Includes replies from before a compaction |
| `/speak list --max 15` | Only the newest 15 (#15 to #1) |
| `/speak 3` | Read the 3rd newest reply (`/speak-full 3` for that whole turn) |
| `/speak stop` | Stop talking |
| `/speak voice list` | List the installed voices (`*` = your default) |
| `/speak voice set bm_george` | Make `bm_george` your default voice (saved in `~/.config/cc-tts/config.json`) |
| `/speak voice get` (or `/speak voice`) | Show your default voice |
| `/speak voice speed get` (or `/speak voice speed`) | Show your default speaking speed |
| `/speak voice speed set 1.15` | Make 1.15 your default speed (0.5 to 2.0, 1.0 = normal) |
| `/speak --voice bm_george` | Use another voice for this reading only (`--speed 1.3` likewise for speed) |
| `/speak --cpu` / `--gpu` | Run the voice model on the CPU / GPU for this reading |
| `/speak output get` (or `/speak output`) | Show where audio plays by default, and where it would play right now |
| `/speak output set local` | Default output: `auto` (SSH client while the tunnel is up, else this machine; the default), `local` (always this machine) or `remote` (always the SSH client, never this machine). `/speak output list` shows them |
| `/speak --local` / `--remote` | Play on this machine / on your SSH client for this reading only (see [Over SSH](#over-ssh)) |

It returns immediately and talks in the background; starting a new reading stops the previous one.
Code blocks, links and markdown symbols are skipped.

Use `/speak`, not `!speak`: the `!` prefix works too, but then the output goes into the agent's
context and the agent replies to it.

**In a plain terminal** the same commands work as `speak`, `speak list`, `speak 3`, `speak stop`.
There is no "current conversation" there, so `speak` reads the latest reply of any agent in the
current folder, and `speak list` shows the latest replies of **all** agents with each agent's folder
as a column. `speak doctor` checks the setup.

## Install

Requirements: Linux with PipeWire or PulseAudio, Claude Code, and [uv](https://docs.astral.sh/uv/)
(Kokoro needs Python 3.10–3.12; uv provides it without touching your system Python).

```bash
# 1. System packages
sudo apt install espeak-ng pulseaudio-utils        # Ubuntu / Debian
sudo pacman -S --needed espeak-ng libpulse         # Arch

# 2. uv, if you don't have it
curl -LsSf https://astral.sh/uv/install.sh | sh

# 3. This repo
git clone https://github.com/elsoon/local-claude-tts.git
cd local-claude-tts
bash install.sh          # CPU-only PyTorch, ~0.8 GB. Works on any machine
bash install.sh --gpu    # or: PyTorch with CUDA, ~5.7 GB, for an NVIDIA GPU
```

`install.sh`:
- creates a Python 3.12 environment in `~/.local/share/cc-tts/venv` with Kokoro and the chosen
  PyTorch build (re-running keeps it; `--reinstall` rebuilds it, `--gpu` / no flag switches build)
- installs the `speak` command into `~/.local/bin`
- downloads the voice model and six voices once (~0.3 GB, in `~/.cache/huggingface`)
- installs the `/speak` command as a Claude Code plugin, read directly from the cloned folder

Then restart your Claude Code sessions (`claude --continue` or `claude --resume` keeps the
conversation) and check with `speak doctor` in a terminal.

The `/speak` plugin needs the `speak` command from `install.sh`. To (re)install just the plugin
from GitHub instead of from your clone, at the Claude Code prompt:

```
/plugin install speak --marketplace elsoon/local-claude-tts
```

## Configuration

Change the settings from inside Claude Code. They are saved in `~/.config/cc-tts/config.json` and
apply to every session right away, no restart needed:

| Setting | Show | Change | Options | Default |
|---|---|---|---|---|
| Voice | `/speak voice get` | `/speak voice set bm_george` | `/speak voice list` | `af_heart` |
| Speed | `/speak voice speed get` | `/speak voice speed set 1.2` | 0.5 to 2.0 (1.0 = normal) | `1.0` |
| Output | `/speak output get` | `/speak output set local` | `auto`, `local`, `remote` (`/speak output list`) | `auto` |

To change something for **one reading only**, add a flag: `--voice NAME`, `--speed X`,
`--local` / `--remote`, `--cpu` / `--gpu`. For example `/speak --voice am_michael --speed 1.3`.
Try a voice before choosing it: `/speak --voice bm_george`.

What wins when several are set: a flag on the command, then the saved setting, then the
environment variable below, then the built-in default.

### Environment variables

Mostly for scripts or a shell setup; the saved settings above are usually easier. Put them in
`~/.bashrc` (or wherever your shell environment comes from) and restart Claude Code.

| Variable | Default | Meaning |
|---|---|---|
| `CC_TTS_DEVICE` | `auto` | Where the voice model runs: `auto` (GPU if the install has CUDA, else CPU), `cpu` or `cuda`. No `/speak` command for this; use `--cpu` / `--gpu` per reading |
| `CC_TTS_TUNNEL_PORT` | `24713` | Port of the SSH audio tunnel (must match `RemoteForward` in your SSH config) |
| `CC_TTS_VOICE` | `af_heart` | Voice, if none is saved with `/speak voice set` |
| `CC_TTS_SPEED` | `1.0` | Speed, if none is saved with `/speak voice speed set` |
| `CC_TTS_OUTPUT` | `auto` | Output, if none is saved with `/speak output set` |

## Performance

Every `speak` starts a fresh process that loads PyTorch and the model, speaks, and exits. Nothing
stays loaded between readings, so GPU memory (about 1 GB while reading) is freed right away.

Measured with an RTX 3070 / 16-thread CPU, for a reply with 48 s of speech:

| | First audio after | All audio generated after | CPU work (avg cores busy) |
|---|---|---|---|
| GPU | 4.9 s | 6.3 s | 9.5 CPU-seconds (~1.5 cores, mostly startup) |
| CPU | 4.7 s | 16.4 s | 95 CPU-seconds (~5.5 cores) |

About 4.3 s of that is loading PyTorch and the model, the same for both, which is why both start
talking equally fast. Text is split at sentence ends, so the first sentence plays while the rest is
generated.

**CPU or GPU?** The difference is what happens after the first sentence: the GPU generates speech
~50× faster than it's spoken, the CPU ~4× (on this 16-thread CPU). With an NVIDIA card, `--gpu` is
the better choice: readings cost your CPU almost nothing (nice while builds or tests run), and there's
no risk of pauses between sentences, which can happen in CPU mode on a processor with far fewer
cores that can't keep ahead of the voice. On a strong CPU with cores to spare, the CPU install sounds
the same and saves ~5 GB.

## Over SSH

> Tested with an Ubuntu 26.04 server and an Arch Linux client (PipeWire 1.6).

When Claude Code runs on a remote Linux machine and you're connected over SSH from another Linux
machine, the audio can play on the machine you're sitting at. It travels through your existing,
encrypted SSH connection: no extra server, nothing exposed to the network.

On the machine you're **sitting at** (the SSH client):

1. Install `pactl`: `sudo apt install pulseaudio-utils` (Ubuntu/Debian) or
   `sudo pacman -S --needed libpulse pipewire-pulse` (Arch, works with PipeWire).
2. Add to `~/.ssh/config`:
   ```
   Host myserver
       HostName <server-address>
       User <your-user>
       RemoteForward 24713 127.0.0.1:4713
       PermitLocalCommand yes
       LocalCommand pactl list short modules | grep -q native-protocol-tcp || pactl load-module module-native-protocol-tcp listen=127.0.0.1 port=4713 auth-anonymous=1 >/dev/null
   ```
   On each `ssh myserver`, this opens an audio socket on your machine that only accepts
   connections from that machine itself (127.0.0.1), and SSH forwards it to port 24713 on the server.
3. Connect, then on the server: `speak doctor` should show "SSH-client audio" as OK, and
   `echo test | speak -` should play on your machine.

`speak` uses the tunnel automatically whenever it's up. Things to know:
- **Left connected from elsewhere?** If an SSH session from another computer is still open, the
  tunnel is up and audio goes *there*. Close that session, or run `/speak output set local`
  (and `/speak output set auto` when you leave), or use `--local` for a single reading. Every `speak` prints where the audio goes
  (`-> this PC's speakers` or `-> your SSH client`).
- **"remote port forwarding failed"** on a second SSH connection is harmless: the first connection
  already holds the tunnel.
- **`--remote`** never falls back to the server's speakers, useful in a shared office.
- **`speak doctor` says the tunnel isn't reachable although you're connected?** `LocalCommand`
  hides errors. A common cause is connecting right after logging in, before the audio service on
  your machine has started. Run the `pactl load-module …` command from the config above by hand on
  your machine (it prints a number when it works); the open SSH connection already holds the
  tunnel. To avoid it for good on a PipeWire client, have PipeWire open the socket at every login
  instead: create `~/.config/pipewire/pipewire-pulse.conf.d/50-tcp.conf` with
  ```
  pulse.cmd = [
    { cmd = "load-module" args = "module-native-protocol-tcp listen=127.0.0.1 port=4713 auth-anonymous=1" flags = [ "nofail" ] }
  ]
  ```
  and run `systemctl --user restart pipewire-pulse`. The `LocalCommand` line then finds the module
  already loaded and does nothing.

Fallback without the tunnel (also for macOS/Windows clients; needs `ffplay` from ffmpeg on the client):

```bash
ssh myserver 'speak list'
ssh myserver 'speak 2 --stdout' | ffplay -f f32le -ar 24000 -ac 1 -nodisp -autoexit -loglevel quiet -
```

## How it works

- **No copies, no hooks.** Claude Code already keeps a transcript of every session in
  `~/.claude/projects/<folder>/<session-id>.jsonl`, with every entry marked as user or agent. `speak`
  reads replies straight from there. A turn starts at each real user message (tool results don't
  count); its reply is the agent's last text before the next one. Compaction keeps earlier messages
  in the same file, so they stay readable.
- **`--full`** also reads the agent's other messages in the turn and the "· summary" progress
  updates, which are stored as thinking blocks marked `thinkingDisplay: "updates"`. Other thinking
  (raw reasoning) is never read.
- **The `/speak` command** is a small Claude Code plugin (`claude-mod/`) that runs
  `speak … --session <this session's id>` and shows the result only to you (`isTextDisplayOnly`),
  so no agent turn starts.
- **If an update breaks it:** if `/speak` suddenly finds no replies, the transcript format changed;
  the parser is `read_replies()` in `speak`. If `/speak` itself disappears, check
  `claude plugin validate claude-mod` and start Claude Code with `--debug`.

## Troubleshooting

- **`/speak` isn't suggested when you type `/spe`:** restart the session, or type `/reload-plugins`.
  `claude plugin list` should show `speak@local-claude-tts` as enabled.
- **It runs but nothing plays:** run `speak doctor` and look at `~/.cache/cc-tts/speak.log`.
- **"No reply from this agent yet":** the agent hasn't written a reply in this conversation yet.
  `/speak list` shows what there is.

## Uninstall

```bash
claude plugin uninstall speak@local-claude-tts
claude plugin marketplace remove local-claude-tts
rm -rf ~/.local/share/cc-tts ~/.cache/cc-tts ~/.local/bin/speak
# optional: the downloaded voice model
rm -rf ~/.cache/huggingface/hub/models--hexgrad--Kokoro-82M
```

## License

MIT, see [LICENSE](LICENSE). Kokoro-82M is Apache-2.0.
