if Mix.env() == :prod, do: raise("Private fixtures require dev or test")
for file <- ~w(offline fresh panel queue), do: Code.require_file("#{file}.ex", __DIR__)

alias DevilsDictionary.PrivatePanel, as: Panel

{packet, args} =
  case System.argv() do
    ["--fresh" | rest] -> {Panel.Fresh.start!(), rest}
    ["--offline" | rest] -> {Panel.Offline.start!(), rest}
    args -> {Panel.packet(), args}
  end

ratings =
  case args do
    [] ->
      %{}

    [path] ->
      for {name, metrics} <- Jason.decode!(File.read!(path)), into: %{} do
        true = name in ["Panel" | Panel.seats()]

        scores =
          for {key, score} <- metrics, into: %{} do
            true = key in ~w(usefulness factual_support persona_fidelity human_acceptance)
            {String.to_existing_atom(key), score}
          end

        {name, scores}
      end
  end

{:ok, pid} = Panel.Queue.start_link(packet: packet)
Panel.Queue.visit(pid)

run =
  Enum.find_value(1..600, fn _ ->
    case Panel.Queue.snapshot(pid) do
      %{status: :pending} ->
        Process.sleep(10)
        nil

      %{history: [%{ballots: _} = receipt | _]} ->
        receipt

      _ ->
        raise "Assessment failed"
    end
  end) || raise "Assessment timed out"

IO.puts(
  Jason.encode!(%{manifest: Panel.manifest(), report: Panel.Benchmark.report(run, ratings)},
    pretty: true
  )
)
