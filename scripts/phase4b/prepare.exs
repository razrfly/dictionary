# Only --execute can start a private service. All other modes are offline.
for f <-
      ~w(../phase5a/offline.ex ../phase5a/fresh.ex ../phase5a/panel.ex pilot.ex cohort.ex runner.ex window.ex),
    do: Code.require_file(f, __DIR__)

alias DevilsDictionary.{Repo, PrivatePilot}
alias DevilsDictionary.PrivatePanel.Fresh
alias DevilsDictionary.Curation.Runtime.ModelConfig
alias DevilsDictionary.Accounts.User
alias DevilsDictionary.Registry.SenseRevision
:test = Mix.env()
alias DevilsDictionary.PrivatePilot.{Window, Cohort}

word =
  case System.argv() do
    ["--plan", w] -> w
    ["--review", n, _] when n in ["1", "5"] -> "nepotism"
    ["--execute", w, _, _] -> w
    ["--verify", w, _, _] -> w
    args when args in [[], ["--mock"], ["--scan"]] -> "nepotism"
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
    for slug <- PrivatePilot.names() do
      %ModelConfig{
        model_name: "granite4.1:3b-q8_0",
        output_contract_version: "evidence-selection-v14"
      } = Repo.get_by!(ModelConfig, slug: "p4g1-g-" <> slug)
    end
  end)

{:ok, seats} =
  Repo.transaction(fn ->
    email = "pilot-4b1@example.invalid"

    user =
      Repo.get_by(User, email: email) ||
        Repo.insert!(%User{email: email, internal_contributor: true})

    actor = DevilsDictionary.Claims.Contributions.account_actor!(user)

    local =
      for config <- configs do
        attrs =
          config
          |> Map.from_struct()
          |> Map.drop([:__meta__, :id, :inserted_at])
          |> Map.merge(%{slug: "pilot-" <> config.slug, created_by_actor_id: actor.id})

        Repo.get_by(ModelConfig, config_hash: config.config_hash) ||
          Repo.insert!(struct!(ModelConfig, attrs))
      end

    PrivatePilot.bind!(%{user: user}, local)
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
    plan = PrivatePilot.freeze!(reader.(), seats, context, DateTime.utc_now())
    true = plan.inventory_hash == DevilsDictionary.Curation.Digest.term(reader.())

    receipt = %{
      mode: "offline",
      word: word,
      eligible: length(reader.().items),
      id: plan.id,
      bindings: plan.bindings,
      requests: DevilsDictionary.Curation.Digest.term(plan.bindings),
      packet: plan.frozen.hash,
      frozen_at: plan.frozen.packet["frozen_at"],
      count: length(plan.frozen.packet["candidates"]),
      context: plan.frozen.context_receipt
    }

    path = Path.join(root, "4b1-" <> plan.frozen.hash <> ".json")
    File.write!(path, Jason.encode!(receipt, pretty: true), [:exclusive])
    IO.inspect({path, receipt.count, length(seats), receipt.context["all_fit"]})

    # Deliberately abstain on every item. Exercise the durable journal without
    # pretending that a synthetic selection has editorial merit.
    if System.argv() == ["--mock"] do
      adapter = fn seat, frozen, opts ->
        id = seat.config.id
        send(self(), {:evidence_review, id, %{selected: [], frozen: frozen}})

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
          :ok = PrivatePilot.Runner.verify!("mock-verified-" <> plan.id)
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
