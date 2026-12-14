// whittle-assistant' kit: draws an app's tree of components, and runs it.
// Everything a tree or Whittle gives is put on the page as text, never as HTML.
(() => {
  "use strict";

  // ---- Theme: system, light or dark, kept in this browser. ----
  const THEME_KEY = "whittle-assistant-theme";
  const theme = {
    get: () => localStorage.getItem(THEME_KEY) || "system",
    set(choice) {
      if (choice === "system") localStorage.removeItem(THEME_KEY);
      else localStorage.setItem(THEME_KEY, choice);
      theme.apply();
    },
    apply() {
      const choice = theme.get();
      if (choice === "system") document.documentElement.removeAttribute("data-theme");
      else document.documentElement.setAttribute("data-theme", choice);
      document.querySelectorAll(".k-theme button").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.choice === choice)));
    },
  };

  // ---- Small helpers ----
  const el = (tag, cls, text) => {
    const n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = String(text);
    return n;
  };

  function get(ctx, path) {
    let v = ctx;
    for (const part of String(path).split(".")) {
      if (v == null) return undefined;
      v = part === "length" && (Array.isArray(v) || typeof v === "string") ? v.length : v[part];
    }
    return v;
  }

  const ONLY = /^\{\{\s*([^{}]+?)\s*\}\}$/;
  const ANY = /\{\{\s*([^{}]+?)\s*\}\}/g;

  // "{{path}}" alone passes the value through; inside text, it's written in.
  // Text whose every value is missing is missing too, so "{{result.cpu}}%"
  // before the first answer shows as nothing yet, not a lone "%".
  function bind(value, ctx) {
    if (typeof value === "string") {
      const only = ONLY.exec(value);
      if (only) return get(ctx, only[1]);
      let found = 0, missing = 0;
      const text = value.replace(ANY, (_, p) => {
        const v = get(ctx, p);
        found++;
        if (v == null) { missing++; return ""; }
        return typeof v === "object" ? JSON.stringify(v) : String(v);
      });
      return found > 0 && missing === found ? null : text;
    }
    if (Array.isArray(value)) return value.map((v) => bind(v, ctx));
    if (value && typeof value === "object") return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, bind(v, ctx)]));
    return value;
  }

  const truthy = (v) => (Array.isArray(v) ? v.length > 0 : !!v && v !== "0");
  const shown = (v) => (v == null ? "" : typeof v === "object" ? JSON.stringify(v) : String(v));

  // A tag's tone from what it says.
  const GOOD = /^(up|running|success|succeeded|passed|pass|completed|ready|active|open|on|connected|latest|bound|healthy|ok)\b/i;
  const BAD = /^(fail|failed|error|exited|crash|cancel|dead|unhealthy|evicted|off\b|down|closed)/i;
  const WAIT = /^(pending|queued|in.progress|waiting|draft|paused|restarting|created|starting)/i;
  const toneOf = (text) => (BAD.test(text) ? "danger" : WAIT.test(text) ? "warning" : GOOD.test(text) ? "success" : "");

  // A percentage, a fraction or a number, as 0..1.
  function fraction(v) {
    if (typeof v === "string") {
      const pct = /(-?\d+(?:\.\d+)?)\s*%/.exec(v);
      if (pct) return Math.max(0, Math.min(1, Number(pct[1]) / 100));
      v = Number(v);
    }
    if (typeof v !== "number" || isNaN(v)) return 0;
    return Math.max(0, Math.min(1, v > 1 ? v / 100 : v));
  }

  // Whittle's rows, with their fields also as row.field.NAME.
  function rowsOf(v) {
    if (!Array.isArray(v)) return [];
    return v.map((r) => (r && Array.isArray(r.fields) && !r.field ? { ...r, field: Object.fromEntries(r.fields) } : r));
  }

  // ---- Components: (props, kids, ctx) -> Node. kids() draws the children. ----
  const C = {
    stack(p, kids) {
      const n = el("div", `k-stack ${p.direction === "row" ? "row" : ""} k-gap-${p.gap || "md"} ${p.align ? "k-align-" + p.align : ""} ${p.wrap ? "wrap" : ""}`);
      n.append(...kids());
      return n;
    },
    grid(p, kids) {
      const n = el("div", `k-grid k-gap-${p.gap || "md"}`);
      n.style.gridTemplateColumns = `repeat(${Number(p.columns) || 2}, minmax(0, 1fr))`;
      n.append(...kids());
      return n;
    },
    card(p, kids) {
      const n = el("section", "k-card");
      if (p.title) n.append(el("h3", "k-card-title", p.title));
      if (p.description) n.append(el("p", "k-card-desc", p.description));
      n.append(...kids());
      return n;
    },
    separator: () => el("hr", "k-sep"),
    tabs(p, kids, ctx, node, watch) {
      const n = el("div", "k-tabs");
      const list = el("div", "k-tabs-list");
      list.setAttribute("role", "tablist");
      const panels = [];
      const tabs = (node.children || []).filter((c) => c && c.type === "tab");
      tabs.forEach((tab, i) => {
        const b = el("button", null, bind((tab.props || {}).label, ctx) || `Tab ${i + 1}`);
        b.type = "button";
        b.setAttribute("role", "tab");
        const panel = el("div", "k-stack k-gap-md");
        panel.setAttribute("role", "tabpanel");
        panel.append(...draw(tab.children || [], ctx, watch));
        b.onclick = () => select(i);
        list.append(b);
        panels.push([b, panel]);
      });
      const select = (i) => panels.forEach(([b, panel], j) => { b.setAttribute("aria-selected", String(i === j)); panel.hidden = i !== j; });
      n.append(list, ...panels.map(([, panel]) => panel));
      select(0);
      return n;
    },
    tab(p, kids) {
      const n = el("div", "k-stack k-gap-md");
      n.append(...kids());
      return n;
    },
    heading: (p) => el(`h${[1, 2, 3].includes(Number(p.level)) ? p.level : 2}`, `k-h${p.level || 2}`, shown(p.text)),
    text(p) {
      const cls = ["k-text", p.tone && p.tone !== "default" ? `k-tone-${p.tone}` : "", p.size === "sm" ? "k-sm" : p.size === "lg" ? "k-lg" : "", p.mono ? "k-mono" : "", p.weight === "medium" ? "k-medium" : p.weight === "bold" ? "k-bold" : ""];
      return el("p", cls.join(" "), shown(p.text));
    },
    badge(p) {
      const text = shown(p.text);
      const tone = !p.tone || p.tone === "auto" ? toneOf(text) : p.tone === "default" ? "" : p.tone;
      return el("span", `k-badge ${p.variant || (tone ? "" : "secondary")} ${tone ? "t-" + tone : ""}`, text);
    },
    alert(p) {
      const n = el("div", `k-alert ${p.tone || "info"}`);
      n.setAttribute("role", p.tone === "danger" ? "alert" : "status");
      if (p.title) n.append(el("p", "k-alert-title", p.title));
      if (p.text) n.append(el("p", null, shown(p.text)));
      return n;
    },
    code: (p) => el("pre", "k-code", shown(p.text)),
    kbd: (p) => el("kbd", "k-kbd", shown(p.text)),
    stat(p) {
      const n = el("div", "k-stat");
      n.append(el("p", "k-stat-label", shown(p.label)), el("p", `k-stat-value ${p.tone && p.tone !== "default" ? "k-tone-" + p.tone : ""}`, shown(p.value ?? "–")));
      if (p.hint) n.append(el("p", "k-stat-hint", shown(p.hint)));
      return n;
    },
    progress(p) {
      const f = fraction(p.value);
      const n = el("div", `k-progress ${p.tone || ""}`);
      const top = el("div", "k-progress-top");
      top.append(el("span", null, shown(p.label)), el("span", null, `${Math.round(f * 100)}%`));
      const bar = el("div", "k-progress-bar");
      bar.setAttribute("role", "progressbar");
      bar.setAttribute("aria-valuenow", String(Math.round(f * 100)));
      bar.setAttribute("aria-valuemin", "0");
      bar.setAttribute("aria-valuemax", "100");
      if (p.label) bar.setAttribute("aria-label", shown(p.label));
      const fill = el("span");
      fill.style.width = `${f * 100}%`;
      bar.append(fill);
      n.append(top, bar);
      return n;
    },
    table(p) {
      const rows = rowsOf(p.rows);
      if (!rows.length) return C.empty({ title: p.empty || "Nothing to show" });
      const columns = Array.isArray(p.columns) && p.columns.length ? p.columns : Object.keys(rows[0]).filter((k) => typeof rows[0][k] !== "object").map((key) => ({ key, label: key }));
      const wrap = el("div", "k-table-wrap");
      const t = el("table", "k-table");
      const head = el("tr");
      columns.forEach((c) => head.append(el("th", null, c.label ?? c.key)));
      const thead = el("thead");
      thead.append(head);
      const body = el("tbody");
      rows.forEach((r) => {
        const tr = el("tr");
        columns.forEach((c) => {
          const v = shown(get(r, c.key));
          const td = el("td");
          td.append(c.badge && v ? C.badge({ text: v }) : document.createTextNode(v));
          tr.append(td);
        });
        body.append(tr);
      });
      t.append(thead, body);
      wrap.append(t);
      return wrap;
    },
    list(p) {
      const rows = rowsOf(p.rows);
      if (!rows.length) return C.empty({ title: p.empty || "Nothing to show" });
      const n = el("div");
      const groups = [...new Set(rows.map((r) => r.group ?? ""))];
      for (const g of groups) {
        if (g) n.append(el("p", "k-group", g));
        const ul = el("ul", "k-list");
        rows.filter((r) => (r.group ?? "") === g).forEach((r) => {
          const li = el("li");
          li.append(el("span", "t", shown(r.title)), el("span", "s", shown(r.subtitle)));
          if (r.tag) li.append(C.badge({ text: r.tag }));
          if (Array.isArray(r.fields) && r.fields.length) li.title = r.fields.map(([k, v]) => `${k}: ${v}`).join("\n");
          ul.append(li);
        });
        n.append(ul);
      }
      return n;
    },
    fields(p) {
      const dl = el("dl", "k-fields");
      (Array.isArray(p.items) ? p.items : []).forEach((pair) => {
        if (Array.isArray(pair)) dl.append(el("dt", null, shown(pair[0])), el("dd", null, shown(pair[1])));
      });
      return dl;
    },
    empty(p) {
      const n = el("div", "k-empty");
      n.append(el("p", "k-empty-title", shown(p.title || "Nothing yet")));
      if (p.text) n.append(el("p", null, shown(p.text)));
      return n;
    },
    skeleton(p) {
      const n = el("div", "k-skeleton");
      n.setAttribute("aria-label", "Loading");
      for (let i = 0; i < (Number(p.lines) || 3); i++) n.append(el("span"));
      return n;
    },
    input(p, _k, ctx) {
      const i = el("input", "k-input");
      i.dataset.name = p.name || "input";
      i.autocomplete = "off";
      if (p.placeholder) i.placeholder = shown(p.placeholder);
      if (p.value != null) i.value = shown(p.value);
      i.onkeydown = (e) => { if (e.key === "Enter") { e.preventDefault(); ctx.run?.(); } };
      return labelled(i, p.label);
    },
    textarea(p) {
      const t = el("textarea", "k-textarea");
      t.dataset.name = p.name || "text";
      t.rows = Number(p.rows) || 6;
      if (p.placeholder) t.placeholder = shown(p.placeholder);
      return labelled(t, p.label);
    },
    select(p) {
      const s = el("select", "k-select");
      s.dataset.name = p.name || "input";
      (Array.isArray(p.options) ? p.options : []).forEach((o) => {
        const opt = el("option", null, shown(o.label ?? o.value));
        opt.value = shown(o.value);
        s.append(opt);
      });
      if (p.value != null) s.value = shown(p.value);
      return labelled(s, p.label);
    },
    button(p, _k, ctx) {
      // Running again is an icon; its label is what a screen reader says and the tooltip shows.
      if (p.action === "refresh") {
        const label = shown(p.label || "Run again");
        const b = el("button", "k-button ghost k-icon-button");
        b.type = "button";
        b.title = label;
        b.setAttribute("aria-label", label);
        b.append(refreshIcon());
        b.onclick = () => ctx.refresh?.();
        return b;
      }
      const b = el("button", `k-button ${p.variant && p.variant !== "default" ? p.variant : ""}`, shown(p.label || "Run"));
      b.type = "button";
      b.onclick = () => ctx.run?.();
      return b;
    },
    result: (p, _k, ctx) => result(ctx, p),
    updated: (_p, _k, ctx) => el("span", "k-meta", ctx.updated ? `Updated ${ctx.updated}` : ""),
    theme() {
      const n = el("div", "k-theme");
      n.setAttribute("role", "group");
      n.setAttribute("aria-label", "Theme");
      for (const [choice, label] of [["system", "System"], ["light", "Light"], ["dark", "Dark"]]) {
        const b = el("button", null, label);
        b.type = "button";
        b.dataset.choice = choice;
        b.setAttribute("aria-pressed", String(theme.get() === choice));
        b.onclick = () => theme.set(choice);
        n.append(b);
      }
      return n;
    },
  };

  // A circular arrow, drawn as SVG nodes rather than markup.
  function refreshIcon() {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    for (const [k, v] of Object.entries({ viewBox: "0 0 24 24", width: "16", height: "16", fill: "none", stroke: "currentColor", "stroke-width": "2", "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true" })) svg.setAttribute(k, v);
    for (const d of ["M21 12a9 9 0 1 1-2.64-6.36", "M21 3v6h-6"]) {
      const path = document.createElementNS(ns, "path");
      path.setAttribute("d", d);
      svg.append(path);
    }
    return svg;
  }

  function labelled(control, label) {
    if (!label) {
      control.setAttribute("aria-label", control.placeholder || control.dataset.name);
      return control;
    }
    const wrap = el("label", "k-field-wrap");
    wrap.append(el("span", "k-label", shown(label)), control);
    return wrap;
  }

  // ---- What Whittle said: rows, text, a choice, or a change to agree to. ----
  const settledOf = (r) => ({ command: r.command, target: r.target, repo: r.repo, count: r.count });

  function result(ctx, p = {}) {
    const r = ctx.result;
    if (ctx.busy && !r) return C.skeleton({ lines: 3 });
    if (!r) return p.empty ? C.empty({ title: p.empty }) : el("div");
    const n = el("div", "k-stack k-gap-sm");

    if (r.status === "error") {
      n.append(C.alert({ title: "Nothing ran", text: r.why, tone: "danger" }));
      return n;
    }
    if (r.status === "choose") {
      const card = C.card({ title: "Which one?" }, () => []);
      const bar = el("div", "k-stack row wrap k-gap-sm");
      r.names.forEach((name) => {
        const b = C.button({ label: name, variant: "outline" }, null, {});
        b.onclick = () => ctx.run?.({ settle: { ...settledOf(r), [r.choosing]: name } });
        bar.append(b);
      });
      card.append(bar);
      n.append(card);
      return n;
    }
    if (r.status === "ask") {
      const card = C.card({ title: r.step != null ? `Step ${r.step} would change something. Run it?` : "This would change something. Run it?" }, () => []);
      card.classList.add("k-ask");
      card.append(C.code({ text: r.shown }));
      if (r.step != null) card.append(el("p", "k-meta", "Running it agrees to this step and any later one."));
      const bar = el("div", "k-stack row k-gap-sm");
      const yes = C.button({ label: "Run it", variant: "destructive" }, null, {});
      yes.onclick = () => ctx.run?.({ settle: settledOf(r), yes: true });
      const no = C.button({ label: "Don't", variant: "outline" }, null, {});
      no.onclick = () => ctx.set?.({ result: { status: "done", model: r.model, answer: "Nothing changed." } });
      bar.append(yes, no);
      card.append(bar);
      n.append(card);
      return n;
    }
    const rows = r.view && Array.isArray(r.view.rows) ? r.view.rows : [];
    n.append(rows.length ? C.list({ rows }) : C.code({ text: r.output ?? r.answer ?? "" }));
    n.append(el("p", "k-meta", r.shown ? `${r.model} ran: ${r.shown}` : `Answered by ${r.model}. Read it: small models get things wrong.`));
    return n;
  }

  // ---- Drawing a tree. Parts that read what changes are drawn again when it does. ----
  const LIVE_TYPES = new Set(["result", "updated"]);
  const reads = (node) => {
    if (!node || typeof node !== "object") return typeof node === "string" && /\{\{\s*(result|updated|busy)/.test(node);
    if (LIVE_TYPES.has(node.type)) return true;
    if (typeof node.each === "string" && /^(result|updated)/.test(node.each)) return true;
    if (typeof node.if === "string" && /^(result|updated|busy)/.test(node.if)) return true;
    return /\{\{\s*(result|updated|busy)/.test(JSON.stringify(node.props || {}));
  };

  function draw(nodes, ctx, watch) {
    const out = [];
    for (const node of Array.isArray(nodes) ? nodes : [nodes]) out.push(...part(node, ctx, watch));
    return out;
  }

  function part(node, ctx, watch) {
    if (watch && reads(node)) {
      const holder = el("div", "k-live");
      const redraw = () => holder.replaceChildren(...part(node, { ...watch.ctx(), ...scope(ctx, watch.ctx()) }, null));
      watch.parts.push(redraw);
      redraw();
      return [holder];
    }
    if (node == null) return [];
    if (typeof node === "string") return [document.createTextNode(shown(bind(node, ctx)))];
    if (node.each) {
      const items = get(ctx, node.each);
      if (!Array.isArray(items)) return [];
      const as = node.as || "item", index = node.index || "i";
      return rowsOf(items).flatMap((item, i) => draw(node.children || [], { ...ctx, [as]: item, [index]: i }, watch));
    }
    if (node.if) return draw(truthy(get(ctx, node.if)) ? node.children || [] : node.else || [], ctx, watch);
    const component = C[node.type];
    if (!component) return [el("p", "k-error", `No component called ${node.type}.`)];
    return [component(bind(node.props || {}, ctx), () => draw(node.children || [], ctx, watch), ctx, node, watch)];
  }

  // What an each put in scope stays in scope when its part is drawn again.
  const scope = (ctx, now) => Object.fromEntries(Object.entries(ctx).filter(([k]) => !(k in now)));

  // ---- An app: draws its view, and runs it through whittle-assistant. ----
  function mount(root, view, options = {}) {
    const state = { result: options.result ?? null, updated: options.updated ?? null, busy: false };
    const watch = { parts: [], ctx: () => ({ ...base, ...state }) };
    const base = { app: options.app || {}, run, refresh: () => run({ fresh: true }), set };
    let busy = false, timer;

    function set(change) {
      Object.assign(state, change);
      watch.parts.forEach((redraw) => redraw());
      root.querySelectorAll(".k-button").forEach((b) => (b.disabled = state.busy));
    }

    async function run(extra = {}) {
      if (!options.key || busy) return;
      const body = { ...options.params };
      if (!extra.fresh) root.querySelectorAll("[data-name]").forEach((f) => (body[f.dataset.name] = f.value));
      if (extra.settle) body.settle = extra.settle;
      if (extra.yes) body.yes = true;
      busy = true;
      set({ busy: true });
      let reply;
      try {
        const res = await fetch(options.url || location.pathname + "/run", {
          method: "POST",
          headers: { "content-type": "application/json", "x-assistant-key": options.key },
          body: JSON.stringify(body),
        });
        if (res.status === 403) {
          // whittle-assistant started again with a new key; this page holds the old one.
          clearInterval(timer);
          reply = { status: "error", why: "whittle-assistant started again since this page opened. Reload the page." };
        } else reply = await res.json();
      } catch {
        reply = { status: "error", why: `whittle-assistant isn't running. Start it again: whittle-assistant open` };
      }
      busy = false;
      if (reply.view && Array.isArray(reply.view.rows)) reply.view.rows = rowsOf(reply.view.rows);
      set({ busy: false, result: reply, updated: new Date().toLocaleTimeString() });
      options.done?.(reply, state.updated);
    }

    root.replaceChildren(...draw(view, watch.ctx(), watch));
    set({});

    // A board runs now and every so often; not while hidden, busy, or waiting for someone.
    // Hidden is the page in the background, or the board in a view that isn't shown.
    // Drawn again with an answer from `ran` (ms), it runs once that answer is due again.
    if (options.key && base.app.block === "board") {
      const every = (Number(base.app.every) || 30) * 1000;
      const waiting = () => state.result && ["ask", "choose"].includes(state.result.status);
      const tick = () => { if (!busy && !waiting() && !document.hidden && !root.closest("[hidden]")) run({ fresh: true }); };
      const due = options.ran ? Math.max(0, options.ran + every - Date.now()) : 0;
      if (due) timer = setTimeout(() => { tick(); timer = setInterval(tick, every); }, due);
      else { run({ fresh: true }); timer = setInterval(tick, every); }
    }
    return { run, set, stop: () => clearInterval(timer), state };
  }

  window.WhittleKit = { mount, theme, el, components: C };

  // Pages describe themselves in <script type="application/json" id="kit-data">.
  document.addEventListener("DOMContentLoaded", () => {
    theme.apply();
    document.querySelectorAll("[data-kit-theme]").forEach((slot) => slot.replaceChildren(C.theme()));
    const data = document.getElementById("kit-data");
    if (!data) return;
    const page = JSON.parse(data.textContent);
    if (page.app) mount(document.getElementById("app"), page.app.view, { app: page.app, key: page.key });
    if (page.gallery) {
      page.gallery.forEach((item, i) => {
        const slot = document.getElementById(`ex-${i}`);
        if (slot) mount(slot, item.view, { app: { name: "gallery", block: "ask" }, result: item.result });
      });
    }
  });
})();
