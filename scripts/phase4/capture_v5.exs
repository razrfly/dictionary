defmodule DictionaryPhase4CaptureV5 do
  @moduledoc "Private opt-in development capture. Decoded response, not byte-exact HTTP. Never starts inference."
  use GenServer
  @version "development-capture-v5"
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)
  def sample_now(pid), do: GenServer.call(pid, :sample, 10_000)
  def finish(pid, result), do: GenServer.call(pid, {:finish, result}, 10_000)

  def measure(root, fun, opts) do
    {:ok, pid} = GenServer.start(__MODULE__, Keyword.merge(opts, root: root, owner: self()))

    try do
      result = fun.(pid)
      summary = finish(pid, result)
      {result, summary}
    rescue
      e ->
        if Process.alive?(pid), do: finish(pid, %{execution_error: inspect(e.__struct__)})
        reraise e, __STACKTRACE__
    after
      if Process.alive?(pid), do: GenServer.stop(pid)
    end
  end

  @impl true
  def init(opts) do
    root = Keyword.fetch!(opts, :root)
    File.mkdir!(root)
    File.chmod!(root, 0o700)
    basis = Keyword.fetch!(opts, :basis)

    true =
      basis in [
        :synthetic_decoder,
        :capability_development_v2,
        :granite_development_v1,
        :granite_development_v2
      ]

    owner = Keyword.get(opts, :owner)
    owner_monitor = if is_pid(owner), do: Process.monitor(owner), else: nil

    s = %{
      owner_monitor: owner_monitor,
      root: root,
      sample: Keyword.fetch!(opts, :sample),
      interval: Keyword.get(opts, :interval, 250),
      seq: 0,
      samples: 0,
      errors: [],
      peak: nil,
      events: 0,
      finished: false,
      basis: basis
    }

    s =
      record(s, :started, %{
        version: @version,
        basis: basis,
        interval_ms: s.interval,
        decoded_not_wire: true,
        process_rss_is_not_physical_footprint: true
      })

    s = take_sample(s)
    schedule(s.interval)
    {:ok, s}
  end

  @impl true
  def handle_info(:tick, %{finished: false} = s) do
    s = take_sample(s)
    schedule(s.interval)
    {:noreply, s}
  end

  def handle_info(:tick, s), do: {:noreply, s}

  # WordNet-only packets also emit a retention-checked diagnostic. It is
  # supplemental evidence, not a second model response or generation charge.
  def handle_info({:evidence_diagnostic, id, data}, %{finished: false} = s) do
    {:noreply, record(s, :evidence_diagnostic, %{attempt_id: id, data: data})}
  end

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{owner_monitor: ref} = s),
    do: {:stop, :normal, s}

  def handle_info({kind, id, data}, %{finished: false} = s)
      when kind in [:decoder_exchange, :source_exchange, :development_final] do
    # Runtime-provided captures are already retention-checked and thinking-redacted.
    response = get_in(data, [:captured, :response])

    if is_map(response) and get_in(response, ["message", "thinking"]) not in [nil, ""],
      do: raise("unredacted thinking refused")

    s = record(s, kind, %{attempt_id: id, data: data})
    {:noreply, %{s | events: s.events + 1}}
  end

  @impl true
  def handle_call(:sample, _from, s) do
    s = take_sample(s)
    {:reply, snapshot(s), s}
  end

  def handle_call({:finish, result}, _from, %{finished: false} = s) do
    s = take_sample(s)
    s = record(s, :result, %{result: result, sampling: snapshot(s)})
    {:reply, snapshot(s), %{s | finished: true}}
  end

  defp snapshot(s),
    do: %{
      version: @version,
      peak_process_tree_rss_bytes: s.peak,
      sample_count: s.samples,
      sample_errors: Enum.reverse(s.errors),
      captured_events: s.events,
      interval_ms: s.interval,
      claim:
        "Maximum observed process-tree RSS, not continuous peak, unique unified memory or physical footprint"
    }

  defp take_sample(s) do
    sample =
      try do
        s.sample.()
      rescue
        e -> {:error, {:sample_exception, inspect(e.__struct__)}}
      catch
        k, v -> {:error, {k, inspect(v)}}
      end

    case sample do
      {:ok, n} when is_integer(n) and n > 0 ->
        s = record(s, :rss_sample, %{resident_bytes: n})
        %{s | samples: s.samples + 1, peak: max(s.peak || 0, n)}

      other ->
        error = inspect(other)
        s = record(s, :rss_unavailable, %{error: error})
        %{s | errors: [error | s.errors]}
    end
  end

  defp schedule(:infinity), do: :ok
  defp schedule(ms), do: Process.send_after(self(), :tick, ms)

  defp record(s, kind, data) do
    seq = s.seq + 1

    envelope = %{
      sequence: seq,
      kind: kind,
      at: DateTime.utc_now(),
      monotonic_ms: System.monotonic_time(:millisecond),
      data: data
    }

    stem = String.pad_leading(to_string(seq), 6, "0") <> "-" <> to_string(kind)
    # Durable original term precedes potentially failing JSON conversion.
    sync_new(Path.join(s.root, stem <> ".etf"), :erlang.term_to_binary(envelope))
    sync_new(Path.join(s.root, stem <> ".json"), Jason.encode!(normalize(envelope), pretty: true))
    %{s | seq: seq}
  end

  defp sync_new(path, bytes) do
    {:ok, f} = File.open(path, [:write, :binary, :exclusive])

    try do
      :ok = IO.binwrite(f, bytes)
      :ok = :file.sync(f)
    after
      File.close(f)
    end

    File.chmod!(path, 0o600)
  end

  def normalize(%DateTime{} = v), do: DateTime.to_iso8601(v)
  def normalize(%NaiveDateTime{} = v), do: NaiveDateTime.to_iso8601(v)

  # Structs do not implement Enumerable. Keep their type explicit in JSON;
  # the preceding durable ETF record retains the original typed value.
  def normalize(v) when is_struct(v),
    do: %{
      "struct_type" => Atom.to_string(v.__struct__),
      "fields" => normalize(Map.from_struct(v))
    }

  def normalize(v) when is_tuple(v),
    do: %{"tuple" => v |> Tuple.to_list() |> Enum.map(&normalize/1)}

  def normalize(v) when is_list(v), do: Enum.map(v, &normalize/1)
  def normalize(v) when is_map(v), do: Map.new(v, fn {k, x} -> {k, normalize(x)} end)
  def normalize(v), do: v

  def tree_sample(run_dir, ps_fun \\ fn -> System.cmd("/bin/ps", ["-Ao", "pid=,ppid=,rss="]) end) do
    with {:ok, body} <- File.read(Path.join(run_dir, "ollama.pid")),
         {root, ""} <- Integer.parse(String.trim(body)),
         {text, 0} <- ps_fun.(),
         {:ok, bytes} <- tree_bytes(text, root) do
      {:ok, bytes}
    else
      value -> {:error, {:tree_sample_unavailable, inspect(value)}}
    end
  end

  def tree_bytes(text, root) do
    rows =
      Enum.map(String.split(text, "\n", trim: true), fn line ->
        case String.split(line) do
          [a, b, c] ->
            with {pid, ""} <- Integer.parse(a),
                 {ppid, ""} <- Integer.parse(b),
                 {rss, ""} <- Integer.parse(c),
                 true <- rss >= 0,
                 do: %{pid: pid, ppid: ppid, rss: rss},
                 else: (_ -> :invalid)

          _ ->
            :invalid
        end
      end)

    cond do
      :invalid in rows ->
        {:error, :invalid_ps_rows}

      not Enum.any?(rows, &(&1.pid == root)) ->
        {:error, :root_missing}

      true ->
        ids = descendant_ids(rows, MapSet.new([root]))

        bytes =
          rows
          |> Enum.filter(&MapSet.member?(ids, &1.pid))
          |> Enum.map(&(&1.rss * 1024))
          |> Enum.sum()

        if bytes > 0, do: {:ok, bytes}, else: {:error, :zero_rss}
    end
  end

  defp descendant_ids(rows, ids) do
    next =
      Enum.reduce(rows, ids, fn r, acc ->
        if MapSet.member?(ids, r.ppid), do: MapSet.put(acc, r.pid), else: acc
      end)

    if next == ids, do: ids, else: descendant_ids(rows, next)
  end
end
