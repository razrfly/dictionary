defmodule DevilsDictionary.Sources.EvidenceFetch do
  use Ecto.Schema

  schema "evidence_fetches" do
    field :source_id, :integer
    field :scope_key, :string
    field :kind, :string
    field :term, :string
    field :lexeme_ids, {:array, :integer}
    field :state, :string
    field :generation, :integer, default: 1
    field :lease_until, :utc_datetime_usec
    field :retry_after, :utc_datetime_usec
    field :source_record_id, :integer
    field :outcome, :string
    field :summary, :map, default: %{}
    timestamps(type: :utc_datetime_usec)
  end
end
