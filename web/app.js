"use strict";

const $ = (id) => document.getElementById(id);
const log = $("log"), input = $("input"), chips = $("chips"), statusEl = $("status");
const bridge = (action, extra = {}) =>
  window.webkit.messageHandlers.bridge.postMessage({ action, ...extra });

let busy = false;
let current = null;      // { el, raw } for the assistant message being streamed
let renderQueued = false;
let aboutText = "", showAboutHint = false;
const emptyTemplate = $("empty") ? $("empty").cloneNode(true) : null;

// ---------- Markdown + math ----------

marked.setOptions({ gfm: true, breaks: false });

function escapeHtml(s) {
  return s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
}

function renderMarkdown(src) {
  const code = [], math = [];
  const keepCode = (m) => { code.push(m); return `\u0000C${code.length - 1}\u0000`; };
  const keepMath = (tex, display) => { math.push({ tex, display }); return `@@M${math.length - 1}@@`; };

  // Protect code first so `$` inside code is not treated as math.
  src = src.replace(/```[\s\S]*?(?:```|$)/g, keepCode).replace(/`[^`\n]+`/g, keepCode);
  src = src
    .replace(/\$\$([\s\S]+?)\$\$/g, (_, t) => keepMath(t, true))
    .replace(/\\\[([\s\S]+?)\\\]/g, (_, t) => keepMath(t, true))
    .replace(/\\\(([\s\S]+?)\\\)/g, (_, t) => keepMath(t, false))
    .replace(/(^|[^\\$])\$(?!\s)((?:\\.|[^$\\\n])+?)(?<!\s)\$(?!\d)/g, (_, pre, t) => pre + keepMath(t, false));
  src = src.replace(/\u0000C(\d+)\u0000/g, (_, i) => code[+i]);

  let html = DOMPurify.sanitize(marked.parse(src));
  return html.replace(/@@M(\d+)@@/g, (_, i) => {
    const m = math[+i];
    try {
      return katex.renderToString(m.tex, { displayMode: m.display, throwOnError: false, strict: "ignore", trust: false });
    } catch (e) {
      return `<code>${escapeHtml(m.tex)}</code>`;
    }
  });
}

// ---------- Log helpers ----------

function scrollToEnd(force = false) {
  const nearBottom = log.scrollHeight - log.scrollTop - log.clientHeight < 120;
  if (force || nearBottom) log.scrollTop = log.scrollHeight;
}

function addNote(text, err = false) {
  if (!text) return;
  const n = document.createElement("div");
  n.className = "note" + (err ? " err" : "");
  n.textContent = text;
  log.appendChild(n);
  scrollToEnd(true);
}

function hideEmpty() { const e = $("empty"); if (e) e.remove(); }

function addUserMessage(text, atts) {
  hideEmpty();
  const el = document.createElement("div");
  el.className = "msg user";
  if (atts.length) {
    const box = document.createElement("div");
    box.className = "atts";
    for (const a of atts) {
      if (a.thumb) { const img = document.createElement("img"); img.src = a.thumb; box.appendChild(img); }
      else { const s = document.createElement("span"); s.textContent = (a.kind === "link" ? "🔗 " : "📄 ") + a.name; box.appendChild(s); }
    }
    el.appendChild(box);
  }
  const t = document.createElement("div");
  t.textContent = text || "Explain this.";
  el.appendChild(t);
  log.appendChild(el);
  scrollToEnd(true);
}

function addAutoShot(thumb, caption) {
  const el = document.createElement("div");
  el.className = "autoshot";
  const img = document.createElement("img");
  img.src = thumb;
  const cap = document.createElement("span");
  cap.textContent = "📸 Claude took a screenshot: " + caption.replace(/^Screenshot of /, "");
  el.append(img, cap);
  if (current) log.insertBefore(el, current.el); else log.appendChild(el);
  scrollToEnd(true);
}

function startAssistant() {
  const el = document.createElement("div");
  el.className = "msg assistant";
  log.appendChild(el);
  const ind = document.createElement("div");
  ind.className = "typing";
  ind.innerHTML = '<span class="dots"><i></i><i></i><i></i></span><span class="label"></span>';
  el.appendChild(ind);
  current = { el, raw: "", ind };
  setActivity("Thinking…");
  scrollToEnd(true);
}

// The activity label next to the dots ("Thinking…", "Reading the document…").
function setActivity(text) {
  if (!current) return;
  const label = current.ind.querySelector(".label");
  label.textContent = text || "";
  current.ind.classList.toggle("has-label", !!text);
}

function queueRender() {
  if (renderQueued) return;
  renderQueued = true;
  requestAnimationFrame(() => {
    renderQueued = false;
    if (!current) return;
    current.el.innerHTML = renderMarkdown(current.raw);
    current.el.appendChild(current.ind);   // keep the indicator after the text
    scrollToEnd();
  });
}

function setBusy(b) {
  busy = b;
  $("btn-send").textContent = b ? "Stop" : "Send";
}

function renderChips(items) {
  chips.innerHTML = "";
  for (const a of items) {
    const c = document.createElement("div");
    c.className = "chip";
    if (a.thumb) { const img = document.createElement("img"); img.src = a.thumb; c.appendChild(img); }
    const n = document.createElement("span");
    n.className = "name";
    n.textContent = (a.kind === "pdf" ? "📄 " : a.kind === "link" ? "🔗 " : a.kind === "text" ? "📝 " : "") + a.name;
    n.title = a.name;
    c.appendChild(n);
    const x = document.createElement("button");
    x.className = "x"; x.textContent = "×"; x.title = "Remove";
    x.onclick = () => bridge("removeAttachment", { id: a.id });
    c.appendChild(x);
    chips.appendChild(c);
  }
}

// ---------- Events from Swift ----------

window.App = {
  on(ev) {
    switch (ev.type) {
      case "config":
        if (!document.body.classList.contains("resizing")) setFooterHeight(ev.footerHeight || null, false);
        $("cfg").textContent = ev.found ? "" : "Claude Code not found";
        $("sel-model").value = ev.modelID;
        $("sel-effort").value = ev.effort;
        $("btn-web").classList.toggle("on", !!ev.web);
        aboutText = ev.about || "";
        showAboutHint = !aboutText && !ev.customized;
        updateAboutHint();
        break;
      case "openAbout": openAbout(ev.text); break;
      case "focus": input.focus(); break;
      case "attachments": renderChips(ev.items); break;
      case "userMessage": addUserMessage(ev.text, ev.attachments); break;
      case "assistantStart": setBusy(true); startAssistant(); break;
      case "textBlock": if (current && ev.separate) current.raw += "\n\n"; break;
      case "delta": if (current) { current.raw += ev.text; queueRender(); } break;
      case "status": setActivity(ev.text); break;
      case "assistantEnd":
        if (current) {
          current.el.innerHTML = renderMarkdown(current.raw);
          if (!current.raw.trim()) current.el.remove();
          current = null;
        }
        statusEl.textContent = "";
        addNote(ev.note, ev.stopped);
        setBusy(false);
        break;
      case "autoShot": addAutoShot(ev.thumb, ev.caption); break;
      case "notice": addNote(ev.text); break;
      case "error": addNote(ev.text, true); break;
      case "savedState": {
        const b = $("btn-star");
        b.textContent = ev.on ? "★" : "☆";
        b.classList.toggle("on", ev.on);
        b.disabled = !ev.on && !ev.canSave;
        b.title = ev.on ? "Saved. Click to remove from saved chats" : "Save this chat";
        break;
      }
      case "savedList": renderHistory(ev.items, ev.current); break;
      case "closeHistory": $("history").hidden = true; break;
      case "restore":
        $("history").hidden = true;
        log.innerHTML = "";
        current = null; setBusy(false);
        for (const it of ev.items) {
          if (it.role === "user") addUserMessage(it.text, it.attachments || []);
          else if (it.role === "shot") addAutoShot(it.thumb, it.caption);
          else if (it.role === "assistant") {
            if (it.text && it.text.trim()) {
              const el = document.createElement("div");
              el.className = "msg assistant";
              el.innerHTML = renderMarkdown(it.text);
              log.appendChild(el);
            }
            addNote(it.note, it.stopped);
          }
        }
        addNote("Saved chat reopened. Your next message continues it (the first reply re-reads the conversation).");
        input.focus();
        break;
      case "cleared":
        log.innerHTML = "";
        if (emptyTemplate) { log.appendChild(emptyTemplate.cloneNode(true)); updateAboutHint(); }
        current = null; setBusy(false); statusEl.textContent = "";
        addNote("New conversation.");
        input.focus();
        break;
    }
  },
};

// ---------- Input ----------

// ---------- Resizable input area ----------

const footer = document.querySelector("footer");
const splitter = $("splitter");
let footerH = null;   // null = automatic (grows with the text)

function clampFooter(h) {
  return Math.max(90, Math.min(h, window.innerHeight - 120));
}

function setFooterHeight(h, save = true) {
  footerH = h ? clampFooter(h) : null;
  if (footerH) {
    footer.classList.add("fixed");
    footer.style.height = footerH + "px";
    input.style.height = "";
  } else {
    footer.classList.remove("fixed");
    footer.style.height = "";
    autosize();
  }
  if (save) bridge("saveFooter", { h: footerH || 0 });
}

splitter.addEventListener("pointerdown", (e) => {
  e.preventDefault();
  splitter.setPointerCapture(e.pointerId);
  document.body.classList.add("resizing");
  const move = (ev) => setFooterHeight(window.innerHeight - ev.clientY, false);
  const up = () => {
    splitter.removeEventListener("pointermove", move);
    splitter.removeEventListener("pointerup", up);
    document.body.classList.remove("resizing");
    setFooterHeight(footerH, true);
  };
  splitter.addEventListener("pointermove", move);
  splitter.addEventListener("pointerup", up);
});
splitter.addEventListener("dblclick", () => setFooterHeight(null, true));
window.addEventListener("resize", () => { if (footerH) setFooterHeight(footerH, false); });

function autosize() {
  if (footerH) { input.style.height = ""; return; }
  input.style.height = "auto";
  input.style.height = Math.min(input.scrollHeight + 2, 160) + "px";
}
input.addEventListener("input", autosize);

function submit() {
  if (busy) return;   // only the Stop button stops a reply
  const text = input.value;
  if (!text.trim() && !chips.children.length) return;
  bridge("send", { text });
  input.value = "";
  autosize();
}

input.addEventListener("keydown", (e) => {
  // keyCode 229 = Enter that confirms input-method (e.g. Pinyin) text; don't send on it.
  if (e.key === "Enter" && !e.shiftKey && !e.isComposing && e.keyCode !== 229) { e.preventDefault(); submit(); }
});
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && !$("about").hidden) { e.preventDefault(); closeAbout(); return; }
  if (e.key === "Escape") { e.preventDefault(); bridge("collapse"); }
  if (e.metaKey && e.key.toLowerCase() === "n") { e.preventDefault(); bridge("newChat"); }
});

$("sel-model").onchange = (e) => bridge("setSetting", { key: "model", value: e.target.value });
$("sel-effort").onchange = (e) => bridge("setSetting", { key: "effort", value: e.target.value });
$("btn-web").onclick = () => bridge("setSetting", { key: "web", value: !$("btn-web").classList.contains("on") });
$("btn-send").onclick = () => (busy ? bridge("stop") : submit());
$("btn-new").onclick = () => { $("history").hidden = true; bridge("newChat"); };
$("btn-star").onclick = () => bridge("toggleSaved");
$("btn-history").onclick = () => {
  const h = $("history");
  if (h.hidden) { bridge("listSaved"); h.hidden = false; } else h.hidden = true;
};
$("btn-history-close").onclick = () => { $("history").hidden = true; };

// ---------- About you ----------

function updateAboutHint() {
  document.querySelectorAll(".about-hint").forEach((h) => { h.hidden = !showAboutHint; });
}
function openAbout(text) {
  $("history").hidden = true;
  const t = $("about-text");
  t.value = text != null ? text : aboutText;
  $("about").hidden = false;
  t.focus();
  t.setSelectionRange(t.value.length, t.value.length);
}
function closeAbout() { $("about").hidden = true; input.focus(); }
function saveAbout() {
  bridge("saveAbout", { text: $("about-text").value });
  closeAbout();
}
$("btn-about-close").onclick = closeAbout;
$("btn-about-cancel").onclick = closeAbout;
$("btn-about-save").onclick = saveAbout;
$("about-text").addEventListener("keydown", (e) => {
  if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) { e.preventDefault(); saveAbout(); }
});
// The hint link lives in the empty state, which is re-created on New Conversation.
log.addEventListener("click", (e) => {
  if (e.target.closest(".about-link")) { e.preventDefault(); openAbout(); }
});

function renderHistory(items, currentId) {
  const list = $("history-list");
  list.innerHTML = "";
  if (!items.length) {
    list.innerHTML = '<div class="history-empty">No saved chats yet. Click ☆ in a chat to keep it.</div>';
    return;
  }
  for (const it of items) {
    const row = document.createElement("div");
    row.className = "history-row" + (it.id === currentId ? " current" : "");
    const main = document.createElement("div");
    main.className = "history-main";
    const t = document.createElement("div");
    t.className = "history-title";
    t.textContent = it.title;
    const d = document.createElement("div");
    d.className = "history-date";
    d.textContent = new Date(it.updated * 1000).toLocaleString([], { dateStyle: "medium", timeStyle: "short" }) +
      (it.id === currentId ? " · open now" : "");
    main.append(t, d);
    main.onclick = () => bridge("openSaved", { id: it.id });
    const del = document.createElement("button");
    del.className = "history-del";
    del.textContent = "Delete";
    del.onclick = (e) => {
      e.stopPropagation();
      if (del.dataset.armed) bridge("deleteSaved", { id: it.id });
      else { del.dataset.armed = "1"; del.textContent = "Confirm"; del.classList.add("armed"); }
    };
    row.append(main, del);
    list.appendChild(row);
  }
}
$("btn-menu").onclick = () => bridge("menu");
$("btn-collapse").onclick = () => bridge("collapse");
$("btn-region").onclick = () => bridge("captureRegion");
$("btn-screen").onclick = () => bridge("captureScreen");
$("btn-doc").onclick = () => bridge("attachCurrent");

// ---------- Drag & drop / paste files ----------

function sendFile(file) {
  const r = new FileReader();
  r.onload = () => {
    const s = String(r.result);
    bridge("addFile", { name: file.name || "pasted", mime: file.type, b64: s.slice(s.indexOf(",") + 1) });
  };
  r.readAsDataURL(file);
}

let dragDepth = 0;
document.addEventListener("dragenter", (e) => { e.preventDefault(); dragDepth++; document.body.classList.add("dragging"); });
document.addEventListener("dragleave", () => { if (--dragDepth <= 0) { dragDepth = 0; document.body.classList.remove("dragging"); } });
document.addEventListener("dragover", (e) => e.preventDefault());
document.addEventListener("drop", (e) => {
  e.preventDefault();
  dragDepth = 0; document.body.classList.remove("dragging");
  for (const f of e.dataTransfer.files) sendFile(f);
});
document.addEventListener("paste", (e) => {
  const files = [...(e.clipboardData?.files || [])];
  if (files.length) { e.preventDefault(); files.forEach(sendFile); }
});

// Links in answers open in the default browser (handled natively).
bridge("ready");
input.focus();
