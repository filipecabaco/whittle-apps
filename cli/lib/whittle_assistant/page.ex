defmodule WhittleAssistant.Page do
  @moduledoc """
  The pages: the assistant (the panel and the chat), each widget, and the kit's
  gallery. Each is plain HTML that loads `/kit.css` and `/kit.js`, with what it
  shows as JSON the kit reads. Every page has the System, Light and Dark switch
  at the top.
  """

  alias WhittleAssistant.Kit

  @external_resource Path.expand("../../priv/kit/kit.css", __DIR__)
  @external_resource Path.expand("../../priv/kit/kit.js", __DIR__)
  @external_resource Path.expand("../../priv/kit/assistant.js", __DIR__)
  @css File.read!(Path.expand("../../priv/kit/kit.css", __DIR__))
  @js File.read!(Path.expand("../../priv/kit/kit.js", __DIR__))
  @assistant_js File.read!(Path.expand("../../priv/kit/assistant.js", __DIR__))

  def css, do: @css
  def js, do: @js
  def assistant_js, do: @assistant_js

  # Sets the theme before anything is drawn, so a dark page never flashes light.
  @early ~s|<script>try{var t=localStorage.getItem("whittle-assistant-theme");if(t)document.documentElement.setAttribute("data-theme",t)}catch(e){}</script>|

  @doc """
  The assistant: a rail, and two spaces, the panels of widgets and the chat.
  `board` is the panel it shows, with its widgets and the list of panels, as the
  API gives it. `view` is the space it opens on, "panel" or "chat"; the page
  switches between them without loading again, so the chat keeps its place.
  """
  def assistant(board, key, view \\ "panel") do
    chat = view == "chat"
    this = board["panel"]

    shell("Whittle Assistant", """
    <div class="a-app">
      <nav class="a-rail" aria-label="Assistant">
        <a class="a-brand" href="/" data-view="panel" aria-label="Whittle Assistant, the first panel"><b>Whittle</b><span>assistant</span></a>
        <a class="a-nav" href="/chat" data-view="chat"#{current(chat)}>#{icon(:chat)}<span>Chat</span></a>
        <p class="a-rail-label" id="panels-label">Panels</p>
        <ul class="a-panels" id="panels" aria-labelledby="panels-label">#{Enum.map_join(board["panels"], &panel_link(&1, !chat and &1["id"] == this["id"]))}</ul>
        <button type="button" class="a-nav a-add" id="add-panel">#{icon(:plus)}<span>New panel</span></button>
        <div class="a-rail-end">
          <a class="a-nav" href="/kit">#{icon(:kit)}<span>Components</span></a>
          <div class="a-rail-theme" data-kit-theme></div>
        </div>
      </nav>

      <main class="a-main">
        <section id="view-panel" class="a-view" aria-labelledby="panel-title"#{if chat, do: " hidden"}>
          <header class="a-head">
            <div>
              <h1 id="panel-title">#{h(this["name"])}</h1>
              <p class="a-sub" id="panel-sub">Widgets that each ask one of Whittle's models on this Mac.</p>
            </div>
            <div class="a-actions">
              <button type="button" class="k-button outline" id="edit" aria-pressed="false">Edit</button>
              <button type="button" class="k-button" id="new">New widget</button>
            </div>
          </header>
          <div id="panel" class="a-grid"></div>
        </section>

        <section id="view-chat" class="a-view a-chat" aria-labelledby="chat-title"#{if !chat, do: " hidden"}>
          <header class="a-head">
            <div>
              <h1 id="chat-title">Chat</h1>
            </div>
            <div class="a-actions">
              <button type="button" class="k-button ghost" id="clear" hidden>New chat</button>
            </div>
          </header>
          <div id="log" class="a-log" role="log" aria-live="polite"></div>
          <form id="say" class="a-say">
            <label for="text" class="a-hidden">Ask Whittle, or describe a widget</label>
            <textarea id="text" class="k-textarea" rows="1" placeholder="Ask anything, or: make a widget that shows my containers" autocomplete="off"></textarea>
            <button class="k-button" type="submit">Send</button>
            <p class="k-meta a-hint"><kbd class="k-kbd">Return</kbd> sends, <kbd class="k-kbd">Shift</kbd> <kbd class="k-kbd">Return</kbd> starts a new line, <kbd class="k-kbd">@name</kbd> changes a widget.</p>
          </form>
        </section>
      </main>
    </div>
    #{data(%{assistant: Map.put(board, "key", key)})}
    <script src="/assistant.js" defer></script>
    """)
  end

  defp panel_link(p, here) do
    count = if p["count"] > 0, do: ~s(<span class="a-count">#{p["count"]}</span>), else: ""

    ~s(<li><a class="a-nav" href="/p/#{URI.encode(p["id"])}" data-view="panel" data-panel="#{h(p["id"])}"#{current(here)}><span class="a-dot" aria-hidden="true"></span><span class="a-name">#{h(p["name"])}</span>#{count}</a></li>)
  end

  defp current(true), do: ~s( aria-current="page")
  defp current(false), do: ""

  # Drawn icons, one stroke and size, never glyphs.
  @icons %{
    panel:
      ~s(<rect x="3.5" y="3.5" width="7" height="7" rx="1.5"/><rect x="13.5" y="3.5" width="7" height="7" rx="1.5"/><rect x="3.5" y="13.5" width="7" height="7" rx="1.5"/><rect x="13.5" y="13.5" width="7" height="7" rx="1.5"/>),
    chat: ~s(<path d="M20.5 12a8 8 0 0 1-11.8 7l-4.2 1.2 1.2-4A8 8 0 1 1 20.5 12z"/>),
    plus: ~s(<path d="M12 5v14M5 12h14"/>),
    kit: ~s(<path d="M12 3.5 20.5 8 12 12.5 3.5 8z"/><path d="m3.5 12 8.5 4.5 8.5-4.5"/><path d="m3.5 16 8.5 4.5 8.5-4.5"/>)
  }

  defp icon(name),
    do:
      ~s(<svg class="a-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">#{@icons[name]}</svg>)

  # A page with no crumb or column of its own: the assistant lays itself out.
  defp shell(title, body) do
    """
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
    <meta name="color-scheme" content="light dark">
    <title>#{h(title)}</title>
    #{@early}
    <link rel="stylesheet" href="/kit.css">
    <script src="/kit.js" defer></script>
    </head>
    <body class="a-body">
    #{body}
    </body>
    </html>
    """
  end

  def missing(why), do: page("Not found", "/", ~s(<div class="k-head"><h1>Not found</h1><p>#{h(why)}</p></div>))

  @doc "One widget on a page of its own."
  def widget(widget, key) do
    page(widget["title"], "/", """
    <div class="k-head">
      <h1>#{h(widget["title"])}</h1>
      <p>Asks <b>#{h(widget["model"])}</b>, on this Mac.</p>
    </div>
    <div id="app" class="k-root"></div>
    #{data(%{app: widget, key: key})}
    """)
  end

  @doc "Every component, drawn from its example, with a made-up answer for the ones that show one."
  def gallery do
    sample = %{
      "status" => "done",
      "model" => "docker",
      "shown" => "docker ps",
      "output" => "",
      "view" => %{
        "rows" => [
          %{"title" => "web", "subtitle" => "nginx:1.27", "tag" => "Up 3 hours"},
          %{"title" => "db", "subtitle" => "postgres:17", "tag" => "Exited (1)"}
        ]
      }
    }

    items =
      for c <- Kit.catalog(), c["example"] do
        %{name: c["name"], about: c["about"], view: [c["example"]], result: if(c["name"] in ["result", "updated"], do: sample)}
      end

    body =
      items
      |> Enum.with_index()
      |> Enum.map_join(fn {item, i} ->
        ~s(<section class="k-gallery-item"><h2>#{h(item.name)}</h2><p>#{h(item.about)}</p><div id="ex-#{i}" class="k-root"></div></section>)
      end)

    page("Components", "/", """
    <div class="k-head"><h1>Components</h1><p>What widgets and the chat's answers are built from. See them as data: <code>whittle-assistant widget components</code></p></div>
    <div class="k-gallery">#{body}</div>
    #{data(%{gallery: items})}
    """)
  end

  # Inside <script>, so "<" is written as \\u003c, which JSON reads back as it was.
  defp data(value),
    do: ~s(<script type="application/json" id="kit-data">#{value |> JSON.encode!() |> String.replace("<", "\\u003c")}</script>)

  defp page(title, back, body) do
    crumb =
      if back,
        do: ~s(<p class="k-crumb"><a href="#{back}">Whittle Assistant</a></p>),
        else: ~s(<p class="k-crumb"><b>Whittle Assistant</b></p>)

    """
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="color-scheme" content="light dark">
    <title>#{h(title)} · Whittle</title>
    #{@early}
    <link rel="stylesheet" href="/kit.css">
    <script src="/kit.js" defer></script>
    </head>
    <body><main>
    <div class="k-top">#{crumb}<div data-kit-theme></div></div>
    #{body}
    </main></body>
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
end
