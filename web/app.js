"use strict";

const $ = (id) => document.getElementById(id);
const log = $("log"), input = $("input"), chips = $("chips");
const bridge = (action, extra = {}) =>
  window.webkit.messageHandlers.bridge.postMessage({ action, ...extra });

let busy = false;
let current = null;      // { el, raw } for the assistant message being streamed
let renderQueued = false;
let aboutText = "", showAboutHint = false;
let signIn = false;      // ChatGPT is chosen but nobody is signed in
const emptyTemplate = $("empty").cloneNode(true);

// make("div", "chip", "text"): an element with a class and plain text.
function make(tag, cls, text) {
  const el = document.createElement(tag);
  if (cls) el.className = cls;
  if (text) el.textContent = text;
  return el;
}
const icon = (name) => {
  const t = document.createElement("template");
  t.innerHTML = `<svg><use href="#i-${name}"/></svg>`;
  return t.content.firstChild;
};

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
    .replace(/(^|[^\\$])\$(?!\s)((?:\\[\s\S]|[^$\\\n]|\n(?!\s*\n))+?)(?<!\s)\$(?!\d)/g, (_, pre, t) => pre + keepMath(t, false));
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
  log.appendChild(make("div", "note" + (err ? " err" : ""), text));
  scrollToEnd(true);
}

function addUserMessage(text, atts) {
  if ($("empty")) $("empty").remove();
  const el = make("div", "msg user");
  if (atts.length) {
    const box = make("div", "atts");
    for (const a of atts) {
      if (a.thumb) { const img = make("img"); img.src = a.thumb; box.appendChild(img); }
      else box.appendChild(make("span", "", a.name));
    }
    el.appendChild(box);
  }
  el.appendChild(make("div", "", text || "Explain this."));
  log.appendChild(el);
  scrollToEnd(true);
}

// One line for each thing the assistant read, looked at or noted, so nothing happens unseen.
function addActivity(text, thumbs) {
  const el = make("div", "activity");
  const label = make("span", "", text);
  label.title = text;
  el.appendChild(label);
  for (const t of thumbs || []) { const img = make("img"); img.src = t; el.appendChild(img); }
  if (current) log.insertBefore(el, current.el); else log.appendChild(el);
  scrollToEnd();
}

// A finished answer, with a button that copies its Markdown and TeX source.
function finishAnswer(el, raw) {
  el.innerHTML = renderMarkdown(raw);
  const b = make("button", "copy", "Copy");
  b.onclick = () => { bridge("copy", { text: raw }); b.textContent = "Copied"; setTimeout(() => (b.textContent = "Copy"), 1200); };
  el.appendChild(b);
}

// ---------- Work mode ----------

// A question from the tools. The assistant waits until it is answered.
function askUser(q) {
  document.querySelectorAll(".ask").forEach((n) => n.remove());
  const el = make("div", "ask");
  el.setAttribute("role", "group");
  const text = make("div", "ask-text");
  if (q.kind === "command") {
    text.append(make("b", "", `Run this command for ${q.who}?`));
    if (q.why) text.append(make("div", "", q.why));
    el.append(text, make("pre", "", q.subject),
      make("div", "small", `Runs in ${q.folder}, without network, and can write only there. Undo doesn't cover it.`));
  } else if (q.kind === "file") {
    text.append(make("b", "", `Let ${q.who} change this file?`));
    el.append(text, make("div", "path", q.subject), make("div", "small", "It isn't a LaTeX or text file, so Margin asks first. This covers the rest of this chat."));
  } else {
    text.append(make("b", "", `Let ${q.who} change notes in this folder?`));
    el.append(text, make("div", "path", q.subject), make("div", "small", "Includes everything inside it, and Margin won't ask again for it. Earlier versions are kept, and you can remove the folder under ⋯ → Work Folders."));
  }
  const row = make("div", "ask-actions");
  const answer = (allow) => { bridge("answer", { id: q.id, allow }); el.remove(); setActivity("Working…"); };
  const no = make("button", "", q.kind === "command" ? "Don't run" : "Don't allow");
  const yes = make("button", "primary", q.kind === "command" ? "Run once" : q.kind === "file" ? "Allow" : "Allow folder");
  no.onclick = () => answer(false);
  yes.onclick = () => answer(true);
  row.append(no, yes);
  el.append(row);
  log.appendChild(el);
  setActivity("Waiting for your answer…");
  scrollToEnd(true);
}

