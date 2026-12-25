"""Disposable offline checks for the local debrief and Web journal export."""

import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

from test_campaign_dashboard import QA, TOOLS, crossing
from test_campaign_report import Synthetic
import campaign_report as review


ORIGIN = "http://127.0.0.1:17420/"
DB = "/userfs"
STORE = "FILE_DATA"
STEM = "/userfs/godot/app_userdata/脑腐清除计划 BRAINROT.EXE/field_review/run"
ROOT = TOOLS.parents[1]


def command(*args, failure=False):
    result = subprocess.run([sys.executable, "-B", str(TOOLS / "campaign_report.py"), *args],
                            capture_output=True, text=True, timeout=15, check=False)
    assert (result.returncode != 0) == failure, (result.returncode, result.stderr)
    return result.stdout


def fixture_cli(folder):
    a = crossing("a", phase="skip")
    b = Synthetic("b", "preview").ready().end().add("stop")
    sample = folder / "sample.jsonl"
    sample.write_bytes(a.open("rb").getvalue() + b'\ninvalid\n' + b.open("rb").getvalue())
    args = [sample, sample, "--channel", "test"]
    data = json.loads(command(*args, "--format", "json"))
    assert data["quality"]["bad_lines"] == 2 and data["quality"]["duplicate_rows"] == len(a.rows)
    assert data["quality"]["excluded_rows"] == 2 * len(b.rows)
    assert data["transitions"]["transit2"]["counts"]["paired"] == 1
    output = folder / "cli.html"
    command(*args, "--format", "html", "--output", output)
    original = output.read_text()
    command(*args, "--format", "html", "--output", output, failure=True)
    assert output.read_text() == original and a.run not in original
    assert "本机预览" in command(sample, "--channel", "preview", "--format", "html")
    assert "没有可玩样本" in command(sample, "--format", "html")
    return output


def check_fit(page):
    problems = page.evaluate("""() => [
      ...document.querySelectorAll('body,main,article,section,td,th,.rate,.stats,button,summary'),
    ].filter(el => el.getBoundingClientRect().width > 2 &&
                    !(el.closest('thead') && el.closest('thead').getBoundingClientRect().width <= 1) &&
                    el.scrollWidth > el.clientWidth + 2).map(el => el.tagName + '.' + el.className)""")
    assert not problems, (page.viewport_size, problems[:8])


def inspect_report(browser, folder, output, inspect):
    sample = QA / "analytics/field-review.html"
    context = browser.new_context(java_script_enabled=False, offline=True, service_workers="block")
    requests = []
    context.on("request", lambda r: requests.append(r.url))
    page = context.new_page()
    page.set_default_timeout(4000)
    page.goto(output.as_uri())
    assert page.locator("summary").count() == 10
    page.goto(sample.as_uri())
    assert page.locator(".route").is_visible() and not page.locator(".stress").is_visible()
    assert "正常推进" in page.locator(".route .board").inner_text()
    assert "1/2" in page.locator(".route .lane").nth(1).inner_text()
    assert "1/1" in page.locator(".route .lane").nth(1).inner_text()
    assert page.locator(".route .stats strong").all_inner_texts() == ["6", "5", "1", "0"]
    page.keyboard.press("Tab")
    page.keyboard.press("ArrowRight")
    assert page.locator(".stress .stats strong").all_inner_texts() == ["15", "4", "9", "0"]
    assert page.locator(".stress").is_visible() and not page.locator(".route").is_visible()
    page.keyboard.press("ArrowLeft")
    page.keyboard.press("Tab")
    page.keyboard.press("Enter")
    assert page.locator(".route details[open]").count() == 1
    page.keyboard.press("Enter")
    for name in ("route", "stress"):
        page.locator(f'label[for="{name}"]').click()
        for width in (1440, 900, 390, 320):
            page.set_viewport_size({"width": width, "height": 960})
            check_fit(page)
            if inspect and name == "route" and width in (1440, 390):
                page.evaluate("scrollTo(0,0)")
                page.screenshot(path=folder / f"route{width}.png")
        for summary in page.locator(f".{name} summary").all():
            summary.click()
        assert page.locator(f".{name} details[open]").count() == 10
        for width in (1440, 820, 768, 590, 390, 320):
            page.set_viewport_size({"width": width, "height": 900})
            check_fit(page)
        if name == "route":
            text = page.locator(".route details").nth(7).inner_text()
            assert "1.3 / 1.3" in text and "0.0 / 0.0" in text and "n=1" in text
            if inspect:
                page.set_viewport_size({"width": 1280, "height": 850})
                page.locator(".route details").nth(7).evaluate("node => node.scrollIntoView()")
                page.screenshot(path=folder / "timing.png")
    assert all(url in (output.as_uri(), sample.as_uri()) for url in requests), requests
    context.close()


