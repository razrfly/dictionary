defmodule DevilsDictionary.Curation.Runtime.EvidenceReview do
  @moduledoc """
  Memory-only explanation/source inspection while evidence remains valid.
  No hidden reasoning or raw model response is retained. The durable ledger
  keeps hashes; reviewers can retain their own judgments and source references.
  Source expiry/change or the bounded review window prevents further reads.
  """
  use GenServer
  alias DevilsDictionary.Curation.Runtime.EvidencePacket
  alias DevilsDictionary.Curation.Digest

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)
  def inspect_attempt(pid, attempt_id), do: GenServer.call(pid, {:inspect, attempt_id})
  def forget(pid, attempt_id), do: GenServer.call(pid, {:forget, attempt_id})

  @impl true
  def init(opts) do
    ttl = Keyword.get(opts, :ttl_ms, 15 * 60_000)

    if is_integer(ttl) and ttl in 1..1_800_000,
      do: {:ok, %{entries: %{}, ttl: ttl, now: Keyword.get(opts, :now, &DateTime.utc_now/0)}},
      else: {:stop, :invalid_review_window}
  end

  @impl true
  def handle_info({:evidence_review, id, data}, state) do
    expires = DateTime.add(state.now.(), state.ttl, :millisecond)
    Process.send_after(self(), {:expire, id}, state.ttl)
    {:noreply, put_in(state, [:entries, id], Map.put(data, :review_until, expires))}
  end

  def handle_info({:expire, id}, state),
    do: {:noreply, %{state | entries: Map.delete(state.entries, id)}}

  # Source payloads must not escape the review window through status/crash logs.
  @impl true
  def format_status(status) do
    Map.new(status, fn
      {key, _} when key in [:state, :message, :reason, :log] -> {key, :redacted}
      other -> other
    end)
  end

  @impl true
  def handle_call({:forget, id}, _from, state),
    do: {:reply, :ok, %{state | entries: Map.delete(state.entries, id)}}

  def handle_call({:inspect, id}, _from, state) do
    case state.entries[id] do
      nil ->
        {:reply, {:error, :review_unavailable}, state}

      entry ->
        now = state.now.()

        if DateTime.compare(now, entry.review_until) == :lt and
             EvidencePacket.verify(entry.frozen, entry.reader.(), now) == :ok do
          ids = Enum.map(entry.selected, & &1["candidate_id"])
          sources = Enum.filter(entry.frozen.packet["candidates"], &(&1["candidate_id"] in ids))

          receipt = %{
            attempt_id: id,
            packet_hash: entry.frozen.hash,
            inspected_at: now,
            review_until: entry.review_until,
            explanation_hashes: Enum.map(entry.selected, &Digest.sha256(&1["reason"])),
            source_refs: Enum.map(sources, &DevilsDictionary.Curation.Evidence.receipt/1)
          }

          {:reply, {:ok, %{selected: entry.selected, sources: sources, receipt: receipt}}, state}
        else
          {:reply, {:error, :review_expired_or_stale},
           %{state | entries: Map.delete(state.entries, id)}}
        end
    end
  rescue
    _ ->
      {:reply, {:error, :review_expired_or_stale},
       %{state | entries: Map.delete(state.entries, id)}}
  end
end
