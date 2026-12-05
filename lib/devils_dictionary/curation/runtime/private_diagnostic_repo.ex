defmodule DevilsDictionary.Curation.Runtime.PrivateDiagnosticRepo do
  @moduledoc "Private operational diagnostic pool; normal connection pooling, never a long-lived sandbox owner."
  alias DevilsDictionary.Repo
  @database "devils_dictionary_testp4decoderlive"
  def start! do
    unless System.get_env("MIX_ENV") == "test" and Repo.config()[:database] == @database and
             Repo.config()[:port] == 5434,
           do:
             raise(
               "diagnostic requires its exact isolated test database on dictionary's endpoint"
             )

    Application.ensure_all_started([:ecto_sql, :req])
    {:ok, pid} = Repo.start_link(pool: DBConnection.ConnectionPool, pool_size: 3)

    %{
      pid: pid,
      pool: DBConnection.ConnectionPool,
      database: @database,
      model_deadline_ms: 120_000
    }
  end
end
