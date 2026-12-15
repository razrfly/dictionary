defmodule DevilsDictionary.Curation.Runtime.DecoderDiagnostic do
  @moduledoc "Frozen synthetic execution diagnostic; no persona scoring, real sources or publication."
  alias DevilsDictionary.Curation.{Digest, EvidenceSelection}
  alias DevilsDictionary.Curation.Runtime.{Endpoint, Ollama}
  @instruction "decoder-structural-v1"
  @conditions %{
    "A" => {"evidence-selection-v10", "evidence-selection-v10"},
    "B" => {"evidence-selection-v11", "evidence-selection-v10"},
    "C" => {"evidence-selection-v10", "evidence-selection-v11"},
    "D" => {"evidence-selection-v11", "evidence-selection-v11"}
  }
  def instruction, do: @instruction

  def conditions,
    do:
      Map.new(@conditions, fn {label, {guidance, schema}} ->
        {label, %{guidance: guidance, schema: schema}}
      end)

  def contract(label), do: "decoder-diagnostic-v1-" <> label
  def known_contract?(value), do: value in Enum.map(Map.keys(@conditions), &contract/1)
  def order("S1"), do: ~w(A B D C)
  def order("S2"), do: ~w(D C A B)
  def order("S3"), do: ~w(B A C D)
  def cases, do: ~w(S1 S2 S3)

  def spec(id) when id in ~w(S1 S2 S3) do
    candidate = %{
      "candidate_id" => "synthetic:c1",
      "meaning_ids" => ["synthetic:m1"],
      "spans" => [
        %{
          "evidence_id" => "synthetic:e1",
          "text" => "Invented structural fixture; no real-world claim."
        }
      ]
    }

    reason = if id == "S3", do: ~S(The label is "A" in C:\demo.), else: "Synthetic fixture."

    expected =
      if id == "S2",
        do: %{"decision" => "abstain", "selected" => []},
        else: %{
          "decision" => "select",
          "selected" => [
            %{
              "candidate_id" => "synthetic:c1",
              "meaning_id" => "synthetic:m1",
              "evidence_ids" => ["synthetic:e1"],
              "relation" => "literal",
              "reason" => reason
            }
          ]
        }

    %{id: id, packet: %{"candidates" => [candidate]}, expected: expected}
  end

  def request(config, id) do
    label = String.replace_prefix(config.output_contract_version, "decoder-diagnostic-v1-", "")
    {guidance, schema} = Map.fetch!(@conditions, label)
    spec = spec(id)

    messages =
      [
        %{
          role: "system",
          content:
            "Synthetic deterministic structural copying test, not persona quality. Return exactly the expected_response object supplied by the user, with no prose or extra object. Copying that object is the sole useful action here; do not make an editorial selection. All IDs and text are invented. The following guidance is the experimental factor and does not change the required object."
        },
        %{role: "user", content: Jason.encode!(%{case_id: id, expected_response: spec.expected})}
      ]
      |> EvidenceSelection.guide_messages(guidance)

    %{
      messages: messages,
      schema: EvidenceSelection.schema(spec.packet, schema),
      spec: spec,
      guidance: guidance,
      schema_version: schema,
      label: label
    }
  end

  def freeze(config, id) do
    r = request(config, id)

    identity = %{
      version: "decoder-diagnostic-v1",
      case_id: id,
      expected: r.spec.expected,
      packet: r.spec.packet
    }

    %{
      packet: r.spec.packet,
      hash: Digest.term(identity),
      bytes: byte_size(Jason.encode!(identity)),
      summary: %{synthetic: true, diagnostic_version: "decoder-diagnostic-v1", case_id: id},
      evidence_fingerprint: Digest.term(identity),
      prompt_sha256: Digest.term(r.messages),
      decoder_diagnostic: r
    }
  end

  def valid?(config, frozen) do
    config.instruction_version == @instruction and known_contract?(config.output_contract_version) and
      diagnostic_generation?(config) and
      frozen == freeze(config, frozen.decoder_diagnostic.spec.id)
  rescue
    _ -> false
  end

  # Non-thinking artifacts must be able to omit an unsupported API field.
  # Preserve every historical explicit-false configuration, while still
  # requiring false for artifacts that advertise thinking. No bound changes.
  defp diagnostic_generation?(config) do
    base = %{
      "num_ctx" => 8192,
      "num_predict" => 1024,
      "temperature" => 0,
      "seed" => 195,
      "keep_alive" => "10m"
    }

    config.generation == Map.put(base, "think", false) or
      ("thinking" not in (config.capabilities || []) and config.generation == base)
  end

  def validate(response, frozen, opts) do
    message = if is_map(response["message"]), do: response["message"], else: %{}
    content = message["content"]
    parsed = if is_binary(content), do: Jason.decode(content), else: :error

    reasons =
      []
      |> add(response["done"] != true, "not_done")
      |> add(response["done_reason"] == "length", "output_limit")
      |> add(response["done_reason"] not in ["stop", "length"], "unknown_completion")
      |> add(is_binary(message["thinking"]) and message["thinking"] != "", "unexpected_thinking")
      |> add(message["tool_calls"] not in [nil, []], "tool_calls")
      |> add(
        not is_binary(content) or byte_size(content) > Endpoint.get(:max_output_bytes, opts),
        "output_transport_shape"
      )
      |> add(not match?({:ok, _}, parsed), "invalid_json")
      |> add(
        match?({:ok, _}, parsed) and elem(parsed, 1) != frozen.decoder_diagnostic.spec.expected,
        "expected_response_mismatch"
      )

    observed = %{
      "output_bytes" => if(is_binary(content), do: byte_size(content), else: 0),
      "generation_stop" => response["done_reason"]
    }

    if reasons == [] do
      outcome = if elem(parsed, 1)["decision"] == "abstain", do: :abstained, else: :accepted
      {:ok, %{outcome: outcome, result: %{synthetic_exact_match: true}, observed: observed}}
    else
      {:refused, reasons, observed}
    end
  end

  defp add(reasons, true, code), do: reasons ++ [code]
  defp add(reasons, false, _), do: reasons

  def capture({:ok, response}) do
    thinking = if is_map(response["message"]), do: response["message"]["thinking"], else: nil

    response =
      if is_map(response["message"]),
        do: Map.update!(response, "message", &Map.delete(&1, "thinking")),
        else: response

    %{
      response: response,
      hidden_thinking_present: is_binary(thinking) and thinking != "",
      hidden_thinking_bytes: if(is_binary(thinking), do: byte_size(thinking), else: 0),
      hidden_thinking_sha256: if(is_binary(thinking), do: Digest.sha256(thinking), else: nil),
      capture_basis:
        "Decoded synthetic HTTP response; thinking content excluded, not byte-exact HTTP archive"
    }
  end

  def capture(error), do: %{error: inspect(error)}

  def request_body(config, frozen),
    do:
      Ollama.request_body(
        config,
        frozen.decoder_diagnostic.messages,
        frozen.decoder_diagnostic.schema
      )
end
