defmodule DevilsDictionary.Curation.Runtime.System do
  @moduledoc """
  What the runtime needs to know about the host, read from the host.

    * `volume/1`: whether a mount point is a mounted, **external** volume.
      The model cache must be on one, and an unmounted drive's empty
      mount-point directory on the internal disk is never used in its place.
    * `memory/0`: swap, a pressure percentage, physical bytes and a
      reclaimable-adjusted available-byte estimate. Never multiply the pressure
      percentage by physical memory to infer headroom.
      This is the pause signal of #195, not a benchmark of a model.
    * `read_file/1`, `dir?/1`: the manifest and root checks.
    * `process_alive?/1`, `process_command/1`: whether a process id still
      exists, and what it runs, for recovery.
    * `processes/0`, `signal/2`: the process table, and a signal to one
      process, so a stop can find and end the service's runners (#221 S1).

  The suite substitutes `Runtime.FakeSystem`. Nothing here creates, downloads
  or starts anything.
  """

  @doc """
  `{:ok, %{mounted, external, internal, device}}` or `{:error, reason}`.
  `external` and `internal` are each true only when diskutil says so;
  without its `Internal` key, both are false.
  """
  def volume(mount_point) do
    with {out, 0} <-
           System.cmd("diskutil", ["info", "-plist", mount_point], stderr_to_stdout: true),
         {:ok, mounted_at} <- plist_string(out, "MountPoint") do
      internal = plist_bool(out, "Internal")

      {:ok,
       %{
         mounted: mounted_at == mount_point,
         external: internal == false,
         internal: internal == true,
         device: plist_string(out, "DeviceNode") |> elem(1)
       }}
    else
      _ -> {:ok, %{mounted: false, external: false, internal: false, device: nil}}
    end
  rescue
    _ -> {:error, :volume_unreadable}
  end

  @doc "`{:ok, %{swap_used_bytes, swap_total_bytes, free_percent}}` or `{:error, :unavailable}`."
  def memory do
    with {swap, 0} <- System.cmd("sysctl", ["-n", "vm.swapusage"]),
         {pressure, 0} <- System.cmd("memory_pressure", ["-Q"]),
         {vm, 0} <- System.cmd("vm_stat", []),
         {physical, 0} <- System.cmd("sysctl", ["-n", "hw.memsize"]),
         {:ok, bytes} <- memory_bytes(vm, physical),
         [_, total, used] <- Regex.run(~r/total = ([\d.]+)M\s+used = ([\d.]+)M/, swap),
         [_, free] <- Regex.run(~r/free percentage: (\d+)%/, pressure) do
      {:ok,
       %{
         swap_total_bytes: megabytes(total),
         swap_used_bytes: megabytes(used),
         free_percent: String.to_integer(free),
         total_bytes: bytes.total_bytes,
         available_bytes: bytes.available_bytes
       }}
    else
      _ -> {:error, :unavailable}
    end
  rescue
    _ -> {:error, :unavailable}
  end

  @doc "Ollama v0.34.4 Darwin reclaimable-adjusted estimate; not pressure percentage or a no-swap guarantee."
  def memory_bytes(vm, physical) do
    with {total, ""} <- Integer.parse(String.trim(physical)),
         [_, page] <- Regex.run(~r/page size of (\d+) bytes/, vm) do
      counts =
        for [_, key, value] <- Regex.scan(~r/^([^:\n]+):\s+(\d+)\./m, vm),
            into: %{},
            do: {key, String.to_integer(value)}

      used =
        (Map.fetch!(counts, "Pages active") + Map.fetch!(counts, "Pages inactive") +
           Map.fetch!(counts, "Pages speculative") + Map.fetch!(counts, "Pages wired down") +
           Map.fetch!(counts, "Pages occupied by compressor") -
           Map.fetch!(counts, "Pages purgeable") - Map.fetch!(counts, "File-backed pages")) *
          String.to_integer(page)

      if total > 0 and used >= 0,
        do: {:ok, %{total_bytes: total, available_bytes: max(total - used, 0)}},
        else: {:error, :unavailable}
    else
      _ -> {:error, :unavailable}
    end
  rescue
    _ -> {:error, :unavailable}
  end

  @doc "Atomically replace a small operational receipt; never a model or application configuration."
  def write_runtime_state(path, body) do
    tmp = path <> ".new-" <> Integer.to_string(System.unique_integer([:positive]))

    with {:ok, f} <- File.open(tmp, [:write, :binary, :exclusive]) do
      result =
        try do
          with :ok <- IO.binwrite(f, body), do: :file.sync(f)
        after
          File.close(f)
        end

      with :ok <- result, do: File.rename(tmp, path)
    end
  end

  def local_endpoint?(url), do: URI.parse(url).host in ["127.0.0.1", "localhost", "::1"]

  def process_started(pid) do
    case System.cmd("ps", ["-p", Integer.to_string(pid), "-o", "lstart="]) do
      {out, 0} -> if String.trim(out) != "", do: {:ok, String.trim(out)}, else: {:error, :unknown}
      _ -> {:error, :unknown}
    end
  end

  def listener_pids(port) do
    case System.cmd("lsof", ["-t", "-nP", "-iTCP:#{port}", "-sTCP:LISTEN"],
           stderr_to_stdout: true
         ) do
      {out, 0} -> {:ok, out |> String.split() |> Enum.map(&String.to_integer/1) |> Enum.uniq()}
      {"", 1} -> {:ok, []}
      _ -> {:error, :unavailable}
    end
  rescue
    _ -> {:error, :unavailable}
  end

  @doc "Reads a file."
  def read_file(path), do: File.read(path)

  @doc "Whether a directory exists."
  def dir?(path), do: File.dir?(path)

  @doc "Whether an OS process id is still running."
  def process_alive?(pid) when is_integer(pid) do
    match?({_, 0}, System.cmd("kill", ["-0", Integer.to_string(pid)], stderr_to_stdout: true))
  end

  @doc """
  The executable an OS process id runs, as `ps` reports it (a full path on
  macOS): `{:ok, path}` or `:error`. After a reboot a recorded pid can belong
  to another program, so being alive does not make it the service.
  """
  def process_command(pid) when is_integer(pid) do
    case System.cmd("ps", ["-p", Integer.to_string(pid), "-o", "comm="], stderr_to_stdout: true) do
      {out, 0} -> {:ok, String.trim(out)}
      _ -> :error
    end
  end

  @doc """
  Every process on the host as `%{pid, ppid, command}`, with `command` as
  `process_command/1` reports it: `{:ok, processes}` or `{:error,
  :unavailable}`. A command may contain spaces (the volume is `LLM Models`),
  so it is the rest of the line after the two ids.
  """
  def processes do
    case System.cmd("ps", ["-Ao", "pid=,ppid=,comm="], stderr_to_stdout: true) do
      {out, 0} ->
        {:ok,
         for line <- String.split(out, "\n", trim: true),
             [pid, ppid, command] <- [String.split(String.trim(line), ~r/\s+/, parts: 3)] do
           %{pid: String.to_integer(pid), ppid: String.to_integer(ppid), command: command}
         end}

      _ ->
        {:error, :unavailable}
    end
  rescue
    _ -> {:error, :unavailable}
  end

  @doc "Sends `:term` or `:kill` to an OS process id: `:ok`, or `:error` if it was not delivered."
  def signal(pid, signal) when is_integer(pid) and signal in [:term, :kill] do
    flag = if signal == :term, do: "-TERM", else: "-KILL"

    case System.cmd("kill", [flag, Integer.to_string(pid)], stderr_to_stdout: true) do
      {_, 0} -> :ok
      _ -> :error
    end
  end

  defp megabytes(value) do
    {mb, _} = Float.parse(value)
    round(mb * 1024 * 1024)
  end

  defp plist_string(plist, key) do
    case Regex.run(~r{<key>#{key}</key>\s*<string>([^<]*)</string>}, plist) do
      [_, value] -> {:ok, value}
      _ -> {:error, :missing}
    end
  end

  defp plist_bool(plist, key) do
    case Regex.run(~r{<key>#{key}</key>\s*<(true|false)/>}, plist) do
      [_, "true"] -> true
      [_, "false"] -> false
      _ -> nil
    end
  end
end
