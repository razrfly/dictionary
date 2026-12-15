defmodule DevilsDictionary.Repo.Migrations.BindPersonaModels do
  use Ecto.Migration

  def up do
    alter table(:curation_configuration_members) do
      add :model_config_id, references(:local_model_configs, on_delete: :restrict)
      add :bot_actor_id, references(:actors, on_delete: :restrict)
      add :binding_hash, :text
    end

    create constraint(:curation_configuration_members, :curation_seat_binding_shape,
             check:
               "(model_config_id IS NULL AND bot_actor_id IS NULL AND binding_hash IS NULL) OR (model_config_id IS NOT NULL AND bot_actor_id IS NOT NULL AND binding_hash ~ '^[0-9a-f]{64}$')"
           )

    execute """
    CREATE OR REPLACE FUNCTION curation_roster_hash(version_id bigint) RETURNS text AS $$
      SELECT encode(sha256(convert_to(COALESCE(string_agg(
        m.slot || ':' || m.profile_id || ':' || m.profile_version_id || ':' || m.voting_weight ||
        CASE WHEN m.model_config_id IS NULL THEN '' ELSE
          ':' || m.model_config_id || ':' || m.bot_actor_id || ':' || m.binding_hash END,
        ',' ORDER BY m.slot), ''), 'UTF8')), 'hex')
      FROM curation_configuration_members m WHERE m.configuration_version_id = version_id;
    $$ LANGUAGE sql STABLE;
    """

    execute """
    CREATE FUNCTION curation_seat_binding_check() RETURNS trigger AS $$
    BEGIN
      IF NEW.model_config_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM local_model_configs mc, curator_profile_versions pv, actors a
        WHERE mc.id = NEW.model_config_id AND pv.id = NEW.profile_version_id
          AND pv.profile_id = NEW.profile_id AND mc.instruction_version = pv.template_version
          AND a.id = NEW.bot_actor_id AND a.actor_kind = 'bot'
          AND NEW.binding_hash = encode(sha256(convert_to(pv.profile_id || ':' || pv.id || ':' || pv.manifest_hash || ':' || mc.config_hash, 'UTF8')), 'hex')
          AND a.metadata->>'curation_binding_hash' = NEW.binding_hash
          AND a.metadata->>'model_config_hash' = mc.config_hash
          AND a.metadata->>'profile_manifest_hash' = pv.manifest_hash
      ) THEN
        RAISE EXCEPTION 'incompatible or unattributed persona seat binding' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql;
    """

    execute """
    CREATE TRIGGER curation_seat_binding BEFORE INSERT ON curation_configuration_members
      FOR EACH ROW EXECUTE FUNCTION curation_seat_binding_check();
    """

    execute """
    CREATE FUNCTION curation_bound_roster_check() RETURNS trigger AS $$
    DECLARE seats integer; bound integer;
    BEGIN
      SELECT count(*), count(model_config_id) INTO seats, bound
        FROM curation_configuration_members WHERE configuration_version_id = NEW.configuration_version_id;
      IF bound > 0 AND (bound <> 5 OR seats <> 5) THEN
        RAISE EXCEPTION 'a bound roster requires exactly five distinct seats' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
      RETURN NULL;
    END;
    $$ LANGUAGE plpgsql;
    """

    execute """
    CREATE CONSTRAINT TRIGGER curation_bound_roster AFTER INSERT ON curation_configuration_members
      DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION curation_bound_roster_check();
    """

    # An attributed bot's identity must not be relabelled after a seat cites it.
    execute """
    CREATE FUNCTION curation_bound_actor_check() RETURNS trigger AS $$
    BEGIN
      IF EXISTS (SELECT 1 FROM curation_configuration_members WHERE bot_actor_id = OLD.id)
         AND (NEW.label, NEW.actor_kind, NEW.bot_source_id, NEW.entity_id, NEW.metadata)
           IS DISTINCT FROM (OLD.label, OLD.actor_kind, OLD.bot_source_id, OLD.entity_id, OLD.metadata) THEN
        RAISE EXCEPTION 'bound curation actor identity is immutable' USING ERRCODE = 'integrity_constraint_violation';
      END IF;
      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql;
    """

    execute """
    CREATE TRIGGER curation_bound_actor BEFORE UPDATE ON actors
      FOR EACH ROW EXECUTE FUNCTION curation_bound_actor_check();
    """
  end

  def down do
    execute """
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM curation_configuration_members WHERE model_config_id IS NOT NULL)
        OR EXISTS (SELECT 1 FROM actors WHERE metadata ? 'curation_binding_hash') THEN
        RAISE EXCEPTION 'refusing to roll back retained persona binding history';
      END IF;
    END $$;
    """

    execute "DROP TRIGGER curation_bound_actor ON actors"
    execute "DROP FUNCTION curation_bound_actor_check()"
    execute "DROP TRIGGER curation_bound_roster ON curation_configuration_members"
    execute "DROP FUNCTION curation_bound_roster_check()"
    execute "DROP TRIGGER curation_seat_binding ON curation_configuration_members"
    execute "DROP FUNCTION curation_seat_binding_check()"

    execute """
    CREATE OR REPLACE FUNCTION curation_roster_hash(version_id bigint) RETURNS text AS $$
      SELECT encode(sha256(convert_to(COALESCE(string_agg(
        m.slot || ':' || m.profile_id || ':' || m.profile_version_id || ':' || m.voting_weight,
        ',' ORDER BY m.slot), ''), 'UTF8')), 'hex')
      FROM curation_configuration_members m WHERE m.configuration_version_id = version_id;
    $$ LANGUAGE sql STABLE;
    """

    drop constraint(:curation_configuration_members, :curation_seat_binding_shape)

    alter table(:curation_configuration_members) do
      remove :model_config_id
      remove :bot_actor_id
      remove :binding_hash
    end
  end
end
