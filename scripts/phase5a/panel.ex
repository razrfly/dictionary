defmodule DevilsDictionary.PrivatePanel do
  @moduledoc "Synthetic ballots on a fixture or a frozen installed inventory."
  alias DevilsDictionary.PrivatePanel.Offline

  @pilot ~w(nepotism corruption hypocrisy scandal propaganda vanity greed ambition envy cowardice fame influence celebrity privilege fashion truth justice freedom morality wisdom war mercy promise distance gratitude)
  def pilot, do: @pilot

  def manifest do
    for {word, index} <- Enum.with_index(@pilot, 1) do
      %{
        word: word,
        order: index,
        cohort: :development,
        holdout_eligible: false,
        exposure: if(word in ~w(nepotism mercy distance), do: :known, else: :review_required),
        stage: if(index == 1, do: :offline_available, else: :planned)
      }
    end
  end

  @seats ["Voltaire", "Hitchens", "Bierce", "Le Guin", "Vonnegut"]
  def seats, do: @seats

  def packet(revision \\ :original) do
    %{
      sense: "family preference in appointments",
      lead:
        "Favoring relatives when distributing jobs or opportunities, especially through a position of power.",
      sources: [
        %{
          id: "A",
          kind: "Usage example",
          date: if(revision == :late, do: "2026-12-14", else: "2026-12-10"),
          text:
            "The director waived the interview requirement for her nephew and offered him the post."
        },
        %{
          id: "B",
          kind: "Satire",
          date: "2026-12-11",
          text: "The vacancy was open to everyone with the right grandmother."
        },
        %{
          id: "C",
          kind: "Contrast",
          date: "2026-12-12",
          text:
            "A friend receives a contract as a favor. Without a family tie, cronyism may fit better."
        }
      ],
      gaps: ["News · missing", "Quotation archive · expired, withheld"]
    }
  end

  def fingerprint(packet),
    do: :crypto.hash(:sha256, :erlang.term_to_binary(packet)) |> Base.encode16(case: :lower)

  # Columns correspond to A, B and C. Each script sees only the frozen case.
  defp script("Voltaire"),
    do: [
      {:yes, "The waived rule exposes the gap between equal opportunity and practice."},
      {:yes, "The absurd qualification makes inherited advantage visible."},
      {:no, "The contract shifts attention from the family exception."}
    ]

  defp script("Hitchens"),
    do: [
      {:yes,
       "The exception and the relationship are explicit. Kinship alone would prove little."},
      {:no, "The joke names no actual decision or rule."},
      {:yes, "A favor to a friend tests the limit of the accusation."}
    ]

  defp script("Bierce"),
    do: [
      {:yes, "One waived interview does the work of a sermon."},
      {:yes, "A pedigree becomes a job description in one line."},
      {:no, "The neighboring vice deserves its own entry."}
    ]

  defp script("Le Guin"),
    do: [
      {:yes, "The director controls who must pass through the interview."},
      {:no, "The joke leaves the excluded applicants unseen."},
      {:yes, "Changing the relationship changes the name we give the arrangement."}
    ]

  defp script("Vonnegut"),
    do: [
      {:abstain, "We never hear what happened to the other applicants."},
      {:yes, "The unlucky applicant cannot go home and change grandmothers."},
      {:abstain, "There is too little about the people affected by the contract."}
    ]

  defp dossier(name) do
    slug = name |> String.downcase() |> String.replace(" ", "-")
    {:ok, manifest} = DevilsDictionary.Curation.Agents.PanelDossiers.fetch(slug)
    %{slug: slug, hash: fingerprint(manifest), principle: hd(manifest["dossier"]["principles"])}
  end

  # These editorial examples are written for exact spans. New evidence gets no invented rationale.
  @roles %{
    "e7eacb97e71f49813967b8068f3d875907bc9e99594418cb61ee3ea0d7c29ac9" => :historical,
    "7882690e41f2e1b053db76365bf1509e2fae46ff665f83054f46f78b673aaaf1" => :brand,
    "07141a1bf1e07e5934a14ead2b0e14adb6f1e34d54222f6d4dfd9b1aa00b6179" => :reported,
    "6afff087df7604f569acdd91a229610089f5cfd093cf0dc533a760eda587f0dc" => :modern,
    "c06256739ba08a5042d8a5b81a78211ba4d883e25f2c4af2999d70051d375435" => :usage,
    "ef27cae58a29cd09d4bae46c6b3c95746af985a98e74a7b4718362a4d5fab0b3" => :wordnet
  }
  defp choices("Voltaire"),
    do: %{
      historical:
        {:yes, "The narrow focus on nephews makes the grandmother in the lead a useful surprise."},
      brand:
        {:yes,
         "Brand loyalty borrows the language of family privilege. Keep the analogy explicit."},
      modern:
        {:yes, "The contrast between relationship and ability exposes the pretense of merit."},
      usage: {:yes, "The promise of advancement makes the implied criticism audible."},
      wordnet: {:no, "The example of jobs adds less than the explicit test of ability."}
    }

  defp choices("Hitchens"),
    do: %{
      historical: {:yes, "The dated definition documents a narrower use of the word."},
      brand: {:no, "A metaphor about incumbents cannot establish family preference."},
      modern: {:yes, "The narrow and broad readings are explicitly separated."},
      usage: {:no, "Connections alone do not identify a relative or a decision maker."},
      wordnet: {:yes, "It identifies who holds power and gives a concrete hiring context."}
    }

  defp choices("Bierce"),
    do: %{
      historical: {:yes, "The short gloss puts nephews beside the grandmother of the lead."},
      brand: {:no, "The retail metaphor takes too long to reach the word."},
      modern: {:no, "The shorter jobs gloss leaves the satire room."},
      usage: {:yes, "The phrase about connections lets the euphemism do the work."},
      wordnet: {:yes, "Jobs make the favor concrete in a few words."}
    }

  defp choices("Le Guin"),
    do: %{
      historical: {:no, "The narrow family role obscures the wider question of access."},
      brand: {:yes, "The passage shifts attention to who has access to display space."},
      modern:
        {:yes,
         "Readers can see how the circle of beneficiaries widens from relatives to friends."},
      usage: {:yes, "Addressing the reader as a beneficiary changes the point of view."},
      wordnet: {:yes, "The people with power to grant jobs are named as a group."}
    }

  defp choices("Vonnegut"),
    do: %{
      historical: {:abstain, "The short gloss leaves the consequences unstated."},
      brand: {:yes, "The analogy gives a losing product a place in a family story."},
      modern:
        {:yes, "The contrast with ability makes the human cost of being passed over legible."},
      usage:
        {:yes,
         "The cheerful advice about connections reads like an unfair rule for getting ahead."},
      wordnet: {:no, "The example names a job but gives no individual perspective."}
    }

  defp responses(name, %{mode: :offline} = packet) do
    for item <- packet.sources do
      case @roles[item.envelope["evidence_sha256"]] do
        :reported ->
          {:abstain,
           "This is a reported accusation. Preserve the attribution without using a person as an example of wrongdoing."}

        nil ->
          case item.envelope["source"] do
            "guardian" ->
              {:abstain,
               "Dated reporting is available for inspection. No reviewed script supports a claim about the people it mentions."}

            "urban-dictionary" ->
              {:abstain,
               "Individual contributor wording is available as usage evidence. No script is pinned to this observation."}

            _ ->
              {:abstain, "No synthetic assessment is pinned to this revision."}
          end

        role ->
          Map.fetch!(choices(name), role)
      end
    end
  end

  defp responses(name, _), do: script(name)

  defp reference(item),
    do: %{
      id: item.id,
      relation: item.kind,
      meaning: item[:meaning],
      evidence_id: item[:evidence_id],
      evidence_ids: for(span <- get_in(item, [:envelope, "spans"]) || [], do: span["evidence_id"])
    }

  defp valid_packet?(%{mode: :offline} = p), do: Offline.valid?(p)
  defp valid_packet?(p), do: p in [packet(), packet(:late)]

  defp script_version(%{fresh: true}), do: "fresh-script-v1"
  defp script_version(%{mode: :offline}), do: "offline-script-v1"
  defp script_version(_), do: "script-v1"

  def ballot(name, packet) do
    {us, votes} =
      :timer.tc(fn ->
        Enum.zip_with(packet.sources, responses(name, packet), fn item, {choice, reason} ->
          Map.merge(reference(item), %{decision: choice, reason: reason})
        end)
      end)

    {:memory, bytes} = Process.info(self(), :memory)

    %{
      persona: name,
      dossier: dossier(name),
      model: script_version(packet),
      packet: fingerprint(packet),
      sense: packet.sense,
      votes: votes,
      latency_us: us,
      worker_bytes: bytes
    }
  end

  def decide(packet, ballots) do
    # Reject incomplete panels, mismatched evidence and attempts to vote on the lead.
    valid =
      valid_packet?(packet) and Enum.map(ballots, & &1.persona) == @seats and
        Enum.all?(ballots, fn b ->
          b.dossier == dossier(b.persona) and b.packet == fingerprint(packet) and
            b.model == script_version(packet) and b.sense == packet.sense and
            Enum.map(
              b.votes,
              &Map.take(&1, [:id, :relation, :meaning, :evidence_id, :evidence_ids])
            ) ==
              Enum.map(packet.sources, &reference/1) and
            Enum.all?(b.votes, fn vote ->
              vote.decision in [:yes, :no, :abstain] and is_binary(vote.reason) and
                String.trim(vote.reason) != ""
            end)
        end)

    if valid do
      counts =
        for item <- packet.sources, into: %{} do
          {item.id,
           Enum.count(ballots, fn b ->
             Enum.any?(b.votes, &(&1.id == item.id and &1.decision == :yes))
           end)}
        end

      %{
        ballots: ballots,
        counts: counts,
        selected:
          packet.sources
          |> Enum.filter(&(counts[&1.id] >= 4))
          |> Enum.sort_by(&counts[&1.id], :desc)
          |> Enum.reduce([], fn item, acc ->
            limit = if item.kind in ["example", "quotation"], do: 2, else: 1
            if Enum.count(acc, &(&1.kind == item.kind)) < limit, do: acc ++ [item], else: acc
          end)
      }
    else
      :invalid
    end
  rescue
    _ in [KeyError, BadMapError, Protocol.UndefinedError, MatchError, ArgumentError] -> :invalid
  end
