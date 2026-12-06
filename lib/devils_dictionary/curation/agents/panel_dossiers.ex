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