// What was changed for one question, with the lines before and after, and Undo.
function addChanges(c) {
  const el = make("div", "changes");
  el.dataset.turn = c.turn;
  const head = make("div", "changes-head");
  const count = c.files.reduce((n, f) => n + f.hunks.length, 0);
  head.append(make("b", "", c.files.length === 1
    ? (c.files[0].new ? "Created " : "Changed ") + c.files[0].name
    : `${count} changes in ${c.files.length} files`));
  const undo = make("button", "", "Undo");
  undo.onclick = () => { undo.disabled = true; bridge("undo", { turn: c.turn }); setTimeout(() => (undo.disabled = false), 1500); };
  head.append(undo);
  el.append(head);
  const details = make("details");
  details.append(make("summary", "", "Show what changed"));
  for (const f of c.files) {
    for (const h of f.hunks) {
      details.append(make("div", "where", `${f.name}, line ${h.line}${h.all ? " and elsewhere" : ""}`));
      const pre = make("pre");
      for (const [sign, cls, text] of diffLines(h.old, h.new)) pre.append(make("span", cls, sign + " " + text));
      details.append(pre);
    }
  }
  el.append(details);
  if (c.undone) markUndone(el);
  log.appendChild(el);
  scrollToEnd();
}
function markUndone(el) {
  el.classList.add("undone");
  el.querySelector(".changes-head button").replaceWith(make("span", "small", "Undone"));
}
// Common first and last lines are shown once, as context.
function diffLines(a, b) {
  const x = a ? a.split("\n") : [], y = b ? b.split("\n") : [];
  let i = 0, j = 0;
  while (i < x.length && i < y.length && x[i] === y[i]) i++;
  while (j < x.length - i && j < y.length - i && x[x.length - 1 - j] === y[y.length - 1 - j]) j++;
  return [
    ...x.slice(Math.max(0, i - 1), i).map((t) => [" ", "same", t]),
    ...x.slice(i, x.length - j).map((t) => ["−", "del", t]),
    ...y.slice(i, y.length - j).map((t) => ["+", "add", t]),
    ...x.slice(x.length - j, x.length - j + 1).map((t) => [" ", "same", t]),
  ];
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
  $("btn-send").querySelector("use").setAttribute("href", b ? "#i-stop" : "#i-send");
  $("btn-send").title = b ? "Stop" : "Send (Enter)";
  $("btn-send").setAttribute("aria-label", b ? "Stop" : "Send");
}

function renderChips(items) {
  chips.innerHTML = "";
  for (const a of items) {
    const c = make("div", "chip");
    if (a.thumb) { const img = make("img"); img.src = a.thumb; c.appendChild(img); }
    else c.appendChild(icon(a.kind === "link" ? "web" : "doc"));
    const n = make("span", "name", a.name);
    n.title = a.name;
    const x = make("button", "icon");
    x.title = "Remove";
    x.appendChild(icon("close"));
    x.onclick = () => bridge("removeAttachment", { id: a.id });
    c.append(n, x);
    chips.appendChild(c);
  }
}

function renderSignIn(needed, waiting) {
  signIn = needed;
  $("signin").hidden = !needed;
  const [text, button] = $("signin").children;
  text.textContent = waiting ? "Finish signing in in your browser." : "Margin uses your own ChatGPT plan.";
  button.textContent = waiting ? "Cancel" : "Sign in with ChatGPT";
  button.classList.toggle("primary", !waiting);
  button.onclick = () => bridge(waiting ? "cancelSignIn" : "signIn");
}

// A chat stays with the assistant it was started with.
function offerSwitch(ev) {
  document.querySelectorAll(".note.switch-engine").forEach((n) => n.remove());
  const el = make("div", "note switch-engine", `This chat is with ${ev.from}, so ${ev.to} needs a new one.` +
    (ev.saved ? "" : " Save this one first (☆ at the top) if you want to keep it."));
  const b = make("button", "", `New chat with ${ev.to}`);
  b.onclick = () => bridge("switchEngine", { value: ev.value });
  el.appendChild(b);
  log.appendChild(el);
  scrollToEnd(true);
}