end

defmodule DevilsDictionary.PrivatePanel.Benchmark do
  @moduledoc """
  One matched development run. External reviewers supply optional scores by
  persona or "Panel". Binary metrics are 0/1, fidelity is 0..2. Missing scores
  have zero observations. Worker memory is a snapshot, not model peak RSS.
  """
  def report(run, ratings \\ %{}) do
    rows =
      for b <- run.ballots do
        ids = for %{decision: :yes, id: id} <- b.votes, do: id

        %{
          persona: b.persona,
          dossier: b.dossier.hash,
          model: b.model,
          packet: b.packet,
          slate: ids,
          candidates: length(b.votes),
          abstentions: Enum.count(b.votes, &(&1.decision == :abstain)),
          retained: Enum.count(run.selected, &(&1.id in ids)),
          latency_us: b.latency_us,
          worker_bytes: b.worker_bytes,
          scores: scores(ratings, b.persona)
        }
      end

    %{
      case_id:
        cond do
          run.packet[:fresh] -> "nepotism-fresh-v1"
          run.packet[:mode] == :offline -> "nepotism-offline-v1"
          true -> "nepotism-v1"
        end,
      seats: rows,
      panel: scores(ratings, "Panel"),
      distinct_slates: length(Enum.uniq_by(rows, & &1.slate)),
      proposed: Enum.sum(Enum.map(rows, &length(&1.slate))),
      candidates: length(run.packet.sources),
      gaps: run.packet.gaps,
      accepted: length(run.selected),
      latency_us: run.elapsed_us,
      simulated_units: 5,
      inference_usd: 0,
      swap: nil
    }
  end

  defp scores(ratings, key) do
    for metric <- [:usefulness, :factual_support, :persona_fidelity, :human_acceptance],
        into: %{} do
      max_score = if metric == :persona_fidelity, do: 2, else: 1

      score =
        case get_in(ratings, [key, metric]) do
          nil -> %{value: nil, n: 0}
          n when is_integer(n) and n >= 0 and n <= max_score -> %{value: n, n: 1}
          _ -> raise ArgumentError, "invalid score for #{metric}"
        end

      {metric, score}
    end
  end
end
