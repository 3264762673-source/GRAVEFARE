(() => {
  "use strict";
  const $ = id => document.getElementById(id);
  const data = JSON.parse($("media").textContent);
  const fps = data.fps;
  const pad = (n, digits = 2) => String(n).padStart(digits, "0");
  const clock = f => [Math.floor(f / (3600 * fps)), Math.floor(f / (60 * fps)) % 60,
                      Math.floor(f / fps) % 60, f % fps].map(n => pad(n)).join(":");
  const press = (id, yes) => $(id).setAttribute("aria-pressed", String(yes));
  const buttons = ["prev", "play", "next", "scrub", "copy"];
  const isBlind = () => document.body.classList.contains("blind");
  let film, video, ready, frame, index, cue, clockHandle, receiptTimer;
  let muted = false, speed = 1;

  function pending(message) {
    $("message").textContent = message;
    $("message").hidden = !message;
    ready = false;
    buttons.forEach(id => $(id).disabled = true);
    document.querySelectorAll(".shot, .pair button").forEach(b => b.disabled = true);
  }

  function captions() {
    const lang = $("language").value;
    const track = film.tracks[lang];
    const sample = (frame + 0.5) * 1000 / fps;
    const at = track ? track.findIndex(c => c[0] <= sample && sample < c[1]) : -1;
    if (at === cue && $("caption").lang === lang) return;
    cue = at;
    $("caption").textContent = at < 0 ? "" : track[at][2];
    $("caption").lang = lang;
    $("unvoiced").hidden = !(at >= 0 && at < film.unvoiced);
  }

  function draw(n) {
    const f = Math.max(0, Math.min(film.frames - 1, n));
    if (f === frame) return;
    frame = f;
    const shot = film.shots.findIndex((s, i) => f >= s[0] && f < (film.shots[i + 1]?.[0] ?? film.frames));
    if (shot !== index) {
      index = shot;
      const [, code, name, action] = film.shots[shot];
      $("code").textContent = code;
      $("name").textContent = name;
      $("intentLabel").textContent = code + "　" + name;
      $("action").textContent = action;
      Array.from($("shots").children).forEach((b, i) => {
        b.classList.toggle("current", i === index);
        b.setAttribute("aria-current", i === index ? "step" : "false");
      });
    }
    $("time").textContent = clock(f);
    $("frame").textContent = pad(f, 3);
    $("prev").disabled = !ready || !f;
    $("next").disabled = !ready || f === film.frames - 1;
    $("scrub").value = f;
    $("scrub").setAttribute("aria-valuetext", isBlind() ? clock(f) : $("code").textContent + "，帧 " + f);
    $("line").style.setProperty("--played", (100 * f / (film.frames - 1)) + "%");
    for (const pair of $("points").getElementsByTagName("button")) {
      pair.classList.toggle("current", Number(pair.dataset.frame) === f);
    }
    captions();
  }

  function displayPlayState() {
    const playing = !video.paused;
    const text = playing ? "暂停" : "播放";
    $("playText").textContent = text;
    $("play").setAttribute("aria-label", text);
    $("playIcon").setAttribute("d", playing ? "M5 4H10V20H5ZM14 4H19V20H14Z" : "M6 3L21 12 6 21Z");
  }

  // Synchronize to presented frames during playback. Paused seeking uses sample centres.
  function stopClock() {
    if (clockHandle == null) return;
    if (video.cancelVideoFrameCallback) video.cancelVideoFrameCallback(clockHandle);
    else cancelAnimationFrame(clockHandle);
    clockHandle = null;
  }
  function follow() {
    if (video.paused || clockHandle != null) return;
    const owner = video;
    const next = (_, meta) => {
      if (video !== owner) return;
      clockHandle = null;
      if (owner.paused) return;
      if (!owner.seeking) draw(meta ? Math.round(meta.mediaTime * fps) : Math.floor(owner.currentTime * fps));
      follow();
    };
    clockHandle = video.requestVideoFrameCallback
      ? video.requestVideoFrameCallback(next) : requestAnimationFrame(next);
  }

  function seek(n) {
    if (!ready) return;
    video.pause();
    stopClock();
    draw(n);
    video.currentTime = (frame + 0.5) / fps;
    displayPlayState();
  }

  async function toggle() {
    if (!ready) return;
    if (!video.paused) {
      seek(frame);
      return;
    }
    if (video.ended || frame === film.frames - 1) seek(0);
    const owner = video;
    // A parked frame uses its centre. A full playthrough must include the audio head.
    if (frame === 0) owner.currentTime = 0;
    try {
      await owner.play();
    } catch (e) {
      if (owner !== video || e.name === "AbortError") return;
      $("message").textContent = "浏览器未能播放影片。请检查本地视频文件后重试。";
      $("message").hidden = false;
    }
  }

  function jump(f) {
    seek(f);
    const box = $("picture").getBoundingClientRect();
    if (box.top < 0 || box.bottom > innerHeight) $("deck").scrollIntoView({block:"start"});
  }

  function makeIndex() {
    $("shots").replaceChildren();
    $("line").replaceChildren();
    $("points").replaceChildren();
    $("heading").textContent = film.pairs.length ? "镜头索引" : "连续机位";
    $("runningTime").textContent = (film.frames / fps).toFixed(1) + " 秒 · " + fps + " 帧/秒";
    $("scrub").max = film.frames - 1;
    $("duration").textContent = "/ " + clock(film.frames);
    $("last").textContent = pad(film.frames - 1, 3);
    film.shots.forEach(([start, code, title], i) => {
      const end = (film.shots[i + 1]?.[0] ?? film.frames) - 1;
      const row = document.createElement("button");
      row.className = "shot";
      const id = document.createElement("b");
      id.textContent = code;
      const range = document.createElement("code");
      range.textContent = pad(start, 3) + "–" + pad(end, 3);
      row.append(id, title, range);
      row.onclick = () => jump(start);
      $("shots").append(row);
      if (start) {
        const tick = document.createElement("i");
        tick.style.left = (100 * start / (film.frames - 1)) + "%";
        $("line").append(tick);
      }
    });
    if (film.pairs.length) {
      const heading = document.createElement("h2");
      const help = document.createElement("small");
      help.textContent = "点帧号看接触瞬间";
      heading.append("敲击对照", help);
      $("points").append(heading);
      for (const [place, ...targets] of film.pairs) {
        const row = document.createElement("div");
        row.className = "pair";
        row.append(place);
        targets.forEach((n, i) => {
          const button = document.createElement("button");
          button.textContent = n;
          button.dataset.frame = n;
          button.setAttribute("aria-label", place + "，第" + (i + 1) + "下，帧 " + n);
          button.onclick = () => jump(n);
          row.append(button);
        });
        $("points").append(row);
      }
    } else {
      const title = document.createElement("h2");
      title.textContent = film.title;
      $("points").append(title);
    }
  }

  function clearReceipt() {
    clearTimeout(receiptTimer);
    $("receipt").textContent = "";
    $("manual").hidden = true;
    $("manual").value = "";
  }

  function selectFilm(ending) {
    if (video) {
      stopClock();
      video.pause();
      video.remove();
      video.removeAttribute("src");
      video.load();
    }
    clearReceipt();
    press("main", !ending);
    press("ending", ending);
    film = ending ? JSON.parse(new TextDecoder().decode(
      Uint8Array.from(atob(data.private), c => c.charCodeAt(0)))) : data.main;
    frame = index = cue = null;
    makeIndex();
    pending("");
    $("caption").textContent = "";
    $("unvoiced").hidden = true;
    $("code").textContent = $("name").textContent = "";
    $("intentLabel").textContent = $("action").textContent = "";
    $("time").textContent = "--:--:--:--";
    $("frame").textContent = "---";
    $("scrub").value = 0;
    $("scrub").removeAttribute("aria-valuetext");
    $("line").style.setProperty("--played", "0%");
    const owner = document.createElement("video");
    video = owner;
    owner.setAttribute("aria-label", film.title);
    owner.playsInline = true;
    owner.muted = muted;
    owner.defaultPlaybackRate = speed;
    owner.preload = "auto";
    owner.disablePictureInPicture = true;
    // MP4 may include native subtitles. Only the separate gutter may present text.
    const disableTracks = () => {
      for (const track of owner.textTracks) {
        if (track.mode !== "disabled") track.mode = "disabled";
      }
    };
    owner.textTracks.addEventListener("addtrack", disableTracks);
    owner.textTracks.addEventListener("change", disableTracks);
    owner.onloadedmetadata = disableTracks;
    owner.onclick = toggle;
    displayPlayState();
    owner.onloadeddata = () => {
      if (owner !== video || ready) return;
      disableTracks();
      if (Math.abs(owner.duration * fps - film.frames) > 0.5) {
        pending("影片长度与审片表不符，请核对本地剪辑版本。");
        return;
      }
      ready = true;
      owner.playbackRate = speed;
      buttons.forEach(id => $(id).disabled = false);
      document.querySelectorAll(".shot, .pair button").forEach(b => b.disabled = false);
      seek(0);
    };
    owner.onplay = () => {
      if (owner !== video) return;
      disableTracks();
      $("message").hidden = true;
      displayPlayState();
      follow();
    };
    owner.onpause = () => {
      if (owner !== video) return;
      displayPlayState();
      if (owner.paused) stopClock();
    };
    owner.onended = () => {
      if (owner === video && owner.ended) draw(film.frames - 1);
    };
    owner.onerror = () => {
      if (owner !== video) return;
      stopClock();
      pending("无法读取影片。请保留审片文件夹的完整结构，并使用支持 MP4 的浏览器打开。");
    };
    $("picture").append(owner);
    owner.src = film.src;
  }

  $("prev").onclick = () => seek(frame - 1);
  $("next").onclick = () => seek(frame + 1);
  $("play").onclick = toggle;
  $("scrub").oninput = e => seek(Number(e.target.value));
  $("language").onchange = () => { if (ready) captions(); };
  $("mute").onclick = () => {
    muted = !muted;
    video.muted = muted;
    press("mute", muted);
    $("mute").textContent = muted ? "已静音" : "静音";
  };
  function rate(value) {
    speed = value;
    video.playbackRate = speed;
    press("normal", speed === 1);
    press("slow", speed !== 1);
  }
  $("normal").onclick = () => rate(1);
  $("slow").onclick = () => rate(0.25);
  $("main").onclick = () => selectFilm(false);
  $("ending").onclick = () => selectFilm(true);
  $("blind").onclick = () => {
    document.body.classList.toggle("blind");
    const hidden = isBlind();
    $("blind").textContent = hidden ? "退出盲看" : "进入盲看";
    $("blind").title = hidden ? "显示镜头名称和动作提示" : "隐藏镜头名称和动作提示";
    if (ready) $("scrub").setAttribute("aria-valuetext", hidden ? clock(frame) : $("code").textContent + "，帧 " + frame);
    clearReceipt();
  };

  $("fullscreen").hidden = !document.fullscreenEnabled;
  $("fullscreen").onclick = async () => {
    try {
      if (document.fullscreenElement) await document.exitFullscreen();
      else await $("deck").requestFullscreen();
    } catch {
      $("fullscreen").hidden = true;
    }
  };
  document.addEventListener("fullscreenchange", () => {
    const label = document.fullscreenElement ? "退出全屏" : "全屏";
    $("fullscreen").setAttribute("aria-label", label);
    $("fullscreen").title = label;
  });

  $("copy").onclick = async () => {
    const owner = video;
    clearReceipt();
    const line = [film.title, $("code").textContent, clock(frame), "帧 " + frame].join(" · ");
    try {
      await navigator.clipboard.writeText(line);
      if (owner !== video) return;
      $("receipt").textContent = "已复制　" + line;
      receiptTimer = setTimeout(clearReceipt, 4200);
    } catch {
      if (owner !== video) return;
      $("receipt").textContent = "请手动复制　";
      $("manual").hidden = false;
      $("manual").value = line;
      $("manual").select();
    }
  };

  // Preserve native keyboard behavior on focused controls and during text selection.
  document.addEventListener("click", event => {
    if (event.detail) event.target.closest("button")?.blur();
  });
  document.addEventListener("keydown", event => {
    if (!ready || event.defaultPrevented || event.isComposing ||
        event.ctrlKey || event.altKey || event.metaKey || event.shiftKey ||
        event.target.closest("button,a,input,select,textarea,[contenteditable]")) return;
    if (event.key === " ") {
      event.preventDefault();
      if (!event.repeat) toggle();
    } else if (event.key === "ArrowLeft" || event.key === "ArrowRight") {
      event.preventDefault();
      seek(frame + (event.key === "ArrowLeft" ? -1 : 1));
    }
  });
  selectFilm(false);
})();
