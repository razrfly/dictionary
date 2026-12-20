# --compact336-v8-check freezes only. --compact336-v8-run is exclusive to stage one.
for f <-
      ~w(../phase5a/offline.ex ../phase5a/fresh.ex ../phase5a/panel.ex pilot.ex runner.ex cohort.ex window.ex worker.ex),
    do: Code.require_file(f, __DIR__)

alias DevilsDictionary.{Repo, PrivatePilot}
alias DevilsDictionary.PrivatePanel.Fresh
alias DevilsDictionary.Curation.Runtime.ModelConfig
alias DevilsDictionary.Accounts.User
alias DevilsDictionary.Registry.SenseRevision
:test = Mix.env()
alias DevilsDictionary.PrivatePilot.{Window, Cohort}

pilot336 = Enum.take(System.argv(), 1) in [["--compact336-v8-check"], ["--compact336-v8-run"]]

if pilot336 do
  Application.put_env(:devils_dictionary, :pilot336, true)
  Code.require_file("decision.ex", __DIR__)
  for f <- ~w(journal.ex ratings.ex browser.ex stage336.ex), do: Code.require_file(f, __DIR__)
end

word =
  case System.argv() do
    [mode, w] when mode in ~w(--compact336-v8-run --compact336-v8-check) ->
      w

    [mode]
    when mode in ~w(--compact336-v8-run --compact336-v8-check --scan-v25 --drain --proof-v25) ->
      "nepotism"

    [op, w] when op in ~w(--plan --control-check --control --matched-check --compare) ->
      w

    ["--inspect", w] ->
      w

    ["--review", n, _] when n in ["1", "5"] ->
      "nepotism"

    ["--execute", w, _, _] ->
      w

    ["--verify", w, _, _] ->
      w

    args when args in [[], ["--mock"], ["--scan"]] ->
      "nepotism"
  end

true = word in Cohort.words()
"p4b1prep" = System.fetch_env!("MIX_TEST_PARTITION")
Logger.configure(level: :warning)
{:ok, _} = Application.ensure_all_started(:ecto_sql)
{:ok, _} = Application.ensure_all_started(:postgrex)

{:ok, _} =
  Repo.start_link(
    pool: DBConnection.ConnectionPool,
    pool_size: 3,
    parameters: [synchronous_commit: "on"]
  )

5434 = Repo.config()[:port]

[["devils_dictionary_testp4b1prep", "7693849764459364596"]] =
  Repo.query!("select current_database(),system_identifier::text from pg_control_system()").rows

PrivatePilot.Runner.install!()

