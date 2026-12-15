defmodule DevilsDictionary.PrivatePanel do
  @moduledoc "Closed, synthetic development case. No source or inference clients."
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
        stage: if(index == 1, do: :fixture, else: :planned)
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

  def ballot(name, packet) do
    {us, votes} =
      :timer.tc(fn ->
        Enum.zip_with(packet.sources, script(name), fn item, {choice, reason} ->
          %{id: item.id, relation: item.kind, decision: choice, reason: reason}
        end)
      end)

    {:memory, bytes} = Process.info(self(), :memory)

    %{
      persona: name,
      dossier: dossier(name),
      model: "script-v1",
      packet: fingerprint(packet),
      sense: packet.sense,
      votes: votes,
      latency_us: us,
      worker_bytes: bytes
    }
  end

  def decide(packet, ballots) do
    # Only the exact allowlisted fixture and complete, independent receipts can pass.
    valid =
      packet in [packet(), packet(:late)] and Enum.map(ballots, & &1.persona) == @seats and
        Enum.all?(ballots, fn b ->
          b.dossier == dossier(b.persona) and b.packet == fingerprint(packet) and
            b.model == "script-v1" and b.sense == packet.sense and
            Enum.map(b.votes, &{&1.id, &1.relation}) ==
              Enum.map(packet.sources, &{&1.id, &1.kind}) and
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
        selected: Enum.filter(packet.sources, &(counts[&1.id] >= 4))
      }
    else
      :invalid
    end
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
      case_id: "nepotism-v1",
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
