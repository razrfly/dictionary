defmodule DevilsDictionary.PrivatePanel.Queue do
  @moduledoc "One in-memory fixture slot. Reserve five simulated call units before spawning."
  use GenServer
  alias DevilsDictionary.PrivatePanel, as: Panel

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)
  def visit(pid, mode \\ :check), do: GenServer.call(pid, mode)
  # A single outstanding fixture provider may return after the initial freeze.
  def late_source(pid), do: GenServer.call(pid, :late_source)
  def snapshot(pid), do: GenServer.call(pid, :snapshot)
  @impl true
  def init(opts) do
    {:ok,
     %{
       packet: Keyword.get(opts, :packet, Panel.packet()),
       status: :ready,
       barrier: Keyword.get(opts, :barrier, 30_000),
       late: Keyword.get(opts, :source, :waiting),
       cooldown: Keyword.get(opts, :cooldown, 60_000),
       job: nil,
       edition: nil,
       assessed: nil,
       history: [],
       attempts: [],
       spent: 0,
       cap: Keyword.get(opts, :cap, 30),
       day: Date.utc_today(),
       retry_at: 0,
       adapter: Keyword.get(opts, :adapter, &Panel.ballot/2),
       timeout: Keyword.get(opts, :timeout, 5000),
       backoff: Keyword.get(opts, :backoff, 60)
     }}
  end

  @impl true
  def handle_call(:snapshot, _, s), do: {:reply, s, s}

  def handle_call(:late_source, _, %{packet: %{mode: :offline}} = s), do: {:reply, :frozen, s}

  def handle_call(:late_source, _, %{late: phase} = s)
      when phase in [:collecting, :outstanding] do
    {:reply, :included, check(%{s | packet: Panel.packet(:late), late: :done}, :check)}
  end

  def handle_call(:late_source, _, %{late: :waiting} = s) do
    Process.send_after(self(), :follow_up, s.cooldown)
    {:reply, :scheduled, %{s | late: :scheduled}}
  end

  def handle_call(:late_source, _, s), do: {:reply, :coalesced, s}

  def handle_call(mode, _from, s) do
    next = check(s, mode)
    {:reply, next, next}
  end

  defp check(s, mode) do
    s = if s.day == Date.utc_today(), do: s, else: %{s | spent: 0, day: Date.utc_today()}

    cond do
      s.late == :outstanding ->
        Process.send_after(self(), :freeze, s.barrier)
        %{s | status: :collecting, late: :collecting}

      s.late == :collecting or s.job != nil ->
        s

      System.system_time(:second) < s.retry_at ->
        s

      mode == :check and s.assessed == Panel.fingerprint(s.packet) and s.status != :failed ->
        s

      s.spent + 5 > s.cap ->
        %{s | status: :deferred}

      true ->
        launch(s)
    end
  end

  defp launch(s) do
    parent = self()

    {pid, ref} =
      spawn_monitor(fn ->
        {us, result} =
          :timer.tc(fn ->
            ballots =
              Enum.map(Panel.seats(), fn name ->
                send(parent, {:started, self(), name})
                ballot = s.adapter.(name, s.packet)
                send(parent, {:returned, self(), name})
                ballot
              end)

            if Panel.Offline.current?(s.packet),
              do: Panel.decide(s.packet, ballots),
              else: :invalid
          end)

        send(parent, {:done, self(), result, us})
      end)

    timer = Process.send_after(self(), {:timeout, pid}, s.timeout)
    %{s | job: {pid, ref, timer}, attempts: [], spent: s.spent + 5, status: :pending}
  end

  @impl true
  def handle_info({:started, pid, name}, %{job: {pid, _, _}} = s) do
    {:noreply, %{s | attempts: s.attempts ++ [{name, :interrupted}]}}
  end

  def handle_info({:returned, pid, name}, %{job: {pid, _, _}} = s) do
    {:noreply, %{s | attempts: List.keyreplace(s.attempts, name, 0, {name, :returned})}}
  end

  def handle_info(:freeze, %{late: :collecting} = s) do
    {:noreply, check(%{s | late: :waiting}, :check)}
  end

  def handle_info(:follow_up, %{job: nil} = s) do
    {:noreply, check(%{s | packet: Panel.packet(:late), late: :done}, :check)}
  end

  def handle_info(:follow_up, s), do: {:noreply, %{s | late: :due}}

  def handle_info({:done, pid, %{selected: items} = result, us}, %{job: {pid, ref, timer}} = s) do
    if s.late == :due, do: send(self(), :follow_up)
    Process.cancel_timer(timer)
    Process.demonitor(ref, [:flush])

    status =
      cond do
        items == [] ->
          :no_consensus

        s.edition && Enum.map(s.edition.selected, & &1.id) == Enum.map(items, & &1.id) ->
          :unchanged

        true ->
          :complete
      end

    receipt =
      Map.merge(result, %{
        packet: s.packet,
        elapsed_us: us,
        at: DateTime.utc_now(),
        outcome: status
      })

    edition = if status == :complete, do: receipt, else: s.edition

    {:noreply,
     %{
       s
       | assessed: Panel.fingerprint(s.packet),
         status: status,
         job: nil,
         edition: edition,
         history: [receipt | s.history]
     }}
  end

  def handle_info({:timeout, pid}, %{job: {pid, _, _}} = s) do
    Process.exit(pid, :kill)
    {:noreply, s}
  end

  def handle_info({:DOWN, ref, :process, _, _}, %{job: {_, ref, timer}} = s) do
    if s.late == :due, do: send(self(), :follow_up)
    Process.cancel_timer(timer)
    failure = %{packet: s.packet, attempts: s.attempts, at: DateTime.utc_now(), outcome: :failed}

    {:noreply,
     %{
       s
       | job: nil,
         status: :failed,
         history: [failure | s.history],
         retry_at: System.system_time(:second) + s.backoff
     }}
  end

  def handle_info(_, s), do: {:noreply, s}
end
