defmodule DevilsDictionary.Curation.Runtime.Lifecycle do
  @moduledoc """
  One physical-service operation across workers: inventory, unload, load/chat,
  post-call inventory and settlement. The session advisory lock is additional
  to Gateway's durable holder/fence; a crash still leaves that holder fenced.
  Busy callers are deferred without touching residency, never queued in Ollama.
  Only the bound database/service authority can acquire this lock.
  """
  alias DevilsDictionary.Curation.{Digest, Runtime.Authority}
  alias DevilsDictionary.Repo

  def with_slot(opts, fun) do
    with {:ok, identity} <- Authority.check(opts) do
      <<key::signed-64, _::binary>> = :crypto.hash(:sha256, Digest.term(identity))

      Repo.checkout(fn ->
        case Repo.query!("SELECT pg_try_advisory_lock($1::bigint)", [key]).rows do
          [[true]] ->
            try do
              fun.()
            after
              Repo.query!("SELECT pg_advisory_unlock($1::bigint)", [key])
            end

          [[false]] ->
            {:refused, :slot_busy}
        end
      end)
    else
      {:error, reason, _detail} -> {:refused, reason}
    end
  end
end
