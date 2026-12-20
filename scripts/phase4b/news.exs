# Isolated provider cache refresh. Never loaded by the HTTP preview.
alias DevilsDictionary.{Repo, Registry, Discovery, Sources}
Code.require_file("../phase5a/offline.ex", __DIR__)
Code.require_file("../phase5a/panel.ex", __DIR__)
words = System.argv()

partition = System.get_env("MIX_TEST_PARTITION")

allowed =
  partition == "p5fresh25" or
    (partition == "p336fresh" and length(words) == 1 and
       hd(words) in ~w(nepotism corruption hypocrisy scandal propaganda vanity greed envy cowardice fame celebrity privilege truth justice freedom ambition influence fashion morality wisdom) and
       not File.exists?("../../private/STOP-336"))

unless Mix.env() == :test and allowed and
         System.get_env("DD_NO_OBAN") == "1" and is_nil(System.get_env("PHX_SERVER")) and
         words != [] and Enum.all?(words, &(&1 in DevilsDictionary.PrivatePanel.pilot())) and
         Application.fetch_env!(:devils_dictionary, Oban)[:testing] == :manual,
       do: raise("requires isolated p5fresh25, manual jobs, and pilot words")

Logger.configure(level: :error)
{:ok, _} = Application.ensure_all_started(:devils_dictionary)
Ecto.Adapters.SQL.Sandbox.mode(Repo, :auto)
5434 = Repo.config()[:port]

expected = "devils_dictionary_test" <> partition

[[^expected, "7693849764459364596"]] =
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

config.(:discovery, timeout_ms: 12000, max_retries: 0)
Application.put_env(:devils_dictionary, :discovery_req_options, redirect: false)

Application.put_env(
  :devils_dictionary,
  :user_agent,
  "WordhoardPrivatePreview/1.0 (https://github.com/razrfly/dictionary)"
)

Discovery.cleanup()
Discovery.purge_expired_payloads()
false = File.exists?("/Volumes/LLM Models/dictionary/private/STOP-V25")
true = enabled?.("guardian") and is_binary(key) and byte_size(key) > 0
ctx = Sources.Catalog.seed!()

for word <- Enum.uniq(words) do
  lex =
    Repo.get_by(Registry.Lexeme, lemma: word, language_tag: "en", part_of_speech: "noun") ||
      (fn ->
         {:ok, lex} =
           Registry.create_lexeme(%{
             lemma: word,
             slug: word,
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
    term: word,
    language: "en",
    relevance: "term"
  }

  result =
    case Discovery.request(target, "guardian") do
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

  IO.puts("#{word} · #{result}")
end
