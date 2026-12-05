Code.require_file(Path.expand("../../scripts/phase4/capture_v4.exs", __DIR__))
ExUnit.start()

defmodule DictionaryPhase4CaptureV4Test do
  use ExUnit.Case, async: true
  alias DictionaryPhase4CaptureV4, as: C

  defp root,
    do:
      Path.join(
        System.tmp_dir!(),
        "dictionary-capture-v4-" <>
          Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)
      )

  defp start_capture(sample) do
    r = root()

    p =
      start_supervised!(
        {C, [root: r, basis: :synthetic_decoder, sample: sample, interval: :infinity]}
      )

    {r, p}
  end

  test "tuple receipt and unchanged decoded response persist before completion" do
    {r, p} = start_capture(fn -> {:ok, 1024} end)

    data = %{
      request: %{model: "synthetic-only"},
      captured: %{
        response: %{"message" => %{"content" => "{\"first\":true}"}, "done_reason" => "stop"}
      }
    }

    send(p, {:decoder_exchange, 1, data})
    C.sample_now(p)
    [event] = Path.wildcard(Path.join(r, "*-decoder_exchange.etf"))
    assert %{data: %{data: ^data}} = event |> File.read!() |> :erlang.binary_to_term([:safe])
    assert [] = Path.wildcard(Path.join(r, "*-result.etf"))

    result =
      {:ok, %{state: :completed, outcome: :accepted, finished_at: ~U[2026-12-05 21:30:32Z]}}

    assert %{captured_events: 1, peak_process_tree_rss_bytes: 1024} = C.finish(p, result)
    [receipt] = Path.wildcard(Path.join(r, "*-result.etf"))

    assert %{data: %{result: ^result}} =
             receipt |> File.read!() |> :erlang.binary_to_term([:safe])
  end

  test "maximum includes initial, triggered and final samples with errors visible" do
    a =
      start_supervised!(
        {Agent, fn -> [{:ok, 100}, {:ok, 900}, {:error, :permission}, {:ok, 300}] end}
      )

    sample = fn -> Agent.get_and_update(a, fn [h | t] -> {h, t} end) end
    {r, p} = start_capture(sample)
    C.sample_now(p)
    C.sample_now(p)

    assert %{peak_process_tree_rss_bytes: 900, sample_count: 3, sample_errors: [error]} =
             C.finish(p, {:refused, :swap_growth})

    assert error =~ "permission"
    assert length(Path.wildcard(Path.join(r, "*-rss_sample.json"))) == 3
  end

  test "unavailable sampling stays null with errors, never fabricated zero" do
    {_r, p} = start_capture(fn -> {:error, :missing_pid} end)

    assert %{peak_process_tree_rss_bytes: nil, sample_count: 0, sample_errors: [_, _]} =
             C.finish(p, {:uncertain, %{attempt_id: 1}})
  end

  test "process tree sums only root and all descendants in KiB" do
    assert {:ok, 614_400} = C.tree_bytes("10 1 100\n11 10 200\n12 11 300\n99 1 9999\n", 10)
  end

  test "missing root, malformed process rows and zero reading are explicit" do
    assert {:error, :root_missing} = C.tree_bytes("11 1 100\n", 10)
    assert {:error, :invalid_ps_rows} = C.tree_bytes("10 1 broken\n", 10)
    assert {:error, :zero_rss} = C.tree_bytes("10 1 0\n", 10)
  end

  test "process command failure is explicit" do
    r = root()
    File.mkdir!(r)
    File.write!(Path.join(r, "ollama.pid"), "10\n")
    assert {:error, {:tree_sample_unavailable, _}} = C.tree_sample(r, fn -> {"denied", 1} end)
  end

  test "capture roots cannot overwrite an existing first observation" do
    r = root()
    File.mkdir!(r)
    Process.flag(:trap_exit, true)

    assert {:error, _} =
             C.start_link(
               root: r,
               basis: :synthetic_decoder,
               sample: fn -> {:ok, 1} end,
               interval: :infinity
             )
  end

  test "exception after first response preserves response, final sample and execution error" do
    r = root()

    assert_raise RuntimeError, "synthetic post-call failure", fn ->
      C.measure(
        r,
        fn p ->
          send(
            p,
            {:decoder_exchange, 1,
             %{captured: %{response: %{"message" => %{"content" => "first"}}}}}
          )

          raise "synthetic post-call failure"
        end,
        basis: :synthetic_decoder,
        sample: fn -> {:ok, 4096} end,
        interval: :infinity
      )
    end

    assert [_] = Path.wildcard(Path.join(r, "*-decoder_exchange.etf"))
    [f] = Path.wildcard(Path.join(r, "*-result.json"))
    d = Jason.decode!(File.read!(f))
    assert get_in(d, ["data", "sampling", "peak_process_tree_rss_bytes"]) == 4096
    assert get_in(d, ["data", "result", "execution_error"]) == "RuntimeError"
  end

  test "actual ps sampling and independent capture survive a benign child allocation" do
    dir = root()
    File.mkdir!(dir)
    File.write!(Path.join(dir, "ollama.pid"), System.pid())
    journal = root()

    {{:ok, :synthetic}, summary} =
      C.measure(
        journal,
        fn collector ->
          port =
            Port.open({:spawn_executable, ~c"/usr/bin/python3"}, [
              :binary,
              :exit_status,
              args: [
                "-c",
                "import sys; allocation=bytearray(16*1024*1024); print('ready',flush=True); sys.stdin.readline()"
              ]
            ])

          assert_receive {^port, {:data, "ready\n"}}, 5000
          C.sample_now(collector)

          send(
            collector,
            {:decoder_exchange, 99,
             %{captured: %{response: %{"message" => %{"content" => "offline fixture only"}}}}}
          )

          Port.command(port, "done\n")
          assert_receive {^port, {:exit_status, 0}}, 5000
          {:ok, :synthetic}
        end,
        basis: :synthetic_decoder,
        sample: fn -> C.tree_sample(dir) end,
        interval: :infinity
      )

    assert summary.sample_count == 3
    assert summary.peak_process_tree_rss_bytes > 16 * 1024 * 1024
    assert summary.sample_errors == []
    assert summary.captured_events == 1

    assert summary.claim =~ "not continuous peak"
  end

  test "periodic sampler actually runs without relying on final sample" do
    owner = self()
    r = root()

    p =
      start_supervised!(
        {C,
         [
           root: r,
           basis: :synthetic_decoder,
           sample: fn ->
             send(owner, :sample_observed)
             {:ok, 1024}
           end,
           interval: 10
         ]}
      )

    assert_receive :sample_observed, 1000
    assert_receive :sample_observed, 1000
    summary = C.finish(p, {:ok, %{outcome: :accepted}})
    assert summary.sample_count >= 3
  end

  test "malformed first message and refusal stay unchanged, with all approved capture events" do
    {r, p} = start_capture(fn -> {:ok, 2048} end)
    raw = "{unfinished first output"

    send(
      p,
      {:source_exchange, 2,
       %{captured: %{response: %{"message" => %{"content" => raw}, "done_reason" => "length"}}}}
    )

    send(p, {:development_final, 2, %{unvalidated_final_message: raw}})
    summary = C.finish(p, {:refused, %{attempt_id: 2, reasons: ["truncated"]}})
    assert summary.captured_events == 2
    [f] = Path.wildcard(Path.join(r, "*-source_exchange.json"))
    d = Jason.decode!(File.read!(f))
    assert get_in(d, ["data", "data", "captured", "response", "message", "content"]) == raw
    [f] = Path.wildcard(Path.join(r, "*-result.etf"))

    assert %{data: %{result: {:refused, %{reasons: ["truncated"]}}}} =
             File.read!(f) |> :erlang.binary_to_term([:safe])
  end

  @tag capture_log: true
  test "JSON serialization failure retains original raw event and does not kill caller cleanup" do
    r = root()

    assert catch_exit(
             C.measure(
               r,
               fn collector ->
                 send(
                   collector,
                   {:decoder_exchange, 3,
                    %{
                      captured: %{response: %{"message" => %{"content" => "first preserved"}}},
                      synthetic_unencodable: self()
                    }}
                 )

                 {:ok, :synthetic}
               end,
               basis: :synthetic_decoder,
               sample: fn -> {:ok, 1024} end,
               interval: :infinity
             )
           )

    [event] = Path.wildcard(Path.join(r, "*-decoder_exchange.etf"))
    d = File.read!(event) |> :erlang.binary_to_term([:safe])

    assert get_in(d, [:data, :data, :captured, :response, "message", "content"]) ==
             "first preserved"

    assert [_] = Path.wildcard(Path.join(r, "*-rss_sample.etf"))
  end
end