# All responses are fulfilled from strings. No server is started.
def local_page(browser):
    context = browser.new_context(offline=True, service_workers="block", accept_downloads=True)
    page = context.new_page()
    page.set_default_timeout(5000)
    errors = []
    page.on("pageerror", lambda err: errors.append(str(err)))
    html = (TOOLS / "local_review.html").read_text()
    responses = {ORIGIN: html, ORIGIN + "frame": '<iframe src="/"></iframe>',
                 "http://127.0.0.1:17421/frame": f'<iframe src="{ORIGIN}"></iframe>',
                 (TOOLS / "local_review.html").as_uri(): html}

    def handle(route):
        url = route.request.url
        if url not in responses:
            errors.append("Unexpected request")
            route.abort()
            return
        route.fulfill(status=200, body=responses[url], content_type="text/html; charset=utf-8")

    context.route("**/*", handle)
    context.add_init_script("""
      window.probes = [];
      for (let [proto, name] of [[IDBFactory.prototype,"databases"], [IDBFactory.prototype,"open"],
        [IDBDatabase.prototype,"transaction"], [IDBObjectStore.prototype,"get"],
        [IDBObjectStore.prototype,"put"], [IDBObjectStore.prototype,"delete"],
        [IDBObjectStore.prototype,"getAll"], [IDBObjectStore.prototype,"openCursor"]]) {
        const orig = proto[name];
        if(!orig) continue;
        proto[name] = function(...args) {
          if (!window.seeding) probes.push([name,...args]);
          return orig.apply(this,args);
        };
      }
    """)
    page.goto(ORIGIN)
    assert not page.evaluate("navigator.onLine") and not page.evaluate("probes.length")
    return context, page, errors


def populate(page, kind, trail):
    page.evaluate("""async ([kind,trail]) => {
      window.seeding = true;
      await new Promise((resolve,reject) => {
        const open = indexedDB.open('/userfs', 4);
        open.onupgradeneeded = () => open.result.createObjectStore(kind === "other" ? "other" : "FILE_DATA");
        open.onerror = () => reject("seed open");
        open.onsuccess = () => {
          const db = open.result;
          if (kind === "other") { db.close(); resolve(); return; }
          const tx = db.transaction('FILE_DATA','readwrite');
          const store = tx.objectStore('FILE_DATA');
          const encoder = new TextEncoder();
          const project = '/userfs/godot/app_userdata/脑腐清除计划 BRAINROT.EXE';
          const put = (i, contents) => store.put({contents,mode:33188},project+'/field_review/run'+i+'.jsonl');
          const good = encoder.encode(trail+'\\n');
          if (kind === "bad" || kind === "partial") {
            put(0, "not a byte array");
            put(1, new Uint8Array(524289));
            put(2, new Uint8Array([0xff,0x0a]));
            put(3, encoder.encode('{"not":"allowed"}\\n'));
            put(5, encoder.encode("x".repeat(8192)+"\\n"));
            const row = JSON.parse(trail.split("\\n")[0]);
            put(6,encoder.encode([
              JSON.stringify({...row,extra:"not-allowed"}),
              JSON.stringify(row).replace('"seq":1','"seq":1,"seq":1'),
              JSON.stringify({...row,combat:{shots:2,unknown:123}}),
              JSON.stringify({...row,channel:"other"})
            ].join("\\n")+"\\n"));
          }
          if (kind === 'partial') put(4, encoder.encode(trail+'\\n{"incomplete":'));
          if (kind === "good") {
            put(0,good);
            put(7,good.buffer);
          }
          if (kind === "first" || kind === "running") put(0,good);
          put(8,good);
          // Neither the old guessed location nor a sibling project's files belong to this game.
          store.put({contents:good},'/userfs/field_review/run0.jsonl');
          store.put({contents:good},'/userfs/godot/app_userdata/Other/field_review/run0.jsonl');
          store.put({contents:good},'/userfs/unrelated');
          tx.onerror = () => reject("seed write");
          tx.oncomplete = () => { db.close(); resolve(); };
        };
      });
      window.seeding = false;
    }""", [kind, trail])


def read_click(page):
    page.locator("#read").click()
    page.locator("#read:enabled").wait_for()


