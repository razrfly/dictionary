# Read-only companion to the isolated Phase 5 preview. Run from the repository root.
for path <- ~w(phase5a/offline phase5a/fresh phase5a/panel phase4b/pilot phase4b/runner),
    do: Code.require_file(Path.expand("../#{path}.ex", __DIR__))

defmodule DevilsDictionary.PrivatePilot.Review do
  use Phoenix.Component
  import Plug.Conn
  alias DevilsDictionary.{Repo, PrivatePilot}
  alias DevilsDictionary.PrivatePanel.Fresh
  alias DevilsDictionary.Curation.Digest

  @mark "data:image/png;base64," <>
          Base.encode64(File.read!("priv/static/images/guardian-powered-by.png"))
  @live "private-nepotism-4b1-v24"
  def init(opts), do: opts

  def call(conn, _) do
    conn =
      conn
      |> put_resp_header("cache-control", "private, no-store")
      |> put_resp_header("x-robots-tag", "noindex, nofollow")
      |> put_resp_header("referrer-policy", "no-referrer")
      |> put_resp_header(
        "content-security-policy",
        "default-src 'none'; style-src 'unsafe-inline'; img-src data:; frame-ancestors 'none'; base-uri 'none'"
      )

    if conn.host == "127.0.0.1" and conn.remote_ip == {127, 0, 0, 1} and conn.method == "GET" and
         conn.request_path == "/nepotism" do
      show(conn)
    else
      send_resp(conn, 404, "")
    end
  end

  defp show(conn) do
    {page, inv} = inventory()
    {mode, events, charges, diagnostics} = read()
    report = build(inv, events, mode, charges) |> Map.put(:diagnostics, diagnostics)
    html = render(%{report: report, page: page}) |> Phoenix.HTML.Safe.to_iodata()
    conn |> put_resp_content_type("text/html") |> send_resp(200, html)
  rescue
    _ ->
      send_resp(
        conn,
        503,
        "Evidence or receipts unavailable, expired or changed. Edition withheld."
      )
  end

  defp inventory do
    old = Repo.put_dynamic_repo(Corpus)

    try do
      page = Fresh.read!()

      inv =
        PrivatePilot.inventory!(page, fn
          "lexeme:" <> _ ->
            "nepotism"

          "sense_revision:" <> id ->
            Repo.get!(DevilsDictionary.Registry.SenseRevision, String.to_integer(id)).gloss
        end)

      {page, inv}
    after
      Repo.put_dynamic_repo(old)
    end
  end

  defp read do
    {:ok, result} =
      Repo.transaction(fn ->
        Repo.query!("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
        rows = Repo.query!("SELECT event,data FROM pilot_events WHERE panel=$1", [@live]).rows

        charges =
          Repo.query!(
            "SELECT a.arm, a.id, a.outcome, sum(l.amount_ms) FILTER (WHERE l.kind='charge') FROM inference_attempts a LEFT JOIN inference_ledger_entries l ON l.attempt_id=a.id WHERE a.request_key LIKE $1 GROUP BY a.arm,a.id,a.outcome",
            [@live <> ":%"]
          ).rows

        diagnostics =
          Repo.query!(
            "SELECT arm,refusal_reasons FROM inference_attempts WHERE request_key LIKE $1",
            [@live <> ":%"]
          ).rows
          |> Map.new(fn [arm, codes] -> {arm, codes} end)

        {:live, Map.new(rows, fn [k, v] -> {k, v} end), charges, diagnostics}
      end)

    result
  end

  def build(inv, events, mode, charges) do
    names = PrivatePilot.names()
    claim = events["claimed"]

    if claim do
      true = Enum.map(claim["bindings"], & &1["persona"]) == names
      true = Digest.term([inv, Enum.map(claim["bindings"], & &1["binding"])]) == claim["identity"]
    end

    offered =
      if claim,
        do: Map.get(claim, "candidate_ids", Enum.map(inv.items, & &1["candidate_id"])),
        else: []

    true = Enum.all?(offered, fn id -> Enum.any?(inv.items, &(&1["candidate_id"] == id)) end)

    seats =
      for name <- names do
        receipt = events["receipt-" <> name]
        valid = events["validated-" <> name]
        charge = Enum.find(charges, fn [arm, _, _, _] -> arm == name end)

        if valid do
          binding = Enum.find(claim["bindings"], &(&1["persona"] == name))

          true =
            receipt["packet_hash"] == claim["packet"] and
              receipt["prompt_sha256"] == binding["prompt"] and receipt["state"] == "completed" and
              receipt["transport_retries"] == 0 and receipt["outcome"] == valid["decision"] and
              receipt["model_config_id"] == binding["binding"]["model_config_id"]

          if mode == :live do
            [^name, id, outcome, ms] = charge
            true = id == receipt["attempt_id"] and outcome == valid["decision"] and is_number(ms)
          end

          true =
            Enum.sort(Enum.map(valid["votes"], & &1["id"])) ==
              Enum.sort(offered)
        end

        %{
          name: name,
          abstention_code: valid && valid["abstention_code"],
          votes: valid && valid["votes"],
          status:
            cond do
              valid -> valid["decision"]
              receipt -> receipt["outcome"] || receipt["state"]
              charge -> Enum.at(charge, 2) || "pending settlement"
              events["started-" <> name] -> "started"
              true -> "no ballot"
            end,
          ms: charge && List.last(charge)
        }
      end

    counts =
      Map.new(offered, fn id ->
        {id,
         Enum.count(seats, fn s ->
           Enum.any?(s.votes || [], &(&1["id"] == id and &1["decision"] == "yes"))
         end)}
      end)

    complete = events["complete"]

    if complete do
      {:ok, at, _} = DateTime.from_iso8601(complete["evaluated_at"])

      votes =
        for s <- seats do
          %{votes: Enum.map(s.votes, fn v -> %{id: v["id"], score: v["score"]} end)}
        end

      ranking = PrivatePilot.Runner.rank(counts, votes)
      edition = PrivatePilot.Runner.highlights(inv.items, ranking, counts, at)
      current = PrivatePilot.Runner.highlights(inv.items, ranking, counts, DateTime.utc_now())

      true =
        is_nil(events["stopped"]) and counts == complete["counts"] and
          ranking == complete["ranking"] and edition.selected == complete["selected"] and
          edition.reasons == complete["reasons"] and current == edition
    end

    %{
      mode: mode,
      offered: offered,
      mark: @mark,
      seats: seats,
      counts: counts,
      reasons: (complete && complete["reasons"]) || %{},
      ranking: (complete && complete["ranking"]) || offered,
      chosen: if(complete, do: complete["selected"], else: []),
      packet: claim && claim["packet"],
      status:
        cond do
          events["stopped"] -> "Stopped · " <> events["stopped"]["reason"]
          complete && complete["selected"] == [] -> "Complete · no consensus"
          complete -> "Complete · private proposal"
          claim -> "Incomplete · no edition"
          true -> "Awaiting live ballots"
        end
    }
  end

  def check! do
    {page, inv} = inventory()

    [[panel]] =
      Repo.query!(
        "SELECT panel FROM pilot_events WHERE panel LIKE 'mock-verified-v24-%' AND event='complete' ORDER BY recorded_at DESC LIMIT 1"
      ).rows

    events =
      Map.new(
        Repo.query!("SELECT event,data FROM pilot_events WHERE panel=$1", [panel]).rows,
        fn [k, v] -> {k, v} end
      )

    %{chosen: [], status: "Complete · no consensus"} = mock = build(inv, events, :mock, [])

    html =
      render(%{report: mock, page: page})
      |> Phoenix.HTML.Safe.to_iodata()
      |> IO.iodata_to_binary()

    true = html =~ "MOCK REHEARSAL"
    true = length(mock.seats) == 5
    [candidate | _] = page.sources

    selected_html =
      render(%{report: %{mock | chosen: [candidate.id]}, page: page})
      |> Phoenix.HTML.Safe.to_iodata()
      |> IO.iodata_to_binary()

    true =
      selected_html =~
        Phoenix.HTML.html_escape(candidate.text)
        |> Phoenix.HTML.Safe.to_iodata()
        |> IO.iodata_to_binary()

    partial = build(inv, Map.drop(events, ["complete", "validated-bierce"]), :mock, [])
    [] = partial.chosen
    "Incomplete · no edition" = partial.status

    try do
      build(%{inv | items: tl(inv.items)}, events, :mock, [])
      raise "withdrawal not detected"
    rescue
      MatchError -> :ok
    end

    IO.puts("Mock receipts, rendering, partial and withdrawal checks passed")
  end

  def render(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta name="viewport" content="width=device-width, initial-scale=1" /><meta
          http-equiv="refresh"
          content="10"
        />
        <title>Nepotism · panel review</title>
        <style phx-no-curly-interpolation>
          body{margin:4vw auto;max-width:980px;padding:1rem;color:#242920;background:#faf7ed;font:18px/1.5 Georgia,serif}
          h1{font-size:clamp(3rem,9vw,6rem);letter-spacing:-.06em;margin:.2em 0}
          header,small,th,td{font:600 14px/1.5 system-ui}header{border-top:5px solid;padding:1em 0;color:#85331f}
          table{width:100%;border-collapse:collapse}td,th{padding:.6em;border-bottom:1px solid #ccc;text-align:left}section{overflow:auto}
          a{color:#166154}small{display:block;overflow-wrap:anywhere}aside{background:#e5eee4;padding:1em}
        </style>
      </head>
      <body>
        <header>
          PRIVATE · V24 · {if @report.mode == :live, do: "GRANITE", else: "MOCK REHEARSAL"} · UNPUBLISHED
        </header>
        <h1>nepotism</h1><aside>{@report.status}</aside>
        <p>{@page.lead}</p><small>Bierce · fixed lead outside voting</small>
        <p>
          <a href="http://127.0.0.1:4585/nepotism#objective">Inspect original evidence in the synthetic preview</a>
        </p>
        <h2>Proposed highlights</h2>
        <p :if={@report.chosen == []}>No approved highlights.</p>
        <article
          :for={
            item <-
              Enum.sort_by(@page.sources, fn item ->
                Enum.find_index(@report.chosen, &(&1 == item.id))
              end)
          }
          :if={item.id in @report.chosen}
        >
          <a :if={item.envelope["source"] == "guardian"} href="https://www.theguardian.com/"><img
            src={@report.mark}
            width="80"
            alt="Powered by The Guardian"
          /></a>
          <small :if={item.kind == "news"}>Current context · attributed commentary, not independent verification</small>
          <p>{item.text}</p>
          <small><a href={item.envelope["source_url"]} rel="noreferrer">{item.envelope["attribution"]}</a>
          · {item.envelope["published_at"] || item.date}</small>
          <small :if={item.envelope["expires_at"]}>Expires {item.envelope["expires_at"]}</small>
          <small :if={item.envelope["source"] == "urban-dictionary"}>Unverified individual contribution</small>
          <a href={"http://127.0.0.1:4585/nepotism#"<>item.id}>{item.envelope["source"]} · {item.kind} · {item.id}</a>
          · {@report.counts[item.id]}/5
        </article>
        <p :if={@report.packet}>
          The panel received {length(@report.offered)} of {length(@page.sources)} eligible candidates.
        </p>
        <section>
          <table>
            <thead>
              <tr>
                <th>Evidence</th><th :for={s <- @report.seats}>{s.name}</th><th>Yes</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={
                item <-
                  Enum.sort_by(@page.sources, fn item ->
                    Enum.find_index(@report.ranking, &(&1 == item.id))
                  end)
              }>
                <td>
                  <small>{@report.reasons[item.id]}</small>
                  <a href={"http://127.0.0.1:4585/nepotism#"<>item.id}>{item.envelope["source"]} · {item.id}</a>
                </td>
                <td :for={s <- @report.seats}>
                  {if s.votes,
                    do:
                      (case Enum.find(s.votes, &(&1["id"] == item.id)) do
                         nil -> "not shown"
                         v -> Enum.join([v["decision"], v["code"]], " · ")
                       end),
                    else: "—"}
                </td>
                <td>
                  {if item.id in @report.offered and Enum.any?(@report.seats, &is_list(&1.votes)),
                    do: @report.counts[item.id],
                    else: "—"}
                </td>
              </tr>
            </tbody>
          </table>
        </section>
        <p>
          Four endorsements are required. The edition takes at most one modern dictionary definition, one usage example and one attributed Guardian item from the last 30 days. The table preserves raw judgments. The edition favors common senses and matching sentence examples from the same revision. Ballots are ranked by endorsements, then points for core definitions (3), useful examples (2) and current context (1). Ties use candidate ID. Uncertain means abstention.
        </p>
        <h2>Receipts</h2><small>{@report.packet}</small>
        <article :for={s <- @report.seats}>
          <h3>{s.name} · {s.status}</h3>
          <small :if={s.abstention_code}>{s.abstention_code}</small>
          <small :for={code <- get_in(@report, [:diagnostics, s.name]) || []}>{code}</small>
          <small>{if s.ms, do: "#{s.ms} ms charged", else: "No settled charge"}</small>
          <small :for={v <- s.votes || []} :if={v["decision"] == "yes"}>{v["id"]} · {v["relation"]} · {Enum.join(
            v["evidence_ids"],
            ", "
          )} · explanation digest {v["reason_hash"]}</small>
        </article>
      </body>
    </html>
    """
  end
end

alias DevilsDictionary.{Repo, PrivatePilot.Review, PrivatePanel.Fresh}
:test = Mix.env()
"p4b1prep" = System.fetch_env!("MIX_TEST_PARTITION")
Logger.configure(level: :warning)
Application.ensure_all_started(:ecto_sql)
Application.ensure_all_started(:postgrex)

for {name, db} <- [
      {Repo, "devils_dictionary_testp4b1prep"},
      {Corpus, "devils_dictionary_v2"},
      {Fresh, "devils_dictionary_testp5fresh"}
    ] do
  {:ok, _} =
    Repo.start_link(
      name: name,
      database: db,
      hostname: "127.0.0.1",
      port: 5434,
      pool: DBConnection.ConnectionPool,
      pool_size: 2,
      parameters: [default_transaction_read_only: "on"]
    )
end

[["devils_dictionary_testp4b1prep", "7693849764459364596", "on"]] =
  Repo.query!(
    "select current_database(),system_identifier::text,current_setting('transaction_read_only') from pg_control_system()"
  ).rows

case System.argv() do
  ["--check"] ->
    Review.check!()

  [] ->
    {:ok, _} = Application.ensure_all_started(:bandit)
    {:ok, _} = Bandit.start_link(plug: Review, ip: {127, 0, 0, 1}, port: 4591)
    Process.sleep(:infinity)
end
