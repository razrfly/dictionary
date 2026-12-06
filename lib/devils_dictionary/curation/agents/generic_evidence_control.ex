defmodule DevilsDictionary.Curation.Agents.GenericEvidenceControl do
  @moduledoc "Neutral comparison control, never a sixth panel persona or voting seat."
  @version "generic-evidence-control-v1"
  @instruction "Select useful material that illuminates the supplied intended meaning. Use only supplied evidence. Preserve source attribution, genre, dates and material uncertainty. Do not select or change the fixed lead. Abstain when no eligible material adds useful evidence. Explain relevance plainly; do not imitate an author or invent a contrast."

  def version, do: @version
  def instruction, do: @instruction

  # Empty profile body follows the existing generic-editor profile contract.
  # The version pins the neutral instruction separately from historical controls.
  def manifest do
    %{
      "slug" => "generic-editor",
      "template_version" => @version,
      "dossier" => %{},
      "source_refs" => [],
      "deceased_evidence_refs" => []
    }
  end
end
