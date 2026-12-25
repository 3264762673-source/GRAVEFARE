"""Exercise the assembled local document with real-time Chrome playback."""
from contextlib import contextmanager
from hashlib import sha256
from pathlib import Path
import sys

from playwright.sync_api import sync_playwright

from build import LOCKED, MOVIE, QUESTIONS, ROOT, verify

ENTRY = ROOT / "FirstView.html"
URL = ENTRY.as_uri()
FILM = (ROOT / MOVIE).as_uri()
WINDOWS = [(568, 320), (844, 390), (390, 844), (1366, 768)]
ART = ROOT.parents[2] / "tmp/checks/CG-AFTER-FIRST"
CAPTURE = "--capture" in sys.argv
CUES = {lang: [block.split("\n", 2)[2] for block in
               (ROOT / "conform" / f"AfterTwoTaps.{lang}.srt").read_text().strip().split("\n\n")]
        for lang in ("en", "zh")}
SPLIT = {"en": ["Over here! By the window.", "I moved my bag."],
         "zh": ["这儿！靠窗的位置。", "我把书包挪开了。"]}

# Observe real transport events, presentation callbacks and canvas forwarding.
# Use an in-memory clipboard double so a test cannot affect the host clipboard.
OBSERVER = """
window.copies=[]; window.frames=[]; window.events=[]; window.openings=[];
Object.defineProperty(navigator,"clipboard",{value:{writeText:async t=>copies.push(t)},configurable:true});
const snapshot=(event,v)=>events.push([event,v.currentTime,v.muted,v.playbackRate,v.volume]);
const play=HTMLMediaElement.prototype.play;
HTMLMediaElement.prototype.play=function(){snapshot("request",this);return play.call(this)};
for(const ev of ["pause","ended","seeking"]) {
  document.addEventListener(ev,e=>snapshot(ev,e.target),true);
}
let forwarded=false, current;
const cached = new WeakMap();
const draw=CanvasRenderingContext2D.prototype.drawImage;
CanvasRenderingContext2D.prototype.drawImage=function(...args) {
  const source=args[0];
  if (args.length!==3 || args[1]!==0 || args[2]!==0 || (source.videoWidth||source.width)!==this.canvas.width ||
      (source.videoHeight||source.height)!==this.canvas.height) throw Error("Unexpected frame transform");
  draw.apply(this,args);
  if (!this.canvas.isConnected) cached.set(this.canvas,current);
  else if (source instanceof HTMLCanvasElement) openings.push(cached.get(source));
  else forwarded=true;
};
const request=HTMLVideoElement.prototype.requestVideoFrameCallback;
HTMLVideoElement.prototype.requestVideoFrameCallback=function(cb) {
  return request.call(this,(now,meta)=>{
    forwarded=false;
    current=Math.round(meta.mediaTime*30);
    cb(now,meta);
    frames.push([Math.round(meta.mediaTime*30),forwarded,document.querySelector("#caption").textContent]);
  });
};
"""

BOUNDS = """
() => {
 const $=s=>document.querySelector(s);
 const bounds=el=>el.getBoundingClientRect();
 const image=bounds($("video:not([hidden]),canvas"));
 const band=bounds($("#caption")), range=document.createRange();
 range.selectNodeContents($("#caption"));
 const ink=bounds(range);
 const visible=r=>r.left>=0 && r.top>=0 && r.right<=innerWidth+.1 && r.bottom<=innerHeight+.1;
 const all=[...document.querySelectorAll("button")].map(bounds).filter(r=>r.width>0);
 const buttons=all.every(r=>visible(r) && r.height>=44 && r.width>=44);
 const ok=document.body.scrollHeight<=innerHeight && visible(image)&&visible(band)&&buttons&&image.bottom<=band.top+.1 &&
     Math.abs(image.width-image.height*16/9)<.1 &&
     (ink.width===0 || (ink.top>=band.top && ink.bottom<=band.bottom &&
                         ink.left>=band.left && ink.right<=band.right));
 const rows=[...range.getClientRects()].filter(r=>r.width>0).length;
 return {ok, image:[image.width,image.height], top:image.top, ink:[ink.width, ink.height], rows};
}
"""


