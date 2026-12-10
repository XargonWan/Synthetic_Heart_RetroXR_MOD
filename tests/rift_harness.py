"""Run: python rift_harness.py   (SYNTH_REPO, PLUGINS_REPO, GODOT, RETROXR_PROJECT override the paths).
Drive the REAL rift socket against the RetroXR mod's probe (Godot, headless).

Server side = the RetroXR extension (``extensions/retroxr`` of the official plugins repository: its Door and its
connector, unchanged) behind a real WebSocket route; only the Core's API the extension calls (the Vessel's enter and
leave, her body, voice, Karada, Goals) is played by this file. Verbs go through connector.act().
"""
import asyncio, importlib, os, sys, types

SYNTH = os.environ.get("SYNTH_REPO", os.path.expanduser("~/gits/Synthetic_Heart"))
PLUGINS = os.environ.get("PLUGINS_REPO", os.path.expanduser("~/gits/synthetic-heart-official-plugins"))
sys.path.insert(0, SYNTH); os.chdir(SYNTH)
sys.path.insert(0, os.path.join(PLUGINS, "extensions", "retroxr"))

import uvicorn
from fastapi import FastAPI, WebSocket, WebSocketDisconnect
from core import webui_auth
from plugins.rift_vessel.embodiment_assets import describe_assets

ext_main = importlib.import_module("ext_main")
connector_mod = importlib.import_module("connector")

# WRONGPW=1: the server wants a token the probe does not type, so the rift must be refused.
webui_auth.configured_token = (lambda: "the-real-token") if os.environ.get("WRONGPW") else (lambda: None)
PORT = 8765
# HOST=1 runs Godot on the host through flatpak-spawn (needed from a flatpak session).
# PROBE=summoner runs the Summoner OBJECT (needs the autoloads); default is the headless link+body.
# PROBE=follow runs follow_e2e_probe.tscn: a room change with "follow me", the next room's pod opening the rift by itself.
PROBE_ARGS = (["res://mods/xargon.synth_rift/tests/summoner_probe.tscn"] if os.environ.get("PROBE") == "summoner"
              else ["res://mods/xargon.synth_rift/tests/follow_e2e_probe.tscn"] if os.environ.get("PROBE") == "follow"
              else ["res://mods/xargon.synth_rift/tests/carry_e2e_probe.tscn"] if os.environ.get("PROBE") == "carry"
              else ["--script", "res://mods/xargon.synth_rift/tests/e2e_probe.gd"])
GODOT = os.environ.get("GODOT", os.path.expanduser("~/Godot/Godot_v4.8-retroxr_linux.x86_64"))
PROJECT = os.environ.get("RETROXR_PROJECT", os.path.expanduser("~/gits/RetroXR-xargon/RetroXR"))


EVENTS = []
GAZE_FLAG = ""   # the file the probe writes once its gaze test is over


class FakeAuris:
    """Their ears, without an engine: reads the WAV the mod sent (a real file) and says what it was."""
    heard = []