// How much of the conversation is re-read with every question. Quiet until it matters.
function renderMeter(tokens) {
  const m = $("meter");
  m.hidden = tokens < 30000;
  if (m.hidden) return;
  m.textContent = `Each question now re-reads ${Math.round(tokens / 1000)}k tokens. `;
  const b = make("button", "", "Start fresh");
  b.onclick = () => bridge("newChat");
  m.append(b, " when you change topic.");
}

// ---------- Events from Swift ----------

window.App = {
  on(ev) {
    switch (ev.type) {
      case "config":
        if (!document.body.classList.contains("resizing")) setFooterHeight(ev.footerHeight || null, false);
        $("doc").classList.toggle("err", !ev.found);
        if (!ev.found) $("doc").textContent = ev.tool + " not found";
        else if ($("doc").textContent.endsWith(" not found")) $("doc").textContent = "";
        $("btn-model").textContent = ev.modelName;
        $("btn-model").setAttribute("aria-label", "Model: " + ev.modelName);
        renderSignIn(ev.signIn, ev.signingIn);
        $("sel-effort").value = ev.effort;
        $("btn-web").classList.toggle("on", !!ev.web);
        $("btn-work").classList.toggle("on", !!ev.work);
        $("btn-work").setAttribute("aria-pressed", !!ev.work);
        input.placeholder = ev.work ? "Ask, or say what to change…" : "Ask about what you're reading…";
        aboutText = ev.about || "";
        showAboutHint = !aboutText && !ev.customized;
        updateAboutHint();
        break;
      case "openAbout": openAbout(ev.text); break;
      case "document": if (!$("doc").classList.contains("err")) $("doc").textContent = $("doc").title = ev.title || ""; break;
      case "switchEngine": offerSwitch(ev); break;
      case "context": renderMeter(ev.tokens); break;
      case "memory": renderMemory(ev.on, ev.items); break;
      case "focus": input.focus(); break;
      case "draft": if (ev.text) { input.value = ev.text; autosize(); } break;
      case "attachments": renderChips(ev.items); break;
      case "userMessage": addUserMessage(ev.text, ev.attachments); break;
      case "assistantStart": setBusy(true); startAssistant(); break;
      case "textBlock": if (current && ev.separate) current.raw += "\n\n"; break;
      case "delta": if (current) { current.raw += ev.text; queueRender(); } break;
      case "status": setActivity(ev.text); break;
      case "assistantEnd":
        if (current) {
          if (current.raw.trim()) finishAnswer(current.el, current.raw); else current.el.remove();
          current = null;
        }
        addNote(ev.note, ev.stopped);
        setBusy(false);
        break;
      case "activity": addActivity(ev.text, ev.thumbs); break;
      case "question": askUser(ev); break;
      case "questionDone": document.querySelectorAll(".ask").forEach((n) => n.remove()); break;
      case "changes": addChanges(ev); break;
      case "undone":
        if (ev.all) document.querySelectorAll(`.changes[data-turn="${ev.turn}"]:not(.undone)`).forEach(markUndone);
        break;
      case "notice": addNote(ev.text); break;
      case "error": addNote(ev.text, true); break;
      case "savedState": {
        const b = $("btn-star");
        b.classList.toggle("on", ev.on);
        b.disabled = !ev.on && !ev.canSave;
        b.title = ev.on ? "Saved. Click to remove it from saved chats" : "Save this chat";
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
          else if (it.role === "activity") addActivity(it.text, it.thumbs);
          else if (it.role === "changes") addChanges(it);
          else if (it.role === "shot") addActivity(it.caption, [it.thumb]);   // saved by 0.1
          else if (it.role === "assistant") {
            if (it.text && it.text.trim()) {
              const el = make("div", "msg assistant");
              finishAnswer(el, it.text);
              log.appendChild(el);
            }
            addNote(it.note, it.stopped);
          }
        }
        addNote("Saved chat reopened. Your next message continues it.");
        input.focus();
        break;
      case "cleared":
        log.innerHTML = "";
        log.appendChild(emptyTemplate.cloneNode(true));
        updateAboutHint();
        renderMeter(0);
        current = null; setBusy(false);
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
  return Math.max(96, Math.min(h, window.innerHeight - 120));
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
  if (busy || signIn) return;   // only the Stop button stops a reply; keep the text until signed in
  const text = input.value;
  if (!text.trim() && !chips.children.length) return;
  bridge("send", { text });
  input.value = "";
  autosize();
}

// The buttons of the empty state.
log.addEventListener("click", (e) => {
  const b = e.target.closest(".starters button");
  if (!b || busy) return;
  if (b.dataset.act) bridge(b.dataset.act); else if (!signIn) bridge("send", { text: b.dataset.ask });
});

input.addEventListener("keydown", (e) => {
  // keyCode 229 = Enter that confirms input-method (e.g. Pinyin) text; don't send on it.
  if (e.key === "Enter" && !e.shiftKey && !e.isComposing && e.keyCode !== 229) { e.preventDefault(); submit(); }
});
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape") {
    e.preventDefault();
    if (document.querySelector(".sheet:not([hidden])")) closeSheets(); else bridge("collapse");
  }
  if (e.metaKey && e.key.toLowerCase() === "n") { e.preventDefault(); bridge("newChat"); }
});

