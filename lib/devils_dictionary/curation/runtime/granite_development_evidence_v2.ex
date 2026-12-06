defmodule DevilsDictionary.Curation.Runtime.GraniteDevelopmentEvidenceV2 do
  @moduledoc "Exact permitted development inventories; no expected answers, network or inference."
  alias DevilsDictionary.Curation.Digest
  @path "/Volumes/LLM Models/dictionary/private/phase4-granite-development-v2/sources.json"
  @sha "5fa9b57117aa27c750f70f4420fd4ef7c0894983213908764767ab75154f64e4"
  def version, do: "granite-development-v2"
  def hash, do: @sha

  def inventory(word) do
    bytes = File.read!(@path)
    true = Digest.sha256(bytes) == @sha

    case Enum.find(Jason.decode!(bytes)["cases"], &(&1["word"] == word)) do
      nil ->
        {:error, :unknown_development_case}

      row ->
        inventory = row["inventory"]

        {:ok,
         %{
           target: inventory["target"],
           meanings: inventory["meanings"],
           items: inventory["items"],
           provider_statuses: inventory["provider_statuses"]
         }}
    end
  end
end
