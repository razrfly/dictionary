defmodule DevilsDictionary.Curation.Runtime.GraniteDevelopmentEvidence do
  @moduledoc "Exact permitted development inventories; no expected answers, network or inference."
  alias DevilsDictionary.Curation.Digest
  @path "/Volumes/LLM Models/dictionary/private/phase4-granite-development-v1/sources.json"
  @sha "72af8d4819c0632c6c688d76e98b6b1d3f4c40c7b3eee9d51673447766acbecf"
  def version, do: "granite-development-v1"
  def hash, do: @sha

  def inventory(word) do
    bytes = File.read!(@path)
    true = Digest.sha256(bytes) == @sha

    case Enum.find(Jason.decode!(bytes)["cases"], &(&1["word"] == word)) do
      nil ->
        {:error, :unknown_development_case}

      row ->
        {:ok, Map.new(row["inventory"], fn {k, v} -> {String.to_existing_atom(k), v} end)}
    end
  end
end
