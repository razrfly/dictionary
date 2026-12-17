defmodule DevilsDictionary.PrivatePilot do
  @moduledoc """
  Manual development only. No service startup, qualification, publication or web entry point.
  Full passages and validated reasons live only in memory.
  """
  alias DevilsDictionary.Curation.{Digest, Profiles, ProfileVersion, Runtime, SeatBinding}
  alias DevilsDictionary.Curation.Agents.PanelDossiers
  alias Runtime.{ContextChecks, EvidencePacket, ModelConfig, Ollama}
  alias DevilsDictionary.Sources.{Source, Actor}
  alias DevilsDictionary.Repo

  @names ~w(voltaire hitchens bierce le-guin vonnegut)
  def names, do: @names

  def bind!(author, configs), do: bind!(author, configs, @names)

  def control!(author, config) do
    alias DevilsDictionary.Curation.Profile

    Profiles.generic_editor() ||
      Repo.insert!(%Profile{
        slug: "generic-editor",
        label: "Generic editor",
        subject_label: "none",
        kind: :generic_editor,
        state: :proposed
      })

    [seat] = bind!(author, [config], ["generic-editor"])
    seat
  end

  defp bind!(author, configs, names) do
    profiles = Map.new(Profiles.seed_proposed!(), &{&1.slug, &1})

    profiles = Map.put(profiles, "generic-editor", Profiles.generic_editor())

    seats =
      for slug <- names do
        {:ok, d} = PanelDossiers.fetch(slug)
        p = Map.fetch!(profiles, slug)
        :proposed = p.state

        v =
          Repo.get_by(ProfileVersion, profile_id: p.id, manifest_hash: PanelDossiers.hash(d)) ||
            case Profiles.add_version(author, p.id, %{
                   dossier: d["dossier"],
                   source_refs: d["source_refs"],
                   deceased_evidence_refs: d["deceased_evidence_refs"],
                   template_version: d["template_version"],
                   reason: "Private 4B.1 development only"
                 }) do
              {:ok, version} -> version
            end

        c = Enum.find(configs, &(&1.instruction_version == d["template_version"]))
        hash = SeatBinding.hash(v, c)
        key = "pilot-" <> String.slice(hash, 0, 20)

        src =
          Repo.get_by(Source, slug: key) ||
            Repo.insert!(%Source{
              slug: key,
              name: key,
              tier: :plebs,
              kind: :bot,
              access: :user,
              active: false
            })

        false = src.active

        actor =
          Repo.get_by(Actor, bot_source_id: src.id, actor_kind: :bot) ||
            Repo.insert!(%Actor{
              actor_kind: :bot,
              bot_source_id: src.id,
              label: "Private development " <> slug,
              metadata: SeatBinding.actor_metadata(v, c)
            })

        binding = %{
          profile_id: p.id,
          profile_version_id: v.id,
          bot_actor_id: actor.id,
          model_config_id: c.id,
          binding_hash: hash
        }

        %{slug: slug, binding: binding, dossier: d, config: c}
      end

    check!(seats)
    seats
  end

  def check!(seats) do
    case Enum.map(seats, & &1.slug) do
      ["generic-editor"] ->
        true = SeatBinding.valid?(hd(seats).binding)

      @names ->
        :ok = SeatBinding.validate_members(Enum.map(seats, & &1.binding))

      all ->
        true = all == @names ++ ["generic-editor"]
        {panel, [control]} = Enum.split(seats, 5)
        :ok = check!(panel)
        :ok = check!([control])
    end

    for s <- seats do
      true = PanelDossiers.fetch(s.slug) == {:ok, s.dossier}
      true = SeatBinding.dossier_matches?(s.binding, s.dossier)

      true =
        s.binding.model_config_id == s.config.id and
          Repo.get!(ModelConfig, s.config.id) == s.config
    end

    :ok
  end

  def inventory!(%{fresh: true, sense: "English · nepotism"} = page, label) do
    true = DevilsDictionary.PrivatePanel.Offline.valid?(page)
    [_ | _] = items = Enum.map(page.sources, & &1.envelope)
    ids = Enum.uniq(Enum.flat_map(items, & &1["meaning_ids"]))

    %{
      target: %{
        "word" => "nepotism",
        "language" => "en",
        "fixed_lead_id" => page.lead_record.id,
        "lead_hash" => Digest.term(page.lead_record.envelope)
      },
      meanings: Enum.map(ids, &%{"meaning_id" => &1, "label" => label.(&1)}),
      items: items,
      provider_statuses: []
    }
  end

  def freeze!(inv, seats, context, now) do
    check!(seats)
    packet = fn messages -> List.last(messages).content |> Jason.decode!() end

    opts =
      Keyword.merge(context,
        now: now,
        format: fn c, m -> Runtime.task_schema(packet.(m), c.output_contract_version, nil) end,
        messages: fn c, m ->
          s = Enum.find(seats, &(&1.config.id == c.id))
          Runtime.evidence_messages(packet.(m), s.dossier, c.output_contract_version)
        end
      )

    {:ok, frozen} = ContextChecks.prepare(inv, Enum.map(seats, & &1.config), opts)
    true = frozen.context_receipt["all_fit"]
    plan = seal!(inv, seats, frozen)

    true =
      Enum.map(plan.bindings, & &1.request) ==
        Enum.map(frozen.context_receipt["models"], & &1["wire_sha256"])

    plan
  end

  def seal!(inv, seats, frozen) do
    %{"word" => word, "language" => "en", "fixed_lead_id" => lead} = inv.target
    true = word in DevilsDictionary.PrivatePanel.pilot()
    [_ | _] = items = frozen.packet["candidates"]
    true = Enum.all?(items, &(&1["candidate_id"] != lead))
    :ok = EvidencePacket.verify(frozen, inv, DateTime.utc_now())

    bindings =
      for s <- seats do
        c = s.config
        messages = Runtime.evidence_messages(frozen, s.dossier, c.output_contract_version)
        schema = Runtime.task_schema(frozen, c.output_contract_version, nil)
        request = Ollama.request_body(c, messages, schema)

        %{
          persona: s.slug,
          binding: s.binding,
          model: c.model_name,
          config: c.config_hash,
          dossier: PanelDossiers.hash(s.dossier),
          prompt: Digest.term(messages),
          request: Digest.sha256(Jason.encode!(request))
        }
      end

    # Re-freezing the same evidence at a different time cannot buy another attempt.
    id = Digest.term([inv, Enum.map(bindings, & &1.binding)])
    %{id: id, inventory_hash: Digest.term(inv), bindings: bindings, frozen: frozen, seats: seats}
  end
end