class Ctx:
    """The Core's API as the extension sees it (``ctx``), played by this harness."""

    def __init__(self):
        self.sockets = {}
        self.connector = None
        outer = self

        class Log:
            def _w(self, level, m):
                if level != "debug":
                    print(f"[ext:{level}] {m}")
            def debug(self, m): self._w("debug", m)
            def info(self, m): self._w("info", m)
            def warning(self, m): self._w("warning", m)
            def error(self, m): self._w("error", m)

        class Web:
            async def ws_send(self, conn_id, frame):
                ws = outer.sockets.get(conn_id)
                if ws is None:
                    return False
                try:
                    await ws.send_text(frame)
                    return True
                except Exception:
                    return False

            async def ws_close(self, conn_id, code=1000):
                ws = outer.sockets.get(conn_id)
                if ws is not None:
                    try:
                        await ws.close(code=code)
                    except Exception:
                        pass

        class Vessels:
            async def enter(self, name):
                def emit_event(event):
                    e = types.SimpleNamespace(**event)
                    EVENTS.append(e)
                    print("[synth] event:", e.event_type, "|", e.summary)
                async def emit(event):
                    emit_event(event)
                    return True
                ok = await outer.connector.connect({}, emit)
                return {"ok": ok, "detail": outer.connector.last_error, "session_id": "harness-1"}

            async def leave(self, name):
                await outer.connector.disconnect()
                return {"ok": True}

            async def busy(self, name, seconds, verb): return None
            async def forget_chat(self, name): return True
            async def describe_body(self, name, wanted=None):
                return await describe_assets(wanted)

        class Voice:
            async def synthesize(self, text, engine=""): return None
            async def play(self, path, text="", engine=""): return True
            async def transcribe(self, path, mime=""):
                import wave
                with wave.open(str(path), "rb") as w:
                    FakeAuris.heard.append((w.getframerate(), w.getnchannels(), w.getnframes()))
                return {"text": "bring me the game boy", "language": "en"}

        class Karada:
            async def subscribe(self): return {"animation": {"state": "idle"}, "presence": None}
            async def unsubscribe(self): return True
            async def set_presence(self, state): return state

        class Goals:
            async def add(self, name, description, **kw): return {"status": "ok", "goal": {"description": description}}
            async def note(self, name, note, **kw): return {"status": "ok"}
            async def complete(self, name, **kw): return {"status": "ok"}
            async def abandon(self, name, **kw): return {"status": "ok"}
            async def active(self, name, world=None): return None

        self.log, self.web, self.vessels = Log(), Web(), Vessels()
        self.voice, self.karada, self.goals = Voice(), Karada(), Goals()

    def inbox_path(self, name="file"):
        import tempfile
        return __import__("pathlib").Path(tempfile.mkdtemp(prefix="rift_inbox_")) / name


CTX = Ctx()
CONN = connector_mod.RetroXRConnector(CTX)
CTX.connector = CONN
DOOR = ext_main.Door(CTX, CONN)
app = FastAPI()


async def rift_socket(ws: WebSocket):
    # The Core gates every extension socket behind the WebUI token, as it did the old route.
    if not webui_auth.websocket_authorized(ws):
        await ws.close(code=4401, reason="Invalid or missing API token")
        return
    await ws.accept()
    conn_id = f"h{id(ws)}"
    CTX.sockets[conn_id] = ws
    DOOR.on_open(conn_id, "rift", {})
    try:
        while True:
            DOOR.on_message(conn_id, await ws.receive_text())
    except WebSocketDisconnect:
        pass
    finally:
        DOOR.on_closed(conn_id)
        await asyncio.sleep(0.05)
        CTX.sockets.pop(conn_id, None)


# What the mod downloads their body from: the real Karada skin files and their hash manifest,
# served the way Synth does (/skins static, /api/karada/assets/manifest).
from pathlib import Path
from fastapi.staticfiles import StaticFiles
from core.karada_api import _build_asset_manifest
SKINS = Path(SYNTH) / "skins"
app.mount("/skins", StaticFiles(directory=str(SKINS)), name="skins")


