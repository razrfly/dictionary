defmodule DevilsDictionary.Repo.Migrations.CreateEvidenceFetchesAndLinkAttempts do
  use Ecto.Migration

  def change do
    create table(:evidence_fetches) do
      add :source_id, references(:sources), null: false
      add :scope_key, :text, null: false
      add :kind, :text, null: false
      add :term, :text, null: false
      add :lexeme_ids, {:array, :bigint}, null: false
      add :state, :text, null: false
      add :generation, :integer, null: false, default: 1
      add :lease_until, :utc_datetime_usec
      add :retry_after, :utc_datetime_usec
      add :source_record_id, :bigint
      add :outcome, :text
      add :summary, :map, null: false, default: %{}
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:evidence_fetches, [:source_id, :scope_key])
    create index(:evidence_fetches, [:state, :lease_until])

    create table(:evidence_request_attempts) do
      add :fetch_id, references(:evidence_fetches), null: false
      add :source_id, references(:sources), null: false
      add :stage, :text, null: false
      add :attempted_at, :utc_datetime_usec, null: false
    end

    create index(:evidence_request_attempts, [:source_id, :attempted_at])

    create table(:lexeme_link_attempts, primary_key: false) do
      add :lexeme_id, references(:lexemes, column: :object_id), primary_key: true
      add :attempted_at, :utc_datetime_usec, null: false
      add :outcome, :text, null: false
      add :qids_fetched, :integer, null: false, default: 0
      add :links_written, :integer, null: false, default: 0
      add :retry_after, :utc_datetime_usec
      add :fetch_id, references(:evidence_fetches)
    end

    create constraint(:evidence_fetches, :evidence_fetch_state,
             check: "state IN ('queued','running','succeeded','empty','deferred','failed')"
           )

    create constraint(:lexeme_link_attempts, :lexeme_link_outcome,
             check: "outcome IN ('linked','nothing_to_link','deferred_budget','failed')"
           )

    execute "CREATE INDEX evidence_revision_expiry ON source_record_revisions ((payload->>'expires_at')) WHERE payload ? 'evidence_term'",
            "DROP INDEX evidence_revision_expiry"
  end
end
