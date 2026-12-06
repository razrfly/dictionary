defmodule DevilsDictionary.Curation.Runtime.Residency do
  @moduledoc """
  Verified single-model residency inside Lifecycle's shared operation slot.
  Unknown residency is never adopted or unloaded. Ownership binds the authority,
  server pid, manifest and runner pid/command observations from our completed
  call. A restart, unreadable observation, foreign model or orphan blocks loads.
  Files are operational receipts, not mutations of immutable model bindings.

  Memory plans are operator-reviewed, hash/config/context-bound estimates or
  measurements; no generic bytes-per-parameter guess authorizes a load. Absence
  of a plan or measured byte availability fails closed. Plans do not qualify
  quality and never relax existing free-percent/swap safeguards.
  """
  alias DevilsDictionary.Curation.Runtime.{
    Authority,
    Endpoint,
    Gateway,
    Ollama,
    Readiness,
    ServiceProcess
  }

  alias DevilsDictionary.Curation.Digest

  def plan_path(config, opts \\ []),
    do:
      Path.join([Endpoint.get(:models_root, opts), "memory-plans", config.config_hash <> ".json"])

  def owner_path(opts), do: Path.join(Endpoint.get(:run_dir, opts), "residency-v1.json")

  def prepare(config, attempt, opts) do
    with true <- config.id == attempt.model_config_id,
         :ok <- holder(attempt, opts),
         {:ok, snapshot} <- inventory(opts),
         {:ok, mode} <- transition(config, snapshot, opts),
         :ok <- memory_admit(config, mode, opts) do
      {:ok, mode}
    else
      false -> {:error, :model_binding_mismatch}
      error -> error
    end
  end

  # Used only by the benchmark cold boundary, while Lifecycle owns the same lock.
  def release_owned(config, opts) do
    with %{state: :available, holder_attempt_id: nil} <- Gateway.service!(opts[:service_key]),
         {:ok, s} <- inventory(opts) do
      case s.models do
        [] ->
          empty?(s)

        [m] ->
          with true <- matches?(m, config),
               :ok <- owned?(s, m, opts),
               do: unload(s, m, opts),
               else: (_ -> {:error, :foreign_residency})

        _ ->
          {:error, :multiple_resident_models}
      end
    else
      %{state: _} -> {:error, :slot_busy}
      error -> error
    end
  end

  def record(config, attempt, opts) do
    with true <- config.id == attempt.model_config_id,
         :ok <- holder(attempt, opts),
         {:ok, s} <- inventory(opts) do
      case s.models do
        [] ->
          with :ok <- empty?(s), do: write_owner(%{"owned" => nil}, opts)

        [m] ->
          with true <- matches?(m, config),
               true <- length(s.runners) == 1,
               true <-
                 is_integer(m["context_length"]) and
                   m["context_length"] == config.generation["num_ctx"],
               {:ok, authority} <- Authority.check(opts) do
            write_owner(
              %{
                "authority" => authority,
                "server_pid" => s.pid,
                "server_started" => s.started,
                "model" => config.model_name,
                "manifest_digest" => config.manifest_digest,
                "context_tokens" => m["context_length"],
                "runners" => s.runners
              },
              opts
            )
          else
            _ -> {:error, :residency_unverified}
          end

        _ ->
          {:error, :multiple_resident_models}
      end
    end
  end

  def inventory(opts) do
    system = Endpoint.system(opts)

    with {:ok, _} <- Authority.check(opts),
         {:ok, body} <- system.read_file(Path.join(Endpoint.get(:run_dir, opts), "ollama.pid")),
         {pid, ""} <- Integer.parse(String.trim(body)),
         {:ok, command} <- system.process_command(pid),
         true <- command == Endpoint.get(:binary, opts),
         true <-
           system.local_endpoint?(Endpoint.get(:base_url, opts)),
         {:ok, [^pid]} <- system.listener_pids(Endpoint.port(opts)),
         {:ok, started} <- system.process_started(pid),
         {:ok, table} <- system.processes(),
         {:ok, models} <- Ollama.loaded(opts),
         true <- Enum.all?(models, &is_map/1) do
      path = Path.dirname(Endpoint.get(:binary, opts))

      runner? = fn row ->
        Path.dirname(row.command) == path and
          Path.basename(row.command) in Endpoint.get(:runner_names, opts)
      end

      runners =
        table
        |> ServiceProcess.descendants(pid)
        |> Enum.filter(runner?)
        |> Enum.map(&Map.take(&1, [:pid, :command]))

      orphans = Enum.filter(table, &(&1.ppid == 1 and runner?.(&1)))

      if orphans == [],
        do: {:ok, %{pid: pid, started: started, models: models, runners: runners}},
        else: {:error, :unowned_runner}
    else
      _ -> {:error, :residency_unreadable}
    end
  end

  defp holder(attempt, opts) do
    case Gateway.service!(opts[:service_key]) do
      %{state: :occupied, holder_attempt_id: id, fence: fence}
      when id == attempt.id and fence == attempt.fence ->
        :ok

      _ ->
        {:error, :slot_not_held}
    end
  end

  defp transition(_config, %{models: []} = s, _opts), do: with(:ok <- empty?(s), do: {:ok, :load})

  defp transition(config, %{models: [m]} = s, opts) do
    with :ok <- owned?(s, m, opts) do
      if matches?(m, config) and is_integer(m["context_length"]) and
           m["context_length"] == config.generation["num_ctx"] do
        # A near-expiry/unknown warm model might expire before dispatch. Reserve
        # the full load envelope unless its lease covers this entire operation.
        {:ok, if(lease_covers_call?(m, opts), do: :reuse, else: :load)}
      else
        with :ok <- unload(s, m, opts), do: {:ok, :load}
      end
    end
  end

  defp transition(_config, _s, _opts), do: {:error, :multiple_resident_models}

  defp lease_covers_call?(m, opts) do
    with value when is_binary(value) <- m["expires_at"],
         {:ok, expires, _} <- DateTime.from_iso8601(value) do
      DateTime.diff(expires, DateTime.utc_now(), :millisecond) >
        Endpoint.get(:deadline_ms, opts) + Endpoint.get(:reservation_margin_ms, opts)
    else
      _ -> false
    end
  end

  defp empty?(%{models: [], runners: []}), do: :ok
  defp empty?(_), do: {:error, :runner_release_unverified}

  defp matches?(m, c),
    do:
      m["name"] == c.model_name and
        String.replace_prefix(m["digest"] || "", "sha256:", "") == c.manifest_digest

  defp owned?(s, m, opts) do
    with {:ok, body} <- Endpoint.system(opts).read_file(owner_path(opts)),
         {:ok, owner} <- Jason.decode(body),
         {:ok, authority} <- Authority.check(opts),
         true <-
           owner["version"] == "residency-v1" and owner["authority"] == authority and
             owner["server_pid"] == s.pid and
             owner["server_started"] == s.started,
         true <-
           owner["context_tokens"] == m["context_length"] and
             owner["model"] == m["name"] and
             owner["manifest_digest"] == String.replace_prefix(m["digest"] || "", "sha256:", ""),
         true <- owner["runners"] == Jason.decode!(Jason.encode!(s.runners)),
         true <- length(s.runners) == 1 do
      :ok
    else
      _ -> {:error, :foreign_residency}
    end
  end

  defp unload(_s, m, opts) do
    case Ollama.unload(m["name"], opts) do
      {:ok, _} -> wait_release(opts, Keyword.get(opts, :unload_polls, 40))
      _ -> {:uncertain, :unload_unconfirmed}
    end
  end

  defp wait_release(_opts, 0), do: {:uncertain, :unload_unconfirmed}

  defp wait_release(opts, n) do
    case inventory(opts) do
      {:ok, %{models: [], runners: []}} ->
        write_owner(%{"owned" => nil}, opts)

      {:ok, _} ->
        Process.sleep(250)
        wait_release(opts, n - 1)

      _ ->
        {:uncertain, :unload_unconfirmed}
    end
  end

  defp write_owner(body, opts) do
    Endpoint.system(opts).write_runtime_state(
      owner_path(opts),
      Jason.encode!(Map.put(body, "version", "residency-v1"))
    )
  end

  def memory_admit(config, mode, opts) when mode in [:load, :reuse] do
    with {:ok, body} <- Endpoint.system(opts).read_file(plan_path(config, opts)),
         {:ok, p} <- Jason.decode(body),
         true <-
           p["version"] == "model-memory-plan-v1" and p["config_hash"] == config.config_hash and
             p["context_tokens"] == config.generation["num_ctx"],
         true <-
           p["basis_kind"] in ["estimate", "measurement"] and is_binary(p["basis_sha256"]) and
             Regex.match?(~r/^[a-f0-9]{64}$/, p["basis_sha256"]),
         {:ok, manifest} <-
           Endpoint.system(opts).read_file(Readiness.manifest_path(config.model_name, opts)),
         true <- Digest.sha256(manifest) == config.manifest_digest,
         %{"layers" => layers} <- Jason.decode!(manifest),
         artifact when artifact > 0 <-
           Enum.reduce(layers, 0, fn l, a ->
             a +
               if(
                 l["mediaType"] in [
                   "application/vnd.ollama.image.model",
                   "application/vnd.ollama.image.projector"
                 ],
                 do: l["size"],
                 else: 0
               )
           end),
         load when is_integer(load) and load >= artifact <- p["load_peak_bytes"],
         reuse when is_integer(reuse) and reuse > 0 and reuse <= load <-
           p["reuse_increment_bytes"],
         {:ok, %{available_bytes: available, total_bytes: total, free_percent: free}} <-
           Endpoint.system(opts).memory(),
         true <-
           is_integer(available) and is_integer(total) and total > 0 and available >= 0 and
             available <= total,
         needed = if(mode == :load, do: load, else: reuse),
         reserve = ceil(total * Endpoint.get(:pause_min_free_percent, opts) / 100),
         true <-
           is_integer(free) and free in 0..100 and
             free >= Endpoint.get(:pause_min_free_percent, opts) and available >= needed + reserve do
      :ok
    else
      _ -> {:error, :memory_admission_unverified}
    end
  rescue
    _ -> {:error, :memory_admission_unverified}
  end
end
