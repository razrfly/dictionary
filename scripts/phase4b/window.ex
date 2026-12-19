defmodule DevilsDictionary.PrivatePilot.Window do
  @moduledoc "Manual, bounded Studio evaluation. No scheduler, publishing or replay."
  alias DevilsDictionary.{Repo, PrivatePilot}
  alias DevilsDictionary.PrivatePilot.Runner
  alias DevilsDictionary.Curation.{Digest, Runtime}
  alias Runtime.{Endpoint, Gateway, ServiceProcess, Residency, Readiness}
  @root "/Volumes/LLM Models/dictionary/private"
  @opts [
    service_key: "private-nepotism-4b1",
    run_dir: @root <> "/4b1-runtime",
    max_transport_retries: 0
  ]

  # mix run --no-start does not boot the Req supervision tree.
  def start_http! do
    {:ok, _} = Application.ensure_all_started(:req)
    pid = Process.whereis(Req.FinchSupervisor)
    true = is_pid(pid) and Process.alive?(pid)
    :ok
  end

  def budget! do
    {json, 0} = System.cmd("python3", [Path.join(__DIR__, "account.py")])
    Jason.decode!(json)
  end

  defp write!(path, value) do
    {:ok, file} = File.open(path, [:write, :binary, :exclusive])

    try do
      :ok = File.chmod(path, 0o600)
      :ok = IO.binwrite(file, Jason.encode!(value))
      :ok = :file.sync(file)
    after
      File.close(file)
    end
  end

  defp memory!(baseline) do
    {:ok, m} = Runtime.System.memory()
    true = m.free_percent >= 10 and m.available_bytes >= ceil(m.total_bytes * 0.1)
    true = is_nil(baseline) or m.swap_used_bytes - baseline <= 512 * 1024 * 1024
    m.swap_used_bytes
  end

  defp elapsed(t), do: System.monotonic_time(:millisecond) - t

  def receipt_path(hash, requests) do
    true = Enum.all?([hash, requests], &Regex.match?(~r/^[0-9a-f]{64}$/, &1))
    Path.join(@root, "pilot-v24-" <> hash <> "-" <> requests <> ".json")
  end

  def verify!(reader, seats, context, word, hash, requests) do
    :test = Mix.env()
    "p4b1prep" = System.fetch_env!("MIX_TEST_PARTITION")
    true = Regex.match?(~r/^[0-9a-f]{64}$/, hash)
    receipt = File.read!(receipt_path(hash, requests)) |> Jason.decode!()
    ^requests = receipt["requests"]
    {:ok, time, 0} = DateTime.from_iso8601(receipt["frozen_at"])
    {:ok, checked, 0} = DateTime.from_iso8601(receipt["verified_at"])
    true = DateTime.diff(DateTime.utc_now(), checked) in 0..900
    plan = PrivatePilot.freeze!(reader.(), seats, context, time)
    ^word = plan.frozen.packet["target"]["word"]
    ^hash = plan.frozen.hash
    ^requests = Digest.term(plan.bindings)
    if word == "nepotism", do: 8 = length(plan.frozen.packet["candidates"])
    true = receipt["word"] == word and receipt["id"] == plan.id
    true = receipt["bindings"] == Jason.decode!(Jason.encode!(plan.bindings))
    true = plan.inventory_hash == Digest.term(reader.())
    plan
  end

  def execute!(reader, seats, context, word, hash, requests) do
    plan = verify!(reader, seats, context, word, hash, requests)
    :ok = Runner.stage_ready!(word)
    panel = Runner.panel_key(word)
    serve!(reader, plan, context, panel, nil)
  end

  def matched!(reader, plan, context, mode \\ :default) do
    :test = Mix.env()
    "p4b1prep" = System.fetch_env!("MIX_TEST_PARTITION")
    key = Runner.comparison_key!(plan, mode)
    serve!(reader, plan, context, key, key)
  end

  defp serve!(reader, plan, context, panel, job) do
    seats = plan.seats
    hash = plan.frozen.hash
    word = plan.frozen.packet["target"]["word"]
    requests = Digest.term(plan.bindings)
    [[0]] = Repo.query!("SELECT count(*) FROM pilot_events WHERE panel=$1", [panel]).rows

    [[0]] =
      Repo.query!("SELECT count(*) FROM inference_attempts WHERE request_key LIKE $1", [
        panel <> ":%"
      ]).rows

    [[0]] =
      Repo.query!(
        "SELECT count(*) FROM curation_configurations WHERE editor_enabled_version_id IS NOT NULL"
      ).rows

    day = Date.utc_today()
    %{"day" => date, "remaining_ms" => remaining} = budget!()

    true =
      date == Date.to_iso8601(day) and
        remaining >= 30_000 + length(seats) * Endpoint.reservation_ms(Runner.deadline(plan))

    true = DateTime.diff(DateTime.new!(Date.add(day, 1), ~T[00:00:00]), DateTime.utc_now()) > 1800
    Application.delete_env(:devils_dictionary, :curation_runtime)
    Application.delete_env(:devils_dictionary, :curation_runtime_req_options)
    Runtime.System = Endpoint.system()
    [] = Endpoint.req_options()
    :ok = start_http!()
    baseline = memory!(nil)

    for s <- seats do
      expected =
        if s.config.output_contract_version == "pilot-v8" or
             panel in ~w(private-336-nepotism-v5 private-336-nepotism-v6 private-336-nepotism-v7 private-336-nepotism-v8),
           do: "qwen3.5:9b",
           else: "granite4.1:3b-q8_0"

      ^expected = s.config.model_name
      :ok = Residency.memory_admit(s.config, :load, @opts)
      :ok = Residency.memory_admit(s.config, :reuse, @opts)
    end

    File.mkdir_p!(@opts[:run_dir])
    %{alive: false, listening: []} = ServiceProcess.status(@opts)
    {:ok, _} = Gateway.pause("Private pilot readiness", @opts)
    # Preserve the closed, zero-dispatch startup failure. The database claim
    # remains unique by word, even if a different packet has been frozen.
    base =
      Path.join(@root, if(job, do: "pilot-" <> job, else: "pilot-v24-" <> word <> "-" <> hash))

    if is_nil(job) do
      receipt = File.read!(receipt_path(hash, requests)) |> Jason.decode!()
      {:ok, checked, 0} = DateTime.from_iso8601(receipt["verified_at"])
      true = DateTime.diff(DateTime.utc_now(), checked) in 0..900
    end

    t = System.monotonic_time(:millisecond)

    write!(base <> "-start.json", %{
      day: date,
      packet: hash,
      requests: requests,
      at: DateTime.utc_now(),
      headroom_ms: remaining
    })

    startup = ServiceProcess.start(@opts)

    try do
      {:ok, server} = startup
      Process.sleep(2000)
      %{alive: true, pid: pid} = ServiceProcess.status(@opts)
      true = server.pid == pid
      {:ok, []} = Runtime.Ollama.loaded(@opts)

      for s <- seats do
        {:ok, _} = Readiness.check(s.config, Keyword.put(@opts, :allow_paused, true))
      end

      {:ok, _} = Runtime.resume(hd(seats).config, @opts)

      available = fn ->
        memory!(baseline)
        true = Gateway.service!(@opts[:service_key]).state == :available
        max(0, remaining - elapsed(t) - 30000)
      end

      Runner.authorized(
        plan,
        reader,
        context,
        %{
          approved_packet: hash,
          approved_requests: requests,
          day: day,
          remaining_ms: available
        },
        job
      )
    after
      try do
        case startup do
          {:ok, _} -> {:ok, _} = ServiceProcess.stop(@opts)
          {:error, _} -> %{alive: false, listening: []} = ServiceProcess.status(@opts)
        end
      after
        {:ok, _} = Gateway.pause("Private pilot ended", @opts)
      end

      [[cost]] =
        Repo.query!(
          "SELECT coalesce(sum(l.amount_ms),0) FROM inference_attempts a JOIN inference_ledger_entries l ON l.attempt_id=a.id WHERE a.request_key LIKE $1 AND l.kind='charge'",
          [panel <> ":%"]
        ).rows

      write!(base <> "-end.json", %{
        stopped: true,
        charged_ms: cost,
        wall_ms: elapsed(t),
        day: date
      })
    end
  end
end
