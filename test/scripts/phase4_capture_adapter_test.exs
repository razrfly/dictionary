Code.require_file(Path.expand("../../scripts/phase4/capture_v4.exs", __DIR__))
Code.require_file(Path.expand("../../scripts/phase4/readiness_capture_adapter_v4.exs", __DIR__))
ExUnit.start()

defmodule DictionaryPhase4ReadinessCaptureV4Test do
  use ExUnit.Case, async: true
  alias DictionaryPhase4ReadinessCaptureV4, as: A
  defp result, do: {:ok, %{state: :completed, outcome: :accepted}}

  defp samples,
    do: %{
      captured_events: 1,
      sample_count: 2,
      peak_process_tree_rss_bytes: 4096,
      sample_errors: []
    }

  defp service, do: %{state: :available, holder_attempt_id: nil}

  test "normal accepted result still needs available unheld gateway and complete capture" do
    assert A.admission_after?(result(), samples(), service())
    refute A.admission_after?(result(), samples(), %{service() | state: :paused})
    refute A.admission_after?(result(), samples(), %{service() | holder_attempt_id: 1})
  end

  test "missing raw capture or missing/error sampling cannot be admitted as readiness pass" do
    for s <- [
          %{samples() | captured_events: 0},
          %{samples() | sample_count: 0},
          %{samples() | peak_process_tree_rss_bytes: nil},
          %{samples() | sample_errors: ["denied"]}
        ] do
      refute A.admission_after?(result(), s, service())
    end
  end

  test "refused or uncertain model outcome cannot be rescued by successful sampling" do
    refute A.admission_after?({:refused, :invalid}, samples(), service())
    refute A.admission_after?({:uncertain, %{attempt_id: 1}}, samples(), service())
  end
end
