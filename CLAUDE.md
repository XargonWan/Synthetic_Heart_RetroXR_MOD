# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

`xargon.synth_rift` is a **RetroXR mod** written in GDScript (Godot 4.8). It adds one object, the *Synthetic Heart Rift Summoner*: switch it on and Synthetic Heart ("Synth", "SyntH") steps into the room as a body, driven over a WebSocket by a Synthetic Heart server. The mod is a **client only**; it never hosts a server. The server half lives in the separate `~/gits/Synthetic_Heart` repo (`official/retroxr` in the official plugins repository, `extensions/retroxr/`).

This repo is not a Godot project on its own. It is the folder `RetroXR/mods/xargon.synth_rift/` of a RetroXR checkout (RetroXR's `.gitignore` excludes it, so it has its own git repo). Every `res://mods/xargon.synth_rift/...` path assumes that location. The usual checkout is `~/gits/RetroXR-xargon/RetroXR`, and `RetroXR/mods/xargon.synth_rift` is where this code runs from.

`README.txt` has the per-script one-line index. It also lists what is built and what is not (picking up objects, screens and touch are not built).

## Commands

All commands run from outside this folder against the RetroXR project. Godot is `~/Godot/Godot_v4.8-retroxr_linux.x86_64`; the examples write it as `godot`. `<mod>` stands for `res://mods/xargon.synth_rift`.

```sh
# Pure unit suites: no room, headset or server needed
godot --headless --path RetroXR --script <mod>/tests/protocol_tests.gd     # also audio_tests, sound_tests, voice_tests, world_view_tests
# Suites that need a Karada skin folder (they FAIL, not skip, without it)
SKIN=$HOME/gits/Synthetic_Heart/skins/Rei godot --headless --path RetroXR --script <mod>/tests/puppet_tests.gd
SKINS=$HOME/gits/Synthetic_Heart/skins godot --headless --path RetroXR --script <mod>/tests/budget_tests.gd
# Scene probes (a .tscn run by path)
godot --headless --path RetroXR <mod>/tests/nav_probe.tscn                 # also routine_probe, button_ray_probe
python3 -I tests/release_version_test.py    # the version computed from commits
# Offline test of the mod.io publisher (fake API; nothing reaches mod.io), and a dry run of the real script
python3 -I tests/publish_modio_test.py
python3 tools/publish_modio.py --zip dist/xargon.synth_rift-<version>.zip --version <version> --repo OWNER/NAME --dry-run
# End-to-end against a REAL Synth rift socket (starts the server side itself)
python tests/rift_harness.py              # PROBE=summoner runs the Summoner object; WRONGPW=1 tests a refused token; HOST=1 for flatpak
python tests/fetch_probe.py               # AssetFetcher against a deliberately slow HTTP server
# Write the synthesised teleport sounds as wav
godot --headless --path RetroXR --script <mod>/tests/sound_tests.gd -- --write=DIR
```

- To run a single suite, run its `--script` file. Each suite is a `SceneTree` script, and the cases are the `_xxx()` functions called from `_init()`. There is no per-case filter.
- A suite prints `[rift-tests] N cases, M failed` and exits non-zero on any failure **or when it ran zero cases**. A script that fails to compile must not count as a pass. Keep that rule in new suites.
- Python harnesses read `SYNTH_REPO` (default `~/gits/Synthetic_Heart`), `GODOT` and `RETROXR_PROJECT` from the environment.
- Tests named `*_tests.gd` assert. Tests named `*_probe.*` print `[probe]` lines for a human to read. Probes with `OUT=dir` and a window (no `--headless`) write screenshots.
- `tests/loop_scan.gd -- <clip.fbx>` is a measuring tool, not a test. It is how an animation descriptor's `loop` window is chosen.
- There is no linter or build step.

## Architecture

**Entry and registration.** `mod.json` points at `mod_main.gd`, which `extends RetroMod` and registers two object types with `api.register_object`: the tube, `xargon.synth_rift:rift_summoner`, and the lite pad, `xargon.synth_rift:rift_pad`. The type strings are written into save slots, so they are permanent. Never rename them.

**The id was `xenu.synth_rift` until 2026-12-08.** Renaming an id orphans three things a player owns, so `scripts/legacy_ids.gd` (called first thing in `register`) moves them once: `user://mods/<id>/` (renamed whole, never copied: the cache is large), the `"<id>:..."` and `res://mods/<id>/` strings inside `user://scenes/**.json` (slots, `prefs.json`) and the room folders named by id. A marker (`.legacy_ids_done`) in the new folder says it ran. `user://mods.json` (what is switched on) is the game's and is NOT touched: the player switches the renamed mod on. `tests/legacy_ids_tests.gd`. Do not write the old id anywhere else.

**The lite pad** (`scenes/rift_pad.tscn`: the tube's script with `lite = true`) is the SAME machine with a different body, not a second code path. `summoner_pad.gd` builds the same contract as `summoner_model.gd` (lamp, beam, button, screen) plus `pad_mat`, the glass shader; what the pad has no use for is there and draws nothing (a beam with no mesh). The glass is lit by `_pad_tick` from the phase alone: dark idle, climbing while CHARGING, whole while ARRIVING and LEAVING, a flash from `_flash()`, then it FADES (0.9 /s) once OPEN. Synth is told what it is through `SummonerView.summoned_text(..., lite)` and `in_transit_words`: a teleporter, a flat pad, never a capsule (and the `summoned` event carries `device`). The button is the tube's SCREEN (12 x 7 cm, same glass, same words), on a low block on the ring's rim at the front (+Z), its face looking out and up 40 degrees; the disc itself is only glass (`Glass/Dome`) and takes no touch (a `require_trigger` disc was the first version: touch mode fires on the button's ORIGIN, one point of a 58 cm disc). The cyan-only logo lies on the middle of the glass (`Glass/Logo`, additive, read from the pack at run time like the tube's flank logos). Everything stays a DIRECT child of the host except the glass, which sits under a plain `Glass` node so PickableHighlight outlines the ring and not it. `PROBE_SCENE=res://mods/xargon.synth_rift/scenes/rift_pad.tscn` runs `summoner_probe` against the pad (its chest-height / pod-front / Tab-ray / Karada checks are the tube's and fail on a pad; the summon, ARRIVING, ONLINE and chat ones pass). `tests/pad_tests.tscn` (a scene run), `tests/pad_render_probe` (windowed). `mod.json` declares `api_version: 1`.

**Wire flow.** `RiftSummoner` (the pickable and its charge/arrive/leave state machine) owns one `RiftLink` per summon.

- `rift_protocol.gd` is pure: frames, the verb lists, and `socket_url()`, which normalises any spelling of the server address. It is the one file both sides of the protocol must agree on, and `extensions/retroxr/guide.md` of the official plugins repository documents it from the server's side.
- `rift_link.gd` is the WebSocket client, with states CLOSED → CONNECTING → HELLO → OPEN. It never reconnects by itself. The Summoner being on *is* the rift being open.
- `rift_dispatch.gd` carries one verb from socket to body and back. A verb not in `RiftProtocol` never reaches the body, and the server gets `unknown_verb`.
- `synth_body.gd` is the body (a `CharacterBody3D`). `act(verb, payload)` is a coroutine returning `{ok, detail, data}`. It is the single place where verbs become behaviour.

**Verb rule (easy to get wrong).** `IMPLEMENTED_VERBS` in `rift_protocol.gd` is what the `hello` frame offers Synth. Add a verb there only when `SynthBody.act` really does it. A verb that is offered but not implemented wastes a model turn on an error. Verbs in `CORE_VERBS`/`WORLD_VERBS` but not implemented are accepted and answered with a failure. The body never plays, and nothing here writes input to a console.

**The body.** Several layers sit on top of `synth_body.gd`:

- Download and cache: `asset_fetcher.gd` pulls the Karada skin (`model.vrm` plus Mixamo animation clips) from the same host as the socket. Files are cached under `user://mods/xargon.synth_rift/cache/` by sha256 from the server's manifest. A download is abandoned on *stall*, not on total time. `vrm_budget.gd` brings the VRM inside a per-tier cost budget (textures, morph targets, triangles). `body_cache.gd` saves the finished body as a `.scn` keyed by `<sha256>_<tier>_v<BUDGET_VERSION>`. **Bump `BUDGET_VERSION` when the budget logic changes**, or old bodies keep being served.
- Animation: `karada_puppet.gd` retargets Mixamo clips onto the VRM by hand (Mixamo faces +Z, VRoid faces -Z). It handles gaze, clip crossfade, loop windows and an upper-body `mask` layer. `vrm_face.gd` handles blink, emotion layers and a mouth driven by loudness. Until the skin arrives the body is a capsule.
- Perception: `world_view.gd` names things for a person (`unknown item`, never empty) and decides what is in view (180°, not hidden). `summoner_view.gd` gives bearing, distance and side. Synth finds things by *seeing* them (`SynthBody.sight`), never by looking them up.
- Movement: `synth_nav.gd` is a lazy A* on a floor grid. It asks the physics world about a cell only when the search reaches it, because rooms have no navmesh and change as the player moves things. `blocked_fn` can be swapped, which is how `nav_probe` tests it.
- Autonomy: `synth_routines.gd` runs search/explore/watch/fetch on the body's own. Synth is told the result *afterwards* as an event, not asked in between. A new routine, `stop` or `move` replaces the running one.

**Player-side UI and I/O.** `rift_options_panel.gd`/`rift_options_2d.gd` is the pod's own menu, and `rift_settings.gd` is the file behind it (`user://mods/xargon.synth_rift/settings.json`; server address and password live there). `chat_panel.gd`/`chat_2d.gd` is the chat page, with `chat_store.gd` as its log. The panel/2d pairs exist as a 3D panel and a desktop version of the same page, each with its own scene under `scenes/`. `voice_recorder.gd` joins RetroXR's `Microphone` service only while the chat mic is on. It sends a WAV (`audio` frame) and receives `transcript`. `audio_bytes.gd` and `summoner_sounds.gd` (sounds are synthesised in code, with no audio assets) are the audio helpers. The pod's mesh is built in code in `summoner_model.gd`.

## Conventions worth knowing

- Scripts use `preload("res://mods/xargon.synth_rift/scripts/...")` with absolute `res://` paths. Pure logic is kept in static, node-free classes (protocol, dispatch, view, nav, budget) so the headless suites can drive exactly what the room runs.
- The `.uid` files next to scripts are Godot-generated. Commit them together with new scripts.
- Comments are long `##` doc blocks that explain *why* (often the failure that prompted the design). Keep that style, and update the header when behaviour changes.
- Do not bump `version` in `mod.json` for releases: the release workflow computes it from the commits (feat → minor, fix/perf → patch, breaking → major). Keep the README's "Built / Not built" lines current.

- **Two routes to the server (2026-12-08).** `Protocol.socket_urls(server, token, legacy_first)` gives `[extension route, older plugin route]`
  (`/x/official/retroxr/ws/rift`, `/api/vessel/retroxr/ws`); `RiftLink.open_rift(url, hello, fallback_url, legacy)` asks the second when the first closes
  BEFORE the socket opens (the Core answers a socket to an extension it does not serve with a 403 at the handshake, which the client sees as `refused`). The one that
  welcomed is kept in `RiftLink.prefer_legacy` and tried first from then on; a restart asks the new one again, so an upgraded server is found. The frames are
  identical. Never type the route list as `Array[String]` across a function return (a runtime error that aborted `_begin_summon` silently).
  `OLD_ROUTE_ONLY=1` in `rift_harness.py` plays a server on the older plugin (the extension route closed at the handshake): the log must say `over the older route`.
