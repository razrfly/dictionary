defmodule DevilsDictionary.Curation.Runtime.ResidencyTest do
  use DevilsDictionary.DataCase, async: true
  import DevilsDictionary.RuntimeFixtures

  alias DevilsDictionary.Curation.Runtime.{
    Residency,
    Gateway,
    FakeSystem,
    Endpoint,
    Authority,
    Ollama
  }

  setup do
    DevilsDictionary.Fixtures.seed_catalog!()
    config = model_config!() |> ready!()

    opts =
      bind!(
        service_key: "residency-#{System.unique_integer([:positive])}",
        actor_id: config.created_by_actor_id,
        unload_polls: 1
      )

    {:ok, a} =
      Gateway.admit(
        config,
        %{hash: String.duplicate("a", 64), bytes: 1},
        Keyword.put(opts, :request_key, "residency-#{System.unique_integer([:positive])}")
      )

    {:ok, a} = Gateway.dispatch(a, opts)
    %{config: config, attempt: a, opts: opts}
  end

  defp model(c),
    do: %{
      "name" => c.model_name,
      "digest" => c.manifest_digest,
      "context_length" => 8192,
      "expires_at" => DateTime.to_iso8601(DateTime.add(DateTime.utc_now(), 3600, :second))
    }

  defp runner do
    FakeSystem.put(
      alive: MapSet.new([424_242, 424_243]),
      processes: [
        %{
          pid: 424_243,
          ppid: 424_242,
          command: Path.join(Path.dirname(Endpoint.get(:binary)), "llama-server")
        }
      ]
    )
  end

  defp stub(models, unload \\ fn conn -> Req.Test.json(conn, %{"done" => true}) end) do
    Req.Test.stub(Ollama, fn conn ->
      case conn.request_path do
        "/api/ps" -> Req.Test.json(conn, %{"models" => models.()})
        "/api/generate" -> unload.(conn)
        other -> flunk("No load/chat permitted in offline residency test: #{other}")
      end
    end)
  end

  defp switch_attempt(c, target) do
    {:ok, _} = Gateway.complete(c.attempt, %{outcome: :accepted}, c.opts)

    {:ok, a} =
      Gateway.admit(
        target,
        %{hash: String.duplicate("b", 64), bytes: 1},
        Keyword.put(c.opts, :request_key, "switch-#{System.unique_integer([:positive])}")
      )

    {:ok, a} = Gateway.dispatch(a, c.opts)
    a
  end

  test "empty verified service permits only a measured, planned cold admission", c do
    stub(fn -> [] end)
    assert {:ok, :load} = Residency.prepare(c.config, c.attempt, c.opts)
    FakeSystem.put(memory: [{:ok, %{free_percent: 90, available_bytes: 1024 ** 3}}])
    assert {:error, :memory_admission_unverified} = Residency.prepare(c.config, c.attempt, c.opts)
  end

  test "unavailable byte accounting cannot be replaced by pressure percentage", c do
    stub(fn -> [] end)
    FakeSystem.put(memory: [{:ok, %{free_percent: 90, available_bytes: nil}}])
    assert {:error, :memory_admission_unverified} = Residency.prepare(c.config, c.attempt, c.opts)
  end

  test "missing or mismatched immutable memory plan blocks admission", c do
    stub(fn -> [] end)
    FakeSystem.put_file(Residency.plan_path(c.config), "{}")
    assert {:error, :memory_admission_unverified} = Residency.prepare(c.config, c.attempt, c.opts)
  end

  test "memory admission uses the explicit model root and never substitutes the default", c do
    alias DevilsDictionary.Curation.Runtime.Readiness
    opts = Keyword.put(c.opts, :models_root, "/synthetic-isolated-model-root")
    {:ok, plan} = FakeSystem.read_file(Residency.plan_path(c.config, c.opts))
    {:ok, manifest} = FakeSystem.read_file(Readiness.manifest_path(c.config.model_name, c.opts))
    FakeSystem.put_file(Residency.plan_path(c.config, opts), plan)
    assert {:error, :memory_admission_unverified} = Residency.memory_admit(c.config, :load, opts)
    FakeSystem.put_file(Readiness.manifest_path(c.config.model_name, opts), manifest)

    FakeSystem.put_file(
      Readiness.manifest_path(c.config.model_name, c.opts),
      "wrong default manifest"
    )

    assert :ok = Residency.memory_admit(c.config, :load, opts)

    FakeSystem.put_file(
      Readiness.manifest_path(c.config.model_name, opts),
      "wrong explicit manifest"
    )

    assert {:error, :memory_admission_unverified} = Residency.memory_admit(c.config, :load, opts)
  end

  test "unknown resident is not adopted or unloaded even when its tag matches", c do
    runner()
    stub(fn -> [model(c.config)] end, fn _ -> flunk("foreign model must not unload") end)
    assert {:error, :foreign_residency} = Residency.prepare(c.config, c.attempt, c.opts)
  end

  test "multiple residents or an unreadable process table block loading", c do
    runner()
    stub(fn -> [model(c.config), model(c.config)] end)
    assert {:error, :multiple_resident_models} = Residency.prepare(c.config, c.attempt, c.opts)
    FakeSystem.put(processes: :unavailable)
    assert {:error, :residency_unreadable} = Residency.prepare(c.config, c.attempt, c.opts)
  end

  test "same owned model is reused without an unload, using incremental headroom", c do
    runner()
    stub(fn -> [model(c.config)] end, fn _ -> flunk("do not unload a safe same-model reuse") end)
    assert :ok = Residency.record(c.config, c.attempt, c.opts)
    FakeSystem.put(memory: [{:ok, %{free_percent: 60, available_bytes: 7 * 1024 ** 3}}])
    assert {:ok, :reuse} = Residency.prepare(c.config, c.attempt, c.opts)

    assert {:error, :memory_admission_unverified} =
             Residency.memory_admit(c.config, :load, c.opts)
  end

  test "stale server ownership or foreign authority is never unloaded", c do
    runner()
    stub(fn -> [model(c.config)] end, fn _ -> flunk("stale owner must not unload") end)
    assert :ok = Residency.record(c.config, c.attempt, c.opts)
    {:ok, b} = FakeSystem.read_file(Residency.owner_path(c.opts))

    FakeSystem.put_file(
      Residency.owner_path(c.opts),
      Jason.encode!(Map.put(Jason.decode!(b), "server_pid", 999))
    )

    assert {:error, :foreign_residency} = Residency.prepare(c.config, c.attempt, c.opts)
    FakeSystem.put_file(Authority.path(c.opts), "{}")
    assert {:error, :residency_unreadable} = Residency.inventory(c.opts)
  end

  test "an invisible but still resident runner blocks a new load", c do
    runner()
    stub(fn -> [] end)
    assert {:error, :runner_release_unverified} = Residency.prepare(c.config, c.attempt, c.opts)
  end

  test "a switch waits for API absence AND runner exit before memory admission", c do
    runner()
    agent = start_supervised!({Agent, fn -> [model(c.config)] end})

    stub(fn -> Agent.get(agent, & &1) end, fn conn ->
      Agent.update(agent, fn _ -> [] end)
      FakeSystem.put(alive: MapSet.new([424_242]), processes: [])
      Req.Test.json(conn, %{"done" => true})
    end)

    assert :ok = Residency.record(c.config, c.attempt, c.opts)
    target = model_config!(%{tag: "9b"}) |> ready!()
    a = switch_attempt(c, target)
    assert {:ok, :load} = Residency.prepare(target, a, c.opts)
    assert FakeSystem.signals() == []
  end

  test "failed unload or surviving runner cannot authorize a switch", c do
    runner()

    stub(fn -> [model(c.config)] end, fn conn ->
      conn |> Plug.Conn.put_status(500) |> Req.Test.json(%{"error" => "synthetic failure"})
    end)

    assert :ok = Residency.record(c.config, c.attempt, c.opts)
    target = model_config!(%{tag: "9b"}) |> ready!()
    a = switch_attempt(c, target)
    assert {:uncertain, :unload_unconfirmed} = Residency.prepare(target, a, c.opts)
    agent = start_supervised!({Agent, fn -> [model(c.config)] end})

    stub(fn -> Agent.get(agent, & &1) end, fn conn ->
      Agent.update(agent, fn _ -> [] end)
      Req.Test.json(conn, %{"done" => true})
    end)

    assert {:uncertain, :unload_unconfirmed} = Residency.prepare(target, a, c.opts)
    assert FakeSystem.signals() == []
  end

  test "a caller without the durable holder cannot record ownership", c do
    stub(fn -> [] end)

    assert {:error, :slot_not_held} =
             Residency.record(c.config, %{c.attempt | fence: c.attempt.fence + 1}, c.opts)
  end

  test "unverified expiry cannot use the smaller warm-memory reservation", c do
    runner()

    stub(fn -> [Map.delete(model(c.config), "expires_at")] end, fn _ ->
      flunk("same-model lease check must not unload")
    end)

    assert :ok = Residency.record(c.config, c.attempt, c.opts)
    FakeSystem.put(memory: [{:ok, %{free_percent: 60, available_bytes: 7 * 1024 ** 3}}])
    assert {:error, :memory_admission_unverified} = Residency.prepare(c.config, c.attempt, c.opts)
  end

  test "foreign listener and model-binding mismatch block before any mutation", c do
    stub(fn -> [] end)
    FakeSystem.put(listener_pids: {:ok, [999]})
    assert {:error, :residency_unreadable} = Residency.inventory(c.opts)
    other = model_config!(%{tag: "9b"}) |> ready!()
    assert {:error, :model_binding_mismatch} = Residency.prepare(other, c.attempt, c.opts)
  end

  test "runtime quarantines a failed switch without sending a generation", c do
    runner()
    stub(fn -> [model(c.config)] end)
    assert :ok = Residency.record(c.config, c.attempt, c.opts)
    {:ok, _} = Gateway.complete(c.attempt, %{outcome: :accepted}, c.opts)
    target = model_config!(%{tag: "9b"}) |> ready!()

    Req.Test.stub(Ollama, fn conn ->
      case conn.request_path do
        "/api/version" ->
          Req.Test.json(conn, %{"version" => runtime_version()})

        "/api/tags" ->
          Req.Test.json(conn, %{"models" => [model(target), model(c.config)]})

        "/api/ps" ->
          Req.Test.json(conn, %{"models" => [model(c.config)]})

        "/api/generate" ->
          conn |> Plug.Conn.put_status(500) |> Req.Test.json(%{"error" => "synthetic failure"})

        path ->
          flunk("No new generation may start: #{path}")
      end
    end)

    assert {:uncertain, receipt} =
             DevilsDictionary.Curation.Runtime.smoke(
               target,
               Keyword.put(c.opts, :request_key, "blocked-switch")
             )

    assert receipt.state == :uncertain
    assert %{state: :quarantined, holder_attempt_id: id} = Gateway.service!(c.opts[:service_key])
    assert id == receipt.attempt_id
    assert FakeSystem.signals() == []
  end

  test "unload release without enough measured memory still blocks the target", c do
    runner()
    agent = start_supervised!({Agent, fn -> [model(c.config)] end})

    stub(fn -> Agent.get(agent, & &1) end, fn conn ->
      Agent.update(agent, fn _ -> [] end)

      FakeSystem.put(
        alive: MapSet.new([424_242]),
        processes: [],
        memory: [{:ok, %{free_percent: 80, available_bytes: 1024 ** 3}}]
      )

      Req.Test.json(conn, %{"done" => true})
    end)

    assert :ok = Residency.record(c.config, c.attempt, c.opts)
    target = model_config!(%{tag: "9b"}) |> ready!()
    a = switch_attempt(c, target)
    assert {:error, :memory_admission_unverified} = Residency.prepare(target, a, c.opts)
  end
end
