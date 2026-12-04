defmodule DevilsDictionaryWeb.EvidenceMaterials do
  @moduledoc "The same substantive inventory and eligibility used by the opt-in packet."
  use Phoenix.Component
  alias DevilsDictionary.Curation.Evidence

  attr :inventory, :map, required: true
  attr :now, :any, required: true

  def panel(assigns) do
    ids = Enum.map(assigns.inventory.meanings, & &1["meaning_id"])

    omissions =
      case DevilsDictionary.Curation.Runtime.EvidencePacket.build(assigns.inventory,
             now: assigns.now
           ) do
        {:ok, preview} ->
          Map.new(preview.packet["omitted"], &{&1["candidate_id"], &1["reason"]})

        {:error, reason} ->
          Map.new(assigns.inventory.items, &{&1["candidate_id"], Atom.to_string(reason)})
      end

    rows =
      Enum.map(assigns.inventory.items, fn e ->
        %{
          evidence: e,
          display: Evidence.status(e, ids, assigns.now, :display),
          model: Map.get(omissions, e["candidate_id"], "ok")
        }
      end)

    assigns = assign(assigns, :rows, rows)

    ~H"""
    <section id="substantive-evidence" class="border-t border-mist-950/10 py-6 dark:border-white/10">
      <h2 class="font-display text-2xl">Evidence and source passages</h2>
      <p class="my-3 max-w-[70ch] text-sm text-mist-600">
        Source passages support particular meanings. They are source material, not editorial judgments.
        Urban Dictionary is preferred for contemporary crowd definitions; Wiktionary remains available.
      </p>
      <p class="my-2 text-sm text-mist-600" id="evidence-preview-status">
        Bounded evidence preview. Model context has not been measured here; a final packet may omit more material.
      </p>
      <p :if={@rows == []} id="evidence-empty">No substantive source passages are loaded.</p>
      <article
        :for={row <- @rows}
        id={"evidence-" <> row.evidence["candidate_id"]}
        class="my-4 max-w-[70ch] wrap-anywhere border-l-2 border-mist-950/10 pl-4"
        data-packet-status={row.model}
      >
        <h3 class="font-medium">{row.evidence["source"]} · {row.evidence["kind"]}</h3>
        <%= if row.display == "ok" do %>
          <blockquote
            :for={span <- row.evidence["spans"]}
            class="my-2 whitespace-pre-wrap text-base/7"
          >
            {span["text"]}
          </blockquote>
          <p class="text-sm">{row.evidence["attribution"]}</p>
          <p class="text-sm">{row.evidence["permitted_use"]["text_attribution"]}</p>
          <a
            :if={Evidence.safe_url?(row.evidence["permitted_use"]["license_url"])}
            href={row.evidence["permitted_use"]["license_url"]}
            class="mr-3 text-sm underline"
          >
            {row.evidence["permitted_use"]["license"]}
          </a>
          <a
            :if={Evidence.safe_url?(row.evidence["source_url"])}
            href={row.evidence["source_url"]}
            rel="noreferrer noopener"
            class="text-sm underline underline-offset-4"
          >Original source</a>
        <% else %>
          <p class="text-sm">Passage unavailable: {label(row.display)}.</p>
        <% end %>
        <p class="mt-1 text-sm text-mist-600">
          Published: {row.evidence["published_at"] || "not supplied"} ·
          Observed: {row.evidence["observed_at"]} ·
          Expires: {row.evidence["expires_at"] || "corpus revision"}
        </p>
        <p class="mt-1 text-sm" data-evidence-eligibility>
          Model evidence: {label(row.model)}
        </p>
        <details :if={row.display == "ok"} class="mt-2 text-sm">
          <summary class="cursor-pointer">Meaning and evidence reference</summary>
          <p :for={id <- row.evidence["meaning_ids"]}>
            {if String.starts_with?(id, "lexeme:"),
              do: "Word-level usage; not a particular sense: ",
              else: "Meaning: "}
            {meaning_label(@inventory, id)}
          </p>
          <p :for={span <- row.evidence["spans"]}>Evidence reference: {span["evidence_id"]}</p>
        </details>
      </article>
      <details id="evidence-provider-gaps" class="my-3 text-sm">
        <summary class="cursor-pointer">Source availability</summary>
        <p :for={provider <- @inventory.provider_statuses}>
          {provider["source"]}: {label(provider["status"])}
          <span :if={provider["reason"]}> — {label(provider["reason"])}</span>
          <span :if={provider["retry_after"]}> · Retry after {provider["retry_after"]}</span>
        </p>
      </details>
    </section>
    """
  end

  defp label("ok"), do: "eligible"
  defp label(reason), do: String.replace(reason, "_", " ")

  defp meaning_label(inventory, id),
    do:
      Enum.find_value(inventory.meanings, id, fn m -> if m["meaning_id"] == id, do: m["label"] end)
end
