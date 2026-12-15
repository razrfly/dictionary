defmodule DevilsDictionary.Curation.Runtime.EvaluationCohorts do
  @moduledoc "Immutable predeclared development, qualification and final-panel cohort separation."
  alias DevilsDictionary.Curation.Digest
  @roles ~w(development qualification_holdout panel_holdout)

  def declare(groups, used_development \\ []) do
    normalized =
      Map.new(groups, fn {role, terms} -> {to_string(role), Enum.map(terms, &normalize/1)} end)

    all = Enum.flat_map(Map.values(normalized), & &1)
    used = Enum.map(used_development, &normalize/1)

    with true <- Enum.sort(Map.keys(normalized)) == Enum.sort(@roles),
         true <- normalized["development"] != [],
         true <- Enum.all?(all, &(&1 != "")),
         true <- length(all) == length(Enum.uniq(all)),
         true <-
           Enum.all?(
             normalized["qualification_holdout"] ++ normalized["panel_holdout"],
             &(&1 not in used)
           ) do
      body = %{
        "version" => "evaluation-cohorts-v1",
        "groups" => normalized,
        "prior_development" => Enum.sort(Enum.uniq(used))
      }

      {:ok, Map.put(body, "hash", Digest.term(body))}
    else
      _ -> {:error, :overlapping_or_consumed_cohort}
    end
  rescue
    _ -> {:error, :invalid_cohort}
  end

  def label(registry, role, terms) when role in @roles do
    body = Map.delete(registry, "hash")
    wanted = Enum.map(terms, &normalize/1)

    with true <- registry["hash"] == Digest.term(body),
         true <- wanted != [] and length(wanted) == length(Enum.uniq(wanted)),
         true <- Enum.all?(wanted, &(&1 in registry["groups"][role])) do
      {:ok,
       %{
         "role" => role,
         "registry_hash" => registry["hash"],
         "case_ids" => wanted,
         "registry" => registry
       }}
    else
      _ -> {:error, :cohort_membership_mismatch}
    end
  end

  def valid_label?(
        %{"role" => role, "registry_hash" => hash, "case_ids" => cases, "registry" => registry},
        targets
      ) do
    with true <- role in ~w(development qualification_holdout),
         {:ok, declared} <- declare(registry["groups"], registry["prior_development"]),
         true <- declared == registry and hash == registry["hash"],
         {:ok, expected} <- label(registry, role, Enum.map(targets, & &1["word"])) do
      Enum.sort(cases) == Enum.sort(expected["case_ids"])
    else
      _ -> false
    end
  rescue
    _ -> false
  end

  def valid_label?(_, _), do: false

  defp normalize(term), do: term |> String.trim() |> String.normalize(:nfkc) |> String.downcase()
end
