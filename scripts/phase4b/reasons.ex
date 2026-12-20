defmodule DevilsDictionary.PrivatePilot.Reasons do
  @moduledoc "Private, write-once, expiring Studio explanation cache. No source or reason files."
  alias DevilsDictionary.Curation.Digest
  @socket "/Volumes/LLM Models/dictionary/private/336-v4/reasons.sock"
  def cache_key("pilot-v8", word)
      when word in ~w(corruption hypocrisy scandal propaganda vanity greed envy cowardice fame celebrity privilege truth justice freedom ambition influence fashion morality wisdom),
      do: {:v8, word}

  def cache_key(version, _word), do: version

  def socket({:v8, word})
      when word in ~w(corruption hypocrisy scandal propaganda vanity greed envy cowardice fame celebrity privilege truth justice freedom ambition influence fashion morality wisdom),
      do: "/Volumes/LLM Models/dictionary/private/336-v8-#{word}/reasons.sock"

  def socket("pilot-v4"), do: @socket
  def socket("pilot-v8"), do: "/Volumes/LLM Models/dictionary/private/336-v8/reasons.sock"
  def socket("pilot-v7"), do: "/Volumes/LLM Models/dictionary/private/336-v7/reasons.sock"
  def socket("pilot-v6"), do: "/Volumes/LLM Models/dictionary/private/336-v6/reasons.sock"
  def socket("pilot-v5"), do: "/Volumes/LLM Models/dictionary/private/336-v5/reasons.sock"
  @opts [:binary, active: false, packet: 4, packet_size: 65536]
  def listen(path) do
    File.mkdir_p!(Path.dirname(path))
    File.chmod!(Path.dirname(path), 0o700)
    {:ok, s} = :gen_tcp.listen(0, [ifaddr: {:local, path}] ++ @opts)
    File.chmod!(path, 0o600)
    s
  end

  def serve(socket, deadline, cache) do
    remaining = deadline - System.system_time(:second)

    if remaining > 0 do
      case :gen_tcp.accept(socket, min(remaining * 1000, 60000)) do
        {:ok, client} ->
          next =
            try do
              with {:ok, data} <- :gen_tcp.recv(client, 0, 2000),
                   {:ok, msg} <- Jason.decode(data),
                   true <- System.system_time(:second) < deadline do
                {answer, updated} = process(msg, cache)
                :gen_tcp.send(client, Jason.encode!(answer))
                updated
              else
                _ -> cache
              end
            after
              :gen_tcp.close(client)
            end

          serve(socket, deadline, next)

        {:error, :timeout} ->
          serve(socket, deadline, cache)

        _ ->
          :ok
      end
    else
      :gen_tcp.close(socket)
    end
  end

  defp process(["ready"], cache), do: {map_size(cache) == 0, cache}

  defp process(["put", packet, seat, rows], cache) when is_map(rows) do
    key = {packet, seat}
    if Map.has_key?(cache, key), do: {false, cache}, else: {true, Map.put(cache, key, rows)}
  end

  defp process(["get", packet, seat], cache), do: {Map.get(cache, {packet, seat}), cache}
  defp process(_, cache), do: {false, cache}

  defp request(path, msg) do
    {:ok, s} = :gen_tcp.connect({:local, path}, 0, @opts, 2000)

    try do
      :ok = :gen_tcp.send(s, Jason.encode!(msg))
      {:ok, data} = :gen_tcp.recv(s, 0, 3000)
      Jason.decode!(data)
    after
      :gen_tcp.close(s)
    end
  end

  def ready?(path \\ @socket), do: request(path, ["ready"])

  def put!(packet, seat, votes, path \\ @socket) do
    rows = for v <- votes, v.decision == :yes, into: %{}, do: {v.id, v.reason}
    true = request(path, ["put", packet, seat, rows])
  end

  def read!(packet, seat, votes, path \\ @socket) do
    rows = request(path, ["get", packet, seat])
    true = is_map(rows)

    for v <- votes, v["decision"] == "yes" do
      true = Digest.sha256(Map.fetch!(rows, v["id"])) == v["reason_hash"]
    end

    rows
  end

  def run!(expiry, version) do
    path = socket(version)
    true = expiry > System.system_time(:second)
    socket = listen(path)

    try do
      serve(socket, expiry, %{})
    after
      File.rm(path)
    end
  end
end
