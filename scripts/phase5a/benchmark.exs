if Mix.env() == :prod, do: raise("Private fixtures require dev or test")
for file <- ~w(panel queue), do: Code.require_file("#{file}.ex", __DIR__)

alias DevilsDictionary.PrivatePanel, as: Panel

ratings =
  case System.argv() do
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

{:ok, pid} = Panel.Queue.start_link([])
Panel.Queue.visit(pid)

run =
  Enum.find_value(1..600, fn _ ->
    case Panel.Queue.snapshot(pid) do
      %{status: :pending} ->
        Process.sleep(10)
        nil

      %{edition: nil} ->
        raise "Fixture assessment failed"

      %{edition: receipt} ->
        receipt
    end
  end) || raise "Fixture assessment timed out"

IO.puts(
  Jason.encode!(%{manifest: Panel.manifest(), report: Panel.Benchmark.report(run, ratings)},
    pretty: true
  )
)
