defmodule DevilsDictionary.Curation.EvidenceInventoryTest do
  use DevilsDictionary.DataCase, async: true
  import DevilsDictionary.CurationFixtures
  import Phoenix.LiveViewTest
  alias DevilsDictionary.{Repo, Sources, Lexicon}
  alias DevilsDictionary.Lexicon.WordPage
  alias DevilsDictionary.Curation.{Candidates, Evidence, EvidenceInventory}
  alias DevilsDictionary.Curation.Runtime.{Packet, EvidencePacket}
  alias DevilsDictionary.Sources.{Source, CrowdEvidence}

  setup do
    ctx = world!()
    attrs = DevilsDictionary.Sources.UrbanDictionary.source_attrs()

    source =
      Repo.get_by(Source, slug: attrs.slug) || Repo.insert!(Source.changeset(%Source{}, attrs))

    Map.put(ctx, :crowd_source, source)
  end

  defp response do
    %{
      "list" => [
        %{
          "word" => "love",
          "defid" => 123,
          "definition" => "Synthetic contributor definition. " <> String.duplicate("x", 900),
          "author" => "Fixture contributor",
          "written_on" => "2020-01-01T00:00:00Z",
          "permalink" => "https://www.urbandictionary.com/define.php?term=love&defid=123"
        }
      ]
    }
  end

  test "retrieval -> exact source revision -> materials -> packet -> source", ctx do
    Req.Test.stub(CrowdEvidence, fn conn -> Req.Test.json(conn, response()) end)
    now = DateTime.utc_now()
    opts = [now: now, req_options: [plug: {Req.Test, CrowdEvidence}]]
    assert {:ok, record} = CrowdEvidence.fetch("love", [ctx.love.object_id], opts)
    raw = Sources.raw(record)
    assert String.length(raw["evidence"]) == 600
    refute Map.has_key?(raw, "list")
    assert raw["attribution"] == "Fixture contributor · Urban Dictionary"

    page = "love" |> Lexicon.lookup() |> WordPage.build(viewer: :public)
    inventory = Candidates.evidence_for_page(page, now: now)
    assert Enum.any?(inventory.items, &(&1["source"] == "wiktionary"))
    ud = Enum.find(inventory.items, &(&1["source"] == "urban-dictionary"))
    assert :ok == Evidence.verify(ud, raw), inspect(ud)
    {:ok, frozen} = Packet.evidence_for_page(page, now: now)
    assert Enum.any?(frozen.packet["candidates"], &(&1["candidate_id"] == ud["candidate_id"]))
    assert :ok == EvidencePacket.verify(frozen, inventory, now)

    html =
      render_component(&DevilsDictionaryWeb.EvidenceMaterials.panel/1,
        inventory: inventory,
        now: now
      )

    assert Floki.find(Floki.parse_fragment!(html), "#substantive-evidence") != []

    assert Floki.find(
             Floki.parse_fragment!(html),
             ~s([data-packet-status="ok"] a[href="#{record.url}"])
           ) != []

    assert Floki.text(Floki.parse_fragment!(html)) =~ "Fixture contributor"

    count = Repo.aggregate(DevilsDictionary.Corpus.SourceRecordRevision, :count)
    {:ok, _} = CrowdEvidence.fetch("love", [ctx.love.object_id], opts)
    assert count == Repo.aggregate(DevilsDictionary.Corpus.SourceRecordRevision, :count)
    after_expiry = DateTime.add(now, 86_400)
    assert {:error, :packet_stale} == EvidencePacket.verify(frozen, inventory, after_expiry)
  end

  test "failed or wrong-headword retrieval writes no source record", ctx do
    Req.Test.stub(CrowdEvidence, fn conn ->
      Req.Test.json(conn, %{"list" => [%{"word" => "other"}]})
    end)

    count = Repo.aggregate(DevilsDictionary.Sources.SourceRecord, :count)

    assert {:error, :no_exact_definition} =
             CrowdEvidence.fetch("love", [ctx.love.object_id],
               req_options: [plug: {Req.Test, CrowdEvidence}]
             )

    assert {:error, :meaning_mismatch} = CrowdEvidence.fetch("love", [ctx.oats.object_id])
    assert count == Repo.aggregate(DevilsDictionary.Sources.SourceRecord, :count)
  end

  test "fresh source restriction is reflected in display and packet eligibility", ctx do
    page = "love" |> Lexicon.lookup() |> WordPage.build(viewer: :public)
    now = DateTime.utc_now()
    inv = EvidenceInventory.for_page(page, now: now)
    {:ok, frozen} = EvidencePacket.build(inv, now: now)
    assert :ok == EvidencePacket.verify(frozen, inv, now)
    Repo.update!(Ecto.Changeset.change(ctx.sources["wiktionary"], active: false))
    current = EvidenceInventory.for_page(page, now: now)
    assert {:error, :packet_stale} == EvidencePacket.verify(frozen, current, now)
  end
end
