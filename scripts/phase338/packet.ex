defmodule DevilsDictionary.Preview338.Packet do
  @moduledoc "Authored examples for a private, deterministic exercise. No provider or model IO."
  alias DevilsDictionary.Curation.{Digest, Evidence}
  alias DevilsDictionary.Curation.Agents.PanelDossiers
  alias DevilsDictionary.PrivatePilot.Offline337, as: Vote

  @items [
    {"d", "definition", "Desk dictionary",
     "The knack of discovering something valuable or delightful while looking for something else."},
    {"a", "example", "Archive notebook",
     "Looking for a rent receipt, Ada found a recipe in her grandmother’s handwriting. By Sunday the whole family was making it again."},
    {"b", "example", "Field notebook",
     "A botanist searching for a lost pencil spotted a tiny orchid missing from the island’s records for decades."},
    {"c", "quotation", "Fictional research diary",
     "Chance left the wrong slide under my lens. Curiosity kept me there."},
    {"e", "example", "Usage notebook", "By pure luck, he won the raffle."}
  ]
  def items, do: @items
  def word, do: "serendipity"
  def seats, do: Vote.seats() ++ ["generic-editor"]

  # The sixth row is an independent control. It never counts towards the quorum.
  # Each adapter knows only its own seat and the common evidence packet.
  @atlas %{
    "voltaire" => ~w(core context contrast precision irrelevant),
    "bierce" => ~w(core repetitive precision contrast irrelevant),
    "vonnegut" => ~w(core context unclear contrast irrelevant),
    "generic-editor" => ~w(core example example unclear irrelevant)
  }
  @reed %{
    "hitchens" => ~w(core example precision insufficient irrelevant),
    "le-guin" => ~w(core context example precision ambiguous)
  }
  def bind(models) do
    for seat <- seats() do
      {:ok, dossier} = PanelDossiers.fetch(seat)
      key = if Map.has_key?(@atlas, seat), do: "atlas", else: "reed"
      m = Map.fetch!(models, key)

      %{
        "seat" => seat,
        "adapter" => key,
        "model" => m.id,
        "artifact" => m.manifest_digest,
        "dossier" => Digest.term(dossier),
        "policy" => "panel_v1/fixture-1"
      }
    end
  end

  def freeze(state, now) do
    items =
      for {id, kind, credit, text} <- @items, into: %{} do
        attrs = %{
          "candidate_id" => id,
          "revision" => %{
            "item" => id,
            "revision" => state["revision"],
            "sense" => state["sense"]
          },
          "source" => "fixture-#{id}",
          "source_url" => "https://example.org/fixture/#{id}",
          "attribution" => credit,
          "kind" => kind,
          "status" => "ok",
          "meaning_ids" => ["discovery"],
          "observed_at" => state["observed"],
          "expires_at" => state["expiry"],
          "permitted_use" => %{"display" => id not in state["withdrawn"], "model_input" => true}
        }

        {id, Evidence.project(attrs, %{"body" => text}, [["body"]])}
      end

    facts =
      Map.new(items, fn {id, i} ->
        {Digest.term(i),
         %{
           "source" => i["source"],
           "scope" => "discovery",
           "date" => nil,
           "claim" => hd(i["spans"])["sha256"],
           "quotation" => if(id == "c", do: hd(i["spans"])["sha256"]),
           "relation" => if(id == "c", do: "attributed", else: "literal")
         }}
      end)

    p = %{
      items: items,
      facts: facts,
      primary: "d",
      lead: "heading",
      word: word(),
      links: [],
      meanings: ["discovery"]
    }

    if Enum.all?(items, fn {_, i} -> Evidence.status(i, p.meanings, now) == "ok" end), do: p
  end

  def ballot(binding, p) do
    adapter =
      case binding["adapter"] do
        "atlas" -> @atlas
        "reed" -> @reed
      end

    reasons = Map.fetch!(adapter, binding["seat"])

    Enum.zip_with(@items, reasons, fn {id, _, _, _}, reason ->
      key = Digest.term(Map.fetch!(p.items, id))

      vote =
        cond do
          reason in ~w(unclear insufficient ambiguous) -> "abstain"
          reason in ~w(irrelevant repetitive) -> "no"
          true -> "yes"
        end

      %{
        "id" => id,
        "vote" => vote,
        "reason" => reason,
        "binding" => key,
        "facts" => if(vote == "yes", do: p.facts[key])
      }
    end)
  end

  def decide(p, rows, now) do
    result = Vote.evaluate(p, rows, now)

    with %{
           stop: false,
           panel: %{status: :complete, selected: [_ | _]},
           generic: %{status: :complete}
         } <- result,
         true <-
           Enum.all?([result.panel, result.generic], fn arm ->
             Enum.all?(arm.seats, fn {_, s} ->
               Enum.all?(s.rows, &match?({:valid, _}, &1.result))
             end)
           end) do
      {:ok, result}
    else
      _ -> {:error, :blocked}
    end
  end
end
