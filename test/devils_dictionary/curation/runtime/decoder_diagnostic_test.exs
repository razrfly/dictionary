defmodule DevilsDictionary.Curation.Runtime.DecoderDiagnosticTest do
  use DevilsDictionary.DataCase, async: false
  import DevilsDictionary.RuntimeFixtures
  import DevilsDictionary.CurationFixtures, only: [account: 1, actor!: 1]
  alias DevilsDictionary.Curation.Digest
  alias DevilsDictionary.Curation.Runtime
  alias DevilsDictionary.Curation.Runtime.{DecoderDiagnostic, ModelConfig, Attempt, Provenance}

  defp config!(label) do
    base = model_config!(%{instruction_version: DecoderDiagnostic.instruction()})
    attrs = Map.from_struct(base) |> Map.drop([:__meta__, :id, :inserted_at])

    attrs =
      Map.merge(attrs, %{
        slug: base.slug <> "-" <> label,
        output_contract_version: DecoderDiagnostic.contract(label),
        config_hash: Digest.term([base.config_hash, label])
      })

    struct(ModelConfig, attrs) |> Repo.insert!() |> ready!()
  end

  test "non-thinking readiness omits unsupported think while all safeguards stay fixed" do
    original = config!("D")
    assert DecoderDiagnostic.valid?(original, DecoderDiagnostic.freeze(original, "S1"))

    plain = %{
      original
      | capabilities: ["completion", "tools"],
        generation: Map.delete(original.generation, "think")
    }

    frozen = DecoderDiagnostic.freeze(plain, "S1")
    assert DecoderDiagnostic.valid?(plain, frozen)
    refute Map.has_key?(DecoderDiagnostic.request_body(plain, frozen), :think)

    for changed <- [
          %{plain | capabilities: ["completion", "thinking"]},
          %{plain | generation: Map.put(plain.generation, "think", true)},
          %{plain | generation: Map.put(plain.generation, "num_predict", 1025)},
          %{plain | generation: Map.put(plain.generation, "top_p", 0.5)}
        ] do
      refute DecoderDiagnostic.valid?(changed, DecoderDiagnostic.freeze(changed, "S1"))
    end
  end

  test "factor contrasts change only guidance or schema and exact expected objects are unambiguous" do
    configs = Map.new(~w(A B C D), &{&1, config!(&1)})

    for id <- DecoderDiagnostic.cases() do
      r = Map.new(configs, fn {label, c} -> {label, DecoderDiagnostic.request(c, id)} end)
      assert r["A"].schema == r["B"].schema
      assert r["C"].schema == r["D"].schema
      assert r["A"].messages == r["C"].messages
      assert r["B"].messages == r["D"].messages
      refute r["A"].schema == r["C"].schema
      refute r["A"].messages == r["B"].messages

      for {label, c} <- configs do
        frozen = DecoderDiagnostic.freeze(c, id)
        assert DecoderDiagnostic.valid?(c, frozen)
        answer = answer(DecoderDiagnostic.spec(id).expected)
        assert {:ok, _} = DecoderDiagnostic.validate(answer, frozen, [])

        assert {:refused, reasons, _} =
                 DecoderDiagnostic.validate(put_in(answer, ["done_reason"], "length"), frozen, [])

        assert "output_limit" in reasons
        bad = update_in(answer, ["message", "content"], &(&1 <> "{}"))
        assert {:refused, reasons, _} = DecoderDiagnostic.validate(bad, frozen, [])
        assert "invalid_json" in reasons

        refute DecoderDiagnostic.valid?(
                 c,
                 put_in(frozen, [:decoder_diagnostic, :label], label <> "tampered")
               )
      end
    end

    assert hd(DecoderDiagnostic.spec("S3").expected["selected"])["reason"] =~ "C:\\demo"
  end

  test "all twelve synthetic conditions use charged comparison attempts and capture first exchanges" do
    configs = Map.new(~w(A B C D), &{&1, config!(&1)})
    actor = actor!(account([:reviewer]))
    opts = bind!(service_key: "synthetic-decoder-test")
    python = Path.join(System.tmp_dir!(), "decoder-tokens-#{System.unique_integer([:positive])}")

    File.write!(
      python,
      "#!/bin/sh\nread input\nprintf '%s' '{\"all_fit\":true,\"models\":[{\"synthetic\":true}]}'\n"
    )

    File.chmod!(python, 0o700)

    opts =
      Keyword.merge(opts,
        purpose: :comparison,
        actor_id: actor.id,
        diagnostic_pid: self(),
        context_options: [python: python, assets: "/synthetic-test"]
      )

    stub_ollama!(configs["A"],
      chat: fn request ->
        spec = Jason.decode!(List.last(request["messages"])["content"])
        {:json, answer(spec["expected_response"])}
      end
    )

    for id <- DecoderDiagnostic.cases(), label <- DecoderDiagnostic.order(id) do
      c = configs[label]
      f = DecoderDiagnostic.freeze(c, id)

      opts =
        Keyword.merge(opts,
          request_key: "synthetic:#{id}:#{label}",
          comparison: %{arm: label, case: "decoder-v1:#{String.downcase(id)}:1", snapshot: f.hash}
        )

      assert {:ok, %{state: :completed, attempt_id: aid}} = Runtime.diagnose_decoder(c, f, opts)
      assert_receive {:decoder_exchange, ^aid, exchange}
      assert exchange.request == DecoderDiagnostic.request_body(c, f)
      assert exchange.captured.response["done_reason"] == "stop"
    end

    frozen = DecoderDiagnostic.freeze(configs["A"], "S1")

    assert {:refused, :invalid_decoder_diagnostic} =
             Runtime.diagnose_decoder(
               configs["A"],
               put_in(frozen, [:decoder_diagnostic, :label], "tampered"),
               opts
             )

    assert {:refused, :invalid_decoder_diagnostic} =
             Runtime.diagnose_decoder(configs["A"], frozen, Keyword.put(opts, :purpose, :request))

    assert Repo.aggregate(Attempt, :count) == 12

    assert [[12]] =
             Repo.query!("SELECT count(*) FROM inference_ledger_entries WHERE kind='charge'").rows

    assert [[0]] = Repo.query!("SELECT count(*) FROM editorial_composition_publications").rows
  end

  test "full frozen synthetic manifests are JSON serializable before service start" do
    c = config!("A")

    value = %{
      conditions: DecoderDiagnostic.conditions(),
      frozen: DecoderDiagnostic.freeze(c, "S3"),
      request: DecoderDiagnostic.request_body(c, DecoderDiagnostic.freeze(c, "S3"))
    }

    assert {:ok, encoded} = Jason.encode(value)
    decoded = Jason.decode!(encoded)
    assert decoded["conditions"]["A"]["schema"] == "evidence-selection-v10"

    assert decoded["frozen"]["decoder_diagnostic"]["spec"]["expected"] ==
             DecoderDiagnostic.spec("S3").expected
  end

  test "only explicit diagnostic contracts register and hidden thinking never enters captures" do
    c = config!("A")
    stub_ollama!(c)
    actor = actor!(account([:reviewer]))

    assert {:ok, _} =
             Provenance.register(c.model_name, "decoder-registration", actor.id,
               instruction_version: DecoderDiagnostic.instruction(),
               output_contract_version: DecoderDiagnostic.contract("A")
             )

    assert {:error, :unsupported_output_contract} =
             Provenance.register(c.model_name, "bad-decoder", actor.id,
               instruction_version: DecoderDiagnostic.instruction(),
               output_contract_version: "selection-output-v1"
             )

    response =
      answer(DecoderDiagnostic.spec("S2").expected)
      |> put_in(["message", "thinking"], "private hidden content")

    capture = DecoderDiagnostic.capture({:ok, response})
    refute inspect(capture) =~ "private hidden content"
    assert capture.hidden_thinking_bytes > 0
    assert capture.response["message"]["content"] == response["message"]["content"]
  end
end
