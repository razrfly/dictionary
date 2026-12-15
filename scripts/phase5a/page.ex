defmodule DevilsDictionary.PrivatePanel.Page do
  @moduledoc "Isolated loopback Plug. Never mounted on the application router."
  use Phoenix.Component
  import Plug.Conn
  alias DevilsDictionary.PrivatePanel, as: Panel
  alias Panel.Queue

  def init(opts), do: opts

  def call(conn, {pid, password}) do
    conn =
      conn
      |> put_resp_header("cache-control", "private, no-store")
      |> put_resp_header("referrer-policy", "no-referrer")
      |> put_resp_header("x-robots-tag", "noindex, nofollow")
      |> put_resp_header(
        "content-security-policy",
        "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; form-action 'self'; base-uri 'none'"
      )

    if conn.remote_ip == {127, 0, 0, 1} and conn.host == "127.0.0.1" and
         conn.request_path == "/nepotism" do
      conn = Plug.BasicAuth.basic_auth(conn, username: "staff", password: password)
      if conn.halted, do: conn, else: serve(conn, pid)
    else
      send_resp(conn, 404, "")
    end
  end

  defp serve(%{method: "POST"} = conn, pid) do
    if get_req_header(conn, "origin") == ["http://127.0.0.1:4585"] do
      Queue.visit(pid, :refresh)
      conn |> put_resp_header("location", "/nepotism") |> send_resp(303, "")
    else
      send_resp(conn, 403, "")
    end
  end

  defp serve(%{method: "GET"} = conn, pid) do
    state = Queue.visit(pid)
    body = render(%{s: state, p: state.packet}) |> Phoenix.HTML.Safe.to_iodata()
    conn |> put_resp_content_type("text/html") |> send_resp(200, body)
  end

  defp serve(conn, _), do: send_resp(conn, 405, "")

  defp render(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <title>Nepotism · Private proof</title>
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta :if={@s.job} http-equiv="refresh" content="1" />
        <style phx-no-curly-interpolation>
          body{max-width:780px;margin:auto;padding:5vw;background:#faf7ed;color:#242920;font:18px/1.5 Georgia,serif}
          nav,small,button,summary,header{font:600 14px/1.6 system-ui}
          header,nav{display:flex;flex-wrap:wrap;gap:1em;justify-content:space-between}
          header{border-top:5px solid;padding-top:1em;color:#85331f}
          h1{font-size:clamp(3em,10vw,6em);letter-spacing:-.06em;line-height:1;margin:.45em 0}
          h2{border-top:1px solid;padding-top:.45em;margin-top:1.6em}
          a,summary{color:#166154;text-underline-offset:4px}
          article,details{padding:1em 0;border-bottom:1px solid #d5cdbc}
          article:target{background:#fff0bd}
          button{cursor:pointer;background:#155547;color:white;border:0;padding:.5em 1em;border-radius:4px}
          button:hover{background:#84341f}
          summary{cursor:pointer;overflow-wrap:anywhere}
          small{display:block;color:#645647;overflow-wrap:anywhere}
          aside{background:#e5eee4;padding:1em;margin:1em 0}
        </style>
      </head>
      <body>
        <header>
          <span>PRIVATE / 01 &nbsp; TEST FIXTURES ONLY</span><span>Phase 4 · HOLD</span>
        </header>
        <h1>nepotism</h1>
        <nav>
          <a href="#objective">01 Objective</a><a href="#curated">02 Curated</a><a href="#proof">03 Provenance</a>
        </nav>
        <aside>
          <strong>Panel · {@s.status}</strong>
          · {@s.spent}/{@s.cap} simulated calls today (UTC)
          <p :if={@s.status == :failed}>Attempt failed. Check again after 60 seconds.</p>
          <p :if={@s.status == :deferred}>Budget exhausted until tomorrow.</p>
          <form id="reassess" method="post" action="/nepotism">
            <button>Reassess fixture · 5 units</button>
          </form>
          <small>Reload checks for changes free of charge. Reassessment uses the same scripts.</small>
        </aside>
        <h2 id="objective">01 / Objective</h2>
        <small>Invented source inventory · all permitted records · sense 1</small>
        <article id="lead"><small>Desk glossary · 2026-12-09 · definition</small>{@p.lead}</article>
        <article :for={item <- @p.sources} id={item.id}>
          <small>{item.id} · {item.kind} · {item.date}</small>{item.text}
        </article>
        <small :for={gap <- @p.gaps}>{gap}</small>
        <h2 id="curated">02 / Curated</h2>
        <small>Proposed edition · unpublished · <a href="#lead">fixed glossary lead</a></small>
        <p><em>noun</em> &nbsp; {@p.lead}</p>
        <p :if={!@s.edition}>No accepted highlights yet.</p>
        <%= if @s.edition do %>
          <small>Retained edition from {@s.edition.at}</small>
          <article :for={item <- @s.edition.selected}>
            <a href={"#"<>item.id}>{item.kind} · {@s.edition.counts[item.id]}/5</a>
            <p>{item.text}</p>
          </article>
        <% end %>
        <h2 id="proof">03 / Provenance</h2>
        <p>
          Four of five seats must select a highlight. Each script illustrates a dossier lens. These are correlated judgments, never the authors’ own words. No model ran.
        </p>
        <small>Frozen packet · {Panel.fingerprint(@p)} · {@p.sense}</small>
        <details :for={{run, i} <- Enum.with_index(@s.history)} open={i == 0}>
          <summary>{run.at} · {run.outcome} · 5 units reserved</summary>
          <%= if run.outcome != :failed do %>
            <small>Receipt · {Panel.fingerprint(run.packet)}</small><p :for={
              item <- run.packet.sources
            }>
              <a href={"#"<>item.id}>{item.kind}</a>
              · {run.counts[item.id]}/5 · {if item in run.selected,
                do: "chosen",
                else: "below threshold"}
            </p>
            <article :for={b <- run.ballots}>
              <strong>{b.persona}</strong>
              <small>Lens · {b.dossier.principle}</small>
              <small>Dossier SHA-256 · {b.dossier.hash}</small>
              <small>{b.model} · {b.latency_us} µs · worker {b.worker_bytes} B</small>
              <p :for={vote <- b.votes}>
                <a href={"#"<>vote.id}>{vote.id} · {vote.decision}</a> &nbsp; {vote.reason}
              </p>
            </article>
            <small>Panel {run.elapsed_us} µs · {Panel.Benchmark.report(run).distinct_slates}/5 distinct slates · $0 inference</small>
            <small>Usefulness, factual support, persona fidelity, human acceptance and swap unmeasured.</small>
          <% end %>
        </details>
      </body>
    </html>
    """
  end
end