// The model menu is a native one, because it has submenus.
$("btn-model").onclick = (e) => {
  const r = e.currentTarget.getBoundingClientRect();
  bridge("modelMenu", { x: r.left, y: r.top });
};
$("sel-effort").onchange = (e) => bridge("setSetting", { key: "effort", value: e.target.value });
$("btn-web").onclick = () => bridge("setSetting", { key: "web", value: !$("btn-web").classList.contains("on") });
$("btn-work").onclick = () => bridge("setSetting", { key: "work" });
$("btn-send").onclick = () => (busy ? bridge("stop") : submit());
$("btn-new").onclick = () => bridge("newChat");
$("btn-star").onclick = () => bridge("toggleSaved");
$("btn-history").onclick = () => { bridge("listSaved"); $("history").hidden = false; };
function closeSheets() {
  document.querySelectorAll(".sheet").forEach((s) => (s.hidden = true));
  input.focus();
}
document.querySelectorAll(".sheet-close").forEach((b) => (b.onclick = closeSheets));

// ---------- About you, memory ----------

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
function saveAbout() {
  bridge("saveAbout", { text: $("about-text").value });
  closeSheets();
}
$("btn-about-save").onclick = saveAbout;
$("memory-on").onchange = (e) => bridge("setMemory", { on: e.target.checked });

// A row with a title, a subtitle and a delete button that asks once more.
function listItem(title, sub, onDelete) {
  const row = make("div", "item");
  const main = make("div");
  main.append(make("div", "title", title), make("div", "sub", sub));
  row.append(main, confirmButton("Delete", onDelete));
  return row;
}
function confirmButton(label, action) {
  const b = make("button", "", label);
  b.onclick = (e) => {
    e.stopPropagation();
    if (b.classList.contains("armed")) action();
    else { b.classList.add("armed"); b.textContent = "Confirm"; }
  };
  return b;
}

function renderMemory(on, items) {
  $("memory-on").checked = on;
  const box = $("notes");
  box.innerHTML = "";
  for (const it of items) {
    box.appendChild(listItem(it.text, it.paper ? it.title || it.paper : "About you", () => bridge("deleteNote", { id: it.id })));
  }
  if (items.length) {
    const b = confirmButton("Delete all notes", () => bridge("clearNotes"));
    b.classList.add("clear");
    box.appendChild(b);
  } else if (on) box.appendChild(make("div", "empty-list", "No notes yet."));
}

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
  if (!items.length) list.appendChild(make("div", "empty-list", "Nothing saved yet. Chats are deleted when you start a new one, unless you star them."));
  for (const it of items) {
    const date = new Date(it.updated * 1000).toLocaleString([], { dateStyle: "medium", timeStyle: "short" });
    const open = it.id === currentId;
    const row = listItem(it.title, date + (it.engine ? " · " + it.engine : "") + (open ? " · open now" : ""), () => bridge("deleteSaved", { id: it.id }));
    row.classList.toggle("current", open);
    row.onclick = () => bridge("openSaved", { id: it.id });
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
