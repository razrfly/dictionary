defmodule DevilsDictionary.PrivatePanel.Fresh do
  @moduledoc """
  Read a manually populated, disposable source partition alongside the installed
  corpus. The web process has no provider credentials or retrieval path.
  """
  alias DevilsDictionary.{Repo, Lexicon, Discovery}
  alias DevilsDictionary.PrivatePanel.Offline
  alias DevilsDictionary.Curation.{Candidates, Evidence}
  @sources ~w(guardian urban-dictionary poetrydb commons)

  def start! do
    :test = Mix.env()
    "p5fresh" = System.get_env("MIX_TEST_PARTITION")
    Offline.start!()

    {:ok, _} =
      Repo.start_link(
        name: __MODULE__,
        database: "devils_dictionary_testp5fresh",
        hostname: "127.0.0.1",
        port: 5434,
        pool: DBConnection.ConnectionPool,
        pool_size: 2,
        log: false
      )

    cleanup!()
    {:ok, _} = Task.start_link(fn -> sweep() end)
    read!()
  end

  defp sweep do
    Process.sleep(60_000)
    cleanup!()
    sweep()
  end

  defp cleanup! do
    private(fn ->
      Discovery.cleanup()
      Discovery.purge_expired_payloads()
    end)
  end

  defp private(fun) do
    previous = Repo.put_dynamic_repo(__MODULE__)

    try do
      [["devils_dictionary_testp5fresh", "7693849764459364596"]] =
        Repo.query!("SELECT current_database(),system_identifier::text FROM pg_control_system()").rows

      fun.()
    after
      Repo.put_dynamic_repo(previous)
    end
  end

  def read! do
    base = Offline.read!()

    active =
      Repo.query!("SELECT slug FROM sources WHERE active AND slug=ANY($1)", [@sources]).rows
      |> List.flatten()

    inv =
      private(fn ->
        {:ok, inv} =
          Repo.transaction(fn ->
            Repo.query!("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
            page = Lexicon.lookup("nepotism") |> Lexicon.WordPage.build(viewer: :public)
            Candidates.evidence_for_page(page)
          end)

        inv
      end)

    active =
      if DevilsDictionary.Sources.UrbanDictionary.enabled?(),
        do: active,
        else: List.delete(active, "urban-dictionary")

    merge(base, inv, active, DateTime.utc_now())
  end

  # Both databases identify the same English headword, but their IDs are local.
  # Preserve the source binding and map only exact word-level matches.
  def merge(base, %{target: %{"word" => "nepotism", "lexeme_ids" => [id]}} = inv, active, now) do
    [meaning] = Enum.filter(base.meanings, &String.starts_with?(&1, "lexeme:"))

    external =
      for e <- inv.items, e["source"] in @sources do
        status =
          cond do
            e["source"] not in active -> "withdrawn"
            e["meaning_ids"] != ["lexeme:#{id}"] -> "wrong_sense"
            not is_binary(e["expires_at"]) -> "missing_expiry"
            true -> Evidence.status(e, ["lexeme:#{id}"], now, :display)
          end

        Map.merge(e, %{
          "status" => status,
          "source_meaning_ids" => e["meaning_ids"],
          "meaning_ids" => [meaning]
        })
      end

    native = Enum.map([base.lead_record | base.sources ++ base.display_only], & &1.envelope)
    packet = Offline.freeze(native ++ external, base.lead_record.id, base.meanings, now)

    coverage =
      for slug <- @sources do
        state = Enum.find(inv.provider_statuses, &(&1["source"] == slug))
        rows = Enum.filter(external, &(&1["source"] == slug))

        status =
          cond do
            slug not in active -> "withdrawn"
            Enum.any?(rows, &(&1["status"] == "ok")) -> "available"
            rows != [] -> hd(rows)["status"]
            slug == "commons" and state["status"] == "not_loaded" -> "no matching identity"
            state["status"] == "no_substantive_evidence" -> "no eligible match"
            true -> state["status"] || "not loaded"
          end

        "#{slug} · #{status}"
      end

    Map.merge(packet, %{
      fresh: true,
      gaps: Enum.uniq(coverage ++ Enum.drop(base.gaps, -1) ++ Enum.drop(packet.gaps, -1))
    })
  end
end
