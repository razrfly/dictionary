# Definition only. Loading this file performs no inference or process startup.
defmodule DictionaryPhase4ReadinessCaptureV4 do
  alias DictionaryPhase4CaptureV4, as: Capture

  def capture_first(root, run_dir, call_fun) when is_function(call_fun, 1) do
    Capture.measure(root, call_fun,
      basis: :synthetic_decoder,
      sample: fn -> Capture.tree_sample(run_dir) end,
      interval: 250
    )
  end

  def admission_after?(result, sampling, service) do
    match?({:ok, %{state: :completed, outcome: :accepted}}, result) and
      service.state == :available and is_nil(service.holder_attempt_id) and
      sampling.captured_events >= 1 and sampling.sample_count >= 2 and
      is_integer(sampling.peak_process_tree_rss_bytes) and
      sampling.peak_process_tree_rss_bytes > 0 and
      sampling.sample_errors == []
  end
end
