# Explicit, one-word acquisition only. Never loaded by the HTTP preview.
alias DevilsDictionary.{Repo, Registry, Discovery, Sources}
alias DevilsDictionary.Sources.CrowdEvidence

unless Mix.env() == :test and System.get_env("MIX_TEST_PARTITION") == "p5fresh" and
         System.get_env("DD_NO_OBAN") == "1" and is_nil(System.get_env("PHX_SERVER")) and
         System.argv() == ["nepotism"] and
         Application.fetch_env!(:devils_dictionary, Oban)[:testing] == :manual,
       do: raise("requires isolated p5fresh, manual jobs, and nepotism")

Logger.configure(level: :error)
{:ok, _} = Application.ensure_all_started(:devils_dictionary)
Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)
5434 = Repo.config()[:port]

[["devils_dictionary_testp5fresh", "7693849764459364596"]] =
  Repo.query!("SELECT current_database(), system_identifier::text FROM pg_control_system()").rows

{:ok, installed} =
  Postgrex.start_link(
    Keyword.take(Repo.config(), [:username, :password, :port]) ++
      [
        hostname: "127.0.0.1",
        database: "devils_dictionary_v2",
        parameters: [default_transaction_read_only: "on", statement_timeout: "10000"]
      ]
  )

[["devils_dictionary_v2", "7693849764459364596", "on"]] =
  Postgrex.query!(
    installed,
    "SELECT current_database(), system_identifier::text, current_setting('transaction_read_only') FROM pg_control_system()",
    []
  ).rows

enabled? = fn slug ->
  Postgrex.query!(installed, "SELECT active FROM sources WHERE slug=$1", [slug]).rows == [[true]]
end

config = fn key, opts ->
  Application.put_env(
    :devils_dictionary,
    key,
    Keyword.merge(Application.fetch_env!(:devils_dictionary, key), opts)
  )
end

installation = System.get_env("DD_ACCEPTANCE_INSTALLATION", Path.expand("../dictionary"))
env_file = Path.join(installation, ".env")

key =
  System.get_env("GUARDIAN_API_KEY") ||
    Enum.find_value(if(File.regular?(env_file), do: File.stream!(env_file), else: []), fn
      "GUARDIAN_API_KEY=" <> value ->
        value |> String.trim() |> String.trim("\"") |> String.trim("'")

      _ ->
        nil
    end)

config.(:guardian,
  api_key: key,
  endpoint: "https://content.guardianapis.com/search",
  request_interval_ms: 1000,
  min_retry_interval_ms: 5000
)

Application.put_env(
  :devils_dictionary,
  :guardian,
  Keyword.delete(Application.fetch_env!(:devils_dictionary, :guardian), :now)
)

config.(:commons,
  endpoint: "https://commons.wikimedia.org/w/api.php",
  request_interval_ms: 1000,
  min_retry_interval_ms: 5000
)

config.(:poetrydb,
  endpoint: "https://poetrydb.org",
  request_interval_ms: 1000,
  min_retry_interval_ms: 5000
)

config.(:discovery, timeout_ms: 12000, max_retries: 0)
Application.put_env(:devils_dictionary, :discovery_req_options, redirect: false)

Application.put_env(
  :devils_dictionary,
  :user_agent,
  "WordhoardPrivatePreview/1.0 (https://github.com/razrfly/dictionary)"
)

lex =
  Repo.get_by(Registry.Lexeme, lemma: "nepotism", language_tag: "en", part_of_speech: "noun") ||
    (fn ->
       ctx = Sources.Catalog.seed!()

       {:ok, lex} =
         Registry.create_lexeme(%{
           lemma: "nepotism",
           slug: "nepotism",
           language_tag: "en",
           part_of_speech: "noun",
           source_ids: [ctx.sources["wordnet"].id],
           enriched_at: DateTime.utc_now()
         })

       lex
     end).()

target = %{
  object_id: lex.object_id,
  lexeme_ids: [lex.object_id],
  term: "nepotism",
  language: "en",
  relevance: "term"
}

for slug <- ~w(urban-dictionary guardian poetrydb commons) do
  result =
    cond do
      not enabled?.(slug) ->
        :disabled

      slug == "urban-dictionary" ->
        case CrowdEvidence.fetch(target.term, target.lexeme_ids) do
          {:ok, _} -> :available
          {:error, code} when is_atom(code) -> code
          _ -> :unavailable
        end

      true ->
        case Discovery.request(target, slug) do
          {:queued, run} ->
            Discovery.execute_run(run.id)
            Repo.get!(Discovery.Run, run.id).status

          {:cached, _} ->
            :cached

          {_, reason} when is_atom(reason) ->
            reason

          _ ->
            :unavailable
        end
    end

  IO.puts("#{slug} · #{result}")
end