# Their voice: a real WAV (a second of a rising tone) under /media, the way Vox's clips are served.
import math, struct, tempfile, wave
MEDIA = Path(tempfile.mkdtemp(prefix="rift_media_"))
with wave.open(str(MEDIA / "hello.wav"), "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(22050)
    w.writeframes(b"".join(struct.pack("<h", int(9000 * math.sin(2 * math.pi * (300 + 400 * i / 22050) * i / 22050)))
                           for i in range(22050)))
app.mount("/media", StaticFiles(directory=str(MEDIA)), name="media")


# OLD_ROUTE_ONLY=1: a server on the older Rift Vessel plugin. It has no extension route, and the Core answers a socket to
# an extension it does not serve by closing it before the handshake (the client sees a 403): the mod must fall back.
if os.environ.get("OLD_ROUTE_ONLY"):
    @app.websocket("/x/official/retroxr/ws/rift")
    async def _no_extension(ws: WebSocket):
        await ws.close(code=1008)
    app.websocket("/api/vessel/retroxr/ws")(rift_socket)
else:
    app.websocket("/x/official/retroxr/ws/rift")(rift_socket)


@app.get("/api/karada/assets/manifest")
async def _manifest():
    return _build_asset_manifest(SKINS)


def show(label, res):
    print(f"[synth] {label}: ok={res.ok} detail={res.detail!r} data={res.data}")


async def drive():
    try:
        await _drive()
    except Exception:
        import traceback; print("[synth] DRIVE CRASHED"); traceback.print_exc()


async def _drive():
    conn = CONN
    for _ in range(900):
        if conn.is_connected:
            break
        await asyncio.sleep(0.1)
    else:
        print("[synth] NEVER CONNECTED"); return
    print("[synth] rift open; hello =", conn._hello)
    if os.environ.get("PROBE") == "carry":
        # The room change is played in the probe; here: what Synth is told when they are carried into the next room.
        for _ in range(900):
            if any(e.event_type == "room_changed" for e in EVENTS):
                break
            await asyncio.sleep(0.1)
        for e in EVENTS:
            if e.event_type == "room_changed":
                print(f"[synth] event room_changed: {e.summary[:200]!r} data={ {k: (e.data or {}).get(k) for k in ('from_room', 'room', 'follow_me')} }")
        return
    if os.environ.get("PROBE") == "follow":
        for _ in range(300):
            if any(e.event_type == "summoned" for e in EVENTS):
                break
            await asyncio.sleep(0.1)
        for e in EVENTS:
            if e.event_type == "summoned":
                d = e.data or {}
                print(f"[synth] CHECK {'ok  ' if d.get('followed') and d.get('follow_me') else 'FAIL'} follow: summoned says they followed ({e.summary[:140]!r}, data={ {k: d.get(k) for k in ('followed', 'resumed', 'follow_me')} })")
        return
    if os.environ.get("PROBE") != "summoner":
        # The player speaks to them: the clip the probe sends must come out as a chat line.
        chat = await wait_event("chat", timeout=10.0)
        ok = (chat is not None and chat.summary == "player: bring me the game boy" and chat.actor == "player"
              and (chat.data or {}).get("via") == "voice" and FakeAuris.heard == [(16000, 1, 16000)])
        print(f"[synth] CHECK {'ok  ' if ok else 'FAIL'} voice: a spoken clip became a chat line "
              f"({chat.summary if chat else None!r}, wav={FakeAuris.heard})")
    if os.environ.get("PROBE") == "summoner":
        # The Summoner brings them out of the capsule before anything else happens.
        for _ in range(300):
            if any(e.event_type == "summoned" for e in EVENTS):
                break
            await asyncio.sleep(0.1)
        else:
            print("[synth] CHECK FAIL: no 'summoned' event arrived"); return
        ev = next(e for e in EVENTS if e.event_type == "summoned")
        seen = (ev.data or {}).get("seen", [])
        checks = {
            "high salience": ev.salience == 1.0,
            "says they were summoned": "summoned" in ev.summary,
            "SEES the player (not 'cannot see')": "The player is " in ev.summary and "cannot see" not in ev.summary,
            "lists the crate in front": "Crate" in ev.summary,
            "player is in the data": any(e.get("type") == "player" for e in seen),
            "bearings are numbers": all(isinstance(e.get("bearing"), (int, float)) for e in seen),
        }
        for what, ok in checks.items():
            print(f"[synth] CHECK {'ok  ' if ok else 'FAIL'} summoned: {what}")
        # The first prompt arrived while they are still in the capsule: a `say` is HELD (answered at once, said when they
        # are out) and anything else is refused until then. Control: the same `look` works once they are out (below).
        said = await conn.act("say", {"text": "Ciao, eccomi."})
        print(f"[synth] CHECK {'ok  ' if said.ok and 'held' in (said.detail or '') else 'FAIL'} in the capsule: a say is held ({said.detail!r})")
        looked = await conn.act("look", {"target": "player"})
        print(f"[synth] CHECK {'ok  ' if (not looked.ok) and 'not_out_yet' in (looked.detail or '') else 'FAIL'} in the capsule: a look is refused ({looked.detail!r})")
        # The first prompt goes at the welcome now: wait for them to be OUT of the capsule (the mod's `out` frame ends the
        # presence) before the states are driven, or a think/write is sent to a body that is still a ghost in the pod.
        from core.animation_handler import get_karada_state_server
        for _ in range(400):
            if get_karada_state_server().get_presence() != "summon":
                break
            await asyncio.sleep(0.1)
        else:
            print("[synth] CHECK FAIL: they never stepped out of the capsule (presence still 'summon')")
        # They are greeting the player: Karada's states wait until they are done (that is the point), so let them finish.
        await asyncio.sleep(7.0)
        # Karada: their avatar thinks, then speaks (a real clip from /media), then is idle again.
        await conn.send_frame({"type": "karada", "kind": "animation", "payload": {"type": "avatar_animation", "state": "think"}})
        await asyncio.sleep(2.0)
        await conn.send_frame({"type": "karada", "kind": "audio", "payload": {
            "type": "tts-play", "url": "/media/hello.wav", "audio_duration_s": 1.0, "text": "Ciao dal server"}})
        await asyncio.sleep(2.5)
        await conn.send_frame({"type": "karada", "kind": "animation", "payload": {"type": "avatar_animation", "state": "idle"}})
        # The postures and activities their skin has clips for: their hands play a game (a layer over their legs), they
        # crouches and stands up (the clip that ends the state plays in between), they sit.
        for state, wait in (("gaming", 2.0), ("crouch", 2.0), ("idle", 4.5), ("sit", 2.0), ("idle", 1.0)):
            await conn.send_frame({"type": "karada", "kind": "animation", "payload": {"type": "avatar_animation", "state": state}})
            await asyncio.sleep(wait)
        # Their face (an emotion, by the logical name the persona maps), then a change of skin (the same one,
        # which is enough to see their body replaced).
        await conn.send_frame({"type": "karada", "kind": "face", "payload": {"type": "avatar_face", "values": {"mouth_smile": 0.7}}})
        await asyncio.sleep(1.0)
        await conn.send_frame({"type": "karada", "kind": "model", "payload": {"type": "avatar_model", "name": "Rei", "url": "/skins/Rei/model.vrm"}})
        await asyncio.sleep(4.0)
        # The probe types a line to them through the chat page: it must arrive as a player's chat.
        for _ in range(100):
            if any(e.event_type == "chat" for e in EVENTS):
                break
            await asyncio.sleep(0.1)
        chats = [e for e in EVENTS if e.event_type == "chat"]
        ok = bool(chats) and chats[0].actor == "player" and chats[0].summary == "player: ciao Rei, mi senti?" \
            and chats[0].salience == 1.0 and (chats[0].data or {}).get("addressed") is True
        print(f"[synth] CHECK {'ok  ' if ok else 'FAIL'} chat: a player's line, addressed to them ({chats[0].summary if chats else 'none'!r})")
        if os.environ.get("PROBE_EXPECT") == "dismiss":
            return  # the probe sends them back itself
    await asyncio.sleep(1.2)
    show("status", await conn.act("status", {}))
    show("say", await conn.act("say", {"text": "Ciao, sono entrata nella stanza."}))
    show("move to (2,0,2)", await conn.act("move", {"x": 2, "y": 0, "z": 2}))
    show("move through the wall", await conn.act("move", {"x": 0, "y": 0, "z": -6}))
    show("move 50 m away", await conn.act("move", {"x": 50, "y": 0, "z": 0}))
    show("look at (5,0,0)", await conn.act("look", {"x": 5, "y": 0, "z": 0}))
    # What they are offered is what the mod said it can do, and nothing else.
    declared = conn.declared_verbs()
    want = {"say", "move", "look", "status", "follow", "unfollow", "look_at", "inspect", "emote",
            "search", "watch", "pick_up", "put_down", "hand_over", "bring", "stop", "operate", "combine"}
    print(f"[synth] CHECK {'ok  ' if declared == want else 'FAIL'} verbs: the mod declared {sorted(declared)}")
    # Hers on top of what the body can do: her aims and her walks (the core's). Never the two verbs the core uses to build a walk.
    offered = set(conn.get_world_actions()) | set(conn.core_verbs)
    mine = {"set_goal", "update_goal", "explore"}
    print(f"[synth] CHECK {'ok  ' if offered == want | mine and 'observe' not in offered and 'attack' not in offered and not ({'survey', 'look_around'} & offered) else 'FAIL'} verbs: offered to them {sorted(offered)}")
    print(f"[synth] CHECK {'ok  ' if conn.mod_supports('survey') and conn.mod_supports('look_around') else 'FAIL'} verbs: the mod declares the two the core builds a walk with")
    # Curiosity: they can look at things, go to them by name, and ask what they are.
    r = await conn.act("inspect", {"target": "no such thing"})
    print(f"[synth] CHECK {'ok  ' if not r.ok and 'nothing called' in (r.detail or '') else 'FAIL'} inspect: honest about what is not there ({r.detail!r})")
    r = await conn.act("look_at", {"target": "player"})
    print(f"[synth] CHECK {'ok  ' if r.ok else 'FAIL'} look_at: the player ({r.detail!r})")
    r = await conn.act("move", {"target": "Crate"})
    d = r.data.get("position") or {}
    near = ((d.get("x", 99) - 0.8) ** 2 + (d.get("z", 99) - 2.8) ** 2) ** 0.5
    print(f"[synth] CHECK {'ok  ' if r.ok and 0.4 < near < 1.4 else 'FAIL'} move: to a thing by its name, up to it and not into it ({near:.2f} m from it)")
    r1 = await conn.act("follow", {}); r2 = await conn.act("unfollow", {})
    print(f"[synth] CHECK {'ok  ' if r1.ok and r2.ok else 'FAIL'} follow / unfollow")
    show("press_button via connector", await conn.act("press_button", {}))
    # bypass the connector: a raw frame the MOD must refuse on its own
    fut = asyncio.get_running_loop().create_future()
    conn._pending[999] = fut
    await CTX.web.ws_send(conn.conn, __import__("json").dumps({"type": "action", "id": 999, "action": "press_button", "payload": {}}))
    show("press_button RAW to the mod", await asyncio.wait_for(fut, 5))
    show("state frame seen", types.SimpleNamespace(ok=bool(conn._state), detail="", data=conn._state))
    if os.environ.get("PROBE") == "summoner":
        for _ in range(80):
            if any(e.event_type == "sighting" and "Vase" in e.summary for e in EVENTS):
                break
            await asyncio.sleep(0.1)
        sights = [e for e in EVENTS if e.event_type == "sighting"]
        ok = any("Vase" in e.summary and "appeared" in e.summary for e in sights)
        print(f"[synth] CHECK {'ok  ' if ok else 'FAIL'} sighting: a thing put down in the room is told to them ({[e.summary for e in sights]!r})")
        await routines_through_the_socket(conn)
        await asyncio.sleep(12)   # the probe looks at how they behave when nobody is asking their anything
    await inspect_through_the_socket(conn)
    await explore_through_the_socket(conn)
    await CTX.vessels.leave("retroxr")


async def wait_event(kind, timeout=70.0):
    for _ in range(int(timeout * 10)):
        hit = [e for e in EVENTS if e.event_type == kind]
        if hit:
            return hit[-1]
        await asyncio.sleep(0.1)
    return None


async def routines_through_the_socket(conn):
    """I am the model here: I ask for what the model would, and read what comes back."""
    # The probe's gaze test has the body to itself first (a search turns them about).
    for _ in range(900):
        if not GAZE_FLAG or os.path.exists(GAZE_FLAG):
            break
        await asyncio.sleep(0.1)
    # They cannot name what they have not seen: the Game Boy is behind the pod.
    r = await conn.act("look_at", {"target": "Game Boy"})
    print(f"[synth] CHECK {'ok  ' if not r.ok else 'FAIL'} a thing they have not seen cannot be named ({r.detail!r})")
    r = await conn.act("search", {"target": "Game Boy"})
    print(f"[synth] CHECK {'ok  ' if r.ok and 'looking for' in (r.detail or '') else 'FAIL'} search: answered at once, not after the walk ({r.detail!r})")
    ev = await wait_event("search_done")
    ok = ev is not None and (ev.data or {}).get("found") is True and "Game Boy Color" in ev.summary
    print(f"[synth] CHECK {'ok  ' if ok else 'FAIL'} search: told afterwards that they found it: {ev.summary if ev else None!r}")
    # The TV: they go and watch it, and are told afterwards what they saw (a picture too, with a window to draw it).
    EVENTS.clear()
    r = await conn.act("watch", {"target": "TV", "seconds": 4})
    print(f"[synth] CHECK {'ok  ' if r.ok else 'FAIL'} watch: accepted ({r.detail!r})")
    ev = await wait_event("watch_done", 90)
    ok = ev is not None and "watched TV" in ev.summary and "switched on" in ev.summary
    print(f"[synth] CHECK {'ok  ' if ok else 'FAIL'} watch: told afterwards what they saw: {ev.summary if ev else None!r}")
    atts = (ev.data or {}).get("attachments") if ev else None
    windowed = bool(os.environ.get("WINDOWED"))
    print(f"[synth] CHECK {'ok  ' if (bool(atts) == windowed) else 'FAIL'} watch: the picture rode with it as an attachment (windowed={windowed}, got {len(atts or [])})")
    if atts:
        import base64
        raw = base64.b64decode(atts[0]["data"])
        out = os.environ.get("RIFT_PICTURE_COPY", "")
        if out:
            open(out, "wb").write(raw)
        print(f"[synth] picture: {atts[0]['mime_type']}, {len(raw) // 1024} KB")
    # A thing that is not there: they look, and say so (and what they did see).
    EVENTS.clear()
    r = await conn.act("search", {"target": "toaster"})
    ev = await wait_event("search_done", 90)
    ok = ev is not None and (ev.data or {}).get("found") is False and "did not see it" in ev.summary
    print(f"[synth] CHECK {'ok  ' if ok else 'FAIL'} search: honest about what is not there: {ev.summary if ev else None!r}")
    # Fetch it.
    EVENTS.clear()
    r = await conn.act("bring", {"target": "Game Boy"})
    print(f"[synth] CHECK {'ok  ' if r.ok else 'FAIL'} bring: accepted ({r.detail!r})")
    ev = await wait_event("bring_done", 120)
    ok = ev is not None and bool((ev.data or {}).get("ok"))
    print(f"[synth] CHECK {'ok  ' if ok else 'FAIL'} bring: told afterwards how it went: {ev.summary if ev else None!r}")
    st = conn._state or {}
    print(f"[synth] holding in the state frame: {st.get('holding')!r}")
    # What they were told about the room is names a person could say.
    names = [e.get("name") for e in ((st.get("extra") or {}).get("entities") or [])]
    print(f"[synth] CHECK {'ok  ' if names and all(n and not str(n).startswith('@') for n in names) else 'FAIL'} the entities they are told have names: {names!r}")


async def inspect_through_the_socket(conn):
    """`inspect` goes over to the thing and takes it in their hands when it can be lifted. Late, like explore: it moves them."""
    EVENTS.clear()
    r = await conn.act("inspect", {"target": "Game Boy Color"})
    print(f"[synth] CHECK {'ok  ' if r.ok and 'going over' in (r.detail or '') else 'FAIL'} inspect: answered at once, they go over to it ({r.detail!r})")
    ev = await wait_event("inspect_done", timeout=90.0)
    ok = ev is not None and (ev.data or {}).get("holding") is True and "looked at it closely" in ev.summary and "You are holding it now" in ev.summary
    print(f"[synth] CHECK {'ok  ' if ok else 'FAIL'} inspect: a loose thing is walked up to and taken in their hands, and they are told afterwards: {ev.summary[:140] if ev else None!r}")
    await asyncio.sleep(0.6)
    held = (conn._state or {}).get("holding")
    print(f"[synth] CHECK {'ok  ' if held and 'Game Boy' in str(held) else 'FAIL'} inspect: the state frame says they are holding it ({held!r})")
    EVENTS.clear()
    r = await conn.act("inspect", {"target": "Crate"})
    ev = await wait_event("inspect_done", timeout=90.0)
    await asyncio.sleep(0.6)
    still = (conn._state or {}).get("holding")
    ok = ev is not None and "fixed in place" in ev.summary and (ev.data or {}).get("holding") is False and still and "Game Boy" in str(still)
    print(f"[synth] CHECK {'ok  ' if ok else 'FAIL'} inspect: a fixed thing is walked up to and left, and what they held stays in their hands ({still!r}): {ev.summary[:120] if ev else None!r}")
    EVENTS.clear()
    r = await conn.act("put_down", {})
    ev = await wait_event("put_down_done", timeout=20.0)
    print(f"[synth] CHECK {'ok  ' if r.ok and ev is not None and 'put' in ev.summary else 'FAIL'} put_down: what they held is set down ({ev.summary[:80] if ev else None!r})")


async def explore_through_the_socket(conn):
    """The core decides the route; the body answers one question at a time. Last, because it moves them and shows them
    the room: the checks above assume what they have not seen yet."""
    conn.set_explore_budget(45)
    EVENTS.clear()
    r = await conn.act("explore", {})
    print(f"[synth] CHECK {'ok  ' if r.ok and 'going for a walk' in (r.detail or '') and conn.idle_busy() else 'FAIL'} explore: answered at once, the walk goes on ({r.detail!r})")
    ev = await wait_event("explore_done", timeout=120.0)
    d = (ev.data or {}) if ev else {}
    ok = ev is not None and d.get("legs", 0) >= 2 and d.get("distance", 0) > 3.0 and d.get("stopped_because") in ("budget", "nothing_left")
    print(f"[synth] CHECK {'ok  ' if ok else 'FAIL'} explore: a walk of {d.get('legs')} legs, {d.get('distance')} m, ended by {d.get('stopped_because')!r} after {d.get('seconds')} s; came across {[x['name'] for x in d.get('discovered', [])]}")
    print(f"[synth] CHECK {'ok  ' if ev is not None and 'What do you want to do now?' in ev.summary and not conn.idle_busy() else 'FAIL'} explore: told afterwards, and the body is free again")
    print(f"[synth] explore summary: {ev.summary if ev else None}")


async def main():
    server = uvicorn.Server(uvicorn.Config(app, host="127.0.0.1", port=PORT, log_level="warning"))
    st = asyncio.create_task(server.serve())
    await asyncio.sleep(1.0)
    env = dict(os.environ, XENU_SYNTH_URL=f"127.0.0.1:{PORT}")
    if os.environ.get("PROBE") in ("follow", "carry"):
        import tempfile
        env["XENU_SYNTH_FOLLOW"] = "1"
        env["XDG_DATA_HOME"] = tempfile.mkdtemp(prefix="rift_probe_", dir=os.path.expanduser("~/.cache"))
    if os.environ.get("PROBE") == "summoner":
        # The Summoner probe types the server into the object's menu itself, in a
        # throw-away data dir so the player's real settings are never touched.
        import tempfile
        env.pop("XENU_SYNTH_URL")
        env["PROBE_SERVER"] = f"127.0.0.1:{PORT}"
        # In the home folder, not /tmp: a flatpak session's /tmp is private to it.
        env["XDG_DATA_HOME"] = tempfile.mkdtemp(prefix="rift_probe_", dir=os.path.expanduser("~/.cache"))
        env["GAZE_DONE_FILE"] = os.path.join(env["XDG_DATA_HOME"], "gaze_done")
        global GAZE_FLAG
        GAZE_FLAG = env["GAZE_DONE_FILE"]
    # WINDOWED=1: a real window (the picture is drawn; SHOTS=<folder> saves frames of the summon). Never headless for a picture.
    head = ["--resolution", "640x480", "--position", "20,20"] if os.environ.get("WINDOWED") else ["--headless"]
    cmd = [GODOT, *head, "--path", PROJECT, *PROBE_ARGS]
    if os.environ.get("HOST"):
        # Run Godot on the host from inside a flatpak (the GDExtensions only load there;
        # loopback is shared). The probe's own variables go in with --env.
        keys = ("GAZE_DONE_FILE", "XENU_SYNTH_URL", "XENU_SYNTH_TOKEN", "PROBE_SERVER", "PROBE_EXPECT", "XDG_DATA_HOME", "SHOTS", "CHARGE", "PROBE_TIMEOUT", "PROBE_GHOST", "PROBE_SCENE", "OLD_ROUTE_ONLY")
        cmd = ["flatpak-spawn", "--host", *[f"--env={k}={env[k]}" for k in keys if k in env], *cmd]
    proc = await asyncio.create_subprocess_exec(
        *cmd,
        env=env, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)

    async def pump():
        async for line in proc.stdout:
            t = line.decode(errors="replace").rstrip()
            if "[probe]" in t or "[Rift]" in t or "Parse Error" in t or ("SCRIPT ERROR" in t and "Libretro" not in t and "VerletRope" not in t) and "synth_rift" in t:
                print(t)
    pt = asyncio.create_task(pump())
    d = asyncio.create_task(asyncio.sleep(0) if os.environ.get("WRONGPW") else drive())
    try:
        await asyncio.wait_for(proc.wait(), float(os.environ.get("GODOT_TIMEOUT", "420")))
    except asyncio.TimeoutError:
        proc.kill(); print("[harness] godot timeout")
    await pt
    d.cancel()
    server.should_exit = True
    await st

asyncio.run(main())