def capture(page, name):
    if CAPTURE:
        assert ART.is_dir() and not ART.is_symlink()
        page.screenshot(path=ART / f"screen-{name}.png")


@contextmanager
def session(browser, viewport, compare=False, inject="", missing=False):
    width, height = viewport
    touch = width < 1000
    page = browser.new_page(offline=True, has_touch=touch, is_mobile=touch,
                            viewport={"width": width, "height": height})
    try:
        page.set_default_timeout(8000)
        requests, errors = set(), []
        page.on("request", lambda req: requests.add(req.url.partition("#")[0]))
        page.on("pageerror", lambda err: errors.append(str(err)))
        page.add_init_script(OBSERVER + inject)
        page.goto(URL + ("#compare" if compare else ""))
        yield page, (page.tap if touch else page.click)
        assert not errors, errors
        expected = {URL, (ROOT / "missing-test.mp4").as_uri() if missing else FILM}
        assert requests == expected, requests
        assert page.evaluate("()=>!localStorage.length && !sessionStorage.length")
    finally:
        page.context.close()


def welcome(page):
    page.wait_for_function("()=>document.querySelector('#start')?.disabled===false")
    assert page.title() == "独立放映"
    assert page.locator("body").inner_text().split() == [
        "准备放映", "请打开声音。短片只播放一次。", "英文字幕", "中文字幕", "无字幕", "开始观看"]
    assert not page.locator("textarea,a,canvas,input").count()
    assert page.locator('[data-lang="en"]').get_attribute("aria-pressed") == "true"
    assert page.locator("video").evaluate("""v=>v.paused && !v.controls && !v.loop &&
        !v.autoplay && v.currentTime===0 && v.duration===28.3 && !v.getClientRects().length""")
    assert not page.evaluate("()=>copies.length || events.some(e=>e[0]==='request')")
    tracks = page.evaluate("()=>JSON.parse(document.querySelector('#source').textContent).tracks")
    for lang, contents in tracks.items():
        assert sha256(contents.encode()).hexdigest() == LOCKED[lang]


def begin(page, press, language, width):
    welcome(page)
    if language != "en":
        press(f'[data-lang="{language}"]')
    if width == 1366:
        page.locator("#start").press("Enter")
    else:
        press("#start")
    page.wait_for_function("()=>document.querySelector('video').currentTime>.18")
    assert page.evaluate("()=>events.find(e=>e[0]==='request')") == ["request", 0, False, 1, 1]
    assert not page.locator("textarea,a,input,[type=range]").count()
    assert not page.locator("#welcome").is_visible()
    assert page.locator("#caption").text_content() == ("" if language == "off" else CUES[language][0])
    bounds = page.evaluate(BOUNDS)
    assert bounds["ok"], bounds
    print(width, language, bounds)
    if language != "off":
        assert bounds["rows"] == 2
        capture(page, f"first-{width}-{language}")
    return bounds


def short_tests(browser):
    for size in WINDOWS:
        for lang in ("en", "zh"):
            if (size[0], lang) in ((1366, "en"), (844, "zh")):
                continue  # Measured during the full runs below.
            with session(browser, size) as (page, press):
                begin(page, press, lang, size[0])
                if size[0] == 568 and lang == "en":
                    press("#pause")
                    page.wait_for_function("()=>document.querySelector('video').paused")
                    press("#pause")
                    page.wait_for_function("()=>!document.querySelector('video').paused")
    with session(browser, WINDOWS[2]) as (page, press):
        begin(page, press, "off", 390)
        track_count = page.locator("video").evaluate("""v=>{
            const count=v.textTracks.length;
            v.addTextTrack("subtitles","[TEST]","en").mode="showing";
            return count;
        }""")
        page.wait_for_function("()=>[...document.querySelector('video').textTracks].every(t=>t.mode==='disabled')")
        print("Native tracks", track_count, "late track disabled")
        page.locator("video").evaluate("v=>v.currentTime=28.15")
        page.locator("#issue").wait_for()
        assert "连续播完" in page.locator("#reason").inner_text()
        assert not page.locator("textarea").count()