for {name, db} <- [
      {Archive, "devils_dictionary_testp4caplive"},
      {Corpus, "devils_dictionary_v2"},
      {PilotNews,
       if(pilot336,
         do: "devils_dictionary_testp336fresh",
         else: "devils_dictionary_testp5fresh25"
       )},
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

read = fn name, fun ->
  old = Repo.put_dynamic_repo(name)

  try do
    fun.()
  after
    Repo.put_dynamic_repo(old)
  end
end

configs =
  read.(Archive, fn ->
    {model, prefix} =
      if pilot336, do: {"qwen3.5:9b", "p4g1-q9-"}, else: {"granite4.1:3b-q8_0", "p4g1-g-"}

    for slug <- PrivatePilot.names() do
      %ModelConfig{
        model_name: ^model,
        output_contract_version: "evidence-selection-v14"
      } = Repo.get_by!(ModelConfig, slug: prefix <> slug)
    end
  end)

{:ok, seats} =
  Repo.transaction(fn ->
    email = "pilot-4b1@example.invalid"

    user =
      Repo.get_by(User, email: email) ||
        Repo.insert!(%User{email: email, internal_contributor: true})

    actor = DevilsDictionary.Claims.Contributions.account_actor!(user)
    alias DevilsDictionary.Curation.Digest

    local =
      for config <- configs do
        attrs =
          config
          |> Map.from_struct()
          |> Map.drop([:__meta__, :id, :inserted_at, :slug, :config_hash, :created_by_actor_id])

        true = Digest.term(attrs) == config.config_hash

        attrs =
          Map.put(
            attrs,
            :output_contract_version,
            if(pilot336, do: "pilot-v8", else: "evidence-selection-v22")
          )

        hash = Digest.term(attrs)

        attrs =
          attrs
          |> Map.put(:config_hash, hash)
          |> Map.merge(%{
            slug: if(pilot336, do: "pilot-336-v8-", else: "pilot-v22-") <> config.slug,
            created_by_actor_id: actor.id
          })

        Repo.get_by(ModelConfig, config_hash: hash) ||
          Repo.insert!(struct!(ModelConfig, attrs))
      end

    panel = PrivatePilot.bind!(%{user: user}, local)

    if hd(System.argv() ++ [""]) in ~w(--compact336-v8-run --compact336-v8-check --scan-v25 --drain --proof-v25 --control-check --control --matched-check --compare) do
      attrs =
        hd(local)
        |> Map.from_struct()
        |> Map.drop([:__meta__, :id, :inserted_at, :slug, :config_hash, :created_by_actor_id])
        |> Map.put(
          :instruction_version,
          DevilsDictionary.Curation.Agents.GenericEvidenceControl.version()
        )

      hash = Digest.term(attrs)

      config =
        Repo.get_by(ModelConfig, config_hash: hash) ||
          Repo.insert!(
            struct!(
              ModelConfig,
              Map.merge(attrs, %{
                slug: if(pilot336, do: "pilot-336-v8-neutral", else: "v25-neutral-granite"),
                config_hash: hash,
                created_by_actor_id: actor.id
              })
            )
          )

      panel ++ [PrivatePilot.control!(%{user: user}, config)]
    else
      panel
    end
  end)

reader = fn ->
  read.(Corpus, fn ->
    PrivatePilot.inventory!(Fresh.read!(), fn
      "lexeme:" <> _ -> "nepotism"
      "sense_revision:" <> id -> Repo.get!(SenseRevision, String.to_integer(id)).gloss
    end)
  end)
end

root = "/Volumes/LLM Models/dictionary/private"

context = [
  python: root <> "/phase2-tokenizer-venv/bin/python",
  assets:
    root <>
      "/phase4-granite-startup-v1-preserved-20261206/dictionary-granite-evaluation-v1/token-assets"
]

reader = if word == "nepotism", do: reader, else: fn -> Cohort.read!(word) end

case System.argv() do
  [mode, w] when mode in ~w(--compact336-v8-run --compact336-v8-check) ->
    PrivatePilot.Stage336.cohort!(mode, w, seats, context)

  [mode] when mode in ~w(--compact336-v8-run --compact336-v8-check) ->
    PrivatePilot.Stage336.start!(mode, seats, context)

  ["--proof-v25"] ->
    for w <- Cohort.words() do
      read_word = fn -> PrivatePilot.Worker.inventory(w) end
      inv = read_word.()
      plan = PrivatePilot.freeze!(inv, seats, context, DateTime.utc_now())
      true = read_word.() == inv and length(plan.bindings) == 6

      adapter = fn seat, frozen, opts ->
        id = seat.config.id

        reviews =
          Map.new(frozen.packet["candidates"], fn c ->
            code =
              if seat.slug in ~w(voltaire hitchens bierce generic-editor),
                do: "core_definition",
                else: "uncertain"

            {c["candidate_id"], %{"meaning_id" => hd(c["meaning_ids"]), "verdict" => code}}
          end)

        {:ok, selected} =
          DevilsDictionary.Curation.EvidenceSelection.validate_contract(
            reviews,
            frozen,
            inv,
            DateTime.utc_now(),
            seat.config.output_contract_version
          )

        send(
          self(),
          {:evidence_review, id, %{selected: selected, frozen: frozen, assessments: reviews}}
        )

        {:ok,
         %{
           attempt_id: id,
           model_config_id: id,
           request_key: opts[:request_key],
           packet_hash: frozen.hash,
           prompt_sha256: Enum.find(plan.bindings, &(&1.persona == seat.slug)).prompt,
           state: :completed,
           outcome: if(selected == [], do: :abstained, else: :accepted),
           transport_retries: 0,
           reserved_ms: 125_000,
           metrics: %{"wall_ms" => 0}
         }}
      end

      case PrivatePilot.Runner.rehearsal(plan, read_word, adapter, 750_000) do
        {:ok, %{selected: [], control: %{selected: [_ | _]}}} ->
          :ok

        {:error, :duplicate} ->
          [[true]] =
            Repo.query!(
              "select data->'selected' = '[]'::jsonb AND jsonb_array_length(data->'control'->'selected')>0 from pilot_events where panel=$1 AND event='complete'",
              ["mock-verified-v24-" <> plan.id]
            ).rows
      end

      IO.puts(
        Jason.encode!(%{
          word: w,
          mock: true,
          requests: 6,
          eligible: length(inv.items),
          offered: length(plan.frozen.packet["candidates"])
        })
      )
    end

  ["--compare", ^word] ->
    IO.puts(Jason.encode!(PrivatePilot.Worker.compare!(word, seats)))

  [mode] when mode in ~w(--compact336-v8-run --compact336-v8-check --scan-v25 --drain) ->
    PrivatePilot.Worker.cycle!(seats, context, mode)

  [op, ^word] when op in ~w(--control-check --control --matched-check) ->
    alias DevilsDictionary.Curation.Digest
    alias PrivatePilot.Runner
    {panel, [control]} = Enum.split(seats, 5)

    reader =
      if op in ~w(--matched-check),
        do: fn -> PrivatePilot.Worker.inventory(word) end,
        else: reader

    inv = reader.()

    {plan, reference} =
      if op in ~w(--control-check --control) do
        key = Runner.panel_key(word)
        :ok = Runner.verify!(key)

        [[claim, reference]] =
          Repo.query!(
            "SELECT c.data,r.data FROM pilot_events c JOIN pilot_events r ON c.panel=r.panel WHERE c.panel=$1 AND c.event='claimed' AND r.event='complete'",
            [key]
          ).rows

        path = Window.receipt_path(claim["packet"], Digest.term(claim["bindings"]))
        receipt = Jason.decode!(File.read!(path))
        {:ok, at, 0} = DateTime.from_iso8601(receipt["frozen_at"])
        previous = PrivatePilot.freeze!(inv, panel, context, at)
        true = previous.id == claim["identity"] and previous.frozen.hash == claim["packet"]
        true = Jason.decode!(Jason.encode!(previous.bindings)) == claim["bindings"]
        plan = PrivatePilot.freeze!(inv, [control], context, at)
        true = plan.frozen.hash == previous.frozen.hash
        {plan, reference["selected"]}
      else
        {PrivatePilot.freeze!(inv, seats, context, DateTime.utc_now()), nil}
      end

    key = Runner.job_key(plan)

    IO.puts(
      Jason.encode!(%{
        key: key,
        packet: plan.frozen.hash,
        control_config: control.config.config_hash,
        source_config: hd(panel).config.config_hash,
        requests: length(plan.bindings),
        candidates: Enum.frequencies_by(plan.frozen.packet["candidates"], & &1["kind"])
      })
    )

    if op in ~w(--control) do
      {:ok, r} = Window.matched!(reader, plan, context)

      IO.puts(
        Jason.encode!(%{key: key, panel: reference || r.selected, control: r.control.selected})
      )
    end

  ["--inspect", ^word] ->
    inv = reader.()
    panel = PrivatePilot.Runner.panel_key(word)

    [[claim, complete]] =
      Repo.query!(
        "SELECT c.data,r.data FROM pilot_events c JOIN pilot_events r ON c.panel=r.panel WHERE c.panel=$1 AND c.event='claimed' AND r.event='complete'",
        [panel]
      ).rows

    true =
      claim["identity"] ==
        DevilsDictionary.Curation.Digest.term([inv, Enum.map(claim["bindings"], & &1["binding"])])

    rows =
      for id <- complete["selected"] do
        item = Enum.find(inv.items, &(&1["candidate_id"] == id))

        %{
          id: id,
          source: item["source"],
          kind: item["kind"],
          text: Enum.map(item["spans"], & &1["text"])
        }
      end

    IO.puts(
      Jason.encode!(%{
        word: word,
        packet: claim["packet"],
        highlights: rows,
        reasons: complete["reasons"]
      })
    )

  ["--review", n, path] ->
    PrivatePilot.Runner.review!(String.to_integer(n), Jason.decode!(File.read!(path)))

  ["--verify", ^word, hash, requests] ->
    plan = Window.verify!(reader, seats, context, word, hash, requests)
    IO.inspect({:verified, word, length(plan.bindings), length(plan.frozen.packet["candidates"])})

  ["--execute", ^word, hash, requests] ->
    case Window.execute!(reader, seats, context, word, hash, requests) do
      {:ok, result} ->
        IO.puts(Jason.encode!(result))

      {:incomplete, result} ->
        IO.puts(Jason.encode!(Map.put(result, :status, :incomplete)))
        System.halt(2)

      {:error, code} ->
        raise "Panel stopped: #{code}"
    end

  _ ->
    now = DateTime.utc_now()

    {at, baseline} =
      if word == "nepotism" do
        [[hash]] =
          Repo.query!(
            "SELECT data->>'packet' FROM pilot_events WHERE panel='private-nepotism-4b1' AND event='claimed'"
          ).rows

        true = Regex.match?(~r/^[0-9a-f]{64}$/, hash)
        old = File.read!(Path.join(root, "4b1-" <> hash <> ".json")) |> Jason.decode!()
        {:ok, ts, 0} = DateTime.from_iso8601(old["frozen_at"])
        {ts, hash}
      else
        {now, nil}
      end

    inventory = reader.()
    plan = PrivatePilot.freeze!(inventory, seats, context, at)
    true = is_nil(baseline) or plan.frozen.hash == baseline
    true = plan.inventory_hash == DevilsDictionary.Curation.Digest.term(reader.())

    receipt = %{
      mode: "offline",
      verified_at: DateTime.to_iso8601(now),
      word: word,
      eligible: length(inventory.items),
      id: plan.id,
      bindings: plan.bindings,
      requests: DevilsDictionary.Curation.Digest.term(plan.bindings),
      packet: plan.frozen.hash,
      frozen_at: plan.frozen.packet["frozen_at"],
      count: length(plan.frozen.packet["candidates"]),
      context: plan.frozen.context_receipt
    }

    path = Window.receipt_path(plan.frozen.hash, receipt.requests)

    unless System.argv() in [["--mock"], ["--scan"]] do
      File.write!(path, Jason.encode!(receipt, pretty: true), [:exclusive])
    end

    IO.inspect({path, receipt.count, length(seats), receipt.context["all_fit"]})

    # Deliberately abstain on every item. Exercise the durable journal without
    # pretending that a synthetic selection has editorial merit.
    if System.argv() == ["--mock"] do
      adapter = fn seat, frozen, opts ->
        id = seat.config.id

        assessments =
          Map.new(frozen.packet["candidates"], fn c ->
            {c["candidate_id"], %{"meaning_id" => hd(c["meaning_ids"]), "verdict" => "uncertain"}}
          end)

        send(
          self(),
          {:evidence_review, id, %{selected: [], frozen: frozen, assessments: assessments}}
        )

        {:ok,
         %{
           attempt_id: id,
           model_config_id: id,
           request_key: opts[:request_key],
           packet_hash: frozen.hash,
           prompt_sha256: Enum.find(plan.bindings, &(&1.persona == seat.slug)).prompt,
           state: :completed,
           outcome: :abstained,
           transport_retries: 0,
           reserved_ms: 125_000,
           metrics: %{"wall_ms" => 0}
         }}
      end

      case PrivatePilot.Runner.rehearsal(plan, reader, adapter, 625_000) do
        {:ok, %{selected: [], ballots: ballots}} when length(ballots) == 5 ->
          IO.puts("Mock complete")

        {:error, :duplicate} ->
          :ok = PrivatePilot.Runner.verify!("mock-verified-v24-" <> plan.id)
          IO.puts("Mock already claimed and journal verified")
      end
    end

    if System.argv() == ["--scan"] do
      for word <- Cohort.words() do
        try do
          read_word = if word == "nepotism", do: reader, else: fn -> Cohort.read!(word) end
          inv = read_word.()
          true = inv == read_word.()
          p = PrivatePilot.freeze!(inv, seats, context, DateTime.utc_now())
          tokens = Enum.map(p.frozen.context_receipt["models"], & &1["complete_request_tokens"])

          IO.inspect(
            {word, Cohort.stage(word), length(inv.items), length(p.frozen.packet["candidates"]),
             Enum.max(tokens), inv.target["fixed_lead_id"] != nil}
          )
        rescue
          e ->
            IO.inspect(
              {word, e.__struct__,
               Enum.map(Enum.take(__STACKTRACE__, 2), fn {m, f, _, o} -> {m, f, o[:line]} end)}
            )
        end
      end
    end
end
