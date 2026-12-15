defmodule DevilsDictionary.Curation.GenericEvidenceControlTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.Agents.{GenericEvidenceControl, PanelDossiers}
  alias DevilsDictionary.Curation.Runtime.{Contract, Packet}

  test "neutral comparison control neither adds a voting persona nor a legacy editor instruction" do
    assert map_size(PanelDossiers.all()) == 5
    refute Map.has_key?(PanelDossiers.all(), "generic-editor")
    refute GenericEvidenceControl.version() in Packet.instruction_versions()
    assert Contract.version(GenericEvidenceControl.version()) == "evidence-selection-v1"
    assert_raise KeyError, fn -> Packet.instruction!(GenericEvidenceControl.version()) end
  end

  test "only the exact empty generic manifest resolves to the pinned neutral instruction" do
    {:ok, manifest} = PanelDossiers.fetch("generic-editor")
    assert manifest["dossier"] == %{}
    assert PanelDossiers.instruction(manifest) == GenericEvidenceControl.instruction()

    assert_raise MatchError, fn ->
      PanelDossiers.instruction(Map.put(manifest, "dossier", %{"selection" => "forged"}))
    end
  end
end
