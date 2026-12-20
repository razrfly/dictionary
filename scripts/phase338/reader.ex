defmodule DevilsDictionary.Preview338.Reader do
  @moduledoc "Loopback fixture reader. No public Phoenix route, credentials or external resources."
  import Plug.Conn
  alias DevilsDictionary.Preview338.{Flow, Packet}

  @views [
    {"curated", "Curated"},
    {"sources", "Objective"},
    {"decisions", "Provenance"},
    {"compare", "Blind comparison"}
  ]
  @names ["Voltaire", "Hitchens", "Bierce", "Le Guin", "Vonnegut"]
  @css File.read!(Path.join(__DIR__, "reader.css"))
  @art File.read!(Path.join(__DIR__, "lens.svg"))

  def init(opts), do: opts

  def call(conn, opts) do
    c =
      conn
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header("referrer-policy", "no-referrer")
      |> put_resp_header("x-robots-tag", "noindex, nofollow")
      |> put_resp_header("x-content-type-options", "nosniff")
      |> put_resp_header(
        "content-security-policy",
        "default-src 'none'; style-src 'self'; img-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"
      )

    cond do
      conn.remote_ip != {127, 0, 0, 1} or conn.host != "127.0.0.1" or conn.port != 4611 or
          get_req_header(c, "sec-fetch-site") == ["cross-site"] ->
        send_resp(c, 403, "Private preview")

      conn.method != "GET" ->
        send_resp(c, 405, "Read only")

      c.path_info == ["reader.css"] ->
        c |> put_resp_content_type("text/css") |> send_resp(200, @css)

      c.path_info == ["lens.svg"] ->
        c |> put_resp_content_type("image/svg+xml") |> send_resp(200, @art)

      c.path_info == [] ->
        c |> put_resp_header("location", "/serendipity") |> send_resp(303, "")

      c.path_info == ["serendipity"] ->
        show(c, "curated", opts)

      match?(["serendipity", _], c.path_info) and
          List.last(c.path_info) in ~w(curated sources decisions compare) ->
        show(c, List.last(c.path_info), opts)

      true ->
        send_resp(c, 404, "Unknown page")
    end
  end

  defp show(c, tab, opts) do
    if File.exists?(opts.stop) do
      send_resp(c, 503, "Preview on hold")
    else
      {status, data} = Flow.visit()

      c =
        if status in [:queued, :running] do
          if status == :queued, do: send(opts.worker, :drain)
          put_resp_header(c, "refresh", "2")
        else
          c
        end

      body =
        case status do
          :ready ->
            content(tab, data, opts)

          :blocked ->
            "<h2>Edition withheld</h2><p>Evidence or review permissions changed.</p>"

          _ ->
            "<h2>#{if status == :deferred, do: "Review deferred", else: "Review in progress"}</h2>" <>
              sources(data)
        end

      c |> put_resp_content_type("text/html") |> send_resp(200, layout(tab, body))
    end
  end

  defp esc(s), do: s |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
  defp text(i), do: esc(hd(i["spans"])["text"])
  defp short(s), do: String.slice(s, 0, 12)

  defp layout(tab, body) do
    tabs =
      Enum.map_join(@views, fn {path, label} ->
        ~s(<a href="/serendipity/#{path}" #{if tab == path, do: "aria-current=page"}>#{label}</a>)
      end)

    """
    <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Serendipity · The Dictionary</title><link href="/reader.css" rel="stylesheet"></head>
    <body><header><a href="/serendipity"><b>✳</b> The Dictionary</a><small>Private preview</small></header>
    <main><div class="mast"><div><small>English &nbsp; / &nbsp; Noun &nbsp; / &nbsp; 01</small><h1>serendipity</h1>
    <i>ser · en · dip · i · ty</i></div><img src="/lens.svg" alt="" width="216" height="154"></div>
    <nav aria-label="Inspect the edition">#{tabs}</nav>
    <aside>Fixture edition · Original test passages and simulated decisions. No live models or external sources.</aside>
    #{body}</main><footer>Private reading room &nbsp; · &nbsp; No public edition</footer></body></html>
    """
  end

  defp content("sources", d, _), do: sources(d.packet)

  defp content("curated", d, _) do
    items = d.packet.items
    selected = d.result.panel.selected

    cards =
      for id <- selected -- ["d"], into: "" do
        i = items[id]
        tally = Enum.find(d.result.panel.receipt, &(&1.id == id))

        """
        <article><div class="line"><small>#{esc(i["attribution"])}</small><a class="vote" href="/serendipity/decisions##{id}">#{tally.votes}/5 support ↗</a></div>
        <p class="#{i["kind"]}">#{text(i)}</p></article>
        """
      end

    """
    <section class="lead"><small>01 &nbsp; / &nbsp; Primary meaning</small><h2>#{text(items["d"])}</h2>
    <a href="/serendipity/decisions#d">Desk dictionary · Five votes for inclusion ↗</a></section>
    <div class="line ruled"><h3>In use</h3><small>#{length(selected) - 1} highlights</small></div>
    #{cards}<a class="next" href="/serendipity/decisions">Explore all five ballots and the omitted example →</a>
    """
  end

  defp content("decisions", d, _) do
    traces = d.edition["trace"]
    cost = Enum.sum(Enum.map(traces, & &1["ms"]))
    swaps = Enum.sum(Enum.map(traces, & &1["switch_ms"]))

    roster =
      Enum.zip([@names ++ ["Control · excluded"], d.bindings, traces])
      |> Enum.map_join(fn {name, b, t} ->
        "<li><b>#{name}</b> · #{esc(b["adapter"])} · #{t["ms"]} ms<br>Receipt #{t["id"]} · switch #{t["switch_ms"]} ms<br><code>#{short(b["artifact"])} / #{short(b["dossier"])}</code></li>"
      end)

    details =
      Enum.map_join(Packet.items(), fn {id, _, credit, _} ->
        item = d.packet.items[id]
        r = Enum.find(d.result.panel.receipt, &(&1.id == id))

        votes =
          Enum.zip(@names, DevilsDictionary.PrivatePilot.Offline337.seats())
          |> Enum.map_join(fn {name, seat} ->
            row = Enum.find(d.result.panel.seats[seat].rows, &(&1.id == id))

            ~s(<div class="ballot"><b>#{name}</b><strong class="#{row.decision}">#{row.decision}</strong><span>#{explain(row.reason, id)}</span></div>)
          end)

        """
        <article id="#{id}"><div class="line"><small>#{credit}</small><b>#{r.votes}/5 · #{if id in d.result.panel.selected, do: "Included", else: "Omitted"}</b></div>
        <p>#{text(item)}</p>#{votes}<a href="/serendipity/sources##{id}">Evidence #{short(hd(item["spans"])["evidence_id"])} ↗</a></article>
        """
      end)

    """
    <h3>How the panel voted</h3><p class="note">Four of five seats must support each item. A missing ballot blocks the edition. Explanations below describe the recorded fixture codes.</p>
    <details><summary>Bindings, receipts and simulated cost</summary>
    <p class="note">Artifact / dossier fingerprints · #{cost} ms total including the separate control and #{swaps} ms of switching. No inference charges. Packet #{short(d.edition["hash"])} · revision #{d.edition["revision"]}</p><ul>#{roster}</ul></details>
    #{details}
    """
  end

  defp content("compare", d, opts) do
    arms = [[d.result.plain], d.result.panel.selected, d.result.generic.selected]

    opts.order
    |> Enum.zip(~w(A B C))
    |> Enum.map_join(fn {index, label} ->
      ids = Enum.at(arms, index)
      pieces = Enum.map_join(ids, fn id -> "<p>#{text(d.packet.items[id])}</p>" end)
      "<article><small>Reading #{label}</small>#{pieces}</article>"
    end)
    |> then(
      &("<h3>Which reading helps most?</h3><p class=\"note\">The same evidence, three treatments. Names, votes and model details are hidden.</p>" <>
          &1)
    )
  end

  defp sources(p) do
    cards =
      Enum.map_join(Packet.items(), fn {id, kind, credit, _} ->
        i = p.items[id]

        """
        <article id="#{id}"><small>#{kind} &nbsp; / &nbsp; #{credit}</small><p>#{text(i)}</p>
        <code>#{id} · #{short(hd(i["spans"])["evidence_id"])} · revision #{i["revision"]["revision"]}</code></article>
        """
      end)

    "<h3>Source material</h3><p class=\"note\">All five permitted fixture passages, including rejected material. One sense · discovery. Eligible until #{esc(p.items["d"]["expires_at"])}</p>" <>
      cards
  end

  defp explain("core", _), do: "Names the link between chance and discovery."
  defp explain("contrast", "c"), do: "Separates a lucky accident from noticing its value."
  defp explain("contrast", _), do: "Contrasts the search with what turned up."
  defp explain("context", _), do: "Shows why the find mattered to the family."
  defp explain("precision", "b"), do: "Identifies both the search and the unexpected find."
  defp explain("precision", _), do: "Gives curiosity a role in the discovery."
  defp explain("repetitive", _), do: "Repeats a point made by the field example."
  defp explain("irrelevant", _), do: "A prize involves luck without a discovery."
  defp explain("insufficient", _), do: "The diary leaves the discovery unnamed."
  defp explain("ambiguous", _), do: "It is unclear whether anything was discovered."
  defp explain("unclear", _), do: "The personal consequence is unclear."
  defp explain("example", _), do: "Shows a useful find during an unrelated search."
end