def notes(page, press, interrupted):
    page.locator("#finished").wait_for(timeout=35000)
    assert page.evaluate("()=>events.find(e=>e[0]==='ended')[1]") == 28.3
    assert page.locator("body").inner_text().split() == ["放映结束", "主持人记录"]
    assert not page.locator("video,a,textarea").count()
    capture(page, "finished")
    press("#host")
    expected = "中文字幕　·　放映曾中断" if interrupted else "英文字幕　·　未检测到中断"
    assert page.locator("#conditions").text_content() == expected
    assert [s[2:] for s in page.locator("label").all_text_contents()] == QUESTIONS
    capture(page, "notes")
    fields = [" [TEST_1] \n<> & ", "[测试_2]", " [TEST_3]  "]
    lines = ["首看记录", expected]
    for i, text in enumerate(fields):
        page.locator(f"#q{i}").fill(text)
        lines.extend(["", QUESTIONS[i], text])
    original = "\n".join(lines)
    assert not page.evaluate("()=>copies.length")
    press("#next")
    assert "还没有复制" in page.locator("#warning").inner_text()
    press("#cancel")
    assert page.locator("#q0").input_value() == fields[0]
    if interrupted:
        page.evaluate("()=>Object.defineProperty(navigator,'clipboard',{value:undefined})")
    press("#copy")
    if interrupted:
        assert page.locator("#manual").input_value() == original
        assert not page.evaluate("()=>copies.length")
    else:
        assert page.evaluate("()=>copies") == [original]
    page.locator("#q0").fill("[TEST_REVISED]")
    assert page.locator("#manual").is_hidden() and not page.locator("#manual").input_value()
    if interrupted:
        page.once("dialog", lambda d: d.dismiss())
        page.evaluate("()=>{location.hash='compare'}")
        page.wait_for_function("()=>location.hash===''")
        assert page.locator("#q0").input_value() == "[TEST_REVISED]"
        page.once("dialog", lambda d: d.accept())
        page.evaluate("()=>{location.hash='compare'}")
        page.locator("#original").wait_for()
        assert not page.locator("textarea").count()
        page.evaluate("()=>{location.hash=''}")
    else:
        press("#next")
        assert "还没有复制" in page.locator("#warning").inner_text()
        press("#clear")
    page.locator("#start").wait_for()
    welcome(page)
    assert "[TEST" not in page.content()


def complete(browser, interrupted):
    lang = "zh" if interrupted else "en"
    size = WINDOWS[1 if interrupted else 3]
    with session(browser, size) as (page, press):
        opening = begin(page, press, lang, size[0])
        if interrupted:
            press("#pause")
            t = page.locator("video").evaluate("v=>v.currentTime")
            page.wait_for_timeout(250)
            assert page.locator("video").evaluate("v=>v.paused && v.currentTime") == t
            page.keyboard.press("Space")
            page.wait_for_function("()=>!document.querySelector('video').paused")
        page.wait_for_function("()=>document.querySelector('video').currentTime>8.3", timeout=12000)
        assert page.locator("#caption").text_content() == ""
        assert page.evaluate(BOUNDS)["top"] == opening["top"]
        page.wait_for_function("()=>document.querySelector('video').currentTime>22.5", timeout=19000)
        capture(page, "window-" + lang)
        page.wait_for_function("()=>document.querySelector('video').currentTime>27.3")
        assert not page.locator("textarea").count()
        page.wait_for_function("()=>events.some(e=>e[0]==='ended')")
        frames, events = page.evaluate("()=>[frames,events]")
        assert all(cue in {t for _, _, t in frames} for cue in CUES[lang])
        assert len([e for e in events if e[0] == "request"]) == 1 + int(interrupted)
        assert not any(e[0] == "seeking" for e in events)
        print("Full", lang, len(frames), "callbacks", events)
        notes(page, press, interrupted)
        print("Copy, reset and privacy checks passed", lang)


