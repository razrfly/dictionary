defmodule DevilsDictionary.Curation.Agents.PanelDossiers do
  @moduledoc """
  The five immutable Phase 3 editorial lenses. Sources inform principles, not
  simulated authorial opinions. New research requires a new file/version.
  Reading this catalog admits and activates nothing.
  """
  alias DevilsDictionary.Curation.{Digest, Agents.Persona}

  @versions [{"voltaire", 9}, {"hitchens", 2}, {"bierce", 2}, {"vonnegut", 1}, {"le-guin", 1}]
  @root Path.expand("../../../../priv/curation/agents/personas", __DIR__)
  @catalog (for {slug, version} <- @versions, into: %{} do
              path = Path.join([@root, slug, "v#{version}", "profile.json"])
              Module.put_attribute(__MODULE__, :external_resource, path)
              {slug, Jason.decode!(File.read!(path))}
            end)

  def all, do: @catalog

  def fetch("generic-editor"),
    do: {:ok, DevilsDictionary.Curation.Agents.GenericEvidenceControl.manifest()}

  def fetch(slug), do: Map.fetch(@catalog, slug)
  def hash(manifest), do: manifest |> Persona.body() |> Digest.term()

  # Development-only rendering. Keep the immutable dossier, binding and source
  # rules. The examples describe possible evidence, not mandatory story shapes.
  @questions %{
    "voltaire" =>
      "Which confident claim or ideal does the passage test against concrete consequences? A fictional narrator can supply both sides within the same scene. Preserve the genre.",
    "hitchens" =>
      "What specific claim does this record let a reader check? Separate who alleges what from who disputes it. Keep the record’s date and material uncertainty with the claim. Mere usage adds no testable case.",
    "bierce" =>
      "Where do words meet deeds or a demand for proof? Show the precise gap. Distinguish a demand for evidence from proof of the outcome.",
    "le-guin" =>
      "Whose choices or perspectives differ, and how does power matter? Distinct voices within one work can supply the contrast. Attribute each view and leave absent voices unstated.",
    "vonnegut" =>
      "Where does an institution’s stated purpose collide with an actual human need? Require evidence of the concrete human consequence. An institutional plan alone is insufficient."
  }

  def instruction(%{"slug" => "generic-editor"} = manifest, _contract), do: instruction(manifest)

  def instruction(%{"slug" => slug} = manifest, version)
      when version in ~w(pilot-v4 pilot-v5 pilot-v7 pilot-v8) do
    priorities = %{
      "voltaire" =>
        "Favor a contrast between professed fairness and actual privilege. Skip bare scandal without that tension.",
      "hitchens" =>
        "Prefer a dated, checkable exercise of power. Name the source and preserve allegation status. Skip vague rhetoric.",
      "bierce" =>
        "Choose the sharpest economy of language and an illuminating reversal. Skip windy repetition and loose analogies.",
      "le-guin" =>
        "Seek a perspective missing from the lead. Favor specific differences in opportunity. Skip speculation about absent voices.",
      "vonnegut" =>
        "Look for an ordinary person affected by a system. Skip institutional abstractions without a human consequence."
    }

    instruction(manifest, "evidence-selection-v16") <>
      "\nFor the optional passages: " <> Map.fetch!(priorities, slug)
  end

  def instruction(manifest, version)
      when version in ~w(evidence-selection-v17 evidence-selection-v18 evidence-selection-v19 pilot-v1 pilot-v2 pilot-v3),
      do: instruction(manifest, "evidence-selection-v16")

  def instruction(%{"slug" => slug} = manifest, "evidence-selection-v16") do
    true = Map.fetch!(@catalog, slug) == manifest
    dossier = manifest["dossier"]

    """
    #{dossier["disclosure"]}
    #{Map.fetch!(@questions, slug)}
    #{Enum.join(dossier["principles"], " ")}
    #{Enum.join(dossier["blind_spots"], " ")}

    Check each eligible candidate against the intended meaning and this lens.
    Select a highlight when its cited spans answer the question and add something
    beyond the fixed lead. A restatement or a different sense does not qualify.
    Abstain if none qualifies. Never fill a quota or favor agreement with this lens.
    Use only supplied, current, eligible passages and exact meaning links.
    No headline alone. Keep quotations exact. Never change or vote on the lead.
    Name the source for claims about people. Never infer character or motives,
    endorse a claim for the author, imitate their voice or invent missing evidence.
    Keep policy, expiry, schema and publication guards in force.
    #{dossier["voice_constraint"]}
    """
  end

  def instruction(manifest, _contract), do: instruction(manifest)

  def instruction(%{"slug" => "generic-editor"} = manifest) do
    true = manifest == DevilsDictionary.Curation.Agents.GenericEvidenceControl.manifest()
    DevilsDictionary.Curation.Agents.GenericEvidenceControl.instruction()
  end

  def instruction(manifest) do
    manifest["dossier"]
    |> Map.take(
      ~w(disclosure selection principles blind_spots positive_example negative_example abstention voice_constraint)
    )
    |> Jason.encode!(escape: :html_safe)
  end
end
