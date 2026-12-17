defmodule DevilsDictionary.PrivatePanel.Offline do
  @moduledoc """
  Installed English dictionary records only. One read-only snapshot per check.
  No lifecycle admissions, source clients, editor, model or persistent packet.
  """
  alias DevilsDictionary.{Repo, Lexicon}
  alias DevilsDictionary.Curation.{Candidates, Evidence, EvidenceInventory}

  def start! do
    :test = Mix.env()
    {:ok, _} = Application.ensure_all_started(:ecto_sql)
    {:ok, _} = Application.ensure_all_started(:postgrex)

    {:ok, _} =
      Repo.start_link(
        database: "devils_dictionary_v2",
        hostname: "127.0.0.1",
        port: 5434,
        pool: DBConnection.ConnectionPool,
        pool_size: 1,
        log: false,
        parameters: [default_transaction_read_only: "on", statement_timeout: "15000"]
      )

    read!()
  end

  def read! do
    {:ok, packet} =
      Repo.transaction(fn ->
        Repo.query!("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")

        [["devils_dictionary_v2", "7693849764459364596", "on"]] =
          Repo.query!(
            "SELECT current_database(), system_identifier::text, current_setting('transaction_read_only') FROM pg_control_system()"
          ).rows

        page = Lexicon.lookup("nepotism") |> Lexicon.WordPage.build(viewer: :public)
        candidates = Candidates.for_page(page, evidence_only: true)
        lead = Enum.find(candidates.leads, &(&1.lead == {:ok, :priority_source}))
        now = DateTime.utc_now()
        items = EvidenceInventory.corpus(candidates, now)

        meanings =
          Enum.map(candidates.scope.ids, &"lexeme:#{&1}") ++
            for %{kind: :sense_definition, status: :ok, spec: spec} <- candidates.highlights,
                do: "sense_revision:#{spec.sense_revision_id}"

        freeze(items, lead.key, Enum.sort(Enum.uniq(meanings)), now)
      end)

    packet
  end

  def freeze(items, lead_id, meanings, now) do
    {allowed, withheld} =
      Enum.split_with(items, &(Evidence.status(&1, meanings, now, :display) == "ok"))

    {leads, rest} = Enum.split_with(allowed, &(&1["candidate_id"] == lead_id))
    [lead] = leads
    "bierce" = lead["source"]

    {eligible, display_only} =
      Enum.split_with(rest, &(Evidence.status(&1, meanings, now) == "ok"))

    gaps =
      for e <- withheld, do: "#{e["source"]} · #{Evidence.status(e, meanings, now, :display)}"

    %{
      mode: :offline,
      sense: "English · nepotism",
      meanings: meanings,
      lead: item(lead).text,
      lead_record: item(lead),
      sources: Enum.map(eligible, &item/1),
      display_only: Enum.map(display_only, &item/1),
      gaps:
        gaps ++
          [
            "Offline scope · no provider, crowd, news or media requests. No external shelves included."
          ]
    }
  end

  defp item(e) do
    [span | _] = e["spans"]
    [meaning] = e["meaning_ids"]

    %{
      id: e["candidate_id"],
      meaning: meaning,
      evidence_id: span["evidence_id"],
      kind: e["kind"],
      text: Enum.map_join(e["spans"], "\n\n", & &1["text"]),
      date: String.slice(e["observed_at"], 0, 10),
      envelope: e
    }
  end

  def valid?(%{mode: :offline} = packet) do
    now = DateTime.utc_now()
    all = [packet.lead_record | packet.sources ++ packet.display_only]
    spans = for record <- all, span <- record.envelope["spans"], do: span["evidence_id"]
    distinct = Enum.uniq_by(all, & &1.id) == all and Enum.uniq(spans) == spans

    distinct and packet.lead == packet.lead_record.text and
      packet.lead_record.envelope["source"] == "bierce" and
      Enum.all?(all, fn record ->
        use = if record in packet.sources, do: :model, else: :display

        Evidence.status(record.envelope, packet.meanings, now, use) == "ok" and
          item(record.envelope) == record
      end)
  end

  def current?(%{mode: :offline} = packet) do
    valid?(packet) and read!() == packet
  rescue
    _ -> false
  catch
    :exit, _ -> false
  end

  def current?(_), do: true
end
