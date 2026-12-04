defmodule DevilsDictionary.Curation.Phase3BindingsTest do
  use DevilsDictionary.DataCase, async: false
  import DevilsDictionary.CurationFixtures
  import DevilsDictionary.RuntimeFixtures

  alias DevilsDictionary.Curation.{
    Configurations,
    Profiles,
    Profile,
    ProfileVersion,
    SeatBinding,
    Digest
  }

  alias DevilsDictionary.Curation.Agents.PanelDossiers
  alias DevilsDictionary.Sources.{Source, Actor}

  test "five immutable bindings support shared artifacts, new model history and actor fences" do
    reviewer = account([:reviewer])
    author = account([:contributor])
    %{configuration: configuration} = Configurations.seed!()

    members =
      for n <- 1..5 do
        p =
          Repo.insert!(%Profile{
            slug: "test-seat-#{n}",
            label: "Synthetic seat #{n}",
            subject_label: "Test only",
            state: :proposed
          })

        {:ok, v} =
          Profiles.add_version(author, p.id, %{
            template_version: "test-v1",
            reason: "synthetic",
            source_refs: [%{"ref" => "test:source"}],
            deceased_evidence_refs: [%{"ref" => "test:deceased"}]
          })

        config = model_config!(%{instruction_version: "test-v1"})

        source =
          Repo.insert!(%Source{
            slug: "test-seat-bot-#{n}",
            name: "Test bot",
            tier: :plebs,
            kind: :bot,
            access: :user,
            active: false
          })

        bot =
          Repo.insert!(%Actor{
            actor_kind: :bot,
            bot_source_id: source.id,
            label: "test-v1 · #{config.slug}",
            metadata: SeatBinding.actor_metadata(v, config)
          })

        {:ok, _} = Profiles.admit(reviewer, p.id, v.id, reason: "synthetic", bot_actor_id: bot.id)

        %{
          profile_id: p.id,
          profile_version_id: v.id,
          model_config_id: config.id,
          bot_actor_id: bot.id,
          binding_hash: SeatBinding.hash(v, config)
        }
      end

    assert :ok = SeatBinding.validate_members(members)

    assert {:ok, old} =
             Configurations.create_version(reviewer, configuration.id, %{
               reason: "bound draft",
               members: members
             })

    settle!()
    assert old.manifest["mode"] == "manual"
    refute Repo.reload!(configuration).editor_enabled_version_id
    assert length(old.manifest["roster"]) == 5

    assert {:error, :five_distinct_bound_seats_required} =
             SeatBinding.validate_members(tl(members))

    assert {:error, :incompatible_seat_binding} =
             SeatBinding.validate_members([
               %{hd(members) | binding_hash: String.duplicate("0", 64)} | tl(members)
             ])

    {:ok, empty} =
      Configurations.create_version(reviewer, configuration.id, %{
        reason: "SQL guard fixture",
        max_highlights: 2
      })

    settle!()
    m = hd(members)

    assert {:refused, :integrity_constraint_violation, _} =
             refused(fn ->
               Repo.query!(
                 "INSERT INTO curation_configuration_members(configuration_version_id,profile_id,profile_version_id,slot,voting_weight,model_config_id,bot_actor_id,binding_hash) VALUES ($1,$2,$3,1,1,$4,$5,NULL)",
                 [empty.id, m.profile_id, m.profile_version_id, m.model_config_id, m.bot_actor_id]
               )
             end)

    assert {:refused, :integrity_constraint_violation, _} =
             refused(fn ->
               Repo.query!(
                 "INSERT INTO curation_configuration_members(configuration_version_id,profile_id,profile_version_id,slot,voting_weight,model_config_id,bot_actor_id,binding_hash) VALUES ($1,$2,$3,1,1,$4,$5,$6)",
                 [
                   empty.id,
                   m.profile_id,
                   m.profile_version_id,
                   m.model_config_id,
                   m.bot_actor_id,
                   String.duplicate("0", 64)
                 ]
               )
             end)

    first = hd(members)
    pv = Repo.get!(ProfileVersion, first.profile_version_id)
    changed = model_config!(%{instruction_version: "test-v1", tag: "9b"})

    source =
      Repo.insert!(%Source{
        slug: "test-replacement",
        name: "Test replacement",
        tier: :plebs,
        kind: :bot,
        access: :user,
        active: false
      })

    actor =
      Repo.insert!(%Actor{
        actor_kind: :bot,
        bot_source_id: source.id,
        label: "test-v1 · #{changed.slug}",
        metadata: SeatBinding.actor_metadata(pv, changed)
      })

    replacement = %{
      first
      | model_config_id: changed.id,
        bot_actor_id: actor.id,
        binding_hash: SeatBinding.hash(pv, changed)
    }

    assert {:ok, new} =
             Configurations.create_version(reviewer, configuration.id, %{
               reason: "new artifact",
               members: [replacement | tl(members)]
             })

    settle!()
    refute old.roster_hash == new.roster_hash
    assert Repo.reload!(old).manifest == old.manifest

    assert refused(fn ->
             Repo.query!("UPDATE actors SET label = 'renamed' WHERE id = $1", [first.bot_actor_id])
           end)

    assert refused(fn ->
             Repo.query!(
               "UPDATE curation_configuration_members SET binding_hash = $1 WHERE configuration_version_id = $2",
               [String.duplicate("0", 64), old.id]
             )
           end)
  end

  test "legacy roster hashes keep their byte contract; all five dossiers have sourced limits" do
    seats = [%{slot: 1, profile_id: 2, profile_version_id: 3, voting_weight: 1}]
    assert Digest.roster_hash(seats) == Digest.sha256("1:2:3:1")

    assert Map.keys(PanelDossiers.all()) |> Enum.sort() ==
             ~w(bierce hitchens le-guin voltaire vonnegut)

    for {slug, m} <- PanelDossiers.all() do
      assert m["slug"] == slug
      assert [_ | _] = m["source_refs"]
      assert [_ | _] = m["deceased_evidence_refs"]

      for key <-
            ~w(disclosure selection positive_example negative_example abstention voice_constraint),
          do: assert(is_binary(m["dossier"][key]))

      assert length(m["dossier"]["principles"]) >= 3
      assert length(m["dossier"]["blind_spots"]) >= 2
      assert byte_size(PanelDossiers.hash(m)) == 64
    end
  end
end
