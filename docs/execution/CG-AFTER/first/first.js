(() => {
  "use strict";

  const $ = id => document.getElementById(id);
  const source = JSON.parse($("source").textContent);
  const director = location.hash === "#compare";
  const fps = 30, duration = 28.3;
  const from = 22.3, to = 26.4;
  const languages = {en: "英文字幕", zh: "中文字幕", off: "无字幕"};
  const film = document.createElement("video");
  let display, opening;
  let state = "loading", language = "en", cut = "", interrupted = false;
  let presentation, clock, stopTimer, loadTimer, saved = null, writing = false;

  function ms(stamp) {
    const [h, m, s, fraction] = stamp.split(/[:,]/).map(Number);
    return ((h * 60 + m) * 60 + s) * 1000 + fraction;
  }
  function parse(srt) {
    return srt.trim().split(/\r?\n\r?\n/).map(block => {
      const [, timing, ...lines] = block.split(/\r?\n/);
      const [start, end] = timing.split(" --> ").map(ms);
      return {start, end, text: lines.join("\n")};
    });
  }
  const tracks = {en: parse(source.tracks.en), zh: parse(source.tracks.zh), off: []};
  const split = {
    en: ["Over here! By the window.", "I moved my bag."],
    zh: ["这儿！靠窗的位置。", "我把书包挪开了。"]
  };

  function caption(frame) {
    const sample = (frame + 0.5) * 1000 / fps;
    const cues = tracks[language];
    const cue = director ? cues[9] : cues.find(c => c.start <= sample && sample < c.end);
    let text = "";
    if (cue && cue.start <= sample && sample < cue.end) {
      text = cut === "B" ? split[language][sample < 23800 ? 0 : 1] : cue.text;
    }
    if ($("caption").textContent !== text) $("caption").textContent = text;
  }

  function stopUpdates() {
    if (presentation != null) film.cancelVideoFrameCallback(presentation);
    if (clock != null) cancelAnimationFrame(clock);
    clearTimeout(stopTimer);
    presentation = clock = stopTimer = null;
  }

  function updateFrame(_, info) {
    presentation = null;
    if (state !== "playing") return;
    const frame = Math.round(info.mediaTime * fps);
    if (director) {
      // Decoding can lead the audio clock by a frame. Forward only frames
      // from this shot, at source size. Keep 791 until the media clock stops.
      if (frame >= 792) return;
      if (frame >= 669) {
        display.drawImage(film, 0, 0);
        caption(frame);
      }
    } else if (!film.seeking) caption(frame);
    presentation = film.requestVideoFrameCallback(updateFrame);
  }

  // Guard every take, including replays after the native fragment has ended.
  function guard() {
    clock = null;
    if (state !== "playing") return;
    if (!film.seeking) {
      if (!film.requestVideoFrameCallback) caption(Math.floor(film.currentTime * fps));
      if (director) {
        const left = 1000 * (to - film.currentTime);
        // Allow for timer coalescing. Keep the guard inside the final frame.
        if (left <= 7) return endTake();
        if (left < 80) {
          clearTimeout(stopTimer);
          stopTimer = setTimeout(guard, left - 6);
          return;
        }
      }
    }
    clock = requestAnimationFrame(guard);
  }

  function startUpdates() {
    stopUpdates();
    if (film.requestVideoFrameCallback) presentation = film.requestVideoFrameCallback(updateFrame);
    if (director || !film.requestVideoFrameCallback) clock = requestAnimationFrame(guard);
  }

  function issue(message) {
    state = "failed";
    stopUpdates();
    clearTimeout(loadTimer);
    film.pause();
    $("retry").disabled = false;
    $("retry").textContent = "重新检查";
    $("welcome").hidden = $("stage").hidden = true;
    $("reason").textContent = message;
    $("issue").hidden = false;
  }

  function nativeTracksOff() {
    for (const track of film.textTracks) {
      if (track.mode !== "disabled") track.mode = "disabled";
    }
  }

  function allowChoice(allowed) {
    for (const button of $("actions").querySelectorAll("button")) button.disabled = !allowed;
  }

  function endTake(stopped = false) {
    if (!director || state !== "playing") return;
    state = "idle";
    stopUpdates();
    film.pause();
    film.muted = true;
    $("caption").textContent = "";
    $("take").textContent = cut + (stopped ? "　已中断" : "　播放结束");
    allowChoice(true);
  }

  function pause() {
    if (state !== "playing" || director || film.ended) return;
    state = "paused";
    interrupted = true;
    stopUpdates();
    film.pause();
    $("pause").textContent = "继续观看";
    $("pauseStatus").textContent = "已暂停";
  }

  async function play(version = "") {
    if (state !== "idle" && state !== "paused") return;
    const resume = state === "paused";
    state = "playing";
    nativeTracksOff();
    film.playbackRate = 1;
    film.muted = false;
    $("caption").lang = language === "off" ? "zh-Hans" : language;
    if (director) {
      cut = version;
      allowChoice(false);
      $("original").classList.toggle("current", version === "A");
      $("proposal").classList.toggle("current", version === "B");
      $("take").textContent = version + "　正在播放";
      // Seeking to the current frame need not emit a second callback.
      // Restore the verified first frame at the start of every take.
      if (opening) {
        display.drawImage(opening, 0, 0);
        caption(669);
      } else display.clearRect(0, 0, film.videoWidth, film.videoHeight);
      film.currentTime = from;
    } else {
      $("welcome").hidden = true;
      $("stage").hidden = false;
      if (!resume) {
        if (film.currentTime !== 0) film.currentTime = 0;
        caption(0);
      }
      $("pause").textContent = "暂停";
      $("pauseStatus").textContent = "";
    }
    startUpdates();
    try {
      await film.play();
    } catch (err) {
      if (state === "playing") issue("浏览器未能播放本地影片。请允许播放声音后重新检查。");
    }
  }

  function record() {
    const lines = ["首看记录", $("conditions").textContent];
    for (const [i, prompt] of source.questions.entries()) {
      lines.push("", prompt, $("q" + i).value);
    }
    return lines.join("\n");
  }
  function dirty() {
    return state === "notes" && [...$("questions").querySelectorAll("textarea")].some(t => t.value.length)
      && saved !== record();
  }
  function wipe() {
    saved = null;
    for (const t of document.querySelectorAll("textarea")) t.value = "";
    $("notes").replaceChildren();
  }

  function finish() {
    if (director || state !== "playing" || !film.ended) return;
    stopUpdates();
    if (!film.played.length || film.played.start(0) > .034 ||
        film.played.end(0) < duration - .034) {
      issue("影片没有从头连续播完。请核对放映设备后重新开始。");
      return;
    }
    state = "finished";
    $("stage").hidden = true;
    $("caption").textContent = "";
    film.remove();
    $("finished").hidden = false;
    $("host").onclick = showNotes;
  }

  function showNotes() {
    if (state !== "finished") return;
    state = "notes";
    $("finished").hidden = true;
    $("notes").replaceChildren($("responseForm").content.cloneNode(true));
    $("conditions").textContent = languages[language] + "　·　" + (interrupted ? "放映曾中断" : "未检测到中断");
    source.questions.forEach((prompt, i) => {
      const label = document.createElement("label");
      const number = document.createElement("span");
      number.textContent = "0" + (i + 1);
      const field = document.createElement("textarea");
      field.id = "q" + i;
      field.rows = 2;
      field.autocomplete = "off";
      field.spellcheck = false;
      field.setAttribute("autocorrect", "off");
      label.append(number, prompt, field);
      $("questions").append(label);
    });
    $("notes").hidden = false;
    window.scrollTo(0, 0);
    $("questions").oninput = () => {
      $("receipt").textContent = "";
      $("manual").value = "";
      $("manual").hidden = true;
    };
    $("copy").onclick = async () => {
      if (writing) return;
      const text = record();
      writing = true;
      $("next").disabled = $("copy").disabled = true;
      try {
        await navigator.clipboard.writeText(text);
        saved = text;
        $("receipt").textContent = dirty() ? "已复制修改前的内容，请再次复制。" : "已复制，请粘贴到主持人的记录中。";
        $("manual").value = "";
        $("manual").hidden = true;
      } catch {
        $("receipt").textContent = "浏览器未允许写入剪贴板。请手动复制下方文字。";
        $("manual").hidden = false;
        $("manual").value = record();
        $("manual").select();
      } finally {
        writing = false;
        $("next").disabled = $("copy").disabled = false;
      }
    };
    $("next").onclick = () => {
      $("warning").textContent = dirty()
        ? "最新记录可能还没有复制。清空后无法恢复，请先另行留存。"
        : "请确认已另行留存所需内容。清空后无法恢复。";
      $("confirm").showModal();
    };
    $("cancel").onclick = () => $("confirm").close();
    $("clear").onclick = () => {
      $("confirm").close();
      state = "reset";
      wipe();
      location.reload();
    };
  }

  if (director) {
    $("welcome").hidden = true;
    $("welcome").replaceChildren();
    $("stage").className = "director";
    $("stage").hidden = false;
    $("actions").replaceChildren($("director").content.cloneNode(true));
    const surface = document.createElement("canvas");
    surface.width = 1920;
    surface.height = 1080;
    surface.setAttribute("aria-label", "F09");
    $("projection").append(surface);
    display = surface.getContext("2d", {alpha: false});
    $("original").onclick = () => play("A");
    $("proposal").onclick = () => play("B");
  } else {
    $("start").onclick = () => play();
    $("pause").onclick = () => state === "paused" ? play() : pause();
    document.addEventListener("keydown", event => {
      if (event.key !== " " || event.isComposing || event.altKey || event.ctrlKey || event.metaKey ||
          event.target.closest("button,textarea,input,select,[contenteditable]")) return;
      if (state !== "playing" && state !== "paused") return;
      event.preventDefault();
      if (!event.repeat) $("pause").click();
    });
  }

  // A device can defer preload until the host explicitly requests local data.
  function delayedLoad() {
    if (state !== "loading") return;
    $("welcome").hidden = $("stage").hidden = true;
    $("reason").textContent = "浏览器还没有读到影片。请点下方按钮手动载入。";
    $("retry").textContent = "载入本地影片";
    $("issue").hidden = false;
  }
  $("retry").onclick = () => {
    if (state !== "loading") return location.reload();
    $("reason").textContent = "正在读取本地影片，请稍候。";
    $("retry").disabled = true;
    loadTimer = setTimeout(() => {
      $("retry").disabled = false;
      $("retry").textContent = "重新检查";
      issue("仍未读到影片。请核对同一文件夹中的 MP4，并用本地浏览器打开本页。");
    }, 8000);
    film.load();
  };
  for (const button of document.querySelectorAll("[data-lang]")) {
    button.onclick = () => {
      language = button.dataset.lang;
      for (const option of document.querySelectorAll("[data-lang]")) {
        option.setAttribute("aria-pressed", String(option === button));
      }
    };
  }

  // Never mount an image before its permitted start point.
  film.preload = "auto";
  film.playsInline = true;
  film.disablePictureInPicture = true;
  film.disableRemotePlayback = true;
  film.muted = director;
  film.hidden = director;
  film.setAttribute("aria-label", "短片");
  film.textTracks.addEventListener("addtrack", nativeTracksOff);
  film.textTracks.addEventListener("change", nativeTracksOff);
  film.onloadedmetadata = () => {
    nativeTracksOff();
    if (!Number.isFinite(film.duration) || Math.abs(film.duration - duration) > .001 ||
        film.videoWidth !== 1920 || film.videoHeight !== 1080) {
      issue("影片的片长或分辨率与本次放映不符。请核对本地影片版本。");
    } else if (director && (!display || !film.requestVideoFrameCallback)) {
      issue("此浏览器无法单独显示片段。请使用支持逐帧显示的新版浏览器。");
    } else if (director) {
      if (Math.abs(film.currentTime - from) > .0001) film.currentTime = from;
    } else ready();
  };
  function ready() {
    if (state === "failed" || film.readyState < (director ? 2 : 1) || film.seeking) return;
    if (director) {
      if (film.currentTime < from - .0001 || film.currentTime >= to) return;
    }
    if (state !== "loading") return;
    clearTimeout(loadTimer);
    $("issue").hidden = true;
    $("retry").disabled = false;
    $("retry").textContent = "重新检查";
    $(director ? "stage" : "welcome").hidden = false;
    nativeTracksOff();
    state = "idle";
    if (director) {
      allowChoice(true);
      $("take").textContent = "选择 A 或 B 播放";
    } else {
      $("start").querySelector("span").textContent = "开始观看";
      $("start").disabled = false;
    }
  }
  film.onloadeddata = film.oncanplay = film.onseeked = ready;
  film.onplay = () => {
    nativeTracksOff();
    if (state !== "playing") film.pause();
  };
  film.onpause = () => {
    if (!film.paused || film.ended || state !== "playing") return;
    if (director) endTake(film.currentTime < to - .04);
    else pause();
  };
  film.onended = () => director ? endTake() : finish();
  film.onerror = () => issue("无法读取本地影片。请检查同一文件夹中的 MP4 是否完整，并使用支持 MP4 的浏览器。");
  $("projection").append(film);
  loadTimer = setTimeout(delayedLoad, 3000);
  if (director && display && film.requestVideoFrameCallback) {
    function preview(_, info) {
      presentation = null;
      if (state !== "loading" && state !== "idle") return;
      if (Math.round(info.mediaTime * fps) === 669) {
        display.drawImage(film, 0, 0);
        opening = display.canvas.cloneNode();
        opening.getContext("2d", {alpha: false}).drawImage(film, 0, 0);
      } else presentation = film.requestVideoFrameCallback(preview);
    }
    presentation = film.requestVideoFrameCallback(preview);
  }
  film.src = source.movie + (director ? "#t=22.300,26.400" : "");

  document.addEventListener("visibilitychange", () => {
    if (document.hidden) director ? endTake(true) : pause();
  });
  window.addEventListener("beforeunload", event => {
    if (!dirty()) return;
    event.preventDefault();
    event.returnValue = true;
  });
  window.addEventListener("pagehide", () => { stopUpdates(); film.pause(); wipe(); });
  window.addEventListener("pageshow", event => { if (event.persisted) location.reload(); });
  window.addEventListener("hashchange", () => {
    if (director === (location.hash === "#compare")) return;
    if (dirty() && !confirm("最新记录可能还没有复制。是否清空记录并离开放映页？")) {
      history.replaceState(null, "", location.href.split("#")[0]);
      return;
    }
    state = "reset";
    wipe();
    location.reload();
  });
})();
