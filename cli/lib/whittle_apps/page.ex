defmodule WhittleApps.Page do
  @moduledoc """
  The pages: the list of apps, each app, and the kit's gallery. Each is plain
  HTML that loads `/kit.css` and `/kit.js`, with what it shows as JSON the kit
  reads. Every page has the System, Light and Dark switch at the top.
  """

  alias WhittleApps.Kit

  @external_resource Path.expand("../../priv/kit/kit.css", __DIR__)
  @external_resource Path.expand("../../priv/kit/kit.js", __DIR__)
  @css File.read!(Path.expand("../../priv/kit/kit.css", __DIR__))
  @js File.read!(Path.expand("../../priv/kit/kit.js", __DIR__))

  def css, do: @css
  def js, do: @js

  # Sets the theme before anything is drawn, so a dark page never flashes light.
  @early ~s|<script>try{var t=localStorage.getItem("whittle-micro-theme");if(t)document.documentElement.setAttribute("data-theme",t)}catch(e){}</script>|

  def index(apps) do
    rows =
      for app <- apps do
        ~s(<li><a href="/a/#{h(app["name"])}"><span><b>#{h(app["title"])}</b></span><span class="k-badge secondary">#{h(app["model"])}</span></a></li>)
      end

    empty =
      ~s(<div class="k-empty"><p class="k-empty-title">No apps yet</p><p>Make one: <code>whittle-apps micro make "my docker containers"</code></p></div>)

    page("Micro apps", nil, """
    <div class="k-head"><h1>Micro apps</h1><p>Small apps on the models on this Mac. Each asks one Whittle model. <a href="/kit">The components</a></p></div>
    #{if apps == [], do: empty, else: ~s(<ul class="k-apps">#{Enum.join(rows)}</ul>)}
    """)
  end

  def missing(why), do: page("Not found", "/", ~s(<div class="k-head"><h1>Not found</h1><p>#{h(why)}</p></div>))

  def app(app, key) do
    page(app["title"], "/", """
    <div class="k-head">
      <h1>#{h(app["title"])}</h1>
      <p>Asks <b>#{h(app["model"])}</b>, on this Mac.</p>
    </div>
    <div id="app" class="k-root"></div>
    #{data(%{app: app, key: key})}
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
    <div class="k-head"><h1>Components</h1><p>What micro apps are built from. See them as data: <code>whittle-apps micro components</code></p></div>
    <div class="k-gallery">#{body}</div>
    #{data(%{gallery: items})}
    """)
  end

  # Inside <script>, so "<" is written as \\u003c, which JSON reads back as it was.
  defp data(value),
    do: ~s(<script type="application/json" id="kit-data">#{value |> JSON.encode!() |> String.replace("<", "\\u003c")}</script>)

  defp page(title, back, body) do
    crumb = if back, do: ~s(<p class="k-crumb"><a href="#{back}">Micro apps</a></p>), else: ~s(<p class="k-crumb">whittle-apps</p>)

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
