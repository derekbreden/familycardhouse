// Family Card House — Always-On Interactive Live Demo Table
//
// Served at https://demo.familycardhouse.com/ (and /join/*) as well as /v1/demo.
// Zero-account, zero-login interactive showcase of all six house games with embedded
// audio/video layout controls and live `window.__FCH_NATIVE_PREFS__` synchronization.
// Contains zero external purchase/checkout links or pricing copy.

import icon from "./icon.mjs";

export function renderLiveDemoHtml() {
  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#0d493f">
  <link rel="icon" type="image/svg+xml" href="${icon}">
  <title>Family Card House · Live Demo Table</title>
  <style>
    :root {
      --ink: #153e36;
      --felt: #0d493f;
      --felt-hi: #165e51;
      --felt-lo: #082f28;
      --paper: #faf6e9;
      --cream: #fff5d7;
      --card-bg: #fffbef;
      --red: #aa342c;
      --gold: #e1bd78;
      --edge: #d4c9af;
      --muted: #4b6962;
      --heart: #aa342c;
      --diamond: #aa342c;
      --club: #153e36;
      --spade: #153e36;
      --card-scale: 1.08;
      --book: "Iowan Old Style", "Palatino Linotype", Palatino, Georgia, serif;
    }

    :root[data-index-size="standard"] { --card-scale: 0.96; }
    :root[data-index-size="large"] { --card-scale: 1.1; }
    :root[data-index-size="extra_large"] { --card-scale: 1.24; }
    :root[data-high-contrast="true"] {
      --card-bg: #ffffff;
      --heart: #b71c1c;
      --diamond: #0d47a1;
      --club: #1b5e20;
      --spade: #0d1114;
    }

    * { box-sizing: border-box; }
    html, body {
      margin: 0;
      padding: 0;
      min-height: 100%;
      background: var(--paper);
      color: var(--ink);
      font: 16px/1.45 system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    }

    h1, h2, h3, h4 {
      margin: 0;
      font-family: var(--book);
      letter-spacing: -0.025em;
      line-height: 1.15;
    }

    .hidden { display: none !important; }
    .muted { color: var(--muted); font-size: 0.88rem; }

    .btn, .pill {
      font: inherit;
      cursor: pointer;
      border-radius: 10px;
      border: 1px solid var(--edge);
      background: var(--card-bg);
      color: var(--ink);
      padding: 8px 13px;
      font-weight: 600;
      touch-action: manipulation;
      transition: transform 110ms ease, background 120ms ease;
    }
    .btn:active, .pill:active { transform: translateY(1px); }
    .btn.primary { background: var(--felt); color: var(--cream); border-color: var(--felt); }
    .btn.gold { background: var(--gold); color: var(--ink); border-color: var(--gold); }
    .btn.accent { background: var(--red); color: #fff; border-color: var(--red); }
    .btn.subtle { background: transparent; color: var(--cream); border-color: rgba(225, 189, 120, 0.55); }
    .btn.subtle-dark { background: transparent; color: var(--ink); border-color: var(--edge); }
    .btn:disabled { opacity: 0.45; cursor: not-allowed; }
    .pill { font-size: 0.82rem; padding: 5px 11px; border-radius: 999px; }
    .pill[aria-pressed="true"] { background: var(--felt); color: var(--cream); border-color: var(--gold); }

    /* Topbar */
    .topbar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      flex-wrap: wrap;
      padding: 10px 16px;
      background: var(--felt);
      color: var(--cream);
      border-bottom: 1px solid var(--gold);
    }

    .brand { display: flex; align-items: center; gap: 10px; }
    .brand-mark { flex: none; border-radius: 22%; }
    .brand-text strong { font-family: var(--book); font-size: 1.12rem; display: block; }
    .badge { font-size: 0.75rem; color: var(--gold); }
    .topbar-actions { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }

    /* Video hangout dock */
    .video-dock {
      background: var(--felt-lo);
      color: var(--cream);
      padding: 8px 16px 10px;
      border-bottom: 1px solid rgba(225, 189, 120, 0.35);
    }
    .video-controls {
      display: flex;
      align-items: center;
      gap: 6px;
      flex-wrap: wrap;
      margin-bottom: 8px;
    }
    .video-note { margin-left: auto; font-size: 0.78rem; color: rgba(255, 245, 215, 0.78); }
    .video-grid {
      display: flex;
      gap: 8px;
      overflow-x: auto;
      padding-bottom: 2px;
      align-items: center;
    }
    .video-tile {
      position: relative;
      flex: 0 0 auto;
      width: 148px;
      aspect-ratio: 4 / 3;
      border-radius: 12px;
      background: radial-gradient(circle at 50% 35%, #165549, #09251f);
      border: 1.5px solid rgba(225, 189, 120, 0.48);
      display: grid;
      grid-template: minmax(0, 1fr) auto / minmax(0, 1fr);
      place-items: center;
      overflow: hidden;
    }
    .video-tile.speaking {
      border-color: #ffd67a;
      box-shadow: 0 0 0 2px rgba(255, 214, 122, 0.35);
    }
    .video-tile.cam-off { background: #0a201b; }
    .video-avatar {
      width: 40px;
      height: 40px;
      border-radius: 50%;
      background: rgba(225, 189, 120, 0.2);
      border: 1px solid rgba(225, 189, 120, 0.65);
      color: var(--gold);
      display: grid;
      place-items: center;
      font-family: var(--book);
      font-size: 1.15rem;
      font-weight: 700;
    }
    .video-label {
      grid-row: 2;
      width: 96px;
      max-width: 100%;
      padding: 3px 6px;
      border-radius: 8px 8px 0 0;
      background: rgba(3, 18, 15, .82);
      color: var(--cream);
      font: 600 max(var(--player-name-min, 12px), calc(16px * var(--player-name-scale, 1)))/1.2 system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
      text-align: center;
      white-space: nowrap;
      pointer-events: none;
    }
    .video-state { position: absolute; top: 3px; right: 5px; color: #cadcd6; font-size: .7rem; }

    .video-dock[data-layout="audio_only"] .video-tile {
      width: auto;
      aspect-ratio: auto;
      padding: 5px 10px;
      border-radius: 999px;
      display: inline-flex;
      gap: 6px;
    }
    .video-dock[data-layout="audio_only"] .video-avatar { width: 22px; height: 22px; font-size: 0.72rem; }
    .video-dock[data-layout="audio_only"] .video-label { padding: 0; background: transparent; }
    .video-dock[data-layout="audio_only"] .video-state { position: static; }

    .layout-shell {
      width: min(1160px, 96vw);
      margin: 14px auto 26px;
      display: grid;
      gap: 14px;
    }

    .layout-shell.side-dock {
      grid-template-columns: 1fr;
    }
    @media (min-width: 860px) {
      .layout-shell.side-dock {
        grid-template-columns: 196px 1fr;
        align-items: start;
      }
      .layout-shell.side-dock .side-video-column {
        display: grid;
        gap: 8px;
      }
    }

    /* Game selector tabs */
    .game-tabs {
      display: flex;
      flex-wrap: wrap;
      gap: 8px;
      align-items: center;
    }
    .game-tab {
      border: 1.5px solid var(--edge);
      background: var(--card-bg);
      color: var(--ink);
      border-radius: 999px;
      padding: 7px 14px;
      font: inherit;
      font-size: 0.9rem;
      font-weight: 650;
      cursor: pointer;
    }
    .game-tab.active {
      background: var(--felt);
      color: var(--cream);
      border-color: var(--gold);
      box-shadow: 0 2px 10px rgba(13, 73, 63, 0.22);
    }

    .prefs-banner {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      flex-wrap: wrap;
      padding: 9px 14px;
      border-radius: 14px;
      background: #fff9e7;
      border: 1px solid var(--gold);
      font-size: 0.84rem;
    }

    /* Green felt table */
    .game-root {
      border-radius: 22px;
      padding: clamp(14px, 2.5vw, 24px);
      color: var(--cream);
      background: radial-gradient(ellipse at 50% 38%, var(--felt-hi), transparent 78%), var(--felt);
      box-shadow: inset 0 0 0 6px var(--felt), inset 0 0 0 7px rgba(225, 189, 120, 0.52), 0 10px 24px rgba(6, 31, 26, 0.22);
      min-height: 430px;
    }

    .fch-panel {
      background: rgba(7, 44, 37, 0.72);
      border: 1px solid rgba(225, 189, 120, 0.36);
      border-radius: 14px;
      padding: 12px 14px;
    }
    .fch-panel + .fch-panel { margin-top: 12px; }
    .fch-row { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; }
    .fch-between { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 8px; }

    /* Playing cards */
    .fch-hand {
      display: flex;
      flex-wrap: wrap;
      justify-content: center;
      gap: 10px;
      margin-top: 14px;
    }

    .fch-card {
      position: relative;
      width: calc(64px * var(--card-scale));
      aspect-ratio: 5 / 7;
      border-radius: 9px;
      border: 1.5px solid rgba(225, 189, 120, 0.55);
      padding: 4px;
      background: var(--card-bg);
      box-shadow: 0 3px 8px rgba(4, 29, 23, 0.42);
      display: grid;
      place-items: center;
      font-family: var(--book);
      font-weight: 700;
      cursor: default;
      user-select: none;
      transition: transform 110ms ease, box-shadow 110ms ease;
    }
    .fch-card.compact { width: calc(54px * var(--card-scale)); }
    .fch-card.suit-hearts { color: var(--heart); }
    .fch-card.suit-diamonds { color: var(--diamond); }
    .fch-card.suit-clubs { color: var(--club); }
    .fch-card.suit-spades { color: var(--spade); }
    :root[data-high-contrast="true"] .fch-card { border-width: 2px; border-color: currentColor; }

    .fch-card.playable {
      cursor: pointer;
      border: 2px solid var(--gold);
    }
    .fch-card.playable:hover,
    .fch-card.selected {
      transform: translateY(-7px);
      box-shadow: 0 0 0 2.5px var(--gold), 0 8px 16px rgba(4, 29, 23, 0.55);
    }
    .fch-card .tl, .fch-card .br {
      position: absolute;
      font-size: calc(0.84rem * var(--card-scale));
      line-height: 0.92;
      text-align: center;
    }
    .fch-card .tl { top: 4px; left: 5px; }
    .fch-card .br { bottom: 4px; right: 5px; transform: rotate(180deg); }
    .fch-card .tl small, .fch-card .br small { display: block; font-size: 0.78em; }
    .fch-card .pip { font-size: calc(1.45rem * var(--card-scale)); font-weight: 400; line-height: 1; }
    .fch-card.compact .tl, .fch-card.compact .br { font-size: calc(0.72rem * var(--card-scale)); }
    .fch-card.compact .pip { font-size: calc(1.18rem * var(--card-scale)); }

    .slot-placeholder {
      width: calc(54px * var(--card-scale));
      aspect-ratio: 5 / 7;
      border-radius: 9px;
      border: 1.5px dashed rgba(225, 189, 120, 0.45);
      display: grid;
      place-items: center;
      font-size: 0.72rem;
      color: rgba(255, 245, 215, 0.68);
    }

    /* Pitch opponents grid */
    .pitch-seats {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 10px;
      margin: 12px 0;
    }
    @media (min-width: 600px) {
      .pitch-seats { grid-template-columns: repeat(4, minmax(0, 1fr)); }
    }
    .pitch-seat {
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 6px;
      padding: 10px 8px;
      border-radius: 12px;
      background: rgba(0, 0, 0, 0.16);
    }
    .partner-badge {
      font-size: 0.68rem;
      padding: 1px 7px;
      border-radius: 999px;
      background: var(--gold);
      color: var(--ink);
      font-weight: 700;
    }

    /* 15x15 Tiles board */
    .tiles-board {
      display: grid;
      grid-template-columns: repeat(15, minmax(17px, 27px));
      gap: 2px;
      justify-content: center;
      margin: 10px auto;
      overflow-x: auto;
      padding: 4px;
    }
    .tiles-cell {
      aspect-ratio: 1;
      border-radius: 4px;
      border: 1px solid rgba(225, 189, 120, 0.28);
      background: #0b3c33;
      display: grid;
      place-items: center;
      font-size: 9px;
      font-weight: 700;
      color: #d8c8a2;
      cursor: pointer;
      position: relative;
      padding: 0;
    }
    .tiles-cell.tw { background: #7d2521; color: #ffe8d6; }
    .tiles-cell.dw { background: #9b5a34; color: #fff5e1; }
    .tiles-cell.tl { background: #1e4d7a; color: #e2f1ff; }
    .tiles-cell.dl { background: #2d6f67; color: #e2fff8; }
    .tiles-cell.has-tile {
      background: #f5e2b3;
      color: #1d2a22;
      border-color: #b4924c;
      font-size: 14px;
      font-family: var(--book);
    }
    .tiles-cell.pending-tile { box-shadow: 0 0 0 2px #ffcf66; }
    .tiles-cell .pts { position: absolute; right: 2px; bottom: 0; font-size: 7px; font-family: system-ui; }
    .tile-rack { display: flex; justify-content: center; gap: 7px; margin-top: 10px; flex-wrap: wrap; }
    .tile-piece {
      width: calc(42px * var(--card-scale));
      height: calc(42px * var(--card-scale));
      border-radius: 7px;
      border: 1.5px solid #b4924c;
      background: #f5e2b3;
      color: #1d2a22;
      font: 700 19px / 1 var(--book);
      position: relative;
      cursor: pointer;
      display: grid;
      place-items: center;
    }
    .tile-piece.selected { transform: translateY(-6px); box-shadow: 0 0 0 2.5px var(--gold); }
    .tile-piece .pts { position: absolute; right: 4px; bottom: 2px; font-size: 10px; font-family: system-ui; }

    /* Rolling Green circle arena */
    .wash-arena {
      position: relative;
      width: min(360px, 80vw);
      aspect-ratio: 1;
      margin: 12px auto;
      border-radius: 50%;
      background: radial-gradient(circle, #186557, #0a382f 75%);
      border: 3px solid var(--gold);
      overflow: hidden;
      touch-action: none;
      cursor: grab;
    }
    .wash-arena:active { cursor: grabbing; }
    .wash-card {
      position: absolute;
      width: 24px;
      height: 34px;
      border-radius: 4px;
      background: repeating-linear-gradient(45deg, #1b5e4e, #1b5e4e 4px, #124438 4px, #124438 8px);
      border: 1px solid rgba(225, 189, 120, 0.8);
      transform-origin: center center;
      pointer-events: none;
      transition: left 90ms ease-out, top 90ms ease-out, transform 90ms ease-out;
    }

    /* Cribbage 121-hole track */
    .crib-track { display: grid; gap: 8px; }
    .crib-lane {
      display: grid;
      grid-template-columns: minmax(82px, 118px) 1fr 62px;
      align-items: center;
      gap: 10px;
      font-size: 0.88rem;
    }
    .crib-bar {
      height: 16px;
      border-radius: 999px;
      background: #072a23;
      border: 1px solid rgba(225, 189, 120, 0.55);
      overflow: hidden;
    }
    .crib-fill {
      height: 100%;
      background: linear-gradient(90deg, #c99d4e, #f1d48a);
      transition: width 220ms ease;
    }

    /* Setup modal */
    dialog.modal {
      border: 1.5px solid var(--gold);
      border-radius: 18px;
      padding: 0;
      width: min(500px, 92vw);
      background: var(--paper);
      color: var(--ink);
      box-shadow: 0 20px 50px rgba(0, 0, 0, 0.45);
    }
    dialog.modal::backdrop { background: rgba(5, 28, 23, 0.68); }
    .modal-head {
      display: flex;
      justify-content: space-between;
      align-items: center;
      padding: 14px 18px;
      border-bottom: 1px solid var(--edge);
    }
    .modal-body {
      padding: 16px 18px 20px;
      display: grid;
      gap: 12px;
    }
    .prefs-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
    .prefs-grid label { display: flex; flex-direction: column; gap: 4px; font-size: 0.86rem; font-weight: 650; }
    .prefs-grid input[type="text"], .prefs-grid select {
      font: inherit;
      padding: 8px 10px;
      border-radius: 8px;
      border: 1px solid var(--edge);
      background: #fff;
      color: var(--ink);
    }
    .prefs-grid #pName {
      width: 96px;
      height: 44px;
      padding: 0 4px;
      text-align: center;
      font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
      font-size: var(--player-name-min, 16px);
      font-weight: 600;
      line-height: 1.2;
      transition: font-size 140ms ease, border-color 140ms ease, box-shadow 140ms ease;
    }
    .prefs-grid #pName.is-tock {
      border-right-color: var(--gold);
      box-shadow: inset -3px 0 0 var(--gold);
    }
    @media (prefers-reduced-motion: reduce) {
      .prefs-grid #pName { transition: none; }
    }
    .prefs-grid .check-row {
      flex-direction: row;
      align-items: center;
      gap: 8px;
      grid-column: 1 / -1;
    }

    footer.demo-footer {
      text-align: center;
      padding: 12px 16px 24px;
      font-size: 0.82rem;
      color: var(--muted);
    }

    @media (max-width: 640px) {
      .prefs-grid { grid-template-columns: 1fr; }
      .tiles-board { grid-template-columns: repeat(15, minmax(16px, 22px)); }
    }
  </style>
</head>
<body>
  <header class="topbar">
    <div class="brand">
      <img class="brand-mark" width="38" height="38" src="${icon}" alt="">
      <div class="brand-text">
        <strong>Family Card House · Live Demo Table</strong>
        <span class="badge">Always open · 5 seats · No account needed</span>
      </div>
    </div>
    <div class="topbar-actions">
      <button type="button" class="btn subtle" id="btnMySetup">My Setup</button>
    </div>
  </header>

  <section id="videoDock" class="video-dock" data-layout="top_strip" aria-label="Family audio and video controls">
    <div class="video-controls">
      <button type="button" class="pill" id="vcMic" aria-pressed="true">Mic on</button>
      <button type="button" class="pill" id="vcCam" aria-pressed="true">Camera on</button>
      <button type="button" class="pill" id="vcAudioOnly" aria-pressed="false">Audio only</button>
      <button type="button" class="pill" id="vcOtherCall" aria-pressed="false">On another call</button>
      <button type="button" class="pill" id="vcLayout">Layout: Top strip</button>
      <span class="video-note" id="vcStatusNote">Sample table preview · local audio/video stays private</span>
    </div>
    <div id="videoGrid" class="video-grid"></div>
  </section>

  <div class="layout-shell" id="layoutShell">
    <div class="game-tabs" id="gameTabs" role="tablist" aria-label="Choose a house game"></div>

    <div class="prefs-banner">
      <span id="prefsSummary">Setup: Right-handed · Large cards · Trump first</span>
      <button type="button" class="btn subtle-dark" id="btnBannerSetup" style="padding:5px 11px;font-size:0.82rem">Adjust Setup</button>
    </div>

    <main id="gameRoot" class="game-root" aria-live="polite"></main>
  </div>

  <footer class="demo-footer">
    Family Card House · Interactive six-game sample table · Your personal setup stays on this device
  </footer>

  <dialog id="setupModal" class="modal">
    <form method="dialog" class="modal-head">
      <h2>My Setup</h2>
      <button type="submit" class="btn subtle-dark">Done</button>
    </form>
    <div class="modal-body">
      <p class="muted" style="margin:0">Personal preferences stay on your device across every house you visit without changing anyone’s house rules.</p>
      <div class="prefs-grid">
        <label style="grid-column:1 / -1">Your name at the table
          <input id="pName" type="text" spellcheck="false" autocomplete="given-name" placeholder="Your name">
        </label>
        <label>Handedness
          <select id="pHand">
            <option value="right">Right-handed</option>
            <option value="left">Left-handed</option>
          </select>
        </label>
        <label>Card sorting
          <select id="pSort">
            <option value="trump_first">Trump first</option>
            <option value="suit_then_rank">Suit, then rank</option>
            <option value="rank_then_suit">Rank, then suit</option>
            <option value="manual">Manual</option>
          </select>
        </label>
        <label>Card &amp; tile size
          <select id="pSize">
            <option value="standard">Standard</option>
            <option value="large">Large</option>
            <option value="extra_large">Extra large</option>
          </select>
        </label>
        <label>Video layout
          <select id="pLayout">
            <option value="top_strip">Top strip</option>
            <option value="side_dock">Side dock</option>
            <option value="floating_tiles">Floating tiles</option>
            <option value="audio_only">Audio only</option>
            <option value="external_call">On another call</option>
          </select>
        </label>
        <label class="check-row"><input id="pContrast" type="checkbox"> High-contrast 4-color suits</label>
      </div>
    </div>
  </dialog>

  <script>
    (function () {
      "use strict";

      var DEFAULT_PREFS = {
        display_name: "",
        handedness: "right",
        card_sort: "trump_first",
        index_size: "large",
        high_contrast: false,
        video_layout: "top_strip",
        auto_join_audio: true,
        auto_join_camera: true,
        prefer_low_bandwidth: false
      };

      var SUIT_SYM = { hearts: "♥", diamonds: "♦", clubs: "♣", spades: "♠" };
      var SUIT_ORDER = { spades: 1, hearts: 2, clubs: 3, diamonds: 4 };
      var GAMES = [
        { id: "pitch", label: "Pitch" },
        { id: "tiles", label: "Tiles" },
        { id: "rolling_green", label: "Rolling Green Shuffle" },
        { id: "nerts", label: "Nerts" },
        { id: "cribbage", label: "Cribbage" },
        { id: "bridge", label: "Bridge" }
      ];

      var activeGame = "pitch";
      var prefs = Object.assign({}, DEFAULT_PREFS);
      var mediaState = { mic: true, cam: true, audioOnly: false, otherCall: false, layout: "top_strip" };

      function readInitialPrefs() {
        var nativePrefs = window.__FCH_NATIVE_PREFS__;
        if (nativePrefs && typeof nativePrefs === "object") {
          prefs = Object.assign({}, DEFAULT_PREFS, nativePrefs);
        } else {
          try {
            var stored = localStorage.getItem("fch_demo_prefs_v1");
            if (stored) prefs = Object.assign({}, DEFAULT_PREFS, JSON.parse(stored));
          } catch (_e) {}
        }
        mediaState.mic = prefs.auto_join_audio !== false;
        mediaState.cam = prefs.auto_join_camera !== false;
        mediaState.layout = prefs.video_layout || "top_strip";
        mediaState.audioOnly = mediaState.layout === "audio_only";
        mediaState.otherCall = mediaState.layout === "external_call";
      }

      var PLAYER_NAME_INK_WIDTH = 72;
      var PLAYER_NAME_TIERS = [
        { tier: 1, size: 16, ratio: 1 },
        { tier: 2, size: 12, ratio: 0.75 }
      ];
      var PLAYER_NAME_FONT = 'system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif';
      var _nameMeasureCtx = null;
      function measureNamePx(text, sizePx) {
        if (!_nameMeasureCtx) {
          var c = document.createElement("canvas");
          _nameMeasureCtx = c && c.getContext ? c.getContext("2d") : null;
        }
        if (_nameMeasureCtx) {
          _nameMeasureCtx.font = "600 " + sizePx + "px " + PLAYER_NAME_FONT;
          return _nameMeasureCtx.measureText(String(text || "")).width;
        }
        return Array.from(String(text || "")).length * sizePx * 0.56;
      }
      function normalizeNameLive(raw) {
        var clean = "";
        var prevSpace = false;
        for (var i = 0; i < String(raw || "").length; i++) {
          var ch = String(raw || "")[i];
          var code = ch.charCodeAt(0);
          if (code < 32 || code === 127) continue;
          if (/\\s/.test(ch)) {
            if (!clean.length || prevSpace) continue;
            clean += " ";
            prevSpace = true;
          } else {
            clean += ch;
            prevSpace = false;
          }
        }
        return clean;
      }
      function evaluateName(raw) {
        var text = normalizeNameLive(raw);
        var w1 = measureNamePx(text, 16);
        if (w1 <= PLAYER_NAME_INK_WIDTH + 0.05) {
          return { text: text, tier: 1, size: 16, ratio: 1, fits: true };
        }
        var w2 = measureNamePx(text, 12);
        return { text: text, tier: 2, size: 12, ratio: 0.75, fits: w2 <= PLAYER_NAME_INK_WIDTH + 0.05 };
      }
      function clampNameTyping(raw) {
        var norm = normalizeNameLive(raw);
        if (evaluateName(norm).fits) return norm;
        var out = "";
        var chars = Array.from(norm);
        for (var i = 0; i < chars.length; i++) {
          var next = out + chars[i];
          if (measureNamePx(next, 12) <= PLAYER_NAME_INK_WIDTH + 0.05) out = next;
          else break;
        }
        return out.replace(/\\s+$/, "");
      }
      function sanitizePlayerName(raw) {
        return clampNameTyping(raw).trim();
      }
      function applyNameSizing(el, raw) {
        if (!el) return;
        var info = evaluateName(raw);
        el.style.setProperty("--player-name-min", info.size + "px");
        el.style.setProperty("--player-name-scale", String(info.ratio));
        el.dataset.nameTier = String(info.tier);
      }

      function playerName() {
        return sanitizePlayerName(prefs.display_name) || "You";
      }

      function rankLabel(r) {
        return r === 14 ? "A" : r === 13 ? "K" : r === 12 ? "Q" : r === 11 ? "J" : String(r);
      }

      function orderCards(cards, trump) {
        var list = cards.slice();
        if (prefs.card_sort === "trump_first") {
          list.sort(function (a, b) {
            var pa = a.suit === trump ? 0 : SUIT_ORDER[a.suit];
            var pb = b.suit === trump ? 0 : SUIT_ORDER[b.suit];
            return pa !== pb ? pa - pb : b.rank - a.rank;
          });
        } else if (prefs.card_sort === "suit_then_rank") {
          list.sort(function (a, b) {
            var pa = SUIT_ORDER[a.suit];
            var pb = SUIT_ORDER[b.suit];
            return pa !== pb ? pa - pb : b.rank - a.rank;
          });
        } else if (prefs.card_sort === "rank_then_suit") {
          list.sort(function (a, b) {
            if (b.rank !== a.rank) return b.rank - a.rank;
            return (a.suit === trump ? 0 : SUIT_ORDER[a.suit]) - (b.suit === trump ? 0 : SUIT_ORDER[b.suit]);
          });
        }
        if (prefs.handedness === "left") list.reverse();
        return list;
      }

      function makeCard(card, opts) {
        opts = opts || {};
        var el = document.createElement(opts.playable ? "button" : "div");
        if (opts.playable) el.type = "button";
        el.className = "fch-card suit-" + card.suit + (opts.compact ? " compact" : "") + (opts.playable ? " playable" : "") + (opts.selected ? " selected" : "");
        var rl = rankLabel(card.rank);
        var sym = SUIT_SYM[card.suit];
        el.setAttribute("aria-label", (opts.playable ? "Play " : "") + rl + " of " + card.suit);
        el.innerHTML =
          '<span class="tl">' + rl + '<small>' + sym + '</small></span>' +
          '<span class="pip" aria-hidden="true">' + sym + '</span>' +
          '<span class="br" aria-hidden="true">' + rl + '<small>' + sym + '</small></span>';
        if (opts.playable && opts.onClick) el.addEventListener("click", opts.onClick);
        return el;
      }

      function applyPrefs() {
        var root = document.documentElement;
        root.setAttribute("data-handedness", prefs.handedness);
        root.setAttribute("data-index-size", prefs.index_size);
        root.setAttribute("data-high-contrast", prefs.high_contrast ? "true" : "false");

        var sizeMap = { standard: "Standard", large: "Large", extra_large: "Extra large" };
        var sortMap = { trump_first: "Trump first", suit_then_rank: "Suit then rank", rank_then_suit: "Rank then suit", manual: "Manual" };
        document.getElementById("prefsSummary").textContent =
          "Setup: " + (prefs.handedness === "left" ? "Left-handed" : "Right-handed") +
          " · " + (sizeMap[prefs.index_size] || "Large") + " cards" +
          " · " + (sortMap[prefs.card_sort] || "Trump first") +
          (prefs.high_contrast ? " · 4-Color High Contrast" : "");

        var pNameEl = document.getElementById("pName");
        if (document.activeElement !== pNameEl) pNameEl.value = prefs.display_name || "";
        applyNameSizing(pNameEl, pNameEl.value);
        document.getElementById("pHand").value = prefs.handedness;
        document.getElementById("pSort").value = prefs.card_sort;
        document.getElementById("pSize").value = prefs.index_size;
        document.getElementById("pLayout").value = prefs.video_layout;
        document.getElementById("pContrast").checked = Boolean(prefs.high_contrast);

        renderVideoDock();
        renderActiveGame();
      }

      function persistPrefs(nextPartial) {
        prefs = Object.assign({}, prefs, nextPartial);
        if (nextPartial.video_layout) {
          mediaState.layout = nextPartial.video_layout;
          mediaState.audioOnly = mediaState.layout === "audio_only";
          mediaState.otherCall = mediaState.layout === "external_call";
        }
        try { localStorage.setItem("fch_demo_prefs_v1", JSON.stringify(prefs)); } catch (_e) {}
        if (window.fchNative && typeof window.fchNative.savePersonalPrefs === "function") {
          try { window.fchNative.savePersonalPrefs(prefs); } catch (_e) {}
        }
        applyPrefs();
      }

      // ---- Embedded Audio / Video Hangout Controls ----
      function renderVideoDock() {
        var dock = document.getElementById("videoDock");
        var grid = document.getElementById("videoGrid");
        var layoutLabels = {
          top_strip: "Top strip",
          side_dock: "Side dock",
          floating_tiles: "Floating tiles",
          audio_only: "Audio only",
          external_call: "On another call"
        };

        var effectiveLayout = mediaState.otherCall ? "external_call" : mediaState.audioOnly ? "audio_only" : mediaState.layout;
        dock.setAttribute("data-layout", effectiveLayout);
        document.getElementById("vcMic").setAttribute("aria-pressed", String(mediaState.mic && !mediaState.otherCall));
        document.getElementById("vcMic").textContent = mediaState.mic && !mediaState.otherCall ? "Mic on" : "Mic muted";
        document.getElementById("vcCam").setAttribute("aria-pressed", String(mediaState.cam && !mediaState.audioOnly && !mediaState.otherCall));
        document.getElementById("vcCam").textContent = mediaState.cam && !mediaState.audioOnly && !mediaState.otherCall ? "Camera on" : "Camera off";
        document.getElementById("vcAudioOnly").setAttribute("aria-pressed", String(mediaState.audioOnly));
        document.getElementById("vcOtherCall").setAttribute("aria-pressed", String(mediaState.otherCall));
        document.getElementById("vcLayout").textContent = "Layout: " + (layoutLabels[effectiveLayout] || "Top strip");
        document.getElementById("vcStatusNote").textContent = mediaState.otherCall
          ? "Paused so your phone call keeps audio uninterrupted"
          : "Video stays open while switching games";

        grid.replaceChildren();
        if (mediaState.otherCall) {
          var msg = document.createElement("div");
          msg.style.fontSize = "0.84rem";
          msg.style.color = "#d5e4de";
          msg.textContent = "Playing on another call — table audio and camera are paused so nothing interrupts your call.";
          grid.appendChild(msg);
          return;
        }

        var seats = [
          { name: "Grandpa", initial: "G", speaking: true, cam: true },
          { name: "May", initial: "M", speaking: false, cam: true },
          { name: "Frank", initial: "F", speaking: false, cam: true },
          { name: "Jo", initial: "J", speaking: false, cam: true },
          { name: playerName(), initial: playerName().slice(0, 1).toUpperCase(), speaking: false, cam: mediaState.cam }
        ];
        seats.forEach(function (s) {
          var tile = document.createElement("div");
          tile.className = "video-tile" + (s.speaking ? " speaking" : "") + (!s.cam || mediaState.audioOnly ? " cam-off" : "");
          var avatar = document.createElement("div");
          avatar.className = "video-avatar";
          avatar.textContent = s.initial;
          var label = document.createElement("div");
          label.className = "video-label";
          label.textContent = s.name;
          applyNameSizing(label, s.name);
          var state = document.createElement("span");
          state.className = "video-state";
          state.textContent = s.name === playerName() && !mediaState.mic ? "Muted" : "Live";
          tile.append(avatar, label, state);
          grid.appendChild(tile);
        });
      }

      // ---- 1. PITCH (2-trick 5-handed classic hand) ----
      var pitch = resetPitch();
      function resetPitch() {
        return {
          phase: "trick1",
          table: [
            { seat: "Grandpa", partner: true, card: { suit: "hearts", rank: 13 } },
            { seat: "May", partner: false, card: { suit: "hearts", rank: 10 } },
            { seat: "Frank", partner: false, card: { suit: "hearts", rank: 8 } },
            { seat: "Jo", partner: false, card: { suit: "hearts", rank: 6 } }
          ],
          hand: [{ suit: "hearts", rank: 14 }, { suit: "hearts", rank: 4 }],
          recaps: []
        };
      }

      function playPitch(rank) {
        if (pitch.phase === "trick1") {
          if (rank === 4) {
            pitch = {
              phase: "trick2_grandpa",
              table: [
                { seat: "Grandpa", partner: true, card: { suit: "hearts", rank: 9 } },
                { seat: "May", partner: false, card: { suit: "hearts", rank: 5 } },
                { seat: "Frank", partner: false, card: { suit: "hearts", rank: 12 } },
                { seat: "Jo", partner: false, card: { suit: "hearts", rank: 7 } }
              ],
              hand: [{ suit: "hearts", rank: 14 }],
              recaps: [{ n: 1, text: "K♥ 10♥ 8♥ 6♥ 4♥", winner: "Grandpa" }]
            };
          } else {
            pitch = {
              phase: "trick2_you",
              table: [
                { seat: "Grandpa", partner: true, card: null },
                { seat: "May", partner: false, card: null },
                { seat: "Frank", partner: false, card: null },
                { seat: "Jo", partner: false, card: null }
              ],
              hand: [{ suit: "hearts", rank: 4 }],
              recaps: [{ n: 1, text: "K♥ 10♥ 8♥ 6♥ A♥", winner: playerName() }]
            };
          }
        } else if (pitch.phase === "trick2_grandpa" && rank === 14) {
          pitch.phase = "won_both";
          pitch.hand = [];
          pitch.recaps.push({ n: 2, text: "9♥ 5♥ Q♥ 7♥ A♥", winner: playerName() });
        } else if (pitch.phase === "trick2_you" && rank === 4) {
          pitch.phase = "split";
          pitch.table = [
            { seat: "Grandpa", partner: true, card: { suit: "hearts", rank: 9 } },
            { seat: "May", partner: false, card: { suit: "hearts", rank: 5 } },
            { seat: "Frank", partner: false, card: { suit: "hearts", rank: 12 } },
            { seat: "Jo", partner: false, card: { suit: "hearts", rank: 7 } }
          ];
          pitch.hand = [];
          pitch.recaps.push({ n: 2, text: "4♥ 9♥ 5♥ Q♥ 7♥", winner: "Frank" });
        }
        renderActiveGame();
      }

      function renderPitch(root) {
        var head = document.createElement("div");
        head.className = "fch-panel";
        head.innerHTML = '<div class="fch-between"><strong>5-Handed 13-Point Pitch · ♥ Hearts are trump</strong><span>High · Low · Jack · Off-Jack · 2 Jokers · Ten · Both Threes</span></div>';
        root.appendChild(head);

        var grid = document.createElement("div");
        grid.className = "pitch-seats";
        pitch.table.forEach(function (entry) {
          var box = document.createElement("div");
          box.className = "pitch-seat";
          var title = document.createElement("div");
          title.className = "fch-row";
          title.innerHTML = '<strong>' + entry.seat + '</strong>' + (entry.partner ? '<span class="partner-badge">Partner</span>' : '');
          box.appendChild(title);
          if (entry.card) {
            box.appendChild(makeCard(entry.card, { compact: true }));
          } else {
            var sl = document.createElement("div");
            sl.className = "slot-placeholder";
            sl.textContent = "Waiting";
            box.appendChild(sl);
          }
          grid.appendChild(box);
        });
        root.appendChild(grid);

        var status = document.createElement("div");
        status.className = "fch-panel";
        status.style.textAlign = "center";
        var h = "", p = "";
        if (pitch.phase === "trick1") {
          h = "You played the jack Grandpa called on the first trick. You’re his partner.";
          p = "Can you win both tricks together? Tap a card from your hand below.";
        } else if (pitch.phase === "trick2_grandpa") {
          h = "Grandpa’s king won.";
          p = "He led the 9♥ and Frank’s Queen is high. Play your Ace to sweep both tricks.";
        } else if (pitch.phase === "trick2_you") {
          h = "Your ace took Grandpa’s king.";
          p = "You lead the last trick with the 4♥.";
        } else if (pitch.phase === "won_both") {
          h = "You got both tricks!";
          p = "You let Grandpa’s king stand, and your Ace took the last trick.";
        } else {
          h = "One trick each.";
          p = "Your Ace beat your partner’s King, so Frank’s Queen took the final trick.";
        }
        status.innerHTML = '<h3 style="color:var(--cream)">' + h + '</h3><p style="margin:6px 0 0;color:#e7dfcb">' + p + '</p>';
        root.appendChild(status);

        if (pitch.recaps.length) {
          var rec = document.createElement("div");
          rec.className = "fch-panel";
          pitch.recaps.forEach(function (r) {
            var line = document.createElement("div");
            line.className = "fch-between";
            line.style.fontSize = "0.86rem";
            line.innerHTML = '<strong style="color:var(--gold)">' + (r.n === 1 ? 'First of two' : 'Last trick') + '</strong><span>' + r.text + '</span><span>' + r.winner + ' won</span>';
            rec.appendChild(line);
          });
          root.appendChild(rec);
        }

        var hand = document.createElement("div");
        hand.className = "fch-hand";
        if (pitch.hand.length) {
          orderCards(pitch.hand, "hearts").forEach(function (c) {
            hand.appendChild(makeCard(c, { playable: true, onClick: function () { playPitch(c.rank); } }));
          });
        } else {
          var again = document.createElement("button");
          again.type = "button";
          again.className = "btn gold";
          again.textContent = pitch.phase === "won_both" ? "Deal Again" : "Try the Other Card";
          again.onclick = function () { pitch = resetPitch(); renderActiveGame(); };
          hand.appendChild(again);
        }
        root.appendChild(hand);
      }

      // ---- 2. TILES (15x15 crossword board, zero live pre-check, free challenges) ----
      var TILE_PTS = { A:1,B:3,C:3,D:2,E:1,F:4,G:2,H:4,I:1,J:8,K:5,L:1,M:3,N:1,O:1,P:3,Q:10,R:1,S:1,T:1,U:1,V:4,W:4,X:8,Y:4,Z:10 };
      var DEMO_DICT = new Set([
        "HOUSE","HOUSES","CARD","CARDS","PLAY","PLAYS","GAME","GAMES","HAND","HANDS","HOME","HOMES",
        "TABLE","TILE","TILES","QUIZ","ZEST","AXE","OX","EX","ZA","QI","XI","XU","HE","HI","HO","SO",
        "US","UP","TO","AT","AS","IN","ON","OR","OF","IS","IT","BE","BY","WE","ME","NO","GO","DO",
        "SET","ACE","RED","TEN","TWO","ONE","SIX","WIN","SUN","FUN","TEA","SEA","EAR","ART","RAT",
        "STAR","TEAM","SEAT","DEAL","DECK","TRICK","PITCH","NERTS","QAT","ZOO","ZAP","HEX","TAX","BOX","FOX","WAX","MAX","MIX","FIX","JAZZ","FIZZ"
      ]);
      function tileBonus(r, c) {
        if ((r === 0 || r === 7 || r === 14) && (c === 0 || c === 7 || c === 14) && !(r === 7 && c === 7)) return "tw";
        if (r === c || r + c === 14) {
          if (r >= 1 && r <= 4 || r >= 10 && r <= 13) return "dw";
          if (r === 5 || r === 9) return "tl";
          if (r === 6 || r === 8) return "dl";
        }
        if (((r === 1 || r === 13) && (c === 5 || c === 9)) || ((r === 5 || r === 9) && (c === 1 || c === 13))) return "tl";
        if (((r === 0 || r === 14) && (c === 3 || c === 11)) || ((r === 3 || r === 11) && (c === 0 || c === 14)) || ((r === 2 || r === 12) && (c === 6 || c === 8)) || ((r === 6 || r === 8) && (c === 2 || c === 12))) return "dl";
        return "";
      }

      var tiles = resetTiles(true);
      function resetTiles(extraHigh) {
        var board = {};
        "HOUSE".split("").forEach(function (ch, idx) {
          board["7," + (5 + idx)] = { letter: ch, pts: TILE_PTS[ch] };
        });
        var rackLetters = extraHigh ? ["Q", "Z", "X", "A", "I", "S", "T"] : ["C", "A", "R", "D", "S", "E", "T"];
        return {
          extraHigh: extraHigh,
          board: board,
          rack: rackLetters.map(function (ch, i) { return { id: "t" + i, letter: ch, pts: TILE_PTS[ch] }; }),
          pending: [],
          selectedId: null,
          scoreYou: 16,
          scoreMay: 14,
          submittedWords: null,
          lookupBanner: "No live word pre-check while placing tiles. Lay any word, submit it, and challenge freely to look it up together."
        };
      }

      function extractPlacedWords() {
        var combined = Object.assign({}, tiles.board);
        tiles.pending.forEach(function (p) { combined[p.r + "," + p.c] = { letter: p.letter, pts: p.pts }; });
        var words = new Set();
        tiles.pending.forEach(function (p) {
          // Horizontal span
          var c0 = p.c; while (combined[p.r + "," + (c0 - 1)]) c0--;
          var c1 = p.c; while (combined[p.r + "," + (c1 + 1)]) c1++;
          if (c1 > c0) {
            var hw = "";
            for (var c = c0; c <= c1; c++) hw += combined[p.r + "," + c].letter;
            words.add(hw);
          }
          // Vertical span
          var r0 = p.r; while (combined[(r0 - 1) + "," + p.c]) r0--;
          var r1 = p.r; while (combined[(r1 + 1) + "," + p.c]) r1++;
          if (r1 > r0) {
            var vw = "";
            for (var r = r0; r <= r1; r++) vw += combined[r + "," + p.c].letter;
            words.add(vw);
          }
        });
        if (words.size === 0 && tiles.pending.length === 1) {
          words.add(tiles.pending[0].letter);
        }
        return Array.from(words);
      }

      function renderTiles(root) {
        var head = document.createElement("div");
        head.className = "fch-panel";
        head.innerHTML =
          '<div class="fch-between">' +
          '<strong>Tiles · 15×15 Crossword Board · ' + playerName() + ': ' + tiles.scoreYou + ' · May: ' + tiles.scoreMay + '</strong>' +
          '<label class="fch-row" style="font-size:0.84rem;cursor:pointer"><input type="checkbox" id="tilesExtraQZX"' + (tiles.extraHigh ? ' checked' : '') + '> Extra Q, Z &amp; X tiles in bag</label>' +
          '</div>';
        root.appendChild(head);
        head.querySelector("#tilesExtraQZX").addEventListener("change", function (e) {
          tiles = resetTiles(e.target.checked);
          renderActiveGame();
        });

        var banner = document.createElement("div");
        banner.className = "fch-panel";
        banner.style.fontSize = "0.86rem";
        banner.textContent = tiles.lookupBanner;
        root.appendChild(banner);

        var boardEl = document.createElement("div");
        boardEl.className = "tiles-board";
        for (var r = 0; r < 15; r++) {
          for (var c = 0; c < 15; c++) {
            (function (row, col) {
              var key = row + "," + col;
              var fixed = tiles.board[key];
              var pend = tiles.pending.find(function (p) { return p.r === row && p.c === col; });
              var bonus = tileBonus(row, col);
              var cell = document.createElement("button");
              cell.type = "button";
              cell.className = "tiles-cell" + (bonus ? " " + bonus : "") + (fixed || pend ? " has-tile" : "") + (pend ? " pending-tile" : "");
              if (fixed) {
                cell.innerHTML = fixed.letter + '<span class="pts">' + fixed.pts + '</span>';
              } else if (pend) {
                cell.innerHTML = pend.letter + '<span class="pts">' + pend.pts + '</span>';
                cell.onclick = function () {
                  tiles.pending = tiles.pending.filter(function (p) { return !(p.r === row && p.c === col); });
                  renderActiveGame();
                };
              } else {
                cell.textContent = (row === 7 && col === 7) ? "★" : bonus.toUpperCase();
                cell.onclick = function () {
                  if (!tiles.selectedId) return;
                  var t = tiles.rack.find(function (x) { return x.id === tiles.selectedId; });
                  if (!t) return;
                  tiles.pending.push({ id: t.id, letter: t.letter, pts: t.pts, r: row, c: col });
                  tiles.selectedId = null;
                  tiles.submittedWords = null;
                  renderActiveGame();
                };
              }
              boardEl.appendChild(cell);
            })(r, c);
          }
        }
        root.appendChild(boardEl);

        var placedIds = new Set(tiles.pending.map(function (p) { return p.id; }));
        var rackEl = document.createElement("div");
        rackEl.className = "tile-rack";
        tiles.rack.forEach(function (t) {
          if (placedIds.has(t.id)) return;
          var btn = document.createElement("button");
          btn.type = "button";
          btn.className = "tile-piece" + (tiles.selectedId === t.id ? " selected" : "");
          btn.innerHTML = t.letter + '<span class="pts">' + t.pts + '</span>';
          btn.onclick = function () {
            tiles.selectedId = tiles.selectedId === t.id ? null : t.id;
            renderActiveGame();
          };
          rackEl.appendChild(btn);
        });
        root.appendChild(rackEl);

        var controls = document.createElement("div");
        controls.className = "fch-row";
        controls.style.justifyContent = "center";
        controls.style.marginTop = "12px";

        var subBtn = document.createElement("button");
        subBtn.type = "button";
        subBtn.className = "btn gold";
        subBtn.textContent = "Submit Word (" + tiles.pending.length + " tiles)";
        subBtn.disabled = tiles.pending.length === 0;
        subBtn.onclick = function () {
          var words = extractPlacedWords();
          tiles.submittedWords = words;
          tiles.lookupBanner = "Word submitted (" + words.join(", ") + ") — accepted on the felt without auto-blocking. Tap 'Challenge & Look Up (Free)' to check it together!";
          renderActiveGame();
        };

        var chalBtn = document.createElement("button");
        chalBtn.type = "button";
        chalBtn.className = "btn accent";
        chalBtn.textContent = "Challenge & Look Up (Free)";
        chalBtn.disabled = !tiles.submittedWords;
        chalBtn.onclick = function () {
          var words = tiles.submittedWords || [];
          var allOk = words.length > 0 && words.every(function (w) { return DEMO_DICT.has(w); });
          if (allOk) {
            var pts = tiles.pending.reduce(function (acc, p) { return acc + p.pts; }, 0);
            tiles.pending.forEach(function (p) { tiles.board[p.r + "," + p.c] = { letter: p.letter, pts: p.pts }; });
            var used = new Set(tiles.pending.map(function (p) { return p.id; }));
            tiles.rack = tiles.rack.filter(function (t) { return !used.has(t.id); });
            tiles.scoreYou += pts;
            tiles.pending = [];
            tiles.submittedWords = null;
            tiles.lookupBanner = "Shared lookup: " + words.map(function (w) { return w + " ✓ in dictionary"; }).join(" · ") + " — word stands for +" + pts + " points! Challenge cost nothing.";
          } else {
            tiles.pending = [];
            tiles.submittedWords = null;
            tiles.lookupBanner = "Shared lookup: " + words.map(function (w) { return w + (DEMO_DICT.has(w) ? " ✓" : " ✗ not found"); }).join(" · ") + " — tiles returned to rack and turn passes.";
          }
          renderActiveGame();
        };

        var recallBtn = document.createElement("button");
        recallBtn.type = "button";
        recallBtn.className = "btn subtle";
        recallBtn.textContent = "Recall / Reset";
        recallBtn.onclick = function () {
          tiles = resetTiles(tiles.extraHigh);
          renderActiveGame();
        };

        controls.append(subBtn, chalBtn, recallBtn);
        root.appendChild(controls);
      }

      // ---- 3. ROLLING GREEN SHUFFLE (Open ring wash & Threes through Kings) ----
      var RG_ROUNDS = ["", "", "", "Threes", "Fours", "Fives", "Sixes", "Sevens", "Eights", "Nines", "Tens", "Jacks", "Queens", "Kings"];
      var RG_BACKS = ["#b82722", "#162748", "#145944", "#c98b1e"];
      var wash = resetWash();
      function resetWash() {
        var cards = [];
        for (var i = 0; i < 44; i++) {
          var angle = (i / 44) * Math.PI * 2;
          var r = 0.62 + ((i * 37) % 24) / 100;
          cards.push({ x: Math.cos(angle) * r, y: Math.sin(angle) * r, rot: (i * 29) % 360, deck: i % 4 });
        }
        return { cards: cards, roundRank: 3, dealt: [], middle: null };
      }

      function renderRollingGreen(root) {
        var roundLabel = RG_ROUNDS[wash.roundRank] || "Threes";
        var head = document.createElement("div");
        head.className = "fch-panel";
        head.innerHTML =
          '<div class="fch-between">' +
          '<strong>Rolling Green Shuffle · Open ring · ' + roundLabel + '</strong>' +
          '<span><strong>' + wash.roundRank + 's &amp; jokers wild</strong></span>' +
          '</div>' +
          '<p style="margin:6px 0 0;font-size:0.86rem;color:#e7dfcb">Push the face-down cards around the open ring together, then deal 3 each on Threes up to 13 on Kings.</p>';
        var btnBar = document.createElement("div");
        btnBar.className = "fch-row";
        btnBar.style.marginTop = "10px";

        var swirlBtn = document.createElement("button");
        swirlBtn.type = "button";
        swirlBtn.className = "btn";
        swirlBtn.textContent = "Swirl Ring";
        swirlBtn.onclick = function () {
          wash.cards.forEach(function (c) {
            var a = Math.atan2(c.y, c.x) + 0.55 + (Math.random() - 0.5) * 0.35;
            var r = Math.min(0.86, Math.max(0.56, Math.hypot(c.x, c.y) + (Math.random() - 0.5) * 0.16));
            c.x = Math.cos(a) * r;
            c.y = Math.sin(a) * r;
            c.rot = (c.rot + Math.round(Math.random() * 120)) % 360;
          });
          renderActiveGame();
        };

        var dealBtn = document.createElement("button");
        dealBtn.type = "button";
        dealBtn.className = "btn gold";
        dealBtn.textContent = "Deal " + wash.roundRank + " Each (" + roundLabel + ")";
        dealBtn.onclick = function () {
          var suits = ["hearts", "diamonds", "clubs", "spades"];
          wash.dealt = [];
          for (var i = 0; i < wash.roundRank; i++) {
            wash.dealt.push({ suit: suits[(i + Math.floor(Math.random() * 4)) % 4], rank: 2 + Math.floor(Math.random() * 13) });
          }
          wash.middle = { suit: suits[Math.floor(Math.random() * 4)], rank: 2 + Math.floor(Math.random() * 13) };
          wash.roundRank = wash.roundRank >= 13 ? 3 : wash.roundRank + 1;
          renderActiveGame();
        };

        var resetBtn = document.createElement("button");
        resetBtn.type = "button";
        resetBtn.className = "btn subtle";
        resetBtn.textContent = "Gather Ring";
        resetBtn.onclick = function () { wash = resetWash(); renderActiveGame(); };

        btnBar.append(swirlBtn, dealBtn, resetBtn);
        head.appendChild(btnBar);
        root.appendChild(head);

        var arena = document.createElement("div");
        arena.className = "wash-arena";
        var cardNodes = [];
        wash.cards.forEach(function (c) {
          var node = document.createElement("div");
          node.className = "wash-card";
          node.style.background = RG_BACKS[c.deck % RG_BACKS.length];
          node.style.borderColor = "#fff2cf";
          node.style.left = (((c.x + 1) / 2) * 86 + 5) + "%";
          node.style.top = (((c.y + 1) / 2) * 82 + 5) + "%";
          node.style.transform = "rotate(" + Math.round(c.rot) + "deg)";
          arena.appendChild(node);
          cardNodes.push(node);
        });
        if (wash.middle) {
          var midWrap = document.createElement("div");
          midWrap.style.position = "absolute";
          midWrap.style.left = "50%";
          midWrap.style.top = "50%";
          midWrap.style.transform = "translate(-50%, -50%)";
          midWrap.style.pointerEvents = "none";
          midWrap.appendChild(makeCard(wash.middle, { compact: true }));
          arena.appendChild(midWrap);
        }

        var lastPt = null;
        arena.addEventListener("pointerdown", function (e) {
          var r = arena.getBoundingClientRect();
          lastPt = { x: ((e.clientX - r.left) / r.width) * 2 - 1, y: ((e.clientY - r.top) / r.height) * 2 - 1 };
        });
        arena.addEventListener("pointermove", function (e) {
          if (!lastPt) return;
          var r = arena.getBoundingClientRect();
          var nx = ((e.clientX - r.left) / r.width) * 2 - 1;
          var ny = ((e.clientY - r.top) / r.height) * 2 - 1;
          var dx = nx - lastPt.x;
          var dy = ny - lastPt.y;
          if (Math.hypot(dx, dy) < 0.04) return;
          lastPt = { x: nx, y: ny };
          wash.cards.forEach(function (c, idx) {
            var d = Math.hypot(c.x - nx, c.y - ny);
            if (d < 0.45) {
              var f = 1 - d / 0.45;
              c.x += dx * f * 1.25;
              c.y += dy * f * 1.25;
              var mag = Math.hypot(c.x, c.y);
              if (mag > 0.86) { c.x = (c.x / mag) * 0.86; c.y = (c.y / mag) * 0.86; }
              else if (mag < 0.54 && mag > 0.01) { c.x = (c.x / mag) * 0.54; c.y = (c.y / mag) * 0.54; }
              c.rot = (c.rot + (dx - dy) * 90 * f) % 360;
              cardNodes[idx].style.left = (((c.x + 1) / 2) * 86 + 5) + "%";
              cardNodes[idx].style.top = (((c.y + 1) / 2) * 82 + 5) + "%";
              cardNodes[idx].style.transform = "rotate(" + Math.round(c.rot) + "deg)";
            }
          });
        });
        arena.addEventListener("pointerup", function () { lastPt = null; });
        arena.addEventListener("pointercancel", function () { lastPt = null; });
        root.appendChild(arena);

        if (wash.dealt.length) {
          var hand = document.createElement("div");
          hand.className = "fch-hand";
          orderCards(wash.dealt, "hearts").forEach(function (c) { hand.appendChild(makeCard(c)); });
          root.appendChild(hand);
        }
      }

      // ---- 4. NERTS (Simultaneous Ace foundation rivers) ----
      var nerts = resetNerts();
      function resetNerts() {
        return {
          foundations: [
            { suit: "hearts", rank: 14 },
            { suit: "clubs", rank: 14 }
          ],
          nertsPile: [
            { suit: "hearts", rank: 2 },
            { suit: "spades", rank: 14 },
            { suit: "hearts", rank: 3 }
          ],
          waste: [
            { suit: "clubs", rank: 2 },
            { suit: "spades", rank: 2 },
            { suit: "diamonds", rank: 14 }
          ],
          wasteIdx: 0,
          selected: null,
          foundationScored: 4,
          note: "Tap a card in your Nerts pile or Waste, then tap a matching center Ace river (or + Start Ace Pile)!"
        };
      }

      function renderNerts(root) {
        var head = document.createElement("div");
        head.className = "fch-panel";
        head.innerHTML =
          '<div class="fch-between">' +
          '<strong>Nerts · Real-time multiplayer solitaire</strong>' +
          '<span>Nerts left: ' + nerts.nertsPile.length + ' · Foundation cards scored: +' + nerts.foundationScored + '</span>' +
          '</div>' +
          '<p style="margin:6px 0 0;font-size:0.86rem;color:#e7dfcb">' + nerts.note + '</p>';
        root.appendChild(head);

        var center = document.createElement("div");
        center.className = "fch-panel";
        center.innerHTML = '<div style="font-size:0.84rem;color:var(--gold);margin-bottom:8px"><strong>Shared Center Ace Rivers</strong></div>';
        var row = document.createElement("div");
        row.className = "fch-row";

        var startAce = document.createElement("button");
        startAce.type = "button";
        startAce.className = "btn subtle";
        startAce.textContent = "+ Start Ace Pile";
        startAce.onclick = function () {
          if (!nerts.selected) return;
          var card = nerts.selected === "nerts" ? nerts.nertsPile[0] : nerts.waste[nerts.wasteIdx];
          if (card && card.rank === 14) {
            nerts.foundations.push({ suit: card.suit, rank: 14 });
            if (nerts.selected === "nerts") nerts.nertsPile.shift();
            else { nerts.waste.splice(nerts.wasteIdx, 1); nerts.wasteIdx = 0; }
            nerts.foundationScored += 1;
            nerts.selected = null;
            nerts.note = "Started a new " + SUIT_SYM[card.suit] + " Ace river in the center!";
            renderActiveGame();
          } else {
            nerts.note = "Only an Ace can start a brand-new center river.";
            renderActiveGame();
          }
        };
        row.appendChild(startAce);

        nerts.foundations.forEach(function (pile, idx) {
          row.appendChild(makeCard(pile, {
            compact: true,
            playable: Boolean(nerts.selected),
            onClick: function () {
              if (!nerts.selected) return;
              var card = nerts.selected === "nerts" ? nerts.nertsPile[0] : nerts.waste[nerts.wasteIdx];
              var needed = pile.rank === 14 ? 2 : pile.rank + 1;
              if (card && card.suit === pile.suit && card.rank === needed) {
                nerts.foundations[idx] = card;
                if (nerts.selected === "nerts") nerts.nertsPile.shift();
                else { nerts.waste.splice(nerts.wasteIdx, 1); nerts.wasteIdx = 0; }
                nerts.foundationScored += 1;
                nerts.selected = null;
                nerts.note = nerts.nertsPile.length === 0 ? "Your Nerts pile is empty — tap NERTS! to stop the round!" : "Played " + rankLabel(card.rank) + SUIT_SYM[card.suit] + " onto the center river!";
              } else {
                nerts.note = "Build each center river up in the same suit (A → 2 → 3 → …).";
              }
              renderActiveGame();
            }
          }));
        });
        center.appendChild(row);
        root.appendChild(center);

        var mine = document.createElement("div");
        mine.className = "fch-panel";
        var controls = document.createElement("div");
        controls.className = "fch-row";
        controls.style.marginBottom = "10px";

        var flipBtn = document.createElement("button");
        flipBtn.type = "button";
        flipBtn.className = "btn";
        flipBtn.textContent = "Flip 3 from Stock";
        flipBtn.onclick = function () {
          if (nerts.waste.length > 0) nerts.wasteIdx = (nerts.wasteIdx + 1) % nerts.waste.length;
          nerts.selected = null;
          renderActiveGame();
        };
        controls.appendChild(flipBtn);

        if (nerts.nertsPile.length === 0) {
          var callBtn = document.createElement("button");
          callBtn.type = "button";
          callBtn.className = "btn accent";
          callBtn.textContent = "NERTS!";
          callBtn.onclick = function () {
            nerts.note = playerName() + " called NERTS! Round complete with +" + nerts.foundationScored + " points.";
            renderActiveGame();
          };
          controls.appendChild(callBtn);
        }

        var resetBtn = document.createElement("button");
        resetBtn.type = "button";
        resetBtn.className = "btn subtle";
        resetBtn.textContent = "Deal Fresh Round";
        resetBtn.onclick = function () { nerts = resetNerts(); renderActiveGame(); };
        controls.appendChild(resetBtn);
        mine.appendChild(controls);

        var cardsRow = document.createElement("div");
        cardsRow.className = "fch-row";
        cardsRow.style.gap = "18px";
        if (nerts.nertsPile.length) {
          var nWrap = document.createElement("div");
          nWrap.style.textAlign = "center";
          nWrap.innerHTML = '<div style="font-size:0.8rem;color:var(--gold);margin-bottom:5px">Nerts Pile (' + nerts.nertsPile.length + ')</div>';
          nWrap.appendChild(makeCard(nerts.nertsPile[0], {
            playable: true,
            selected: nerts.selected === "nerts",
            onClick: function () { nerts.selected = nerts.selected === "nerts" ? null : "nerts"; renderActiveGame(); }
          }));
          cardsRow.appendChild(nWrap);
        }
        if (nerts.waste.length) {
          var wWrap = document.createElement("div");
          wWrap.style.textAlign = "center";
          wWrap.innerHTML = '<div style="font-size:0.8rem;color:#d6e3dd;margin-bottom:5px">Waste Top</div>';
          wWrap.appendChild(makeCard(nerts.waste[nerts.wasteIdx], {
            playable: true,
            selected: nerts.selected === "waste",
            onClick: function () { nerts.selected = nerts.selected === "waste" ? null : "waste"; renderActiveGame(); }
          }));
          cardsRow.appendChild(wWrap);
        }
        mine.appendChild(cardsRow);
        root.appendChild(mine);
      }

      // ---- 5. CRIBBAGE (Phone-readable 121-hole pegging board) ----
      var crib = resetCrib();
      function resetCrib() {
        return {
          youScore: 104,
          mayScore: 101,
          running: 5,
          starter: { suit: "hearts", rank: 5 },
          pegged: [{ suit: "diamonds", rank: 5 }],
          hand: [
            { suit: "spades", rank: 10 },
            { suit: "clubs", rank: 5 },
            { suit: "diamonds", rank: 11 },
            { suit: "hearts", rank: 4 }
          ],
          note: "May led 5♦ (count 5). Play a 10 or Jack for Fifteen-Two, or play 5♣ for a Pair (+2)!"
        };
      }

      function pegCard(card) {
        var val = Math.min(10, card.rank);
        if (crib.running + val > 31) {
          crib.note = "Count would exceed 31 — tap 'New Count / Go' or pick a smaller card.";
          renderActiveGame();
          return;
        }
        var prev = crib.pegged[crib.pegged.length - 1];
        crib.running += val;
        crib.pegged.push(card);
        crib.hand = crib.hand.filter(function (c) { return !(c.suit === card.suit && c.rank === card.rank); });

        var pts = 0;
        var reasons = [];
        if (crib.running === 15) { pts += 2; reasons.push("Fifteen for 2"); }
        if (crib.running === 31) { pts += 2; reasons.push("Thirty-one for 2"); }
        if (prev && prev.rank === card.rank) { pts += 2; reasons.push("Pair for 2"); }
        if (crib.hand.length === 0 && crib.running < 31) { pts += 1; reasons.push("Last card for 1"); }

        crib.youScore = Math.min(121, crib.youScore + pts);
        crib.note = pts > 0
          ? playerName() + " pegged +" + pts + " (" + reasons.join(" · ") + ") — running count " + crib.running + "/31."
          : playerName() + " played " + rankLabel(card.rank) + SUIT_SYM[card.suit] + " — running count " + crib.running + "/31.";
        renderActiveGame();
      }

      function renderCribbage(root) {
        var track = document.createElement("div");
        track.className = "fch-panel crib-track";
        [
          { name: playerName(), score: crib.youScore },
          { name: "May", score: crib.mayScore }
        ].forEach(function (lane) {
          var row = document.createElement("div");
          row.className = "crib-lane";
          var pct = Math.min(100, Math.round((lane.score / 121) * 100));
          row.innerHTML = '<strong>' + lane.name + '</strong><div class="crib-bar"><div class="crib-fill" style="width:' + pct + '%"></div></div><span>' + lane.score + '/121</span>';
          track.appendChild(row);
        });
        root.appendChild(track);

        var mid = document.createElement("div");
        mid.className = "fch-panel";
        var topRow = document.createElement("div");
        topRow.className = "fch-row";
        topRow.style.gap = "14px";
        topRow.innerHTML = '<div><strong>Starter</strong></div>';
        topRow.appendChild(makeCard(crib.starter, { compact: true }));
        var countInfo = document.createElement("div");
        countInfo.innerHTML = '<strong>Running count: ' + crib.running + ' / 31</strong><div style="font-size:0.84rem;color:#e7dfcb;margin-top:4px">' + crib.note + '</div>';
        topRow.appendChild(countInfo);
        mid.appendChild(topRow);

        var pegRow = document.createElement("div");
        pegRow.className = "fch-row";
        pegRow.style.marginTop = "12px";
        crib.pegged.forEach(function (c) { pegRow.appendChild(makeCard(c, { compact: true })); });
        mid.appendChild(pegRow);
        root.appendChild(mid);

        var hand = document.createElement("div");
        hand.className = "fch-hand";
        if (crib.hand.length) {
          orderCards(crib.hand, "hearts").forEach(function (c) {
            hand.appendChild(makeCard(c, { playable: true, onClick: function () { pegCard(c); } }));
          });
        }
        var resetBtn = document.createElement("button");
        resetBtn.type = "button";
        resetBtn.className = "btn gold";
        resetBtn.textContent = "Deal Next Pegging Hand";
        resetBtn.onclick = function () { crib = resetCrib(); renderActiveGame(); };
        if (!crib.hand.length) hand.appendChild(resetBtn);
        else {
          var bar = document.createElement("div");
          bar.className = "fch-row";
          bar.style.justifyContent = "center";
          bar.style.marginTop = "10px";
          var goBtn = document.createElement("button");
          goBtn.type = "button";
          goBtn.className = "btn subtle";
          goBtn.textContent = "Say 'Go' (Reset count to 0)";
          goBtn.onclick = function () { crib.running = 0; crib.pegged = []; crib.note = "Go called — count resets to 0."; renderActiveGame(); };
          bar.append(goBtn, resetBtn);
          root.appendChild(hand);
          root.appendChild(bar);
          return;
        }
        root.appendChild(hand);
      }

      // ---- 6. BRIDGE (Exposed Dummy & Declarer Permission) ----
      var bridge = resetBridge();
      function resetBridge() {
        return {
          step: "south",
          nsTricks: 9,
          ewTricks: 2,
          dummy: [
            { suit: "spades", rank: 14 },
            { suit: "hearts", rank: 13 },
            { suit: "diamonds", rank: 7 }
          ],
          hand: [
            { suit: "spades", rank: 4 },
            { suit: "hearts", rank: 14 },
            { suit: "clubs", rank: 9 }
          ],
          trick: [{ seat: "West (May)", card: { suit: "spades", rank: 12 } }],
          note: "West led Q♠. As Declarer (South), play a spade from your hand first, then play from exposed Dummy (North)!"
        };
      }

      function renderBridge(root) {
        var head = document.createElement("div");
        head.className = "fch-panel";
        head.innerHTML =
          '<div class="fch-between">' +
          '<strong>Bridge · Contract 4♥ by ' + playerName() + ' (South)</strong>' +
          '<span>Tricks — NS: ' + bridge.nsTricks + ' · EW: ' + bridge.ewTricks + '</span>' +
          '</div>' +
          '<p style="margin:6px 0 0;font-size:0.86rem;color:#e7dfcb">' + bridge.note + '</p>';
        root.appendChild(head);

        var dBox = document.createElement("div");
        dBox.className = "fch-panel";
        dBox.innerHTML = '<strong>Exposed Dummy (North · Grandpa)' + (bridge.step === "dummy" ? " — your play from dummy" : " — visible to all") + '</strong>';
        var dHand = document.createElement("div");
        dHand.className = "fch-hand";
        bridge.dummy.forEach(function (c) {
          var canPlay = bridge.step === "dummy" && c.suit === "spades";
          dHand.appendChild(makeCard(c, {
            compact: true,
            playable: canPlay,
            onClick: function () {
              bridge.dummy = bridge.dummy.filter(function (x) { return !(x.suit === c.suit && x.rank === c.rank); });
              bridge.trick.push({ seat: "Dummy (North)", card: c }, { seat: "East (Frank)", card: { suit: "spades", rank: 8 } });
              bridge.nsTricks += 1;
              bridge.step = "done";
              bridge.note = "Dummy’s A♠ won the trick! Contract 4♥ made with 10 tricks for North-South.";
              renderActiveGame();
            }
          }));
        });
        dBox.appendChild(dHand);
        root.appendChild(dBox);

        var tBox = document.createElement("div");
        tBox.className = "fch-panel";
        var tRow = document.createElement("div");
        tRow.className = "fch-row";
        tRow.style.justifyContent = "center";
        tRow.style.gap = "14px";
        bridge.trick.forEach(function (p) {
          var wrap = document.createElement("div");
          wrap.style.textAlign = "center";
          wrap.innerHTML = '<div style="font-size:0.78rem;color:var(--gold);margin-bottom:4px">' + p.seat + '</div>';
          wrap.appendChild(makeCard(p.card, { compact: true }));
          tRow.appendChild(wrap);
        });
        tBox.appendChild(tRow);
        root.appendChild(tBox);

        var ownHand = document.createElement("div");
        ownHand.className = "fch-hand";
        if (bridge.step === "done") {
          var replay = document.createElement("button");
          replay.type = "button";
          replay.className = "btn gold";
          replay.textContent = "Replay Trick";
          replay.onclick = function () { bridge = resetBridge(); renderActiveGame(); };
          ownHand.appendChild(replay);
        } else {
          orderCards(bridge.hand, "hearts").forEach(function (c) {
            var canPlay = bridge.step === "south" && c.suit === "spades";
            ownHand.appendChild(makeCard(c, {
              playable: canPlay,
              onClick: function () {
                bridge.hand = bridge.hand.filter(function (x) { return !(x.suit === c.suit && x.rank === c.rank); });
                bridge.trick.push({ seat: playerName() + " (South)", card: c });
                bridge.step = "dummy";
                bridge.note = "Now tap A♠ in exposed Dummy (North) to win the trick for your partnership!";
                renderActiveGame();
              }
            }));
          });
        }
        root.appendChild(ownHand);
      }

      // ---- Navigation & Rendering ----
      function renderGameTabs() {
        var box = document.getElementById("gameTabs");
        box.replaceChildren();
        GAMES.forEach(function (g) {
          var btn = document.createElement("button");
          btn.type = "button";
          btn.className = "game-tab" + (activeGame === g.id ? " active" : "");
          btn.setAttribute("role", "tab");
          btn.setAttribute("aria-selected", String(activeGame === g.id));
          btn.textContent = g.label;
          btn.onclick = function () {
            activeGame = g.id;
            renderGameTabs();
            renderActiveGame();
          };
          box.appendChild(btn);
        });
      }

      function renderActiveGame() {
        var root = document.getElementById("gameRoot");
        root.replaceChildren();
        if (activeGame === "pitch") renderPitch(root);
        else if (activeGame === "tiles") renderTiles(root);
        else if (activeGame === "rolling_green") renderRollingGreen(root);
        else if (activeGame === "nerts") renderNerts(root);
        else if (activeGame === "cribbage") renderCribbage(root);
        else if (activeGame === "bridge") renderBridge(root);
      }

      function openSetup() {
        if (window.fchNative && typeof window.fchNative.openPersonalPrefs === "function") {
          window.fchNative.openPersonalPrefs();
          return;
        }
        var dlg = document.getElementById("setupModal");
        if (dlg && typeof dlg.showModal === "function") dlg.showModal();
      }

      // Wire controls
      document.getElementById("btnMySetup").addEventListener("click", openSetup);
      document.getElementById("btnBannerSetup").addEventListener("click", openSetup);

      document.getElementById("vcMic").addEventListener("click", function () { mediaState.mic = !mediaState.mic; renderVideoDock(); });
      document.getElementById("vcCam").addEventListener("click", function () { mediaState.cam = !mediaState.cam; renderVideoDock(); });
      document.getElementById("vcAudioOnly").addEventListener("click", function () {
        mediaState.audioOnly = !mediaState.audioOnly;
        if (mediaState.audioOnly) mediaState.otherCall = false;
        renderVideoDock();
      });
      document.getElementById("vcOtherCall").addEventListener("click", function () {
        mediaState.otherCall = !mediaState.otherCall;
        renderVideoDock();
      });
      document.getElementById("vcLayout").addEventListener("click", function () {
        var order = ["top_strip", "side_dock", "floating_tiles", "audio_only"];
        var next = order[(order.indexOf(mediaState.layout) + 1) % order.length];
        mediaState.layout = next;
        mediaState.audioOnly = next === "audio_only";
        mediaState.otherCall = false;
        persistPrefs({ video_layout: next });
      });

      (function wireDemoNameInput() {
        var pNameEl = document.getElementById("pName");
        var lastValid = "";
        var pinScroll = function () { if (pNameEl.scrollLeft !== 0) pNameEl.scrollLeft = 0; };
        pNameEl.addEventListener("focus", function () { lastValid = pNameEl.value; pinScroll(); });
        pNameEl.addEventListener("keyup", pinScroll);
        pNameEl.addEventListener("keydown", pinScroll);
        pNameEl.addEventListener("input", function (e) {
          var norm = normalizeNameLive(e.target.value);
          var ev = evaluateName(norm);
          var nextVal = ev.fits ? norm : (norm.length - lastValid.length > 1 ? clampNameTyping(norm) : lastValid);
          if (!ev.fits) {
            e.target.classList.remove("is-tock");
            void e.target.offsetWidth;
            e.target.classList.add("is-tock");
            clearTimeout(e.target._tockT);
            e.target._tockT = setTimeout(function () { e.target.classList.remove("is-tock"); }, 220);
          }
          if (e.target.value !== nextVal) e.target.value = nextVal;
          lastValid = nextVal;
          applyNameSizing(e.target, nextVal);
          pinScroll();
          persistPrefs({ display_name: sanitizePlayerName(nextVal) });
        });
        pNameEl.addEventListener("blur", function () {
          var trimmed = sanitizePlayerName(pNameEl.value);
          if (pNameEl.value !== trimmed) pNameEl.value = trimmed;
          lastValid = trimmed;
          applyNameSizing(pNameEl, trimmed);
          pinScroll();
        });
      })();
      document.getElementById("pHand").addEventListener("change", function (e) { persistPrefs({ handedness: e.target.value }); });
      document.getElementById("pSort").addEventListener("change", function (e) { persistPrefs({ card_sort: e.target.value }); });
      document.getElementById("pSize").addEventListener("change", function (e) { persistPrefs({ index_size: e.target.value }); });
      document.getElementById("pLayout").addEventListener("change", function (e) { persistPrefs({ video_layout: e.target.value }); });
      document.getElementById("pContrast").addEventListener("change", function (e) { persistPrefs({ high_contrast: e.target.checked }); });

      window.addEventListener("fch:native-prefs", function (ev) {
        if (ev && ev.detail && typeof ev.detail === "object") {
          prefs = Object.assign({}, DEFAULT_PREFS, ev.detail);
          mediaState.mic = prefs.auto_join_audio !== false;
          mediaState.cam = prefs.auto_join_camera !== false;
          mediaState.layout = prefs.video_layout || "top_strip";
          mediaState.audioOnly = mediaState.layout === "audio_only";
          mediaState.otherCall = mediaState.layout === "external_call";
          applyPrefs();
        }
      });

      readInitialPrefs();
      renderGameTabs();
      applyPrefs();
    })();
  </script>
</body>
</html>`;
}