def compare(browser, size, language, order):
    with session(browser, size, compare=True) as (page, press):
        page.wait_for_function("()=>frames.some(f=>f[1])")
        assert page.evaluate("()=>frames.filter(f=>f[1])") == [[669, True, ""]]
        assert not page.locator("a,textarea").count()
        assert page.locator("video").evaluate("v=>v.hidden && v.muted && v.paused")
        assert page.locator("#proposal").inner_text() == "B　分句提议"
        press(f'[data-lang="{language}"]')
        for mode in order:
            page.evaluate("()=>{events.length=frames.length=openings.length=0}")
            press("#original" if mode == "A" else "#proposal")
            page.wait_for_function("()=>frames.some(f=>f[1])")
            bounds = page.evaluate(BOUNDS)
            assert bounds["ok"], bounds
            capture(page, "compare-" + language + mode)
            page.wait_for_function("()=>events.some(e=>e[0]==='pause')")
            page.wait_for_timeout(160)
            frames, events = page.evaluate("()=>[frames,events]")
            assert page.locator("video").evaluate("v=>v.paused && v.muted")
            assert page.evaluate(BOUNDS)["top"] == bounds["top"]
            assert page.locator("#take").inner_text() == mode + "　播放结束"
            assert [e for e in events if e[0] == "request"] == [["request", 22.3, False, 1, 1]]
            stop = [e[1] for e in events if e[0] == "pause"]
            assert page.evaluate("()=>openings") == [669]
            shown = [(f, t) for f, draw, t in frames if draw]
            print("F09", language, mode, "shown", len(shown), shown[0][0], shown[-1][0],
                  "last callback", frames[-1][0], "stop", stop)
            assert len(stop) == 1 and 26.39 <= stop[0] <= 26.4, stop
            assert {713, 714, 754, 755, 791} <= {f for f, _ in shown}
            for frame, text in shown:
                assert 669 <= frame <= 791
                expected = CUES[language][9] if mode == "A" else SPLIT[language][int(frame >= 714)]
                assert text == (expected if frame < 755 else ""), (mode, frame, text)
        capture(page, "stop-" + language)


def faults(browser):
    src = """const src=Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype,'src');
        Object.defineProperty(HTMLMediaElement.prototype,'src',{...src,set(value){
            src.set.call(this,'missing-test.mp4');
        }});"""
    for director in [False, True]:
        with session(browser, WINDOWS[0], director, src, missing=True) as (page, press):
            page.locator("#issue").wait_for()
            assert "无法读取" in page.locator("#reason").text_content()
            assert page.locator("#retry").is_enabled()
    duration = "Object.defineProperty(HTMLMediaElement.prototype,'duration',{get:()=>1});"
    with session(browser, WINDOWS[0], inject=duration) as (page, press):
        page.locator("#issue").wait_for()
        assert "片长" in page.locator("#reason").text_content()
    blocked = """const src=Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype,'src');
        Object.defineProperty(HTMLMediaElement.prototype,'src',{...src,set(value){
            this.preload="none"; src.set.call(this,value);
        }});"""
    with session(browser, WINDOWS[0], inject=blocked) as (page, press):
        page.locator("#issue").wait_for()
        assert "手动载入" in page.locator("#reason").inner_text()
        press("#retry")
        welcome(page)
    print("Missing files, invalid duration and deferred preload passed")


def main():
    verify(ROOT / MOVIE, LOCKED[MOVIE])
    print(ENTRY.name, sha256(ENTRY.read_bytes()).hexdigest())
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel="chrome", headless=True)
        try:
            print("Chrome", browser.version)
            short_tests(browser)
            faults(browser)
            compare(browser, WINDOWS[0], "en", "AB")
            compare(browser, WINDOWS[3], "zh", "BA")
            complete(browser, False)
            complete(browser, True)
        finally:
            browser.close()
    print("FIRST_VIEW_RESULT passed")


if __name__ == "__main__":
    main()
