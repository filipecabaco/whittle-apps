defmodule WhittleMicro.Page do
  @moduledoc """
  The pages: a list of apps, and each app. Plain HTML with a little script, in
  Whittle's colours. What Whittle answers is only ever put on the page as text.
  """

  def index(apps) do
    rows =
      for app <- apps do
        ~s(<li><a href="/a/#{h(app["name"])}"><b>#{h(app["title"])}</b><span>#{h(app["block"])} · #{h(app["model"])}</span></a></li>)
      end

    empty = ~s(<p class="dim">No apps yet. Make one: <code>whittle-micro make "which docker containers are running"</code></p>)

    page("Micro apps", """
    <header><h1>Micro apps</h1><p class="dim">Small apps on the models on this Mac. Each asks one Whittle model.</p></header>
    #{if apps == [], do: empty, else: ~s(<ul class="apps">#{Enum.join(rows)}</ul>)}
    """)
  end

  def missing(why), do: page("Not found", ~s(<header><h1>Not found</h1><p>#{h(why)}</p><p><a href="/">All apps</a></p></header>))

  def app(app, key) do
    # Inside <script>, so "<" is written as \\u003c, which JSON reads back as it was.
    data = %{app: app, key: key} |> JSON.encode!() |> String.replace("<", "\\u003c")

    controls =
      case app["block"] do
        "board" ->
          ~s(<div class="bar"><button id="go">Run again</button><span class="dim" id="when"></span></div>)

        "ask" ->
          ~s(<form id="form" class="bar"><input id="input" autocomplete="off" autofocus placeholder="#{h(placeholder(app))}" aria-label="Request"><button>Ask</button></form>)

        "paste" ->
          """
          <form id="form" class="stack">
            <textarea id="text" rows="8" placeholder="Paste text here" aria-label="Text"></textarea>
            <div class="bar"><input id="input" value="#{h(app["request"])}" aria-label="What to do with it"><button>Run</button></div>
          </form>
          """
      end

    page(app["title"], """
    <header>
      <p class="crumb"><a href="/">Micro apps</a></p>
      <h1>#{h(app["title"])}</h1>
      <p class="dim">Asks <b>#{h(app["model"])}</b>, on this Mac. Read what it gives you: small models get things wrong.</p>
    </header>
    #{controls}
    <section id="out" aria-live="polite"></section>
    <script type="application/json" id="data">#{data}</script>
    <script>#{script()}</script>
    """)
  end

  defp placeholder(%{"model" => "timezone"}), do: "3pm in tokyo in lisbon"
  defp placeholder(app), do: app["request"]

  defp page(title, body) do
    """
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>#{h(title)} · Whittle</title>
    <style>#{css()}</style>
    </head>
    <body><main>#{body}</main></body>
    </html>
    """
  end

  defp h(nil), do: ""

  defp h(text) do
    text
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&#39;")
  end

  # Whittle's palette, from its DESIGN.md: wood by day, walnut by night.
  defp css do
    """
    :root{--cut:#F5EEDF;--raised:#FBF8F1;--sunk:#EFE5CF;--grain:#D3BF94;--ink:#1E1B16;--ink-2:#5A5040;--chalk:#1F45E0;--on-chalk:#FFF;--bad:#B42318;--good:#1F7A3A;--wait:#9A6700;color-scheme:light dark}
    @media (prefers-color-scheme:dark){:root{--cut:#17130F;--raised:#2E251B;--sunk:#382E22;--grain:#3A3024;--ink:#F1E8D6;--ink-2:#B9AA90;--chalk:#7D97FF;--on-chalk:#17130F;--bad:#FF8A80;--good:#7BD88F;--wait:#F2C14E}}
    *{box-sizing:border-box}
    body{margin:0;background:var(--cut);color:var(--ink);font:15px/1.5 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
    main{max-width:760px;margin:0 auto;padding:40px 20px 80px}
    h1{font-size:26px;line-height:1.2;margin:4px 0 6px;letter-spacing:-.01em}
    a{color:var(--chalk)}
    .dim,.crumb{color:var(--ink-2)}.crumb{margin:0;font-size:13px}
    code,pre,input,textarea{font:13px/1.5 ui-monospace,"JetBrains Mono",Menlo,monospace}
    header{margin-bottom:20px}
    .bar{display:flex;gap:8px;align-items:center;margin:0 0 14px}.stack{display:grid;gap:8px;margin-bottom:14px}.stack .bar{margin:0}
    input,textarea{flex:1;width:100%;padding:9px 11px;border:1px solid var(--grain);border-radius:6px;background:var(--raised);color:var(--ink)}
    input:focus-visible,textarea:focus-visible,button:focus-visible,a:focus-visible{outline:2px solid var(--chalk);outline-offset:2px}
    button{padding:9px 14px;border:0;border-radius:6px;background:var(--chalk);color:var(--on-chalk);font-weight:600;cursor:pointer}
    button.quiet{background:var(--sunk);color:var(--ink)}button:disabled{opacity:.55;cursor:default}
    pre{margin:0;padding:14px;background:var(--raised);border:1px solid var(--grain);border-radius:6px;white-space:pre-wrap;word-break:break-word}
    .card{padding:14px;background:var(--raised);border:1px solid var(--grain);border-radius:6px;margin-bottom:10px}
    .card h2{font-size:16px;margin:0 0 8px}
    .rows{list-style:none;margin:0;padding:0;border:1px solid var(--grain);border-radius:6px;background:var(--raised)}
    .rows li{display:flex;gap:12px;align-items:baseline;padding:10px 14px;border-top:1px solid var(--grain)}.rows li:first-child{border-top:0}
    .rows .t{font-weight:600}.rows .s{color:var(--ink-2);flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
    .group{font-size:12px;text-transform:uppercase;letter-spacing:.06em;color:var(--ink-2);margin:16px 0 6px}
    .tag{font-size:12px;padding:1px 8px;border-radius:999px;background:var(--sunk);white-space:nowrap}.tag.good{color:var(--good)}.tag.bad{color:var(--bad)}.tag.wait{color:var(--wait)}
    .meta{font-size:12px;color:var(--ink-2);margin-top:8px}
    .error{color:var(--bad)}
    .apps{list-style:none;padding:0;margin:0;display:grid;gap:8px}
    .apps a{display:flex;justify-content:space-between;gap:12px;padding:12px 14px;background:var(--raised);border:1px solid var(--grain);border-radius:6px;color:var(--ink);text-decoration:none}
    .apps span{color:var(--ink-2);font-size:13px}
    @media (prefers-reduced-motion:no-preference){button{transition:filter .15s}button:hover:not(:disabled){filter:brightness(1.08)}}
    """
  end

  defp script do
    ~S"""
    const { app, key } = JSON.parse(document.getElementById("data").textContent);
    const out = document.getElementById("out");
    const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = String(text); return n; };
    let busy = false, waiting = false, timer;

    async function run(extra = {}) {
      const body = { ...extra };
      const input = document.getElementById("input"), text = document.getElementById("text");
      if (input && body.input === undefined) body.input = input.value;
      if (text) body.text = text.value;
      busy = true; buttons(true);
      if (!out.firstChild) out.replaceChildren(el("p", "dim", "Working…"));
      try {
        const reply = await fetch(location.pathname + "/run", { method: "POST", headers: { "content-type": "application/json", "x-micro-key": key }, body: JSON.stringify(body) });
        show(await reply.json(), body);
      } catch (e) {
        show({ status: "error", why: "whittle-micro isn't running. Start it again: whittle-micro open " + app.name }, body);
      } finally { busy = false; buttons(false); stamp(); }
    }

    const buttons = (off) => document.querySelectorAll("button").forEach((b) => (b.disabled = off));
    const stamp = () => { const w = document.getElementById("when"); if (w) w.textContent = "Updated " + new Date().toLocaleTimeString(); };
    // What an answer settled, sent back so the next run carries on from it.
    const settled = (r) => ({ command: r.command, target: r.target, repo: r.repo, count: r.count });

    function show(r, sent) {
      waiting = false;
      if (r.status === "error") return out.replaceChildren(el("p", "error", r.why));
      if (r.status === "choose") {
        waiting = true;
        const card = el("div", "card"); card.append(el("h2", null, "Which one?"));
        const bar = el("div", "bar"); bar.style.flexWrap = "wrap";
        for (const name of r.names) {
          const b = el("button", "quiet", name);
          b.onclick = () => run({ input: sent.input, settle: { ...settled(r), [r.choosing]: name } });
          bar.append(b);
        }
        card.append(bar); return out.replaceChildren(card);
      }
      if (r.status === "ask") {
        waiting = true;
        const card = el("div", "card");
        card.append(el("h2", null, r.step != null ? `Step ${r.step} would change something. Run it?` : "This would change something. Run it?"), el("pre", null, r.shown));
        if (r.step != null) card.append(el("p", "meta", "Running it agrees to this step and any later one."));
        const bar = el("div", "bar"); bar.style.marginTop = "10px";
        const yes = el("button", null, "Run it"); yes.onclick = () => run({ input: sent.input, settle: settled(r), yes: true });
        const no = el("button", "quiet", "Don't"); no.onclick = () => out.replaceChildren(el("p", "dim", "Nothing changed."));
        bar.append(yes, no); card.append(bar); return out.replaceChildren(card);
      }
      const nodes = [];
      if (r.view && r.view.rows && r.view.rows.length) nodes.push(...rows(r.view.rows));
      else nodes.push(el("pre", null, r.output ?? r.answer ?? ""));
      nodes.push(el("p", "meta", r.shown ? `${r.model} ran: ${r.shown}` : `Answered by ${r.model}`));
      out.replaceChildren(...nodes);
    }

    const GOOD = /^(up|running|success|passed|pass|completed|ready|active|open|on|connected|latest|bound)\b/i;
    const BAD = /^(fail|error|exited|crash|cancel|dead|unhealthy|evicted|off\b)/i;
    const WAIT = /^(pending|queued|in.progress|waiting|draft|paused|restarting|created)/i;

    function rows(all) {
      const nodes = [];
      const groups = [...new Set(all.map((r) => r.group ?? ""))];
      for (const g of groups) {
        if (g) nodes.push(el("p", "group", g));
        const ul = el("ul", "rows");
        for (const r of all.filter((x) => (x.group ?? "") === g)) {
          const li = el("li");
          li.append(el("span", "t", r.title), el("span", "s", r.subtitle ?? ""));
          if (r.tag) li.append(el("span", "tag " + (BAD.test(r.tag) ? "bad" : WAIT.test(r.tag) ? "wait" : GOOD.test(r.tag) ? "good" : ""), r.tag));
          if (r.fields && r.fields.length) li.title = r.fields.map(([k, v]) => `${k}: ${v}`).join("\n");
          ul.append(li);
        }
        nodes.push(ul);
      }
      return nodes;
    }

    const form = document.getElementById("form");
    if (form) form.onsubmit = (e) => { e.preventDefault(); if (!busy) run(); };
    const go = document.getElementById("go");
    if (go) go.onclick = () => !busy && run();
    if (app.block === "board") {
      run();
      // Not while a run is going, nor while it waits for someone to choose or agree.
      timer = setInterval(() => { if (!busy && !waiting && !document.hidden) run(); }, app.every * 1000);
    }
    """
  end
end
