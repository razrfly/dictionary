defmodule DevilsDictionary.Curation.Runtime.CapabilityPrerequisitesTest do
  use ExUnit.Case, async: true

  alias DevilsDictionary.Curation.Runtime.{
    CapabilityEvidence,
    EvidencePacket,
    Ollama,
    ModelConfig
  }

  test "six exact development cases preserve complete passages and nonempty abstention evidence" do
    specs = CapabilityEvidence.cases()
    assert length(specs) == 6
    assert Enum.count(specs, & &1["fresh"]) == 3

    for spec <- specs do
      {:ok, inv} = CapabilityEvidence.inventory(spec["word"])
      {:ok, frozen} = EvidencePacket.build(inv, now: DateTime.utc_now())
      assert :ok == EvidencePacket.verify(frozen, inv, DateTime.utc_now())
      assert length(frozen.packet["candidates"]) == 1
      assert Enum.all?(hd(inv.items)["spans"], &(String.length(&1["text"]) <= 600))
      assert frozen.packet["target"]["fixed_lead"]["role"] =~ "not eligible"
    end
  end

  test "explicit sampling penalties reach the request; historical omission stays omitted" do
    base = %ModelConfig{
      model_name: "synthetic",
      generation: %{"num_ctx" => 8192, "num_predict" => 1024, "temperature" => 0, "seed" => 195}
    }

    old = Ollama.request_body(base, [], %{})
    refute Map.has_key?(old.options, "presence_penalty")

    generation =
      Map.merge(base.generation, %{
        "presence_penalty" => 1.5,
        "frequency_penalty" => 0,
        "repeat_last_n" => 64,
        "repeat_penalty" => 1.0,
        "top_k" => 20,
        "top_p" => 0.95,
        "min_p" => 0
      })

    body = Ollama.request_body(%{base | generation: generation}, [], %{})

    for key <-
          ~w(presence_penalty frequency_penalty repeat_last_n repeat_penalty top_k top_p min_p),
        do: assert(body.options[key] == generation[key])

    assert Map.drop(
             body.options,
             ~w(presence_penalty frequency_penalty repeat_last_n repeat_penalty top_k top_p min_p)
           ) == old.options
  end
end
