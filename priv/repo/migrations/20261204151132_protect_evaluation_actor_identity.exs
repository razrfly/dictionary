defmodule DevilsDictionary.Repo.Migrations.ProtectEvaluationActorIdentity do
  use Ecto.Migration

  def up do
    drop constraint(:curation_configuration_members, :curation_seat_binding_shape)

    create constraint(:curation_configuration_members, :curation_seat_binding_shape,
             check:
               "(model_config_id IS NULL AND bot_actor_id IS NULL AND binding_hash IS NULL) OR (model_config_id IS NOT NULL AND bot_actor_id IS NOT NULL AND binding_hash IS NOT NULL AND binding_hash ~ '^[0-9a-f]{64}$')"
           )

    execute """
    CREATE OR REPLACE FUNCTION curation_bound_actor_check() RETURNS trigger AS $$
    BEGIN
      IF OLD.metadata ? 'curation_binding_hash' OR EXISTS
         (SELECT 1 FROM curation_configuration_members WHERE bot_actor_id = OLD.id) THEN
        IF TG_OP = 'DELETE' THEN
          RAISE EXCEPTION 'bound curation actor identity is immutable' USING ERRCODE = 'integrity_constraint_violation';
        END IF;
        IF (NEW.label, NEW.actor_kind, NEW.bot_source_id, NEW.entity_id, NEW.metadata)
           IS DISTINCT FROM (OLD.label, OLD.actor_kind, OLD.bot_source_id, OLD.entity_id, OLD.metadata) THEN
          RAISE EXCEPTION 'bound curation actor identity is immutable' USING ERRCODE = 'integrity_constraint_violation';
        END IF;
      END IF;
      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql;
    """

    execute "CREATE TRIGGER curation_bound_actor_delete BEFORE DELETE ON actors FOR EACH ROW EXECUTE FUNCTION curation_bound_actor_check()"
  end

  def down do
    execute """
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM actors WHERE metadata ? 'curation_binding_hash') THEN
        RAISE EXCEPTION 'refusing to roll back retained evaluation actor history';
      END IF;
    END $$;
    """

    execute "DROP TRIGGER curation_bound_actor_delete ON actors"
  end
end
