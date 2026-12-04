defmodule DevilsDictionary.Curation.SeatBinding do
  @moduledoc """
  Reproducible per-seat attribution. A changed dossier or immutable model config
  creates a new hash and a new bot identity; no historical actor is renamed.
  This module validates draft rosters only. It never admits a profile, enables
  an editor, activates a configuration or calls a model.
  """
  alias DevilsDictionary.Curation.{Digest, ProfileVersion}
  alias DevilsDictionary.Curation.Runtime.ModelConfig
  alias DevilsDictionary.Repo
  alias DevilsDictionary.Sources.Actor

  def hash(%ProfileVersion{} = profile, %ModelConfig{} = config) do
    Digest.sha256(
      "#{profile.profile_id}:#{profile.id}:#{profile.manifest_hash}:#{config.config_hash}"
    )
  end

  def actor_metadata(profile, config) do
    %{
      "curation_binding_hash" => hash(profile, config),
      "model_config_hash" => config.config_hash,
      "profile_manifest_hash" => profile.manifest_hash
    }
  end

  def validate_members(members) do
    bound = Enum.filter(members, &Map.has_key?(&1, :model_config_id))

    cond do
      bound == [] and Enum.all?(members, &(Map.take(&1, [:bot_actor_id, :binding_hash]) == %{})) ->
        :ok

      length(bound) != 5 or length(members) != 5 or
          length(Enum.uniq_by(members, & &1.profile_id)) != 5 ->
        {:error, :five_distinct_bound_seats_required}

      Enum.all?(bound, &valid?/1) ->
        :ok

      true ->
        {:error, :incompatible_seat_binding}
    end
  end

  def dossier_matches?(member, dossier) do
    case Repo.get(ProfileVersion, member.profile_version_id) do
      %ProfileVersion{manifest_hash: hash} ->
        hash == DevilsDictionary.Curation.Agents.PanelDossiers.hash(dossier)

      _ ->
        false
    end
  end

  def valid?(member) do
    with true <-
           Enum.all?(
             [:profile_id, :profile_version_id, :model_config_id, :bot_actor_id],
             &is_integer(Map.get(member, &1))
           ),
         %ProfileVersion{} = profile <- Repo.get(ProfileVersion, member.profile_version_id),
         %ModelConfig{} = config <- Repo.get(ModelConfig, member.model_config_id),
         %Actor{actor_kind: :bot} = actor <- Repo.get(Actor, Map.get(member, :bot_actor_id)),
         true <- profile.profile_id == member.profile_id,
         true <- profile.template_version == config.instruction_version,
         true <- Map.get(member, :binding_hash) == hash(profile, config),
         true <-
           Map.take(actor.metadata, Map.keys(actor_metadata(profile, config))) ==
             actor_metadata(profile, config) do
      true
    else
      _ -> false
    end
  end
end
