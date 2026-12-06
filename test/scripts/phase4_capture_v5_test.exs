Code.require_file("../../scripts/phase4/capture_v4.exs", __DIR__)
Code.require_file("../../scripts/phase4/capture_v5.exs", __DIR__)

defmodule DictionaryPhase4CaptureV5Test do
  use ExUnit.Case, async: false
  alias DevilsDictionary.Curation.Runtime.{Attempt, Service}
  alias DictionaryPhase4CaptureV5, as: Capture

  test "observed database struct fails under preserved v4 and serializes explicitly under v5" do
    service = %Service{id: 1, key: "synthetic", state: :paused}
    assert_raise Protocol.UndefinedError, fn -> DictionaryPhase4CaptureV4.normalize(service) end
    normalized = Capture.normalize(%{service: service, attempt: %Attempt{}})
    encoded = Jason.encode!(normalized) |> Jason.decode!()
    assert encoded["service"]["struct_type"] == Atom.to_string(Service)
    assert encoded["service"]["fields"]["state"] == "paused"

    assert encoded["service"]["fields"]["__meta__"]["struct_type"] ==
             "Elixir.Ecto.Schema.Metadata"

    assert encoded["attempt"]["struct_type"] == Atom.to_string(Attempt)
  end

  test "durable result retains the original struct before its readable JSON projection" do
    root =
      Path.join(
        System.tmp_dir!(),
        "p4-capture-v5-#{System.pid()}-#{System.unique_integer([:positive])}"
      )

    original = %Service{id: 1, key: "synthetic", state: :paused}

    assert {^original, summary} =
             Capture.measure(root, fn _ -> original end,
               basis: :synthetic_decoder,
               sample: fn -> {:ok, 100} end,
               interval: :infinity
             )

    assert summary.sample_count == 2
    [term] = Path.wildcard(Path.join(root, "*-result.etf"))
    assert File.read!(term) |> :erlang.binary_to_term() |> get_in([:data, :result]) == original
    [json] = Path.wildcard(Path.join(root, "*-result.json"))

    assert File.read!(json) |> Jason.decode!() |> get_in(["data", "result", "fields", "state"]) ==
             "paused"
  end

  test "plain first-response data and string struct-like keys are unchanged" do
    response = %{
      "__struct__" => "not executable",
      "message" => %{"content" => "unchanged first response"},
      "done" => false
    }

    assert Capture.normalize(response) == response
    assert Jason.decode!(Jason.encode!(Capture.normalize(response))) == response
  end
end
