"""Drive the Grey Line with public browser touches, including five-stop local previews."""

from __future__ import annotations

import argparse
from contextlib import contextmanager
from dataclasses import dataclass
from functools import partial
import hashlib
from http.server import ThreadingHTTPServer
from importlib.metadata import version
from io import BytesIO
import json
import math
import os
from pathlib import Path
import platform
import re
import shutil
import sys
from tempfile import TemporaryDirectory
import threading
import time
from typing import Callable, Iterator
from zipfile import ZipFile

from PIL import Image, ImageChops, ImageFilter, ImageStat
from playwright.sync_api import Error as BrowserError, Page, sync_playwright

if __package__:
    from . import field_web as old
else:
    import field_web as old

from field.web_launcher import GameHandler
from field.greyline_contents import CHAPTERS

ROOT = old.ROOT
SCRATCH = ROOT / "tmp/answer/browserQA"
Point = tuple[int, int]
Frame = Image.Image
Rect = old.Rect
ink, cyan, changed, ring = old.ink, old.cyan, old.changed, old.ring

# Capture both magazine digits so that 24 and 14 are distinguishable.
# Keep the reserve in its own crop even with the wider engraved numerals.
MAGAZINE: Rect = (550, 325, 585, 346)
RESERVE: Rect = (594, 325, 627, 346)
LOAD_BAR: Rect = (483, 327, 536, 346)


def amber(f: Frame, box: Rect) -> int:
    return sum(
        r > 133 and r - g > 12 and g - b > 24
        for r, g, b in f.crop(box).get_flattened_data()
    )


