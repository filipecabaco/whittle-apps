// Whittle Assistant: the panels of widgets and the chat, drawn with the kit.
// Like kit.js, everything from Whittle or a model goes on the page as text, never HTML.
(() => {
  "use strict";

  const $ = (id) => document.getElementById(id);
  // kit.js runs first: both are deferred, and it comes earlier on the page.
  const { el } = WhittleKit;
  const button = (label, cls, onclick, extra = {}) => {
    const b = el("button", `k-button ${cls || ""}`, label);
    b.type = "button";
    b.onclick = onclick;
    Object.entries(extra).forEach(([k, v]) => b.setAttribute(k, v));
    return b;
  };

  let key, sizes;
  let panel = { id: "main", name: "Main" };
  let panels = [];
  let widgets = [];
  let editing = false;
  let view = "panel";
  const mounted = new Map();
  // Each board's last answer, so drawing a panel again (editing it, coming back to
  // it) shows that answer and asks again only when it's due, not every board at once.
  const answers = new Map();
  const asks = (w) => `${w.model}\n${w.request}`;
  const LAST = "whittle-assistant-panel";
  const at = (id) => `/p/${encodeURIComponent(id)}`;

  // The chat, kept for this browser session, so a reload or a trip to a panel doesn't lose it.
  const STORE = "whittle-assistant-chat";
  let turns = [];
  let shown = [];

  async function api(method, path, body) {
    let res;
    try {
      res = await fetch(path, {
        method,
        headers: { "content-type": "application/json", "x-assistant-key": key },
        body: body == null ? undefined : JSON.stringify(body),
      });
    } catch {
      throw new Error("The assistant isn't running. Start it again: whittle-assistant open");
    }
    const reply = await res.json().catch(() => ({ status: "error", why: "The assistant answered in a way this page doesn't know. Reload it." }));
    if (!res.ok) throw new Error(reply.why || "That didn't work.");
    return reply;
  }

  // ---- The spaces: each panel, and the chat ----

  function go(to, { push = true } = {}) {
    view = to;
    $("view-panel").hidden = view !== "panel";
    $("view-chat").hidden = view !== "chat";
    drawRail();
    document.title = view === "chat" ? "Chat · Whittle Assistant" : `${panel.name} · Whittle Assistant`;
    const path = view === "chat" ? "/chat" : at(panel.id);
    if (push && location.pathname !== path) history.pushState(null, "", path);
    if (view === "chat") { $("log").scrollTop = $("log").scrollHeight; $("text").focus(); }
  }

  // Shows a panel, fetched again, in place of the one shown.
  async function open(id, { push = true, highlight } = {}) {
    try {
      take(await api("GET", `/api/panels/${encodeURIComponent(id)}`));
    } catch (error) {
      go("panel", { push });
      notice(error.message);
      return;
    }
    editing = false;
    setEditing();
    go("panel", { push });
    drawPanel();
    refreshPins();
    if (highlight) mark(highlight);
  }

  // What the API gives for a panel: which one, its widgets, and every panel.
  function take(board) {
    panel = board.panel;
    widgets = board.widgets;
    panels = board.panels;
    if (board.sizes) sizes = board.sizes;
    try { localStorage.setItem(LAST, panel.id); } catch {}
  }

  // Takes a panel from the API and draws it, with the rail.
  function show(board) { take(board); drawPanel(); drawRail(); }

  // The rail: the chat, then every panel, the one shown marked.
  function drawRail() {
    $("panels").replaceChildren(...panels.map((p) => {
      const li = el("li");
      const a = el("a", "a-nav");
      a.href = at(p.id);
      a.dataset.view = "panel";
      a.dataset.panel = p.id;
      const dot = el("span", "a-dot");
      dot.setAttribute("aria-hidden", "true");
      a.append(dot, el("span", "a-name", p.name));
      if (p.count) a.append(el("span", "a-count", p.count));
      if (view === "panel" && p.id === panel.id) a.setAttribute("aria-current", "page");
      li.append(a);
      return li;
    }));
    const chat = document.querySelector('.a-rail [data-view="chat"]');
    if (view === "chat") chat.setAttribute("aria-current", "page");
    else chat.removeAttribute("aria-current");
  }

  // A new panel, named in the rail where it will be.
  function addPanel() {
    const add = $("add-panel");
    const form = el("form", "a-add-form");
    const input = el("input", "k-input");
    input.placeholder = "Name, such as Work";
    input.maxLength = 40;
    input.setAttribute("aria-label", "The new panel's name");
    form.append(input);
    add.hidden = true;
    add.after(form);
    input.focus();
    const done = () => { form.remove(); add.hidden = false; };
    input.onkeydown = (e) => { if (e.key === "Escape") { done(); add.focus(); } };
    input.onblur = () => { if (!input.value.trim() && !input.disabled) done(); };
    form.onsubmit = async (e) => {
      e.preventDefault();
      const name = input.value.trim();
      if (!name) return;
      input.disabled = true;
      try {
        const board = await api("POST", "/api/panels", { name });
        done();
        await open(board.panel.id);
      } catch (error) {
        input.disabled = false;
        input.focus();
        notice(error.message);
      }
    };
  }

  // Opens the chat with something to finish typing.
  function compose(text) {
    go("chat");
    const t = $("text");
    t.value = text;
    grow();
    t.focus();
    t.setSelectionRange(text.length, text.length);
  }

  // ---- A panel ----

  function drawPanel() {
    mounted.forEach((m) => m.stop());
    mounted.clear();
    const visible = widgets.filter((w) => !w.hidden);
    const list = editing ? widgets : visible;

    $("panel-title").textContent = panel.name;
    $("panel-sub").textContent = widgets.length
      ? `${visible.length} ${visible.length === 1 ? "widget" : "widgets"}${widgets.length > visible.length ? `, ${widgets.length - visible.length} hidden` : ""}, each asking one of Whittle's models on this Mac.`
      : "Widgets that each ask one of Whittle's models on this Mac.";

    $("panel").replaceChildren(...(editing ? [settings()] : []), ...(list.length ? list.map(card) : [empty()]));
  }

  // What an empty panel offers: a few widgets to make right here, or the chat.
  function empty() {
    const n = el("div", "a-empty");
    n.append(el("h2", "a-empty-title", `Nothing on ${panel.name} yet`), el("p", "a-empty-text", "A widget asks one of Whittle's models on this Mac and shows the answer, again every so often. Start with one of these, or describe your own."));
    const row = el("div", "a-starts");
    ["battery and disk", "the time in Tokyo and Lisbon", "which docker containers are running"].forEach((s) => {
      const b = button(s, "outline a-start", () => make(s, b));
      row.append(b);
    });
    row.append(button("Describe one in the chat", "ghost", () => compose("make a widget that shows ")));
    n.append(row);
    return n;
  }

  async function make(request, b) {
    b.disabled = true;
    b.textContent = `Making ${request}…`;
    try {
      const reply = await api("POST", "/api/widgets", { request, panel: panel.id });
      await reload(reply.widget?.name);
    } catch (error) {
      b.disabled = false;
      b.textContent = request;
      notice(error.message);
    }
  }

  function card(w) {
    const n = el("section", `k-card a-widget${w.hidden ? " a-off" : ""}`);
    // Its columns and rows; narrower screens give it at least half the row.
    n.style.setProperty("--c", w.columns || 3);
    n.style.setProperty("--cm", Math.max(w.columns || 3, 3));
    n.style.setProperty("--r", w.rows || 1);
    n.dataset.name = w.name;
    n.setAttribute("aria-label", w.title);

    const head = el("div", "a-widget-head");
    const title = el("h2", "a-widget-title");
    const link = el("a", null, w.title);
    link.href = `/w/${encodeURIComponent(w.name)}`;
    link.title = "Open it on a page of its own";
    title.append(link);
    head.append(title, el("span", "k-badge secondary", w.model));
    n.append(head);

    if (editing) n.append(tools(w));

    const body = el("div", "k-root a-widget-body");
    n.append(body);
    if (!w.hidden) {
      const last = answers.get(w.name);
      const kept = last && last.asks === asks(w) ? last : {};
      mounted.set(w.name, WhittleKit.mount(body, w.view, {
        app: w,
        key,
        url: `/api/widgets/${encodeURIComponent(w.name)}/run`,
        result: kept.result,
        updated: kept.updated,
        ran: kept.ran,
        // Only an answer: an error is tried again, and a question waits for the person on the page.
        done: (result, updated) => {
          if (["error", "ask", "choose"].includes(result.status)) answers.delete(w.name);
          else answers.set(w.name, { asks: asks(w), result, updated, ran: Date.now() });
        },
      }));
    }
    else body.append(el("p", "k-meta", "Hidden here. Show it to put it back."));

    if (editing) {
      n.draggable = true;
      n.ondragstart = (e) => { e.dataTransfer.setData("text/plain", w.name); n.classList.add("a-dragging"); };
      n.ondragend = () => n.classList.remove("a-dragging");
      n.ondragover = (e) => { e.preventDefault(); n.classList.add("a-over"); };
      n.ondragleave = () => n.classList.remove("a-over");
      n.ondrop = (e) => { e.preventDefault(); n.classList.remove("a-over"); move(e.dataTransfer.getData("text/plain"), w.name); };
    }
    return n;
  }

  // In edit mode: where it goes, how wide, which panel, and changing or removing it.
  function tools(w) {
    const bar = el("div", "a-tools");
    const i = widgets.indexOf(w);

    // Its size: columns of the panel's 6, and rows.
    const cols = choice(`How many columns ${w.title} takes`, range(sizes?.columns || 6).map((c) => [c, `${c} ${c === 1 ? "column" : "columns"}`]), w.columns);
    const rows = choice(`How many rows ${w.title} takes`, range(sizes?.rows || 3).map((r) => [r, `${r} ${r === 1 ? "row" : "rows"}`]), w.rows);
    cols.onchange = rows.onchange = () => save({ sizes: { [w.name]: `${cols.value}x${rows.value}` } }, w.name);

    const earlier = button("Earlier", "ghost", () => move(w.name, widgets[i - 1].name), { "aria-label": `Move ${w.title} earlier` });
    const later = button("Later", "ghost", () => move(w.name, widgets[i + 1].name, true), { "aria-label": `Move ${w.title} later` });
    earlier.disabled = i === 0;
    later.disabled = i === widgets.length - 1;
    bar.append(earlier, later, cols, rows);

    // How often a board asks again.
    if (w.block === "board") {
      const often = [[10, "10 s"], [30, "30 s"], [60, "1 min"], [300, "5 min"], [900, "15 min"], [3600, "1 h"]];
      if (w.every && !often.some(([s]) => s === w.every)) often.push([w.every, `${w.every} s`]);
      const every = choice(`How often ${w.title} runs again`, often.sort((a, b) => a[0] - b[0]).map(([s, t]) => [s, `Every ${t}`]), w.every);
      every.onchange = () => setEvery(w, Number(every.value));
      bar.append(every);
    }

    if (panels.length > 1) {
      const to = el("select", "k-select a-size");
      to.setAttribute("aria-label", `Move ${w.title} to another panel`);
      const stay = el("option", null, `On ${panel.name}`);
      stay.value = "";
      to.append(stay, ...panels.filter((p) => p.id !== panel.id).map((p) => { const o = el("option", null, `Move to ${p.name}`); o.value = p.id; return o; }));
      to.onchange = () => to.value && moveTo(w, to.value);
      bar.append(to);
    }

    bar.append(
      button(w.hidden ? "Show" : "Hide", "ghost", () => toggle(w)),
      button("Change in chat", "ghost", () => compose(`@${w.name} `)),
      button("Remove", "ghost a-danger", () => remove(w)),
    );
    return bar;
  }

  function choice(label, options, value) {
    const s = el("select", "k-select a-size");
    s.setAttribute("aria-label", label);
    options.forEach(([v, text]) => { const o = el("option", null, text); o.value = String(v); s.append(o); });
    s.value = String(value);
    return s;
  }

  function range(n) {
    return Array.from({ length: n }, (_, i) => i + 1);
  }

  async function setEvery(w, seconds) {
    try {
      await api("PUT", `/api/widgets/${encodeURIComponent(w.name)}/every`, { every: seconds });
      await reload();
      document.querySelector(`.a-widget[data-name="${CSS.escape(w.name)}"] .a-tools select[aria-label^="How often"]`)?.focus();
    } catch (error) {
      notice(error.message);
    }
  }

  // In edit mode, above the widgets: the panel's name, and removing it.
  function settings() {
    const n = el("div", "a-settings");
    const field = el("div", "a-field");
    const label = el("label", "k-label", "Name");
    const input = el("input", "k-input a-rename");
    input.id = "panel-name";
    label.htmlFor = input.id;
    input.value = panel.name;
    input.maxLength = 40;
    input.onchange = async () => {
      const name = input.value.trim();
      if (!name || name === panel.name) { input.value = panel.name; return; }
      await save({ name });
      document.title = `${panel.name} · Whittle Assistant`;
      refreshPins();
    };
    input.onkeydown = (e) => { if (e.key === "Enter") { e.preventDefault(); input.blur(); } };
    field.append(label, input);
    n.append(field);
    if (panels.length > 1) n.append(button("Remove panel", "ghost a-danger", removePanel));
    return n;
  }

  async function removePanel() {
    const to = panels.find((p) => p.id !== panel.id);
    const first = panels[0].id === panel.id ? to : panels[0];
    const what = widgets.length ? ` Its ${widgets.length === 1 ? "widget moves" : `${widgets.length} widgets move`} to ${first.name}.` : "";
    if (!confirm(`Remove ${panel.name}?${what}`)) return;
    try {
      const reply = await api("DELETE", `/api/panels/${encodeURIComponent(panel.id)}`);
      await open(reply.panels[0].id);
    } catch (error) {
      notice(error.message);
    }
  }

  function setEditing() {
    $("edit").setAttribute("aria-pressed", String(editing));
    $("edit").textContent = editing ? "Done" : "Edit";
    document.body.classList.toggle("a-editing", editing);
  }

  async function move(name, before, after = false) {
    if (!name || name === before) return;
    const order = widgets.map((w) => w.name).filter((n) => n !== name);
    const i = order.indexOf(before);
    order.splice(after ? i + 1 : i, 0, name);
    await save({ order }, name);
  }

  async function moveTo(w, id) {
    try {
      await api("POST", `/api/panels/${encodeURIComponent(id)}/widgets`, { name: w.name, from: panel.id });
      await reload();
      const to = panels.find((p) => p.id === id);
      notice(`${w.title} is on ${to ? to.name : id} now.`, "info");
    } catch (error) {
      notice(error.message);
    }
  }

  async function toggle(w) {
    const hidden = widgets.filter((x) => x.hidden).map((x) => x.name).filter((n) => n !== w.name);
    if (!w.hidden) hidden.push(w.name);
    await save({ hidden, order: widgets.map((x) => x.name) }, w.name);
  }

  async function remove(w) {
    if (!confirm(`Remove ${w.title}? It's gone from every panel and from Raycast.`)) return;
    try {
      await api("DELETE", `/api/widgets/${encodeURIComponent(w.name)}`);
      await reload();
    } catch (error) {
      notice(error.message);
    }
  }

  async function save(change, focusName) {
    try {
      show(await api("PUT", `/api/panels/${encodeURIComponent(panel.id)}`, change));
      // Keep the keyboard where it was: on the same widget's tools.
      if (focusName) document.querySelector(`.a-widget[data-name="${CSS.escape(focusName)}"] .a-tools .k-button:not(:disabled)`)?.focus();
    } catch (error) {
      notice(error.message);
    }
  }

  async function reload(highlight) {
    show(await api("GET", `/api/panels/${encodeURIComponent(panel.id)}`));
    if (highlight) mark(highlight);
  }

  function mark(name) {
    const n = document.querySelector(`.a-widget[data-name="${CSS.escape(name)}"]`);
    if (!n) return;
    n.classList.add("a-new");
    n.scrollIntoView({ block: "nearest", behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" });
    setTimeout(() => n.classList.remove("a-new"), 2400);
  }

  // Something to say about the panel, said where the panel is.
  function notice(text, tone = "danger") {
    $("view-panel").querySelector(".a-notice")?.remove();
    const n = el("div", `k-alert ${tone} a-notice`);
    n.setAttribute("role", tone === "danger" ? "alert" : "status");
    n.append(el("p", null, text));
    $("panel").before(n);
    setTimeout(() => n.remove(), 6000);
  }

  // ---- The chat ----

  function say(who, reply, { keep = true } = {}) {
    $("log").querySelector(".a-welcome")?.remove();
    const n = el("div", `a-msg a-${who}`);

    if (who === "you") {
      n.append(el("p", "a-bubble", reply));
    } else {
      if (reply.text) n.append(el("p", "a-words", reply.text));
      if (Array.isArray(reply.view) && reply.view.length) {
        const body = el("div", "k-root");
        n.append(body);
        WhittleKit.mount(body, reply.view, {
          app: { name: "chat", model: reply.model, block: "ask" },
          key,
          result: reply.result,
          url: "/api/run",
          params: { model: reply.model, input: reply.request },
        });
      }
      const foot = el("div", "a-foot");
      if (reply.model) foot.append(el("span", "k-meta", reply.model === "large" ? "Answered by the large model." : `Answered by ${reply.model}.`));
      if (reply.pin) foot.append(button(`Pin to ${panel.name}`, "outline a-small-button a-pin", (e) => pin(reply.pin, e.currentTarget)));
      if (reply.widget) foot.append(button("See it", "outline a-small-button", () => toPanel(reply.widget.name, reply.panel)));
      if (reply.kind === "confirm") {
        // Removing waits for the person. A chat brought back from before can't agree again.
        const yes = button(reply.yes || "Remove", "a-small-button a-destroy", () => agree(reply, foot));
        const no = button("Keep it", "ghost a-small-button", () => foot.replaceChildren(el("span", "k-meta", "Kept.")));
        yes.disabled = no.disabled = !keep;
        foot.append(yes, no);
      }
      if (foot.childNodes.length) n.append(foot);
    }

    $("log").append(n);
    $("log").scrollTop = $("log").scrollHeight;
    if (keep) remember(who, reply);
    return n;
  }

  function remember(who, reply) {
    $("clear").hidden = false;
    shown.push({ who, reply });
    shown = shown.slice(-40);
    try { sessionStorage.setItem(STORE, JSON.stringify({ shown, turns })); } catch {}
  }

  function welcome() {
    const n = el("div", "a-welcome");
    n.append(
      el("h2", "a-empty-title", "Ask Whittle"),
      el("p", "a-empty-text", "Each message goes to the smallest model on this Mac that takes it. Lists come back as tables and readings as stats, and you can pin any of them to a panel."),
    );
    const row = el("div", "a-starts");
    ["which docker containers are running", "battery and disk", "make a widget that shows the time in Tokyo and Lisbon"].forEach((s) =>
      row.append(button(s, "outline a-start", () => send(s))),
    );
    n.append(row);
    $("log").replaceChildren(n);
    $("clear").hidden = true;
  }

  // The pin buttons say which panel they pin to: the one last looked at.
  function refreshPins() {
    document.querySelectorAll(".a-pin:not(:disabled)").forEach((b) => { b.textContent = `Pin to ${panel.name}`; });
  }

  // Pinning, making or changing a widget ends on its panel, with that widget marked.
  async function toPanel(name, id) {
    await open(id || panel.id, { highlight: name });
  }

  async function pin(what, b) {
    b.disabled = true;
    b.textContent = "Pinning…";
    try {
      const reply = await api("POST", "/api/widgets", { ...what, panel: panel.id });
      b.textContent = "Pinned";
      await toPanel(reply.widget?.name, reply.panel);
    } catch (error) {
      b.disabled = false;
      b.textContent = `Pin to ${panel.name}`;
      say("whittle", { kind: "answer", text: error.message });
    }
  }

  // The person agreed to what the chat asked about: do it, and show where it changed.
  async function agree(reply, foot) {
    foot.querySelectorAll("button").forEach((b) => { b.disabled = true; });
    let done;
    try {
      done = await api("POST", "/api/do", { action: reply.action, panel: panel.id, yes: true });
    } catch (error) {
      done = { kind: "answer", text: error.message };
    }
    foot.replaceChildren(el("span", "k-meta", "Agreed."));
    say("whittle", done);
    await after(done);
  }

  // After an action: show the panel it changed, or bring the rail up to date.
  async function after(reply) {
    if (reply.kind === "widget") await toPanel(reply.widget.name, reply.panel);
    else if (reply.kind === "done" && reply.panel) await toPanel(reply.highlight, reply.panel);
    else if (reply.kind === "done") await reload().catch(() => {});
  }

  let sending = false;

  async function send(text) {
    text = text.trim();
    if (!text || sending) return;
    sending = true;
    const submit = $("say").querySelector("button[type=submit]");
    submit.disabled = true;
    say("you", text);
    const waiting = el("div", "a-msg a-whittle");
    waiting.append(el("p", "k-meta", "Whittle is working on it…"), WhittleKit.components.skeleton({ lines: 2 }));
    $("log").append(waiting);
    $("log").scrollTop = $("log").scrollHeight;

    let reply;
    try {
      reply = await api("POST", "/api/chat", { text, history: turns.slice(-6), panel: panel.id });
    } catch (error) {
      reply = { kind: "answer", text: error.message };
    }
    waiting.remove();
    turns.push({ role: "you", text }, { role: "whittle", text: reply.text || (reply.result && (reply.result.answer || reply.result.output)) || "" });
    turns = turns.slice(-12);
    say("whittle", reply);

    sending = false;
    submit.disabled = false;
    await after(reply);
  }

  // The box grows with what's typed, up to a few lines.
  function grow() {
    const t = $("text");
    t.style.height = "auto";
    if (!t.value) { t.style.height = ""; t.style.overflowY = "hidden"; return; }
    const border = t.offsetHeight - t.clientHeight;
    t.style.height = `${Math.min(t.scrollHeight + border, 180)}px`;
    t.style.overflowY = t.scrollHeight + border > 180 ? "auto" : "hidden";
  }

  function restore() {
    try {
      const saved = JSON.parse(sessionStorage.getItem(STORE) || "null");
      if (saved && Array.isArray(saved.shown) && saved.shown.length) {
        turns = Array.isArray(saved.turns) ? saved.turns : [];
        saved.shown.forEach(({ who, reply }) => say(who, reply, { keep: false }));
        $("clear").hidden = false;
        shown = saved.shown;
        return;
      }
    } catch {}
    welcome();
  }

  document.addEventListener("DOMContentLoaded", () => {
    const data = $("kit-data");
    if (!data) return;
    const page = JSON.parse(data.textContent).assistant;
    if (!page) return;
    key = page.key;
    view = $("view-chat").hidden ? "panel" : "chat";
    show(page);
    restore();

    // Opened on the chat, it pins to the panel last looked at.
    if (view === "chat") {
      let last;
      try { last = localStorage.getItem(LAST); } catch {}
      if (last && last !== panel.id && panels.some((p) => p.id === last))
        api("GET", `/api/panels/${encodeURIComponent(last)}`).then((b) => { show(b); refreshPins(); }).catch(() => {});
    }

    document.querySelector(".a-rail").addEventListener("click", (e) => {
      const a = e.target.closest("a[data-view]");
      if (!a || e.metaKey || e.ctrlKey || e.shiftKey) return;
      e.preventDefault();
      if (a.dataset.view === "chat") go("chat");
      else open(a.dataset.panel || panels[0].id);
    });
    $("add-panel").onclick = addPanel;
    addEventListener("popstate", () => {
      const p = location.pathname;
      if (p === "/chat") go("chat", { push: false });
      else open(p.startsWith("/p/") ? decodeURIComponent(p.slice(3)) : panels[0].id, { push: false });
    });

    $("edit").onclick = () => {
      editing = !editing;
      setEditing();
      drawPanel();
      if (editing) $("panel-name")?.focus();
    };
    $("new").onclick = () => compose("make a widget that shows ");
    $("clear").onclick = () => {
      turns = [];
      shown = [];
      try { sessionStorage.removeItem(STORE); } catch {}
      welcome();
      $("text").focus();
    };

    const text = $("text");
    $("say").onsubmit = (e) => { e.preventDefault(); const t = text.value; text.value = ""; grow(); send(t); };
    text.oninput = grow;
    text.onkeydown = (e) => { if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); $("say").requestSubmit(); } };
    document.addEventListener("keydown", (e) => { if ((e.metaKey || e.ctrlKey) && e.key === "k") { e.preventDefault(); compose(text.value); } });

    // Raycast and the desktop app can open /chat?ask=… to start with a question.
    const ask = new URLSearchParams(location.search).get("ask");
    if (ask) { history.replaceState(null, "", "/chat"); go("chat", { push: false }); send(ask); }
  });
})();
