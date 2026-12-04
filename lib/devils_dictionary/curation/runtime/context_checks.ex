defmodule DevilsDictionary.Curation.Runtime.ContextChecks do
  @moduledoc """
  Offline exact-token admission for an installed, pinned tokenizer and native
  chat template. Never starts a model or dispatches inference. The same cut is
  measured for all configurations, including the complete serialized request.
  """
  alias DevilsDictionary.Curation.Runtime.{EvidencePacket, Ollama}

  def prepare(inventory, configs, opts) when configs != [] do
    format = Keyword.fetch!(opts, :format)

    fit = fn messages ->
      case measure(configs, messages, format, opts) do
        {:ok, %{"all_fit" => fit}} -> fit
        {:error, reason} -> throw({:context_unavailable, reason})
      end
    end

    try do
      with {:ok, frozen} <-
             EvidencePacket.build(inventory, now: Keyword.fetch!(opts, :now), fits: [fit]),
           {:ok, receipt} <- measure(configs, EvidencePacket.messages(frozen), format, opts) do
        {:ok, Map.put(frozen, :context_receipt, receipt)}
      end
    catch
      {:context_unavailable, reason} -> {:error, {:context_unavailable, reason}}
    end
  end

  def measure(configs, messages, format, opts) do
    requests =
      Enum.map(configs, fn config ->
        rendered =
          Keyword.get(opts, :messages, fn _config, original -> original end).(config, messages)

        actual_format =
          cond do
            is_function(format, 2) -> format.(config, messages)
            is_function(format, 1) -> format.(messages)
            true -> format
          end

        body = Ollama.request_body(config, rendered, actual_format)

        %{
          body: body,
          serialized: Jason.encode!(body),
          pin: %{
            manifest_sha256: strip(config.manifest_digest),
            weights_sha256: strip(config.weights_digest),
            runtime_version: config.runtime_version,
            runtime_template_sha256: strip(config.template_digest)
          }
        }
      end)

    python = Keyword.fetch!(opts, :python)
    script = Path.expand("scripts/context_tokens.py")
    assets = Keyword.fetch!(opts, :assets)

    port =
      Port.open({:spawn_executable, python}, [
        :binary,
        :exit_status,
        :use_stdio,
        args: [script, "measure", "--assets", assets]
      ])

    try do
      Port.command(port, Jason.encode!(%{requests: requests}) <> "\n")
      collect(port, "", System.monotonic_time(:millisecond) + 30_000)
    after
      if Port.info(port), do: Port.close(port)
    end
  rescue
    _ -> {:error, :tokenizer_unavailable}
  end

  defp collect(port, acc, deadline) do
    remaining = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {^port, {:data, data}} when byte_size(acc) + byte_size(data) < 100_000 ->
        collect(port, acc <> data, deadline)

      {^port, {:exit_status, 0}} ->
        case Jason.decode(acc) do
          {:ok, %{"models" => [_ | _], "all_fit" => fit} = receipt} when is_boolean(fit) ->
            {:ok, receipt}

          _ ->
            {:error, :invalid_measurement}
        end

      {^port, {:exit_status, _}} ->
        {:error, :tokenizer_rejected}
    after
      remaining -> {:error, :tokenizer_timeout}
    end
  end

  defp strip("sha256:" <> hash), do: hash
  defp strip(hash), do: hash
end