@dataclass(frozen=True)
class View:
    """Landmarks in logical canvas units, measured independently of the game."""

    w: int
    h: int

    def px(self, n: float) -> int:
        return round(n * self.h / 720)

    @property
    def centre(self) -> Point:
        return (self.w // 2, self.h // 2)

    def station(self, row: int) -> Point:
        return self.px(237), self.px(268 + (row - 1) * 84)

    def button(self, name: str) -> Point:
        # Centres on the 16:9 game surface, inside any side bars.
        # Never read game internals to drive the browser under test.
        order = ("swap", "fire", "aim", "reload", "dash", "stick", "relay")
        points = {
            640: ((410,180), (544,241), (454,112), (474,180), (606,192), (102,243), (557,151)),
            1280: ((819,360), (1088,482), (909,223), (947,360), (1212,385), (205,486), (1114,302)),
        }
        return points[self.w][order.index(name)]

    def hud(self, box: Rect) -> Rect:
        """Scale the 640 × 360 reference crops to the gameplay surface."""
        x, y, right, bottom = box
        scale = self.h / 360
        return round(x * scale), round(y * scale), round(right * scale), round(bottom * scale)

    def middle(self, box: Rect) -> Rect:
        x, y, u, v = box
        cx, _ = self.centre
        return (cx + self.px(x), self.px(y), cx + self.px(u), self.px(v))

    def left(self, box: Rect) -> Rect:
        x, y, u, v = box
        return (self.px(x), self.px(y), self.px(u), self.px(v))

    def menu(self, f: Frame) -> bool:
        # The lock inlays on the last three rows must also survive downsampling.
        return (
            ink(f, self.left((65, 83, 430, 154)), 100) > 580
            and all(
                ink(f, self.left((135, y - 18, 336, y + 18))) > 95
                for y in range(268, 605, 84)
            )
            and all(
                # The selected lock is ivory, the others are brass.
                ink(f, self.left((458, y - 15, 488, y + 15)), 165) > 40
                for y in (436, 520, 604)
            )
        )

    def ticket(self, f: Frame) -> bool:
        # Blue lamps, the chapter, heading and disclosure, two labelled
        # actions and the amber insert at each end of the primary button.
        return (
            all(
                cyan(f, self.middle((x - 13, 300, x + 13, 413))) > 25
                for x in (-350, 350)
            )
            and all(
                ink(f, self.middle((-175, y - 17, 175, y + 17)), 109) > 70
                for y in (145, 204, 368, 451, 548)
            )
            and all(
                amber(f, self.middle((x - 12, 409, x + 12, 492))) > 33
                for x in (-285, 285)
            )
            # Offline disclosure occupies one short line in either locale.
            # Both the Host retry explanation and the bookmark span this margin.
            and all(
                ink(f, self.middle((x, 329, u, 392)), 101) < 12
                for x, u in ((-292, -174), (174, 292))
            )
        )

    def loading(self, f: Frame) -> bool:
        return (
            # The mint light now sits over the terminus on the left
            # half of the ticket. The separate punch is to its right.
            cyan(f, self.middle((-78, 153, -27, 205))) > 3
            and ink(f, self.middle((-205, 328, 205, 400))) > 390
            and ink(f, self.middle((-220, 445, 220, 504))) > 43
            and ink(f, (0, 0, self.w, self.px(106)), 123) < 15
        )

    def cinema(self, f: Frame) -> bool:
        # Narrow views reserve the title area for the actor. Require the three
        # controls instead. Keep the matte and real speaker line independent.
        edge = self.w
        wide = self.w > self.px(1370)
        heading = self.middle((-179, 51, 179, 96))
        controls = ((65, 55, 185, 104), (245, 55, 356, 104), (399, 53, 477, 104))
        strip = self.middle((-235, 490, 235, 570))
        gold = sum(
            r > 172 and g > 118 and r > g + 12 and g > b + 23
            for r, g, b in f.crop(strip).get_flattened_data()
        )
        return (
            ink(f, (0, 0, self.w, self.px(32)), 24) < 12
            and ink(f, (0, self.h - self.px(32), self.w, self.h), 24) < 12
            and ink(
                f,
                (edge - self.px(213), self.px(55), edge - self.px(44), self.px(104)),
                114,
            )
            > 25
            and (not wide or ink(f, heading, 125) > 36)
            and all(ink(f, self.left(box), 130) > 24 for box in controls)
            and gold > 105
            and ink(f, self.middle((-510, 537, 510, 621)), 142) > 180
        )

    def progress(self, f: Frame) -> float:
        """Read the film's thin amber time line from the lower matte."""
        pixels = f.load()
        run = 0
        for y in range(self.h - self.px(47), self.h - self.px(33)):
            # The two outer pixels can blend with the black pillarbox.
            x = 2
            while x < self.w:
                r, g, b = pixels[x, y]
                if r < 213 or not 130 <= g <= 202 or not 48 <= b <= 115:
                    break
                x += 1
            if x > 2:
                run = max(run, x)
        return round(run / self.w, 4)

    def cooldown_samples(self, f: Frame) -> int:
        """Measure the thin cyan dodge arc under the crosshair in 72 directions.

        Contrast each point with the same ray just inside and outside the
        expected arc. Blue glass and the train windows are also cyan.
        """
        pixels = f.load()
        cx, cy = self.w / 2, self.h / 2 + self.h * 50 / 720
        radius = self.h * 17 / 720
        hits = 0
        for i in range(72):
            a = math.tau * i / 72
            dx, dy = math.cos(a), math.sin(a)

            def contrast(offset: float) -> int:
                x, y = (
                    int(cx + dx * (radius + offset)),
                    int(cy + dy * (radius + offset)),
                )
                r, g, b = pixels[x, y]
                return min(g, b) - r

            current = max(contrast(offset) for offset in (-0.5, 0, 0.5))
            if current >= 31 and current - max(contrast(-2.6), contrast(2.6)) > 17:
                hits += 1
        return hits

    def entry(self, f: Frame, chapter: int) -> bool:
        return (
            self.playing(f)
            and not self.reticle(f)
            and ink(f, self.hud(MAGAZINE)) > 19
            and ink(f, self.hud(LOAD_BAR), 155) > 205
            and (chapter >= 3 or self.hand(f) > 178)
            and (chapter != 1 or self.scene(f) > 10)
            and (chapter != 2 or self.scene(f) < -15)
            and ink(f, self.middle((-205, 9, 205, 57)), 135) > 34
        )

    @property
    def label(self) -> Rect:
        x, y = self.button("swap")
        return x - self.px(36), y + self.px(11), x + self.px(36), y + self.px(40)

    def dial(self, name: str) -> Rect:
        x, y = self.button(name)
        r = self.px(60)
        return x - r, y - r, x + r, y + r

    def reticle(self, f: Frame) -> bool:
        # The painted scope button has an ivory sight above the label.
        # Its dark rim is intentionally brighter only on a held press.
        x, y = self.button("aim")
        sight = (x - self.px(23), y - self.px(31), x + self.px(23), y + self.px(3))
        word = (x - self.px(25), y + self.px(4), x + self.px(25), y + self.px(32))
        return ink(f, sight, 151) >= 34 and ink(f, word, 138) >= 33

    def arcs(self, f: Frame) -> dict:
        return {
            "swap_cyan": cyan(f, self.dial("swap")),
            "fire": ring(f, self.button("fire"), self.px(65), True),
            "aim": ring(f, self.button("aim"), self.px(50), False),
            "scope": ring(f, self.centre, self.px(260), True),
            "inner": ring(f, self.centre, self.px(244), True),
        }

    def playing(self, f: Frame) -> bool:
        a = self.arcs(f)
        return (
            a["swap_cyan"] >= 16
            and a["fire"] >= 75
            and ink(f, self.label, 116) > 54
            and ink(f, self.hud(RESERVE)) > 12
        )

    def scoped(self, f: Frame) -> bool:
        a = self.arcs(f)
        return a["scope"] >= 65 and a["scope"] - a["inner"] >= 23

    def paused(self, f: Frame) -> bool:
        return (
            all(
                cyan(f, self.middle((x - 13, 300, x + 13, 413))) > 24
                for x in (-248, 248)
            )
            and all(
                ink(f, self.middle((-111, y - 16, 111, y + 16))) > 52
                for y in (154, 238, 339, 442, 544)
            )
            and all(
                amber(f, self.middle((x - 13, 221, x + 13, 259))) > 25
                for x in (-182, 182)
            )
            and not self.playing(f)
        )

    def thumb(self, f: Frame, x: int, y: int) -> bool:
        # The handle is a jade knob with a central light and a brass bezel.
        # Check the dragged position independently of the muzzle flash.
        radius = self.px(20)
        centre = self.px(7)
        sample = f.crop((x - radius, y - radius, x + radius, y + radius))
        jade = sum(
            22 < g < 88 and g > r + 8 and g > b + 6
            for r, g, b in sample.get_flattened_data()
        )
        return (
            jade > sample.width * sample.height * 0.5
            and ink(f, (x - centre, y - centre, x + centre, y + centre), 116) >= 4
            and ring(f, (x, y), self.px(30), True) >= 57
        )

    def portrait(self, f: Frame) -> bool:
        return (
            ink(f, (12, self.h // 2 - 40, self.w - 12, self.h // 2 + 40), 92) > 100
            and ink(f, (0, 0, self.w, self.h // 3), 65) <= 5
        )

    def scene(self, f: Frame) -> float:
        """The station glass roof is blue. The furnace chimney is ochre."""
        r, _, b = ImageStat.Stat(f.crop(self.middle((-103, 206, 32, 367)))).mean
        return round(b - r, 2)

    def hand(self, f: Frame) -> int:
        return sum(
            r > 157 and 50 < g < 226 and r - b > 72 and r > g + 22
            for r, g, b in f.crop(self.middle((54, 366, 290, 488))).get_flattened_data()
        )

    def reserve_delta(self, f: Frame, ref: Frame) -> int:
        # Weapon swaps can shift the numeric baseline by half a pixel.
        area = self.hud(RESERVE)

        def digits(frame: Frame) -> Frame:
            return frame.crop(area).convert("L").filter(ImageFilter.GaussianBlur(0.9))

        return sum(ImageChops.difference(digits(f), digits(ref)).histogram()[50:])

    def same_mag(self, f: Frame, ref: Frame) -> bool:
        # The adjacent reserve count can change the subpixel origin.
        def digits(frame: Frame, dx: int = 0) -> Frame:
            x, y, right, bottom = self.hud(MAGAZINE)
            return (
                frame.crop((x + dx, y, right + dx, bottom))
                .convert("L")
                .filter(ImageFilter.GaussianBlur(1.0))
            )

        reference = digits(ref)
        return any(
            sum(ImageChops.difference(digits(f, dx), reference).histogram()[50:]) <= 5
            for dx in (0, -1, 1)
        )


def digest(path: Path) -> str:
    with path.open("rb") as src:
        return hashlib.file_digest(src, "sha256").hexdigest()


@contextmanager
def package(path: Path, report: dict) -> Iterator[Path]:
    """Use a private copy of ZIP client data. Never execute bundled code as Python."""
    preview = report.get("settings", {}).get("preview", False)
    if preview and not path.is_file():
        raise ValueError("The five-stop check needs a labelled offline preview ZIP")
    with TemporaryDirectory(dir=SCRATCH) as folder:
        if path.is_file():
            report["zip_sha256"] = digest(path)
            with ZipFile(path) as bundle:
                [index] = [
                    n for n in bundle.namelist() if n.endswith("/client/index.html")
                ]
                prefix = index.removesuffix("client/index.html")
                if preview:
                    if bundle.namelist().count(prefix + "README.txt") != 1:
                        raise ValueError("Expected one preview README")
                    if CHAPTERS not in bundle.read(prefix + "README.txt").decode("utf-8"):
                        raise ValueError("Missing five-stop preview disclosure")
                    report["offline_preview"] = True
                if (
                    bundle.read(prefix + "web_launcher.py")
                    != (ROOT / "tools/field/web_launcher.py").read_bytes()
                ):
                    raise ValueError(
                        "ZIP launcher differs from the tested HTTP handler"
                    )
                client = Path(folder) / "client"
                for file in bundle.infolist():
                    if file.is_dir() or not file.filename.startswith(
                        prefix + "client/"
                    ):
                        continue
                    target = (
                        client / file.filename.removeprefix(prefix + "client/")
                    ).resolve()
                    if not target.is_relative_to(client):
                        raise ValueError("Invalid client member")
                    target.parent.mkdir(parents=True, exist_ok=True)
                    with bundle.open(file) as src, target.open("xb") as dst:
                        shutil.copyfileobj(src, dst)
        else:
            client = path / "client" if (path / "client").is_dir() else path
            launcher = client.parent / "web_launcher.py"
            if (
                launcher.is_file()
                and launcher.read_bytes()
                != (ROOT / "tools/field/web_launcher.py").read_bytes()
            ):
                raise ValueError(
                    "Extracted launcher differs from the tested HTTP handler"
                )
        asset = client / "gamewave-web-pack"
        manifest = json.loads((asset / "manifest.json").read_bytes())
        report["manifest_pck_sha256"] = manifest["pack_sha256"]
        report["wasm_sha256"] = digest(client / "index.wasm")
        for chunk in manifest["chunks"]:
            name = chunk["file"]
            if not re.fullmatch("[a-f0-9]{64}\\.bin", name) or not (
                digest(asset / name) == chunk["sha256"] == name[:-4]
            ):
                raise ValueError("Incorrect Web chunk")
        report["chunk_count"] = len(manifest["chunks"])
        yield client


class Ride:
    """Drive public browser input. Only the HTML shell and screenshots are read."""

    def __init__(self, page: Page, out: Path, info: dict, view: View, timeout: int):
        self.page = page
        self.out = out
        self.info = info
        self.device = view
        # Compare the rendered game area independently of the device cutout.
        self.view = view if view.w * 9 == view.h * 16 else View(640, 360)
        self.cutout = False
        self.timeout = timeout
        self.start = time.monotonic()
        self.cdp = page.context.new_cdp_session(page)
        self.audio: dict[str, str] = {}
        self.info["audio_node_types"] = []
        self.info["audio_connections"] = 0
        self.info.update(
            states={}, actions=[], checks=[], errors=[], limitations=[], audio={}
        )
        self.errors = self.info["errors"]
        page.on("pageerror", lambda exc: self.errors.append(str(exc)[:400]))
        page.on("console", lambda msg: self.console(msg.type, msg.text))
        self.cdp.on("WebAudio.contextCreated", self.audio_event)
        self.cdp.on("WebAudio.contextChanged", self.audio_event)
        self.cdp.on("WebAudio.audioNodeCreated", self.audio_node)
        self.cdp.on("WebAudio.nodesConnected", self.audio_connection)
        self.cdp.on(
            "WebAudio.contextWillBeDestroyed",
            lambda data: self.audio.pop(data["contextId"], None),
        )
        self.cdp.send("WebAudio.enable")

    def console(self, kind: str, text: str) -> None:
        if kind == "error" or any(
            p.search(text) for p in old.web.FATAL_CONSOLE_PATTERNS
        ):
            self.errors.append(text[:400])

    def audio_event(self, event: dict) -> None:
        context = event["context"]
        if context["contextType"] == "realtime":
            self.audio[context["contextId"]] = context["contextState"]

    def audio_node(self, event: dict) -> None:
        kind = event["node"]["nodeType"]
        if kind not in self.info["audio_node_types"]:
            self.info["audio_node_types"].append(kind)

    def audio_connection(self, event: dict) -> None:
        self.info["audio_connections"] += 1

    def clock(self, name: str) -> dict[str, float]:
        clocks = {}
        for key, state in list(self.audio.items()):
            if state == "running":
                data = self.cdp.send("WebAudio.getRealtimeData", {"contextId": key})
                clocks[key] = data["realtimeData"]["currentTime"]
        self.info["audio"][name] = list(clocks.values())
        return clocks

    def elapsed(self) -> float:
        return round(time.monotonic() - self.start, 3)

    def check(self, condition: bool, name: str) -> None:
        if not condition:
            raise AssertionError(name)
        self.info["checks"].append(name)

    def viewport(self, w: int, h: int) -> tuple[float, float, float, float]:
        """Predict the visible canvas without reading any runtime state."""
        scale = min((w - 68) / w, (h - 12) / h)
        x, y = (w - w * scale) / 2, (h - 12 - h * scale) / 2
        return x, y, x + w * scale, y + h * scale

    def verify_frame(self, name: str, w: int, h: int) -> None:
        rect = self.page.locator("#canvas").bounding_box()
        left, top, right, bottom = self.viewport(w, h)
        self.check(
            bool(rect)
            and abs(rect["x"] - left) < 1
            and abs(rect["y"] - top) < 1
            and abs(rect["width"] - right + left) < 1
            and abs(rect["height"] - bottom + top) < 1,
            name + "_unobstructed",
        )
        self.info.setdefault("safe_rects", {})[name] = rect

    def play_rect(self, w: int, h: int) -> tuple[float, float, float, float]:
        frame = self.viewport(w, h) if self.cutout else (0, 0, w, h)
        if w <= h:
            return frame
        left, top, right, bottom = frame
        width = (bottom - top) * 16 / 9
        edge = (right - left - width) / 2
        return left + edge, top, right - edge, bottom

    def physical(self, pos: Point) -> Point:
        size = self.page.viewport_size
        w, h = size["width"], size["height"]
        left, top, right, bottom = self.play_rect(w, h)
        x, y = self.view.w, self.view.h
        if w < h:
            x, y = y, x
        return (
            round(left + pos[0] * (right - left) / x),
            round(top + pos[1] * (bottom - top) / y),
        )

    def wait(
        self,
        name: str,
        detect: Callable[[Frame], bool],
        seconds: float | None = None,
        portrait: bool = False,
    ) -> Frame:
        v = self.view
        limit = self.elapsed() + (seconds or self.timeout)
        while True:
            raw = self.page.screenshot(type="png", timeout=self.timeout * 1000)
            f = Image.open(BytesIO(raw)).convert("RGB")
            size = (v.h, v.w) if portrait else (v.w, v.h)
            d = self.device
            screen = (d.h, d.w) if portrait else (d.w, d.h)
            fitted = True
            if (self.cutout or screen != size) and f.size == screen:
                rect = self.play_rect(*screen)
                if not portrait and d.w * 9 > d.h * 16 and name.endswith("_landscape"):
                    # During rotation the browser can present a stretched frame
                    # before Godot restores the side bars. Check both gutters.
                    l, t, r, b = map(round, rect)
                    fitted = all(
                        ink(f, region, 24) < 4
                        for region in ((l - 14, t, l - 4, b), (r + 4, t, r + 14, b))
                    )
                # Run the same landmark predicates in logical coordinates.
                # Always retain the unmodified screenshot as evidence.
                f = f.resize(size, Image.Resampling.LANCZOS, box=rect)
            ok = fitted and f.size == size and detect(f)
            if ok or self.errors or self.elapsed() >= limit:
                passed = ok and not self.errors
                stem = name if passed else "failed_" + name
                (self.out / f"{stem}.png").write_bytes(raw)
                data = {"t": self.elapsed(), "size": f.size}
                if f.size == (v.w, v.h):
                    data.update(v.arcs(f), scene=v.scene(f), hand=v.hand(f))
                    data["cooldown_samples"] = v.cooldown_samples(f)
                    if v.cinema(f):
                        data["film_progress"] = v.progress(f)
                self.info["states"][stem] = data
                print(stem, data, flush=True)
                self.check(passed, name)
                return f
            self.page.wait_for_timeout(40)

    def tap(self, pos: Point) -> None:
        pos = self.physical(pos)
        self.info["actions"].append([self.elapsed(), "tap", pos])
        self.page.touchscreen.tap(*pos)

    def contact(self, kind: str, *points: Point) -> None:
        points = tuple(self.physical(pos) for pos in points)
        self.info["actions"].append([self.elapsed(), kind, *points])
        self.cdp.send(
            "Input.dispatchTouchEvent",
            {
                "type": "touch" + kind,
                "touchPoints": [
                    {"id": i, "x": x, "y": y} for i, (x, y) in enumerate(points)
                ],
            },
        )

    def turn(self, name: str, after: Callable[[Frame], bool]) -> Frame:
        v = self.view
        d = self.device
        self.page.set_viewport_size({"width": d.h, "height": d.w})
        portrait = View(v.h, v.w)
        self.wait(name + "_portrait", portrait.portrait, portrait=True)
        self.tap((v.h // 2, v.w // 2))
        self.page.wait_for_timeout(2000)
        self.wait(name + "_held", portrait.portrait, 3, portrait=True)
        if self.cutout:
            self.verify_frame(name + "_portrait", d.h, d.w)
        self.page.set_viewport_size({"width": d.w, "height": d.h})
        return self.wait(name + "_landscape", after)

    def enter(self, chapter: int, name: str, rotate: bool = False) -> Frame:
        v = self.view
        if chapter >= 3:
            self.check(self.info.get("offline_preview") is True, name + "_local_only")
            self.tap(v.station(chapter))
            self.wait(name + "_ticket", v.ticket)
            self.page.wait_for_timeout(360)
            self.tap((v.w // 2, v.px(540)))
            self.wait(name + "_cancel_menu", v.menu)
            self.page.wait_for_timeout(260)
            self.tap(v.station(chapter))
            self.wait(name + "_retry", v.ticket)
            self.page.wait_for_timeout(360)
            self.tap((v.w // 2, v.px(446)))
        else:
            self.tap(v.station(chapter))
        film = self.wait(
            name + "_caption", lambda f: v.cinema(f) and v.progress(f) > 0.008
        )
        first = self.clock(name + "_start")
        # A tap outside Skip must leave the letterbox and caption in place.
        self.tap(v.button("fire"))
        self.page.wait_for_timeout(450)
        motion = self.wait(
            name + "_motion",
            lambda f: v.cinema(f)
            and v.progress(f) > v.progress(film) + 0.009
            and changed(film, f, v.middle((-72, 50, 495, 660))) > 430,
        )
        last = self.clock(name + "_motion")
        self.check(
            any(k in first and n > first[k] + 0.2 for k, n in last.items()),
            name + "_audio_clock",
        )
        if rotate:
            restored = self.turn(
                name + "_film", lambda f: v.cinema(f) and v.progress(f) > 0
            )
            self.check(
                -0.003 <= v.progress(restored) - v.progress(motion) < 0.075,
                name + "_timeline_held",
            )
            motion = restored
        self.check(v.progress(motion) < 0.40, name + "_early_skip")
        self.tap((v.w - v.px(133), v.px(77)))
        entry = self.wait(
            name + "_entry",
            lambda f: v.entry(f, chapter),
            seconds=15,
        )
        if self.cutout:
            self.verify_frame(name, self.device.w, self.device.h)
        return entry

    def pause(self, name: str, menu: bool, ref: Frame) -> Frame:
        v = self.view
        self.tap((v.w - v.px(52), v.px(112)))
        self.wait(name + "_pause", v.paused)
        self.tap((v.w // 2, v.px(544 if menu else 238)))
        if menu:
            return self.wait(name + "_menu", View(v.w, v.h).menu)
        return self.wait(
            name + "_resume",
            lambda f: v.playing(f)
            and v.same_mag(f, ref)
            and v.reserve_delta(f, ref) <= 6,
        )

    def focus(self) -> None:
        # Browser focus is often pinned by the automation driver. Require observed
        # loss before attributing an input reset to a real tab switch.
        v, page = self.view, self.page
        self.cdp.send("Emulation.setFocusEmulationEnabled", {"enabled": False})
        other = page.context.new_page()
        try:
            page.bring_to_front()
            page.wait_for_timeout(200)
            self.check(page.evaluate("document.hasFocus()"), "focus_start")
            self.contact("Start", v.button("aim"))
            self.wait("focus_held", v.scoped)
            other.bring_to_front()
            page.wait_for_timeout(380)
            lost = not page.evaluate("document.hasFocus()")
            page.bring_to_front()
            page.wait_for_timeout(300)
            if lost:
                self.check(page.evaluate("document.hasFocus()"), "focus_return")
                self.wait(
                    "focus_released",
                    lambda f: v.playing(f) and v.reticle(f) and not v.scoped(f),
                    5,
                )
            else:
                self.info["limitations"].append(
                    "Browser retained focus during tab switch"
                )
        finally:
            self.contact("Cancel")
            other.close()

    def cycle(self, start: Frame, extended: bool) -> Frame:
        v = self.view
        mag = v.hud(MAGAZINE)
        self.check(not v.reticle(start), "rifle_no_scope_button")
        self.tap(v.button("fire"))
        fired = self.wait(
            "fire",
            lambda f: v.playing(f)
            and ink(f, mag) > 18
            and changed(start, f, mag) >= 14
            and v.reserve_delta(start, f) <= 6
            and changed(start, f, v.label) <= 9,
        )
        self.tap(v.button("swap"))
        sniper = self.wait(
            "sniper",
            lambda f: v.playing(f)
            and v.reticle(f)
            and not v.scoped(f)
            and changed(f, start, v.label) >= 27
            and v.reserve_delta(f, start) >= 14,
        )
        # Measure the colour change against the same button at rest. Canvas
        # resampling on a notched phone softens the one-pixel turquoise rim.
        idle_aim = cyan(sniper, v.dial("aim"))
        try:
            self.contact("Start", v.button("aim"))
            self.wait(
                "scope",
                lambda f: v.playing(f) and v.scoped(f)
                and cyan(f, v.dial("aim")) >= idle_aim + 44,
            )
        finally:
            self.contact("End")
        self.wait(
            "released", lambda f: v.playing(f) and not v.scoped(f) and v.reticle(f)
            and cyan(f, v.dial("aim")) <= idle_aim + 8
        )
        if extended:
            self.focus()
        self.tap(v.button("swap"))
        self.wait(
            "blade",
            lambda f: v.playing(f)
            and not v.reticle(f)
            and not v.scoped(f)
            and changed(f, start, v.label) >= 27
            and changed(f, sniper, v.label) >= 27,
        )
        self.tap(v.button("swap"))
        return self.wait(
            "rifle",
            lambda f: v.playing(f)
            and not v.reticle(f)
            and changed(start, f, v.label) <= 9
            and v.same_mag(f, fired)
            and v.reserve_delta(start, f) <= 6,
        )

    def refill(self, full: Frame) -> Frame:
        v = self.view
        bar = v.hud(LOAD_BAR)
        try:
            self.contact("Start", v.button("fire"))
            self.wait(
                "automatic",
                lambda f: cyan(f, bar) > 20
                and cyan(f, v.dial("reload")) > 34
                and changed(f, full, v.hud(MAGAZINE)) >= 14,
            )
        finally:
            self.contact("Cancel")
        loaded = self.wait(
            "refilled",
            lambda f: v.playing(f)
            and cyan(f, bar) < 8
            and cyan(f, v.dial("reload")) < 10
            and v.same_mag(f, full)
            and v.reserve_delta(f, full) >= 12,
        )
        self.page.wait_for_timeout(900)
        return self.wait(
            "cancelled",
            lambda f: v.playing(f)
            and v.same_mag(f, loaded)
            and v.reserve_delta(f, loaded) <= 6
            and v.hand(f) > 178,
            4,
        )

    def thumbs(self, before: Frame) -> None:
        v = self.view
        origin = v.button("stick")
        x, y = origin[0] + v.px(50), origin[1]
        r = v.px(34)
        stick = (x - r, y - r, x + r, y + r)
        try:
            self.contact("Start", origin, v.button("fire"))
            self.contact("Move", (x, y), v.button("fire"))
            live = self.wait(
                "two_contacts",
                lambda f: v.playing(f)
                and v.thumb(f, x, y)
                and changed(f, before, v.hud(MAGAZINE)) >= 14,
            )
        finally:
            self.contact("End")
        self.page.wait_for_timeout(350)
        steady = self.wait(
            "stick_release",
            lambda f: v.playing(f)
            and changed(f, live, stick) > 120
            and not v.thumb(f, x, y),
        )
        self.page.wait_for_timeout(650)
        idle = self.wait(
            "trigger_release",
            lambda f: v.playing(f)
            and v.same_mag(f, steady)
            and v.reserve_delta(f, steady) <= 6,
            3,
        )
        # Compare the station roof with the previous idle interval. Keep the
        # swipe off the weapon controls and out of the movement half.
        roof = v.middle((-237, 114, 237, 280))
        noise = changed(idle, steady, roof)
        x, y = v.w // 2 + v.px(76), v.px(247)
        try:
            self.contact("Start", (x, y))
            for n in range(1, 5):
                self.contact("Move", (x + n * v.px(46), y))
        finally:
            self.contact("End")
        turned = self.wait(
            "look",
            lambda f: v.playing(f)
            and v.same_mag(f, idle)
            and changed(f, idle, roof) > noise + 670,
            5,
        )
        self.info["roof_pixels"] = {"idle": noise, "swipe": changed(idle, turned, roof)}
        self.tap(v.button("dash"))
        # Leave from inside the cooldown. Waiting it out would hide a leak in
        # the menu or in chapter 2's opening film.
        self.wait(
            "dash",
            lambda f: v.playing(f)
            and cyan(f, v.dial("dash")) > 70
            and v.cooldown_samples(f) >= 33,
            4,
        )

    def navigate(self, origin: str, language: str, notch: bool) -> None:
        page, v = self.page, self.view
        loaded = set()
        # Retain the loading text even if a warm browser removes the overlay
        # between the first paint and our DOM inspection.
        page.add_init_script("""(() => {
            const watch = new MutationObserver(() => {
                const progress = document.querySelector('#status-percent')?.textContent;
                if (progress) {
                    window.__loadingLabel = progress;
                    watch.disconnect();
                }
            });
            watch.observe(document, {childList:true, subtree:true});
        })();""")

        def response(reply):
            resource = reply.url.removeprefix(origin).split("?", 1)[0]
            if reply.url.startswith(origin):
                if reply.status >= 400:
                    self.errors.append(f"HTTP {reply.status} {resource}")
                if reply.ok:
                    loaded.add(resource)

        page.on("response", response)
        page.context.route(
            "**/*",
            lambda route: route.continue_()
            if route.request.url.startswith((origin, "blob:", "data:"))
            else route.abort(),
        )
        page.context.route_web_socket(re.compile("^wss?://"), lambda ws: ws.close())
        if notch:
            try:
                self.cdp.send(
                    "Emulation.setSafeAreaInsetsOverride",
                    {"insets": {"left": 34, "right": 34, "bottom": 12}},
                )
                self.cutout = True
            except BrowserError:
                raise RuntimeError("Browser lacks safe area override")
        reply = page.goto(
            origin + "?language=" + language, wait_until="domcontentloaded"
        )
        self.check(
            reply is not None
            and reply.ok
            and reply.headers.get("cross-origin-opener-policy") == "same-origin"
            and reply.headers.get("cross-origin-embedder-policy") == "require-corp"
            and page.evaluate("window.crossOriginIsolated"),
            "isolated",
        )
        self.info["shell"] = page.evaluate("""() => ({
            lang:document.documentElement.lang, title:document.title,
            progress:window.__loadingLabel || document.querySelector("#status-percent")?.textContent,
            touch:navigator.maxTouchPoints, viewport:document.querySelector('meta[name="viewport"]')?.content
        })""")
        shell = self.info["shell"]
        self.check(shell["touch"] > 0, "touch_device")
        messages = json.loads((ROOT / "localization/messages.json").read_text())["messages"]
        # This legacy browser journey launches only English and Chinese.
        # Both use English for automatic language selection.
        self.check(shell["title"] == messages["rail.window_title"]["translations"]["en"], "edition_title")
        loading = messages["loading.progress"]["translations"]["en"]
        pattern = re.escape(loading).replace(re.escape("{percent}"), r"(?:\d+|--)")
        self.check(
            shell["lang"] == "en" and bool(re.fullmatch(pattern, shell.get("progress") or "")),
            "loading_language",
        )
        self.wait("shell", lambda f: ink(f, (0, 0, v.w, v.h), 85) > 50, 8)
        boot = self.wait(
            "station_loading",
            lambda f: v.loading(f) or v.menu(f),
            max(180, self.timeout),
        )
        self.check(v.loading(boot), "loading_art_observed")
        menu = self.wait("field_rows", v.menu)
        if notch:
            self.verify_frame("menu", self.device.w, self.device.h)
        self.info["title_edge_ink"] = ink(menu, v.left((441, 83, 490, 154)), 146)
        if language == "en" and self.info["title_edge_ink"] < 80:
            self.info["limitations"].append(
                "English shell, short title suggests Chinese game UI. Review screenshots"
            )
        self.check(
            "index.wasm" in loaded
            and "gamewave-web-pack/loader.js" in loaded
            and sum(entry.endswith(".bin") for entry in loaded)
            == self.info["chunk_count"],
            "loaded_wasm_and_chunks",
        )
        self.page.wait_for_timeout(450)

    def journal(self) -> None:
        """Transfer an English native itinerary into a clean mobile origin."""
        v = self.view
        if (v.w, v.h) != (640, 360) or self.info["settings"]["language"] != "en":
            raise ValueError("Use the English phone viewport for this fixture")
        code = (383, 75, 495, 103)
        records = (78, 49, 287, 283)

        def page(frame: Frame, expected: list[int]) -> bool:
            marked = [
                row for row in range(1, 6)
                if ink(frame, (252, row * 41 + 43, 293, row * 41 + 67), 136) > 38
            ]
            return marked == expected and ink(frame, code, 136) > 430

        self.tap((433, 32))
        empty = self.wait("route_empty", lambda f: page(f, []))
        # A native route_exchange.gd profile with stamps 73 and a low valve.
        for digit in "1022187":
            index = (int(digit) - 1) % 10
            self.tap((342 + 48 * (index % 5), 208 + 41 * (index // 5)))
            self.page.wait_for_timeout(320)
        self.wait("route_typed", lambda f: page(f, []) and ink(f, (378, 164, 497, 186), 136) > 150)
        self.tap((526, 292))
        merged = self.wait("route_merged", lambda f: page(f, [1, 2, 4]))
        self.check(changed(merged, empty, code) > 300, "route_code_updated")
        self.tap((348, 292))
        self.wait("route_return", v.menu)
        self.page.wait_for_timeout(6200)
        self.page.reload(wait_until="domcontentloaded")
        self.wait("route_reboot", v.menu, max(180, self.timeout))
        self.page.wait_for_timeout(750)
        self.tap((433, 32))
        again = self.wait("route_reopened", lambda f: page(f, [1, 2, 4]))
        # A shorter confirmation line recentres the card. Both the code
        # and the complete left column must agree at the same translation.
        self.check(
            any(
                all(changed(ImageChops.offset(merged, 0, dy), again, r) < 60 for r in (records, code))
                for dy in range(-4, 5)
            ),
            "route_survives_reload",
        )
        self.check(not self.errors, "clean_console")

    def exercise(self, mode: str) -> None:
        if mode == "journal":
            self.journal()
            return
        # The station selector is outside the level HUD.
        v = self.view
        first = self.enter(1, "belfry", mode == "extended")
        if mode != "route":
            rifle = self.cycle(first, mode == "extended")
            self.pause("belfry", False, rifle)
            if mode == "extended":
                full = self.refill(first)
                self.turn(
                    "play",
                    lambda f: v.playing(f)
                    and v.same_mag(f, full)
                    and v.reserve_delta(f, full) <= 6,
                )
                self.thumbs(full)
        self.pause("belfry_exit", True, first)
        second = self.enter(2, "foundry", mode == "extended")
        self.check(self.view.same_mag(first, second), "fresh_second_magazine")
        self.pause("foundry", False, second)
        if mode == "extended":
            self.info["actions"].append([self.elapsed(), "key", "Escape"])
            self.page.keyboard.press("Escape")
            self.wait("key_pause", v.paused)
            self.tap((v.w // 2, v.px(238)))
            self.wait("touch_resume", lambda f: v.playing(f) and v.same_mag(f, second))
        self.pause("foundry_exit", True, second)
        if self.info.get("offline_preview"):
            previous = second
            for chapter, name in ((3, "yard"), (4, "registry"), (5, "dawn")):
                current = self.enter(chapter, name)
                self.check(v.same_mag(first, current), name + "_fresh_magazine")
                self.check(
                    changed(previous, current, v.middle((-236, 9, 208, 54))) > 100
                    and changed(previous, current, v.middle((-263, 113, 235, 313))) > 700,
                    name + "_new_mission_and_setting",
                )
                self.pause(name + "_exit", True, current)
                previous = current
        again = self.enter(1, "return")
        self.check(self.view.same_mag(first, again), "fresh_return_magazine")
        self.check_overlay()
        self.check(not self.errors, "clean_console")

    def check_overlay(self) -> None:
        # Defer the verdict so a single run records the return to the menu,
        # the next film and the fresh level even if a stale HUD is present.
        states = self.info["states"]
        suspect = [
            name
            for name, data in states.items()
            if (name == "field_rows" or name.endswith("_menu") or "film_progress" in data)
            and data["cooldown_samples"] >= 14
        ]
        self.info["cooldown_leaks"] = suspect
        self.check(not suspect, "no_cooldown_outside_play")


def run(args: argparse.Namespace, out: Path, report: dict) -> None:
    with package(args.client.resolve(), report) as client:
        handler = partial(GameHandler, directory=str(client.resolve()))
        with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                with sync_playwright() as pw:
                    browser = pw.chromium.launch(
                        executable_path=args.chrome,
                        headless=True,
                        args=[
                            "--enable-webgl",
                            "--ignore-gpu-blocklist",
                            "--enable-unsafe-swiftshader",
                            "--disable-background-networking",
                        ],
                    )
                    report["browser"] = browser.version
                    v = View(*map(int, args.size.split("x")))
                    context = browser.new_context(
                        viewport={"width": v.w, "height": v.h},
                        device_scale_factor=1,
                        locale="zh-CN" if args.language == "zh" else "en-US",
                        is_mobile=True,
                        has_touch=True,
                        service_workers="block",
                    )
                    page = context.new_page()
                    try:
                        ride = Ride(page, out, report, v, args.timeout)
                        ride.navigate(
                            f"http://127.0.0.1:{server.server_port}/",
                            args.language,
                            args.notch,
                        )
                        ride.exercise(args.mode)
                    except Exception:
                        if not page.is_closed():
                            try:
                                page.screenshot(path=out / "error.png", timeout=4000)
                            except BrowserError:
                                pass
                        raise
                    finally:
                        context.close()
                        browser.close()
                    if report["errors"]:
                        raise RuntimeError(report["errors"][:3])
            finally:
                server.shutdown()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "client", type=Path, help="ZIP from package_web.py or extracted Web client"
    )
    parser.add_argument(
        "--mode", choices=["route", "controls", "extended", "journal"], default="extended"
    )
    parser.add_argument(
        "--size", choices=["844x390", "640x360", "1280x720"], default="844x390"
    )
    parser.add_argument("--language", choices=["zh", "en"], default="en")
    parser.add_argument(
        "--preview", action="store_true",
        help="Test cancellation and entry to stops 3–5 on an explicitly labelled local preview ZIP",
    )
    parser.add_argument(
        "--notch", action="store_true", help="Probe CDP safe area support"
    )
    parser.add_argument("--timeout", type=int, default=40)
    parser.add_argument("--chrome", default=old.web.DEFAULT_CHROME)
    parser.add_argument("--tag", default=time.strftime("%Y%m%d-%H%M%S"))
    args = parser.parse_args()
    if not re.fullmatch("[a-zA-Z0-9_-]+", args.tag) or args.timeout < 1:
        parser.error("Expected a simple run name and positive timeout")
    out = SCRATCH / args.tag
    out.mkdir(parents=True, exist_ok=False)
    os.environ["TMPDIR"] = str(out)
    report = {
        "settings": vars(args),
        "desktop": [platform.system(), platform.machine()],
        "python": platform.python_version(),
        "playwright": version("playwright"),
        "failures": 0,
    }
    try:
        run(args, out, report)
    except Exception as e:
        report.update(failures=1, exception=f"{type(e).__name__}: {e}")
        print(report["exception"], report.get("errors", [])[:3], file=sys.stderr)
    finally:
        (out / "report.json").write_text(
            json.dumps(report, ensure_ascii=False, indent=2, default=str) + "\n"
        )
    print(
        f"GREYLINE_WEB_RESULT states={len(report.get('states', {}))} "
        f"checks={len(report.get('checks', []))} "
        f"limitations={len(report.get('limitations', []))} failures={report['failures']}"
    )
    return report["failures"]


if __name__ == "__main__":
    raise SystemExit(main())