def inspect_export(browser, folder, inspect):
    context, page, errors = local_page(browser)
    for frame in (ORIGIN + "frame", "http://127.0.0.1:17421/frame"):
        page.goto(frame)
        assert page.frame_locator("iframe").locator("#read").is_disabled() and not errors
        assert not page.frames[-1].evaluate("probes.length")
    page.goto(ORIGIN)
    read_click(page)
    assert page.evaluate("probes") == [["databases"]]
    assert "未找到" in page.inner_text("#status") and page.is_disabled("#save")
    page.evaluate("() => { indexedDB.databases=async()=>[{name:'/userfs'}] }")
    read_click(page)
    page.goto(ORIGIN)
    assert page.evaluate("indexedDB.databases().then(rows=>rows.length)") == 0
    page.evaluate("() => { indexedDB.databases = async()=>{throw new Error('disabled')} }")
    read_click(page)
    assert page.is_disabled("#save") and "无法读取" in page.inner_text("#status")
    page.add_init_script("Object.defineProperty(IDBFactory.prototype,'databases',{value:undefined})")
    page.goto(ORIGIN)
    assert page.is_disabled("#read") and "没有可用" in page.inner_text("#status")
    page.goto((TOOLS / "local_review.html").as_uri())
    assert page.is_disabled("#read") and "已停用" in page.inner_text("#status")
    assert not errors, errors
    context.close()

    trail = crossing("f", phase="skip")
    trail.rows[6].update(combat={"shots": 5, "hits": 7}, fire={"rail": 3},
                         route={"valve_first": "high", "weight": False})
    running = Synthetic("4").ready()
    running.rows[-1]["control"] = "touch"
    running.add("action", action="attack", active=3).add("step", step="d54_m1_gallery", active=5).end("menu")
    for kind in ("other", "empty", "bad", "partial", "first", "running", "good"):
        context, page, errors = local_page(browser)
        await_keys = [["databases"], ["open", DB]]
        sample = running if kind == "running" else trail
        populate(page, kind, sample.open("rb").getvalue().decode())
        if kind in ("first", "running"):
            page.set_viewport_size({"width": 844, "height": 390})
            page.goto(ORIGIN)
            check_fit(page)
        assert page.evaluate("probes") == [] and page.is_disabled("#save")
        read_click(page)
        if kind != "other":
            await_keys += [["transaction", STORE, "readonly"]] + [["get", f"{STEM}{i}.jsonl"] for i in range(8)]
        assert page.evaluate("probes") == await_keys
        assert sample.run not in page.inner_text("body") and not errors, errors
        if kind in ("other", "empty", "bad"):
            assert page.is_disabled("#save")
            expected = {"other": "无法读取", "empty": "没有本游戏日志", "bad": "没有可导出"}
            assert expected[kind] in page.inner_text("#status")
        else:
            assert not page.is_disabled("#save")
            if kind == "first":
                assert "找到 1 份" in page.inner_text("#summary")
            if kind == "running":
                assert "会话尚未闭合" in page.inner_text("#status") and "不完整 1 份" in page.inner_text("#summary")
            elif kind == "partial":
                assert "缺口" in page.inner_text("#status")
                assert "跳过 8 行" in page.inner_text("#summary") and "不可读 2 份" in page.inner_text("#summary")
            else:
                assert "已就绪" in page.inner_text("#status")
            for width in (1100, 390, 320):
                page.set_viewport_size({"width": width, "height": 900})
                check_fit(page)
                if inspect and width == 390 and kind == "good":
                    page.evaluate("() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))")
                    page.screenshot(path=folder / "export.png", full_page=True)
            page.click("#clear")
            assert page.is_disabled("#save")
            read_click(page)
            with page.expect_download() as handle:
                page.click("#save")
            download = handle.value
            assert download.suggested_filename == "gravefare-review.jsonl"
            dest = folder / f"{kind}.jsonl"
            download.save_as(dest)
            rows = [json.loads(line) for line in dest.read_text().splitlines()]
            assert rows == sample.rows * (2 if kind == "good" else 1)
            assert all(review.valid(row) for row in rows)
            report = json.loads(command(dest, "--channel", "test", "--format", "json"))
            if kind == "running":
                assert report["quality"]["unclosed"] == 1 and report["quality"]["open_attempts"] == 0
                assert report["chapters"][0]["ends"] == {"menu": 1}
                assert report["chapters"][0]["by_control"]["touch"]["ready"] == 1
            else:
                assert report["chapters"][1]["ready"] == 1
                assert report["transitions"]["transit2"]["counts"]["skip"] == 1
            assert report["quality"]["duplicate_rows"] == (10 if kind == "good" else 0)
            assert sample.run not in command(dest, "--channel", "test", "--format", "html")
            assert page.is_disabled("#save") and not errors, errors
        context.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--inspect", action="store_true", help="Pause for local visual checks before cleanup")
    parser.add_argument("--attempt", choices=("01", "02", "web-02"), default="01")
    args = parser.parse_args()
    name = "metrics-web-02" if args.attempt == "web-02" else f"debrief-{args.attempt}"
    folder = ROOT / "tmp/checks/CG-TRANSIT-1226" / name
    assert (ROOT / "tmp/.gdignore").is_file() and folder == folder.resolve()
    folder.mkdir(parents=True)
    os.environ["TMPDIR"] = str(folder)
    try:
        output = fixture_cli(folder)
        with sync_playwright() as playwright:
            options = {} if Path(playwright.chromium.executable_path).is_file() else {"channel": "chrome"}
            browser = playwright.chromium.launch(
                headless=True, downloads_path=folder, env=dict(os.environ, HOME=str(folder)), **options)
            try:
                inspect_report(browser, folder, output, args.inspect)
                inspect_export(browser, folder, args.inspect)
                print("FIELD_DASHBOARD_BROWSER_OK", browser.version, flush=True)
            finally:
                browser.close()
        if args.inspect:
            input("Screens ready. Press Enter after review to clean up. ")
    finally:
        shutil.rmtree(folder)
        assert not folder.exists()


if __name__ == "__main__":
    main()
