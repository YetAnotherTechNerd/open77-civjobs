/* Pure ASCII reusable Cyberpunk Skill Minigame Host for open77_civjobs. */
(function () {
  "use strict";

  var GAME_META = {
    grill: {
      title: "Grill / Wok Heat Calibration",
      instructions: "Hold needle inside the emerald searing band and press Lock (SPACE) after 3 seconds."
    },
    tailoring: {
      title: "Tailoring & Fit Trim Alignment",
      instructions: "Align the trim needle inside the green fit zone and press Lock (SPACE)."
    },
    cargo: {
      title: "Cargo Load & Manifest Scan",
      instructions: "Stabilize crate balance inside the target band and press Lock (SPACE)."
    },
    circuit: {
      title: "Circuit & Voltage Calibration",
      instructions: "Match grid frequency inside the target band and press Lock (SPACE)."
    },
    torch_winch: {
      title: "Torch Heat & Winch Tension",
      instructions: "Feather cable tension inside the safe band and press Lock (SPACE)."
    }
  };

  var state = {
    active: false,
    challenge: null,
    startedAt: 0,
    rafId: null,
    needlePos: 0.5,
    bandStart: 0.38,
    bandWidth: 0.22,
    durationMs: 8000,
    minSubmitMs: 3200,
    onDone: null
  };

  function el(id) {
    return document.getElementById(id);
  }

  function seededFloat(seed) {
    var x = Math.sin(Number(seed) || 1) * 10000;
    return x - Math.floor(x);
  }

  function stopLoop() {
    if (state.rafId !== null) {
      cancelAnimationFrame(state.rafId);
      state.rafId = null;
    }
  }

  function finish(score, completed) {
    if (!state.active) return;
    stopLoop();
    var ch = state.challenge;
    var elapsedSec = Math.max(0, (Date.now() - state.startedAt) / 1000);
    state.active = false;
    state.challenge = null;
    el("minigame-modal").classList.add("hidden");
    if (typeof state.onDone === "function" && ch) {
      state.onDone({
        token: ch.token,
        score: Math.round(score),
        completed: completed !== false,
        elapsedSec: elapsedSec
      });
    }
  }

  function tick() {
    if (!state.active) return;
    var elapsed = Date.now() - state.startedAt;
    var progress = Math.min(1, elapsed / state.durationMs);
    var speed = 0.0024 + seededFloat((state.challenge && state.challenge.seed) || 7) * 0.0012;
    state.needlePos = 0.5 + 0.45 * Math.sin(elapsed * speed);

    el("mg-needle").style.left = (state.needlePos * 100).toFixed(2) + "%";
    el("mg-timer-bar").style.width = ((1 - progress) * 100).toFixed(1) + "%";

    var lockBtn = el("btn-mg-lock");
    if (elapsed < state.minSubmitMs) {
      lockBtn.disabled = true;
      lockBtn.textContent = "Calibrating (" + Math.ceil((state.minSubmitMs - elapsed) / 1000) + "s)...";
    } else {
      lockBtn.disabled = false;
      lockBtn.textContent = "Lock Calibration [SPACE]";
    }

    if (progress >= 1) {
      finish(35, false);
      return;
    }
    state.rafId = requestAnimationFrame(tick);
  }

  function lockNow() {
    if (!state.active) return;
    var elapsed = Date.now() - state.startedAt;
    if (elapsed < state.minSubmitMs) return;

    var bandCenter = state.bandStart + state.bandWidth * 0.5;
    var dist = Math.abs(state.needlePos - bandCenter);
    var halfBand = state.bandWidth * 0.5;
    var score = 0;
    if (dist <= halfBand) {
      score = 75 + Math.round((1 - dist / halfBand) * 25);
    } else {
      score = Math.max(15, 70 - Math.round((dist - halfBand) * 180));
    }
    finish(score, score >= 45);
  }

  function open(challenge, onDone) {
    stopLoop();
    state.active = true;
    state.challenge = challenge;
    state.startedAt = Date.now();
    state.onDone = onDone;

    var meta = GAME_META[challenge.gameType] || GAME_META.grill;
    var r = seededFloat(challenge.seed || 42);
    state.bandWidth = 0.22;
    state.bandStart = 0.18 + r * 0.44;

    el("mg-title").textContent = meta.title;
    el("mg-instructions").textContent = meta.instructions;
    el("mg-target-band").style.left = (state.bandStart * 100).toFixed(1) + "%";
    el("mg-target-band").style.width = (state.bandWidth * 100).toFixed(1) + "%";

    var autoBtn = el("btn-mg-autopass");
    if (challenge.accessibilityMode) {
      autoBtn.classList.remove("hidden");
    } else {
      autoBtn.classList.add("hidden");
    }

    el("minigame-modal").classList.remove("hidden");
    state.rafId = requestAnimationFrame(tick);
  }

  function close() {
    stopLoop();
    state.active = false;
    state.challenge = null;
    el("minigame-modal").classList.add("hidden");
  }

  el("btn-mg-lock").addEventListener("click", lockNow);
  el("btn-mg-autopass").addEventListener("click", function () {
    finish(85, true);
  });
  el("btn-mg-cancel").addEventListener("click", function () {
    close();
    if (typeof state.onDone === "function") {
      state.onDone({ cancelled: true });
    }
  });

  window.addEventListener("keydown", function (ev) {
    if (!state.active) return;
    if (ev.code === "Space") {
      ev.preventDefault();
      lockNow();
    } else if (ev.code === "Escape") {
      ev.preventDefault();
      close();
      if (typeof state.onDone === "function") {
        state.onDone({ cancelled: true });
      }
    }
  });

  window.CivJobsMinigameHost = {
    open: open,
    close: close,
    isActive: function () { return state.active; }
  };
})();
