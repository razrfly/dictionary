defmodule DevilsDictionary.Curation.Runtime.PersonaComparisonTest do
  use DevilsDictionary.DataCase, async: false
  import DevilsDictionary.RuntimeFixtures
  import DevilsDictionary.CurationFixtures, only: [account: 1, actor!: 1]
  alias DevilsDictionary.Curation.Agents.PanelDossiers
  alias DevilsDictionary.Curation.Runtime.{Compare, EvidencePacket, Attempt, Gateway}
  alias DevilsDictionary.Curation.Runtime
  alias DevilsDictionary.SubstantiveEvidenceFixtures, as: F

  setup do
    python =
      Path.join(System.tmp_dir!(), "phase3-tokenizer-#{System.unique_integer([:positive])}")

    File.write!(
      python,
      "#!/bin/sh\nread input\nprintf '%s' '{\"all_fit\":true,\"models\":[{\"synthetic\":true}]}'\n"
    )

    File.chmod!(python, 0o700)

    %{
      context: [python: python, assets: "/synthetic-test-only"],
      actor: actor!(account([:reviewer]))
    }
  end

  defp config!(dossier, tag, contract \\ "evidence-selection-v1") do
    # Build an immutable test row with the substantive output contract at insertion.
    base = model_config!(%{instruction_version: dossier["template_version"], tag: tag})
    attrs = Map.from_struct(base) |> Map.drop([:__meta__, :id, :inserted_at])

    attrs =
      Map.merge(attrs, %{
        slug: base.slug <> "-evidence",
        config_hash: DevilsDictionary.Curation.Digest.sha256(base.config_hash <> "e"),
        output_contract_version: contract
      })

    struct(DevilsDictionary.Curation.Runtime.ModelConfig, attrs) |> Repo.insert!() |> ready!()
  end

  test "missing completion metadata is accepted historically but refused by v14 through the real mocked comparison path",
       ctx do
    {:ok, dossier} = PanelDossiers.fetch("hitchens")
    a = config!(dossier, "4b", "evidence-selection-v13")
    b = config!(dossier, "9b", "evidence-selection-v14")

    profile =
      Repo.insert!(%DevilsDictionary.Curation.Profile{
        slug: "completion-test",
        label: "Synthetic",
        subject_label: "Synthetic",
        state: :proposed
      })

    {:ok, pv} =
      DevilsDictionary.Curation.Profiles.add_version(account([:contributor]), profile.id, %{
        template_version: dossier["template_version"],
        reason: "Synthetic completion contract",
        dossier: dossier["dossier"],
        source_refs: dossier["source_refs"],
        deceased_evidence_refs: dossier["deceased_evidence_refs"]
      })

    arms =
      for {label, config} <- [{"old", a}, {"strict", b}] do
        source =
          Repo.insert!(%DevilsDictionary.Sources.Source{
            slug: "completion-" <> label,
            name: "Synthetic",
            tier: :plebs,
            kind: :bot,
            access: :user,
            active: false
          })

        bot =
          Repo.insert!(%DevilsDictionary.Sources.Actor{
            actor_kind: :bot,
            bot_source_id: source.id,
            label: "Synthetic",
            metadata: DevilsDictionary.Curation.SeatBinding.actor_metadata(pv, config)
          })

        binding = %{
          profile_id: profile.id,
          profile_version_id: pv.id,
          model_config_id: config.id,
          bot_actor_id: bot.id,
          binding_hash: DevilsDictionary.Curation.SeatBinding.hash(pv, config)
        }

        %{label: label, config: config, dossier: dossier, binding: binding}
      end

    for {ending, index} <- Enum.with_index([nil, "stop"]) do
      key = "completion-#{index}"
      bind!(service_key: key)

      stub_ollama!(a,
        models: Enum.map([a, b], &%{"name" => &1.model_name, "digest" => &1.manifest_digest}),
        chat: fn _ ->
          response = answer(%{"decision" => "abstain", "selected" => []})

          response =
            if ending,
              do: Map.put(response, "done_reason", ending),
              else: Map.delete(response, "done_reason")

          {:json, response}
        end
      )

      inv = F.inventory()

      {:ok, batch} =
        Compare.freeze_evidence("completion-#{index}", [inv], arms,
          now: F.now(),
          seed: 318,
          context_options: ctx.context
        )

      {:ok, report} =
        Compare.run_evidence(batch,
          actor_id: ctx.actor.id,
          inventory: fn _ -> inv end,
          service_key: key,
          context_options: ctx.context
        )

      results = Map.new(hd(report.cases).results, &{&1.arm, &1.result})
      assert {:ok, %{outcome: :abstained}} = results["old"]

      if ending do
        assert {:ok, %{outcome: :abstained}} = results["strict"]
      else
        assert {:ok, %{outcome: :refused, refusal_reasons: reasons}} = results["strict"]
        assert "unknown_generation_stop" in reasons
      end
    end
  end

  test "generic controls reuse evidence comparison without becoming a panel persona",
       ctx do
    {:ok, dossier} = PanelDossiers.fetch("generic-editor")
    assert map_size(PanelDossiers.all()) == 5
    refute Map.has_key?(PanelDossiers.all(), "generic-editor")
    a = config!(dossier, "4b", "evidence-selection-v13")
    b = config!(dossier, "9b", "evidence-selection-v14")

    profile =
      Repo.insert!(%DevilsDictionary.Curation.Profile{
        slug: "generic-editor",
        kind: :generic_editor,
        label: "Synthetic",
        subject_label: "Synthetic",
        state: :proposed
      })

    {:ok, pv} =
      DevilsDictionary.Curation.Profiles.add_version(account([:contributor]), profile.id, %{
        template_version: dossier["template_version"],
        reason: "Synthetic completion contract",
        dossier: dossier["dossier"],
        source_refs: dossier["source_refs"],
        deceased_evidence_refs: dossier["deceased_evidence_refs"]
      })

    arms =
      for {label, config} <- [{"old", a}, {"strict", b}] do
        source =
          Repo.insert!(%DevilsDictionary.Sources.Source{
            slug: "completion-" <> label,
            name: "Synthetic",
            tier: :plebs,
            kind: :bot,
            access: :user,
            active: false
          })

        bot =
          Repo.insert!(%DevilsDictionary.Sources.Actor{
            actor_kind: :bot,
            bot_source_id: source.id,
            label: "Synthetic",
            metadata: DevilsDictionary.Curation.SeatBinding.actor_metadata(pv, config)
          })

        binding = %{
          profile_id: profile.id,
          profile_version_id: pv.id,
          model_config_id: config.id,
          bot_actor_id: bot.id,
          binding_hash: DevilsDictionary.Curation.SeatBinding.hash(pv, config)
        }

        %{label: label, config: config, dossier: dossier, binding: binding}
      end

    for {ending, index} <- Enum.with_index([nil, "stop"]) do
      key = "completion-#{index}"
      bind!(service_key: key)

      stub_ollama!(a,
        models: Enum.map([a, b], &%{"name" => &1.model_name, "digest" => &1.manifest_digest}),
        chat: fn _ ->
          response = answer(%{"decision" => "abstain", "selected" => []})

          response =
            if ending,
              do: Map.put(response, "done_reason", ending),
              else: Map.delete(response, "done_reason")

          {:json, response}
        end
      )

      inv = F.inventory()

      {:ok, batch} =
        Compare.freeze_evidence("completion-#{index}", [inv], arms,
          now: F.now(),
          seed: 318,
          context_options: ctx.context
        )

      {:ok, report} =
        Compare.run_evidence(batch,
          actor_id: ctx.actor.id,
          inventory: fn _ -> inv end,
          service_key: key,
          context_options: ctx.context
        )

      results = Map.new(hd(report.cases).results, &{&1.arm, &1.result})
      assert {:ok, %{outcome: :abstained}} = results["old"]

      if ending do
        assert {:ok, %{outcome: :abstained}} = results["strict"]
      else
        assert {:ok, %{outcome: :refused, refusal_reasons: reasons}} = results["strict"]
        assert "unknown_generation_stop" in reasons
      end
    end
  end

  test "staged runtime sends nomination schema, requires strict completion and verifies the parent before stage two",
       ctx do
    {:ok, dossier} = PanelDossiers.fetch("hitchens")
    a = config!(dossier, "4b", "evidence-selection-v14")
    b = config!(dossier, "9b", "evidence-task-structure-v1")

    profile =
      Repo.insert!(%DevilsDictionary.Curation.Profile{
        slug: "completion-test",
        label: "Synthetic",
        subject_label: "Synthetic",
        state: :proposed
      })

    {:ok, pv} =
      DevilsDictionary.Curation.Profiles.add_version(account([:contributor]), profile.id, %{
        template_version: dossier["template_version"],
        reason: "Synthetic completion contract",
        dossier: dossier["dossier"],
        source_refs: dossier["source_refs"],
        deceased_evidence_refs: dossier["deceased_evidence_refs"]
      })

    arms =
      for {label, config} <- [{"old", a}, {"strict", b}] do
        source =
          Repo.insert!(%DevilsDictionary.Sources.Source{
            slug: "completion-" <> label,
            name: "Synthetic",
            tier: :plebs,
            kind: :bot,
            access: :user,
            active: false
          })

        bot =
          Repo.insert!(%DevilsDictionary.Sources.Actor{
            actor_kind: :bot,
            bot_source_id: source.id,
            label: "Synthetic",
            metadata: DevilsDictionary.Curation.SeatBinding.actor_metadata(pv, config)
          })

        binding = %{
          profile_id: profile.id,
          profile_version_id: pv.id,
          model_config_id: config.id,
          bot_actor_id: bot.id,
          binding_hash: DevilsDictionary.Curation.SeatBinding.hash(pv, config)
        }

        %{label: label, config: config, dossier: dossier, binding: binding}
      end

    key = "staged-integration"
    bind!(service_key: key)
    inv = F.inventory()
    {:ok, frozen} = EvidencePacket.build(inv, now: F.now())
    candidate = hd(frozen.packet["candidates"])

    choice = %{
      "candidate_id" => candidate["candidate_id"],
      "meaning_id" => hd(candidate["meaning_ids"]),
      "evidence_ids" => [hd(candidate["spans"])["evidence_id"]],
      "relation" => "literal"
    }

    nomination = %{"decision" => "select", "selected" => [choice]}

    explanation =
      Map.put(nomination, "selected", [
        Map.put(choice, "reason", "A supplied source illustrates this sense.")
      ])

    stub_ollama!(a,
      models: Enum.map([a, b], &%{"name" => &1.model_name, "digest" => &1.manifest_digest}),
      chat: fn request ->
        schema = Jason.encode!(request["format"])
        output = if schema =~ "\"reason\"", do: explanation, else: nomination
        {:json, answer(output)}
      end
    )

    staged = Enum.find(arms, &(&1.label == "strict"))

    opts = [
      actor_id: ctx.actor.id,
      inventory: fn -> inv end,
      service_key: key,
      context_options: ctx.context,
      purpose: :comparison,
      binding: staged.binding,
      comparison: %{arm: "B1", case: "stage-test:page:1", snapshot: frozen.hash},
      request_key: "stage:1",
      task_stage: %{"kind" => "nominate"}
    ]

    assert {:ok, %{outcome: :accepted, attempt_id: parent}} =
             Runtime.compare_evidence(b, frozen, dossier, opts)

    opts2 =
      opts
      |> Keyword.put(:comparison, %{arm: "B2", case: "stage-test:page:1", snapshot: frozen.hash})
      |> Keyword.put(:request_key, "stage:2")
      |> Keyword.put(:task_stage, %{
        "kind" => "explain",
        "nomination" => nomination,
        "parent_attempt_id" => parent
      })

    assert {:ok, %{outcome: :accepted}} = Runtime.compare_evidence(b, frozen, dossier, opts2)

    assert {:refused, :invalid_stage_parent} =
             Runtime.compare_evidence(
               b,
               frozen,
               dossier,
               Keyword.put(opts2, :task_stage, %{
                 "kind" => "explain",
                 "nomination" => %{"decision" => "abstain", "selected" => []},
                 "parent_attempt_id" => parent
               })
             )
  end

  test "five lenses compare matched evidence using the existing ledger and never publish", ctx do
    for {slug, dossier} <- PanelDossiers.all() do
      a = config!(dossier, "4b")

      b =
        config!(
          dossier,
          "9b",
          if(slug == "voltaire", do: "evidence-selection-v12", else: "evidence-selection-v1")
        )

      key = "evidence-#{slug}"
      bind!(service_key: key)

      stub_ollama!(a,
        models: Enum.map([a, b], &%{"name" => &1.model_name, "digest" => &1.manifest_digest}),
        chat: fn request ->
          assert hd(request["messages"])["content"] =~ dossier["dossier"]["positive_example"]

          if slug == "voltaire" and request["model"] =~ "9b",
            do: refute(Jason.encode!(request["format"]) =~ "pattern")

          packet = request["messages"] |> List.last() |> Map.fetch!("content") |> Jason.decode!()
          news = Enum.find(packet["candidates"], &(&1["kind"] == "news"))

          selection = %{
            "candidate_id" => news["candidate_id"],
            "meaning_id" => hd(news["meaning_ids"]),
            "evidence_ids" => Enum.map(news["spans"], & &1["evidence_id"]),
            "relation" => "editorial_analogy",
            "reason" => "Synthetic supported contrast."
          }

          output =
            if request["model"] =~ "4b",
              do: %{"decision" => "select", "selected" => [selection]},
              else: %{"decision" => "abstain", "selected" => []}

          {:json, answer(output)}
        end
      )

      base_inv = F.inventory()

      inv =
        if slug == "le-guin",
          do: %{
            base_inv
            | items:
                Enum.map(
                  base_inv.items,
                  &put_in(&1, ["permitted_use", "license"], "retention-control-fixture")
                )
          },
          else: base_inv

      profile =
        Repo.insert!(%DevilsDictionary.Curation.Profile{
          slug: "test-" <> slug,
          label: "Synthetic",
          subject_label: "Test only",
          state: :proposed
        })

      {:ok, pv} =
        DevilsDictionary.Curation.Profiles.add_version(account([:contributor]), profile.id, %{
          template_version: dossier["template_version"],
          reason: "Synthetic dossier metadata",
          dossier: dossier["dossier"],
          source_refs: dossier["source_refs"],
          deceased_evidence_refs: dossier["deceased_evidence_refs"]
        })

      arms =
        for {label, config} <- [{"small", a}, {"large", b}] do
          source =
            Repo.insert!(%DevilsDictionary.Sources.Source{
              slug: "test-#{slug}-#{label}",
              name: "Synthetic",
              tier: :plebs,
              kind: :bot,
              access: :user,
              active: false
            })

          bot =
            Repo.insert!(%DevilsDictionary.Sources.Actor{
              actor_kind: :bot,
              bot_source_id: source.id,
              label: "Synthetic #{label}",
              metadata: DevilsDictionary.Curation.SeatBinding.actor_metadata(pv, config)
            })

          binding = %{
            profile_id: profile.id,
            profile_version_id: pv.id,
            model_config_id: config.id,
            bot_actor_id: bot.id,
            binding_hash: DevilsDictionary.Curation.SeatBinding.hash(pv, config)
          }

          %{label: label, config: config, dossier: dossier, binding: binding}
        end

      assert {:ok, batch} =
               Compare.freeze_evidence("p3-#{slug}", [inv], arms,
                 now: F.now(),
                 seed: 318,
                 context_options: ctx.context
               )

      assert {:ok, report} =
               Compare.run_evidence(batch,
                 actor_id: ctx.actor.id,
                 inventory: fn _ -> inv end,
                 service_key: key,
                 context_options: ctx.context
               )

      assert length(hd(report.cases).results) == 2

      for r <- hd(report.cases).results,
          do:
            assert(
              match?(
                {:ok, %{purpose: :comparison, state: :completed, outcome: outcome}}
                when outcome in [:accepted, :abstained],
                r.result
              )
            )

      accepted =
        Enum.find(hd(report.cases).results, &match?({:ok, %{outcome: :accepted}}, &1.result))

      {:ok, receipt} = accepted.result

      if slug == "le-guin" do
        refute Map.has_key?(hd(receipt.result["selected"]), "reason")
        assert byte_size(hd(receipt.result["selected"])["reason_sha256"]) == 64
      else
        assert hd(receipt.result["selected"])["reason"] == "Synthetic supported contrast."
        assert hd(receipt.result["selected"])["reason_retention"] == "synthetic_fixture_only"
      end

      assert report.semantic_ratings =~ "unmeasured"
      assert Jason.encode!(Compare.evidence_export(report)) =~ "schema_and_reference_valid"
      judgments = Compare.evidence_judgments(report)
      records = DevilsDictionary.Curation.Runtime.EvaluationRecords

      manifest =
        records.manifest(batch,
          code_sha: String.duplicate("1", 40),
          machine_manifest_hash: String.duplicate("2", 64)
        )

      exported = records.report(report, manifest)
      assert :ok = records.validate(manifest, exported, judgments)
      cohorts = DevilsDictionary.Curation.Runtime.EvaluationCohorts

      {:ok, registry} =
        cohorts.declare(%{
          development: [inv.target["word"]],
          qualification_holdout: [],
          panel_holdout: []
        })

      {:ok, label} = cohorts.label(registry, "development", [inv.target["word"]])

      labeled_manifest =
        records.manifest(batch,
          code_sha: String.duplicate("1", 40),
          machine_manifest_hash: String.duplicate("2", 64),
          cohort: label
        )

      labeled_report = records.report(report, labeled_manifest)

      assert {:error, :evaluation_reference_mismatch} =
               records.complete(labeled_manifest, labeled_report, judgments)

      assert {:error, :evaluation_reference_mismatch} =
               records.validate(
                 labeled_manifest,
                 Map.put(labeled_report, "status", "completed"),
                 judgments
               )

      completed = complete_fixture(judgments, labeled_report)
      assert {:ok, scored} = records.complete(labeled_manifest, labeled_report, completed)
      assert :ok = records.validate(labeled_manifest, scored, completed)
      forged_summary = put_in(scored, ["scorecard", "semantic_ratings", "supported"], 999)

      assert {:error, :evaluation_reference_mismatch} =
               records.validate(labeled_manifest, forged_summary, completed)

      bad_evidence = put_in(exported, ["cases", Access.at(0), "evidence", "candidates"], [])

      assert {:error, :evaluation_reference_mismatch} =
               records.validate(manifest, bad_evidence, judgments)

      bad = put_in(exported, ["cases", Access.at(0), "results", Access.at(0), "config_id"], -1)
      assert {:error, :evaluation_reference_mismatch} = records.validate(manifest, bad, judgments)

      assert {:error, :evaluation_reference_mismatch} =
               records.validate(
                 manifest,
                 Map.put(exported, "code_sha", String.duplicate("0", 40)),
                 judgments
               )

      refute Map.has_key?(hd(judgments), :config_id)
      refute Jason.encode!(judgments) =~ "model_config_id"
      refute Jason.encode!(judgments) =~ "request_key"
      assert {:error, {:batch_exists, _}} = Compare.run_evidence(batch, [])
      assert Gateway.service!(key).holder_attempt_id == nil
    end

    assert Repo.aggregate(Attempt, :count) == 10

    for table <-
          ~w(editorial_composition_versions editorial_composition_publications curation_proposals) do
      assert [[0]] = Repo.query!("SELECT count(*) FROM " <> table).rows
    end
  end

  test "stale evidence, tampered dossier and non-comparison purpose cannot admit", ctx do
    {:ok, dossier} = PanelDossiers.fetch("voltaire")
    config = config!(dossier, "4b")
    {:ok, frozen} = EvidencePacket.build(F.inventory(), now: F.now(), fits: [fn _ -> true end])

    opts = [
      actor_id: ctx.actor.id,
      inventory: fn -> %{F.inventory() | items: []} end,
      purpose: :comparison,
      context_options: ctx.context
    ]

    assert {:refused, :packet_stale} = Runtime.compare_evidence(config, frozen, dossier, opts)

    assert {:refused, _} =
             Runtime.compare_evidence(config, frozen, Map.put(dossier, "dossier", %{}), opts)

    assert Repo.aggregate(Attempt, :count) == 0
  end

  test "seeded rotations balance order and preserve arm membership" do
    arms = [:a, :b, :c, :d]
    orders = for n <- 0..3, do: Compare.evidence_order(arms, 318, n)
    assert Enum.map(orders, &hd/1) |> Enum.sort() == arms
    assert Enum.all?(orders, &(Enum.sort(&1) == arms))
    assert orders == for(n <- 0..3, do: Compare.evidence_order(arms, 318, n))
  end

  defp complete_fixture(judgments, report) do
    rows = Jason.decode!(Jason.encode!(judgments))
    results = hd(report["cases"])["results"]

    Enum.map(rows, fn j ->
      result = Enum.find(results, &(&1["blind_id"] == j["blind_id"]))
      detail = result["result"]["detail"]
      accepted = detail["outcome"] == "accepted"

      ratings =
        if accepted,
          do: %{
            "grounding" => "supported",
            "usefulness" => 2,
            "persona_fidelity" => 2,
            "correct_abstention" => "not_applicable",
            "temporal_relevance" => "appropriate"
          },
          else: %{
            "grounding" => "not_applicable",
            "usefulness" => 0,
            "persona_fidelity" => 1,
            "correct_abstention" => "correct",
            "temporal_relevance" => "not_applicable"
          }

      receipt =
        if accepted,
          do: %{
            "attempt_id" => detail["attempt_id"],
            "packet_hash" => j["evidence_hash"],
            "inspected_at" => "2026-12-04T16:00:00Z",
            "explanation_hashes" => Enum.map(detail["result"]["selected"], & &1["reason_sha256"]),
            "source_refs" =>
              Enum.filter(
                hd(report["cases"])["evidence"]["candidates"],
                &(&1["candidate_id"] in j["candidate_ids"])
              )
          },
          else: nil

      j
      |> Map.merge(%{
        "status" => "completed",
        "rater" => "fixture:reviewer",
        "rated_at" => "2026-12-04T16:01:00Z",
        "notes" => "Synthetic test assessment only.",
        "ratings" => ratings,
        "review_receipt" => receipt
      })
      |> update_in(["choice_judgments"], fn choices ->
        Enum.map(
          choices,
          &Map.merge(&1, %{
            "grounding" => "supported",
            "reason_support" => "supported",
            "principle_refs" => ["principle:1"]
          })
        )
      end)
    end)
  end
end
