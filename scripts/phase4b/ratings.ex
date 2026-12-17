defmodule DevilsDictionary.PrivatePilot.Ratings do
  @moduledoc "Append-only owner observations, kept outside the benchmark. Never store source text."
  alias DevilsDictionary.PrivatePilot
  @fields ~w(clarity value support relevance)
  @flags ~w(fabrication attribution allegation expiry)
  def fields, do: @fields
  def flags, do: @flags

  def token(secret, page),
    do: :crypto.mac(:hmac, :sha256, secret, page.view) |> Base.url_encode64()

  def save(dir, secret, page, params) do
    seats = ["none" | PrivatePilot.names()]

    with true <- params["token"] == token(secret, page),
         true <- Enum.all?(@fields, &(params[&1] in ~w(0 1 2))),
         true <- params["prefer"] in ~w(yes no),
         true <- params["editor"] in ~w(panel generic tie neither),
         true <- params["best"] in seats and params["worst"] in seats,
         true <- params["best"] == "none" or params["best"] != params["worst"] do
      scores = Map.new(@fields, &{&1, String.to_integer(params[&1])})
      flags = Enum.filter(@flags, &(params[&1] == "yes"))

      rating = %{
        key: page.key,
        view: page.view,
        word: page.word,
        version: page.version,
        exact: page.exact,
        scores: scores,
        total: Enum.sum(Map.values(scores)),
        flags: flags,
        prefer: params["prefer"],
        editor: params["editor"],
        best: params["best"],
        worst: params["worst"],
        at: DateTime.utc_now()
      }

      File.mkdir_p!(dir)
      File.chmod!(dir, 0o700)

      name =
        Integer.to_string(System.system_time(:microsecond)) <>
          "-" <> Base.url_encode64(:crypto.strong_rand_bytes(12))

      tmp = Path.join(dir, name <> ".tmp")
      File.write!(tmp, Jason.encode!(rating), [:exclusive, :sync])
      File.chmod!(tmp, 0o600)
      File.rename!(tmp, Path.join(dir, name <> ".json"))
      :ok
    else
      _ -> :invalid
    end
  end

  def all(dir) do
    Path.wildcard(Path.join(dir, "*.json"))
    |> Enum.sort()
    |> Enum.map(&(File.read!(&1) |> Jason.decode!()))
  end
end
