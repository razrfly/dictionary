defmodule DevilsDictionary.PrivatePilot.Browser do
  @moduledoc "Isolated loopback review console. Deliberately absent from the application router."
  use Phoenix.Component
  import Plug.Conn
  alias DevilsDictionary.PrivatePilot
  alias PrivatePilot.{Journal, Cohort, Ratings, Runner}

  @mark "data:image/png;base64," <>
          Base.encode64(File.read!("priv/static/images/guardian-powered-by.png"))
  @css File.read!(Path.join(__DIR__, "browser.css"))
  @labels %{"le-guin" => "Le Guin", "generic-editor" => "Generic editor"}
  @cohort ~w(nepotism corruption hypocrisy scandal propaganda vanity greed envy cowardice fame celebrity privilege truth justice freedom)
  def init(opts), do: opts

  def call(conn, opts) do
    conn =
      conn
      |> put_resp_header("cache-control", "private, no-store")
      |> put_resp_header("referrer-policy", "no-referrer")
      |> put_resp_header("x-robots-tag", "noindex, nofollow")
      |> put_resp_header("x-content-type-options", "nosniff")
      |> put_resp_header(
        "content-security-policy",
        "default-src 'none'; style-src 'unsafe-inline'; img-src data:; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"
      )

    if conn.host == "127.0.0.1" and conn.remote_ip == {127, 0, 0, 1} and
         conn.port == Map.get(opts, :port, 4596) and
         conn.scheme == :http do
      dispatch(conn, opts)
    else
      send_resp(conn, 404, "")
    end
  end

  defp dispatch(conn, opts) do
    store = Map.get(opts, :store, Journal)

    case {conn.method, conn.path_info} do
      {"GET", ["pilot"]} when conn.port in [4597, 4598, 4599, 4600, 4601, 4602, 4603, 4604] ->
        conn |> put_resp_header("location", "/pilot/on/nepotism") |> send_resp(303, "")

      {"GET", ["pilot"]} ->
        rows = store.board()
        ratings = Map.new(Ratings.all(opts.dir), &{&1["key"], &1})
        latest = for r <- rows, r.state == "done", rating = ratings[r.key], do: rating

        html(
          conn,
          board(%{
            rows: rows,
            ratings: ratings,
            seat_stats: store.seat_stats(),
            latest: latest,
            cohort: @cohort,
            done: Enum.filter(rows, &(&1.state == "done")),
            names: PrivatePilot.names()
          })
        )

      {method, ["pilot", section, w]}
      when section in ["on", "history"] and method in ["GET", "POST"] ->
        if w in Cohort.words() and
             (conn.port == 4596 or (conn.port == 4604 and section == "on") or
                {section, w} == {"on", "nepotism"}) do
          version = if section == "on", do: "v25", else: "v24"

          p =
            store.page(
              w,
              Map.get(
                %{
                  4597 => "pilot-v3",
                  4598 => "pilot-v3",
                  4599 => "pilot-v4",
                  4600 => "pilot-v5",
                  4601 => "pilot-v6",
                  4604 => "pilot-v8",
                  4603 => "pilot-v8",
                  4602 => "pilot-v7"
                },
                conn.port,
                version
              )
            )

          if method == "POST" do
            save(conn, opts, p)
          else
            last = Enum.find(Enum.reverse(Ratings.all(opts.dir)), &(&1["view"] == p.view))

            html(
              put_private(conn, :review_refresh, Journal.refresh(p.items, DateTime.utc_now())),
              detail(%{
                p: p,
                last: last,
                token: Ratings.token(opts.secret, p),
                path: conn.request_path,
                mark: @mark
              })
            )
          end
        else
          send_resp(conn, 404, "")
        end

      _ ->
        send_resp(conn, 404, "")
    end
  rescue
    _ ->
      send_resp(
        conn,
        409,
        "This review is unavailable. Check current evidence, queue and receipts at /pilot."
      )
  end

  defp save(conn, opts, page) do
    origin = "http://127.0.0.1:#{conn.port}"

    with [^origin] <- get_req_header(conn, "origin"),
         ["application/x-www-form-urlencoded"] <- get_req_header(conn, "content-type"),
         {:ok, body, conn} <- read_body(conn, length: 4096),
         :ok <- Ratings.save(opts.dir, opts.secret, page, URI.decode_query(body)) do
      conn |> put_resp_header("location", conn.request_path <> "#review") |> send_resp(303, "")
    else
      _ -> send_resp(conn, 422, "Invalid or stale rating. Reload the page before scoring.")
    end
  end

  defp html(conn, body) do
    assigns = %{body: body, css: @css, refresh: conn.private[:review_refresh]}

    doc = ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" /><meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta :if={@refresh} http-equiv="refresh" content={@refresh} />
        <title>Reading room · Private dictionary</title><style>
          <%= Phoenix.HTML.raw(@css) %>
        </style>
      </head><body>
        <header>
          <a href="/pilot">The Dictionary <i>/ Reading room</i></a><small>Private · Studio</small>
        </header>
        <main>{@body}</main>
        <footer>Development evidence · Private local models · No publishing controls</footer>
      </body>
    </html>
    """

    conn |> put_resp_content_type("text/html") |> send_resp(200, Phoenix.HTML.Safe.to_iodata(doc))
  end

  defp label(n), do: Map.get(@labels, n, String.capitalize(n))
  defp seconds(ms), do: :erlang.float_to_binary(ms / 1000, decimals: 3) <> " s"
  defp score(nil), do: "—"

  defp score(r),
    do:
      "#{r["total"]}/8 · #{r["prefer"]}" <>
        if(r["exact"], do: "", else: " · partial") <>
        if(r["flags"] == [], do: "", else: " · flagged")

  defp board(assigns) do
    ~H"""
    <small>V25 · Enriched comparison</small>
    <h1>Scoreboard</h1>
    <p>
      Five independent ballots share one model. The generic editor works from the same material and has no vote.
    </p>
    <div class="stats">
      <article><small>Completed</small><strong>{length(@done)} / {length(@rows)}</strong></article>
      <article>
        <small>Identical selections</small><strong>{Enum.count(@done, &(&1.p == &1.g))}</strong>
      </article>
      <article>
        <small>Panel charge</small><strong>{seconds(Enum.sum(Enum.map(@rows, & &1.ms)))}</strong>
      </article>
      <article>
        <small>Editor charge</small><strong>{seconds(Enum.sum(Enum.map(@rows, & &1.gm)))}</strong>
      </article>
    </div>
    <p>
      Counts describe the recorded run. Expired passages are withheld on opening. ★ marks the 15 words in #336. V24 opens the earlier, separate comparison.
    </p>
    <div class="scroll">
      <table id="board">
        <thead>
          <tr>
            <th>Word</th><th>V25</th><th>Seats</th><th>Panel / editor picks</th><th>
              Charge · panel / editor
            </th><th>Owner / prefers over plain</th><th>V24</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={r <- @rows} id={"row-"<>r.word}>
            <th>
              <a :if={r.state == "done"} href={"/pilot/on/"<>r.word}>{r.word}</a><span :if={
                r.state != "done"
              }>{r.word}</span> <i :if={r.word in @cohort}>★</i>
            </th>
            <td>{r.state} {r.failure}</td><td>{r.n}/5</td>
            <td>{if r.p, do: "#{length(r.p)} / #{length(r.g)}", else: "—"}</td>
            <td>{seconds(r.ms)} / {seconds(r.gm)}</td>
            <td>{score(@ratings[r.key])}</td>
            <td>
              <a :if={r.v} href={"/pilot/history/"<>r.word}>V24 · {length(r.v)} picks</a> {score(
                @ratings[Runner.panel_key(r.word)]
              )}
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <h2>Owner review</h2>
    <p>
      {length(@latest)} enriched pages scored · {Enum.count(@latest, & &1["exact"])} intact · {Enum.count(
        @latest,
        &(&1["flags"] != [])
      )} flagged. Partial observations are excluded from preferences below.
    </p>
    <p :for={pick <- ~w(panel generic tie neither)} class="tag">
      {pick} · {Enum.count(@latest, &(&1["exact"] and &1["editor"] == pick))}
    </p>
    <h2>Seat performance</h2>
    <p>
      Validated V25 ballots and endorsements of selected highlights. Best and worst reflect owner reviews of intact pages only.
    </p>
    <p :for={s <- @names}>
      {label(s)} · {Map.get(@seat_stats, s, {0, 0}) |> elem(0)} valid · {Map.get(
        @seat_stats,
        s,
        {0, 0}
      )
      |> elem(1)} selected endorsements · best {Enum.count(
        @latest,
        &(&1["exact"] and &1["best"] == s)
      )} · worst {Enum.count(
        @latest,
        &(&1["exact"] and &1["worst"] == s)
      )}
    </p>
    """
  end

  defp detail(assigns) do
    ~H"""
    <small>{String.upcase(@p.version)} · English · {String.slice(@p.result["evaluated_at"], 0, 10)}</small>
    <h1>{@p.word}</h1>
    <p :if={Map.get(@p, :archived, false)} class="warn">
      Verified receipt view. Original explanation text was session-only. The votes, citations, flags and charges are preserved.
    </p>
    <nav>
      <a :if={@p.version == "v25"} href={"/pilot/history/"<>@p.word}>V24 comparison</a>
      <a
        :if={@p.version not in ~w(pilot-v3 pilot-v4 pilot-v5 pilot-v6 pilot-v7 pilot-v8)}
        href="/pilot"
      >← All words</a><a href="#edition">Curated</a><a href="#materials">Materials</a><a href="#receipt">Receipt</a><a href="#review">Rate</a>
    </nav>
    <p :if={!@p.exact} class="warn" id="partial">
      <b>Partial archive.</b>
      The live inventory differs from the frozen packet. Only matching, currently eligible dictionary revisions are shown alongside historical votes. News and unverified passages are withheld. Scores here are observations only.
    </p>
    <section id="lead">
      <small>Current fixed lead · no vote</small>
      <.passage :if={@p.lead} version={@p.version} item={@p.lead} />
      <p :if={!@p.lead}>No eligible priority lead.</p>
    </section>
    <section id="edition">
      <h2>Curated edition</h2>
      <p :if={length(@p.result["selected"]) < 3} class="warn">
        Below the three-highlight target. Open the receipt for individual decisions.
      </p>
      <p :if={@p.result["selected"] == []}>The panel did not agree on enough highlights.</p>
      <article :for={id <- @p.result["selected"]} class="pick">
        <small>{@p.result["counts"][id]} of 5 · {@p.result["reasons"][id]}</small>
        <.passage version={@p.version} item={@p.items[id]} />
        <p>
          Chosen by {Enum.take(@p.seats, 5)
          |> Enum.filter(
            &if @p.version in ~w(pilot-v3 pilot-v4 pilot-v5 pilot-v6 pilot-v7 pilot-v8),
              do: &1.name in @p.result["support"][id],
              else: &1.votes[id]["decision"] == "yes"
          )
          |> Enum.map_join(", ", &label(&1.name))}
        </p>
        <a href={"#vote-"<>id}>See votes for {id} ↓</a>
      </article>
    </section>
    <details id="plain">
      <summary>Plain-definition control</summary>
      <p>First eligible dictionary definition in the available shortlist, without votes or news.</p>
      <.passage
        version={@p.version}
        item={Enum.find_value(@p.plain, fn item -> if item["kind"] == "definition", do: item end)}
      />
    </details>
    <details id="generic">
      <summary>
        Generic editor · {cond do
          @p.result["selected"] == @p.result["control"]["selected"] ->
            "identical picks"

          Enum.sort(@p.result["selected"]) == Enum.sort(@p.result["control"]["selected"]) ->
            "same picks, different order"

          true ->
            "different picks"
        end}
      </summary>
      <p :if={@p.result["control"]["selected"] == []}>No selections.</p>
      <.passage
        :for={id <- @p.result["control"]["selected"]}
        version={@p.version}
        item={@p.items[id]}
      />
    </details>
    <section id="materials">
      <small>Objective layer</small><h2>Materials</h2>
      <p>
        {map_size(@p.items)} of {length(@p.ids)} offered candidates displayable. Open a record for attribution and span identifiers.
      </p>
      <details :for={id <- @p.ids} id={"source-"<>id}>
        <summary>
          {id} · {if @p.items[id], do: @p.items[id]["source"], else: "withheld"} · {@p.result[
            "reasons"
          ][id]}
        </summary>
        <.passage version={@p.version} item={@p.items[id]} />
        <code :for={s <- @p.items[id]["spans"] || []}>{s["evidence_id"]}</code>
        <a href={"#vote-"<>id}>Individual votes</a>
      </details>
      <p :for={e <- @p.claim["excluded"]}>
        Omitted before voting · {e["candidate_id"]} · {e["reason"]}
      </p>
    </section>
    <section id="receipt">
      <small>Provenance</small><h2>Receipt</h2>
      <p :if={@p.version in ~w(pilot-v3 pilot-v4 pilot-v5 pilot-v6 pilot-v7 pilot-v8)}>
        Four votes for the same meaning qualify a choice. The edition requires three to six highlights across at least two kinds. Omission is neutral. Review the citations and flags for each vote.
      </p>
      <p :if={@p.version not in ~w(pilot-v3 pilot-v4 pilot-v5 pilot-v6 pilot-v7 pilot-v8)}>
        Four of five endorsements qualify an item. Ranking and sense matching select at most one definition, one usage and one news item. A missing selection is not an objection. The journal stores reason codes and hashes, not the original prose.
      </p>
      <p :if={@p.version in ~w(pilot-v5 pilot-v6 pilot-v7 pilot-v8)}>
        Editors ranked up to four passages. Support comes first, then lower total ranks, then source order.
      </p>
      <code>Packet · {@p.claim["packet"]}</code>
      <div class="scroll">
        <table>
          <thead>
            <tr>
              <th>Seat</th><th>Decision</th><th>Model</th><th>Charged</th><th>Tokens</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={s <- @p.seats}>
              <th>{label(s.name)}</th><td>{s.decision} {s.abstention}</td><td>{s.model}</td><td>
                {seconds(s.cost.ms)}
              </td><td>{s.cost.tokens}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <article :for={id <- @p.result["ranking"]} id={"vote-"<>id} class="votes">
        <a href={"#source-"<>id}>{id}</a>
        · {@p.result["counts"][id]}/5 · {@p.result["reasons"][id]}
        <p :if={id in Map.get(@p, :withheld, [])} class="warn">
          Excluded before ranking. This passage contains an allegation and requires human review.
        </p>
        <.source_label :if={@p.version in ~w(pilot-v7 pilot-v8) && @p.items[id]} item={@p.items[id]} />
        <div :for={s <- @p.seats} class="ballot">
          <b>{label(s.name)}</b><span>{if s.votes[id]["decision"] == "yes",
            do: if(s.votes[id]["rank"], do: "Rank #{s.votes[id]["rank"]}", else: "Chosen"),
            else: "Not chosen"}</span>
          <span :if={@p.version in ~w(pilot-v3 pilot-v4 pilot-v5 pilot-v6 pilot-v7 pilot-v8)}>{s.votes[
            id
          ][
            "reason"
          ] ||
            s.votes[id]["decision"]}
          <small>{s.votes[id]["relation"]}</small>
          <strong :for={flag <- s.votes[id]["flags"]} class="warn">{flag}</strong></span>
          <span :if={@p.version not in ~w(pilot-v3 pilot-v4 pilot-v5 pilot-v6 pilot-v7 pilot-v8)}>{s.votes[
            id
          ][
            "code"
          ]
          |> to_string()
          |> String.replace("_", " ")} · {s.votes[id][
            "relation"
          ]}</span>
        </div>
        <details>
          <summary>Evidence references</summary>
          <p :for={s <- @p.seats}>
            {label(s.name)} · {s.votes[id]["meaning"]}<code :for={
              ref <- s.votes[id]["evidence_ids"] || []
            }>{ref}</code>
          </p>
        </details>
      </article>
    </section>
    <section id="review">
      <small>Owner only · {if @p.exact, do: "intact", else: "partial"}</small><h2>Rate this view</h2>
      <p :if={@last} id="saved">Saved · {score(@last)} · {@last["at"]}</p>
      <p>
        Compare the page with both controls above. A new review supersedes your previous score for this view. No AI scores are imported.
      </p>
      <form method="post" id="rating" action={@path}>
        <input type="hidden" name="token" value={@token} />
        <fieldset :for={
          {k, text} <-
            Enum.zip(Ratings.fields(), [
              "Clear meaning",
              "Adds value beyond the definition",
              "Supported by evidence",
              "Relevant today"
            ])
        }>
          <legend>{text}</legend><label :for={n <- 0..2}><input
            type="radio"
            name={k}
            value={n}
            required
          />{n}</label>
        </fieldset>
        <fieldset>
          <legend>Prefer panel over plain definition?</legend><label :for={n <- ~w(yes no)}><input
            type="radio"
            name="prefer"
            value={n}
            required
          />{n}</label>
        </fieldset>
        <fieldset>
          <legend>Preferred edition</legend><label :for={n <- ~w(panel generic tie neither)}><input
            type="radio"
            name="editor"
            value={n}
            required
          />{n}</label>
        </fieldset>
        <fieldset>
          <legend>Hard failures</legend><label :for={
            {k, text} <-
              Enum.zip(Ratings.flags(), [
                "Invented quote",
                "Wrong attribution",
                "Allegation as fact",
                "Expired evidence shown"
              ])
          }><input type="checkbox" name={k} value="yes" />{text}</label>
        </fieldset>
        <label :for={k <- ~w(best worst)}>
          {String.capitalize(k)} reason
          <select name={k}><option value="none">Unassessable</option><option
            :for={s <- PrivatePilot.names()}
            value={s}
          >
            {label(s)}
          </option></select>
        </label>
        <button type="submit">Save private review</button>
      </form>
    </section>
    """
  end

  defp source_label(assigns) do
    ~H"""
    <p class="verified-source">
      <strong>{DevilsDictionary.Curation.RankedBallot.label(@item)}</strong>
      ·
      <a href={@item["source_url"]} target="_blank" rel="noopener noreferrer">{@item["attribution"]}</a>
      <time :if={@item["published_at"]} datetime={@item["published_at"]}>{String.slice(
        @item["published_at"],
        0,
        10
      )}</time>
    </p>
    """
  end

  defp passage(assigns) do
    assigns = Map.put(assigns, :mark, @mark)

    ~H"""
    <div :if={@item} class="passage">
      <p :for={s <- @item["spans"]}>{s["text"]}</p>
      <.source_label :if={@version in ~w(pilot-v7 pilot-v8)} item={@item} />
      <a
        :if={@version not in ~w(pilot-v7 pilot-v8)}
        href={@item["source_url"]}
        target="_blank"
        rel="noopener noreferrer"
      >{@item["attribution"]} ↗</a>
      <span :if={@version not in ~w(pilot-v7 pilot-v8)}>{String.slice(
        @item["published_at"] || "",
        0,
        10
      )}</span>

      <img :if={@item["source"] == "guardian"} src={@mark} alt="Powered by The Guardian" />
    </div>
    <p :if={!@item} class="warn">No eligible passage available.</p>
    """
  end
end
