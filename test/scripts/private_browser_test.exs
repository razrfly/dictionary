for f <-
      ~w(phase5a/offline phase5a/panel phase4b/pilot phase4b/runner phase4b/cohort phase4b/window phase4b/worker phase4b/journal phase4b/ratings phase4b/browser),
    do: Code.require_file("../../scripts/#{f}.ex", __DIR__)

defmodule DevilsDictionary.PrivateBrowserTest do
  use ExUnit.Case, async: true
  import Plug.Test
  import Plug.Conn
  alias DevilsDictionary.PrivatePilot.{Browser, Journal, Ratings}
  @url "http://127.0.0.1:4596/pilot"
  @moduletag :tmp_dir

  def board,
    do: [
      %{
        word: "nepotism",
        state: "done",
        key: "run",
        failure: nil,
        p: [],
        g: [],
        v: [],
        ms: 123,
        gm: 44,
        n: 5
      },
      %{
        word: "truth",
        state: "queued",
        key: nil,
        failure: nil,
        p: nil,
        g: nil,
        v: [],
        ms: 0,
        gm: 0,
        n: 0
      }
    ]

  def seat_stats, do: %{}

  def page("nepotism", version)
      when version in ~w(pilot-v3 pilot-v4 pilot-v5 pilot-v6 pilot-v7) do
    p = page("nepotism", "v25")

    seat = %{
      name: "vonnegut",
      decision: "accepted",
      abstention: nil,
      model: "Granite",
      cost: %{ms: 10, tokens: 1},
      votes: %{"x" => %{"decision" => "unselected", "flags" => []}}
    }

    %{
      p
      | version: version,
        items:
          if(version == "pilot-v7",
            do: %{
              "x" => %{
                "kind" => "news",
                "meaning_ids" => ["pilot_word:nepotism"],
                "source" => "guardian",
                "source_url" => "https://example.org/article",
                "attribution" => "Fixture · The Guardian",
                "published_at" => "2026-11-19T00:00:00Z",
                "spans" => [%{"text" => "A poll about perceptions.", "evidence_id" => "span"}]
              }
            },
            else: %{}
          ),
        seats: [seat],
        ids: ["x"],
        result:
          Map.merge(p.result, %{
            "ranking" => ["x"],
            "counts" => %{"x" => 0},
            "reasons" => %{"x" => "unselected"}
          })
    }
  end

  def page("nepotism", v),
    do: %{
      key: "run",
      word: "nepotism",
      view: v,
      version: v,
      exact: false,
      items: %{},
      lead: nil,
      plain: [],
      result: %{
        "evaluated_at" => "2026-12-17",
        "selected" => [],
        "ranking" => [],
        "control" => %{"selected" => []}
      },
      ids: [],
      claim: %{"packet" => "abc", "excluded" => []},
      seats: []
    }

  def page(_, _), do: raise("private failure")

  setup %{tmp_dir: dir} do
    opts = %{dir: dir, secret: :crypto.strong_rand_bytes(32), store: __MODULE__}
    {:ok, opts: opts}
  end

  defp get(url, opts), do: Browser.call(conn(:get, url), opts)

  defp post(opts, params, origin) do
    conn(:post, @url <> "/on/nepotism", URI.encode_query(params))
    |> put_req_header("content-type", "application/x-www-form-urlencoded")
    |> put_req_header("origin", origin)
    |> Browser.call(opts)
  end

  test "V7 renders verified outlet, date and usage in the receipt without model prose", %{
    opts: opts
  } do
    r = get("http://127.0.0.1:4602/pilot/on/nepotism", Map.put(opts, :port, 4602))
    assert r.status == 200

    labels =
      LazyHTML.from_document(r.resp_body)
      |> LazyHTML.query("#vote-x .verified-source")
      |> LazyHTML.text()

    assert labels =~ "The Guardian"
    assert labels =~ "2026-11-19"
    assert labels =~ "Reported opinion"
  end

  test "a skipped choice has no references and still renders", %{opts: opts} do
    for port <- [4597, 4598, 4599, 4600, 4601, 4602] do
      response = get("http://127.0.0.1:#{port}/pilot/on/nepotism", Map.put(opts, :port, port))
      assert response.status == 200

      assert [_] =
               LazyHTML.from_document(response.resp_body)
               |> LazyHTML.query("#vote-x")
               |> Enum.to_list()
    end
  end

  test "loopback scoreboard shows both versions and no premature link", %{opts: opts} do
    r = get(@url, opts)
    assert r.status == 200
    assert get_resp_header(r, "cache-control") == ["private, no-store"]
    doc = LazyHTML.from_document(r.resp_body)

    assert LazyHTML.query(doc, "#row-nepotism a") |> LazyHTML.attribute("href") == [
             "/pilot/on/nepotism",
             "/pilot/history/nepotism"
           ]

    assert LazyHTML.query(doc, "#row-truth a") |> LazyHTML.attribute("href") == [
             "/pilot/history/truth"
           ]

    assert LazyHTML.query(doc, "style") |> LazyHTML.text() =~ "font-size"
  end

  test "blocks DNS rebinding, remote requests, non-pilot words and incomplete receipts", %{
    opts: opts
  } do
    c = conn(:get, @url)

    for bad <- [%{c | host: "evil.invalid"}, %{c | remote_ip: {10, 0, 0, 1}}, %{c | port: 80}] do
      assert Browser.call(bad, opts).status == 404
    end

    assert get(@url <> "/on/unknown", opts).status == 404
    assert get(@url <> "/on/truth", opts).status == 409
  end

  test "ratings require same origin, matching version and bounded human scores", %{opts: opts} do
    origin = "http://127.0.0.1:4596"
    doc = get(@url <> "/on/nepotism", opts).resp_body |> LazyHTML.from_document()
    [token] = LazyHTML.query(doc, "#rating input[name=token]") |> LazyHTML.attribute("value")

    p = %{
      "clarity" => "2",
      "support" => "2",
      "value" => "1",
      "relevance" => "2",
      "token" => token,
      "prefer" => "yes",
      "editor" => "tie",
      "best" => "none",
      "worst" => "none",
      "attribution" => "yes",
      "raw" => "do not save"
    }

    assert post(opts, p, "http://evil.invalid").status == 422

    for bad <- [
          %{p | "support" => "3"},
          %{p | "token" => Ratings.token(opts.secret, page("nepotism", "v24"))},
          %{p | "editor" => "yes"}
        ] do
      assert post(opts, bad, origin).status == 422
    end

    assert Ratings.all(opts.dir) == []
    assert post(opts, p, origin).status == 303

    assert [%{"total" => 7, "exact" => false, "flags" => ["attribution"]} = r] =
             Ratings.all(opts.dir)

    refute Map.has_key?(r, "raw")
    assert post(opts, %{p | "value" => "2"}, origin).status == 303
    assert length(Ratings.all(opts.dir)) == 2
    assert get(@url, opts).status == 200
  end

  test "a fourth endorsement is required even with a neutral yes" do
    panel =
      for i <- 1..5,
          do: %{name: i, votes: %{"a" => %{"decision" => if(i <= 3, do: "yes", else: "no")}}}

    result = %{"counts" => %{"a" => 3}, "selected" => ["a"]}
    assert_raise MatchError, fn -> Journal.check_counts!(panel, ["a"], result, 4) end
    assert_raise MatchError, fn -> Journal.check_counts!(tl(panel), ["a"], result, 4) end
    four = put_in(hd(Enum.reverse(panel)), [:votes, "a", "decision"], "yes")

    assert Journal.check_counts!(
             [four | Enum.take(panel, 4)],
             ["a"],
             %{result | "counts" => %{"a" => 4}},
             4
           )
  end

  test "partial views withhold news and mismatched evidence, expiry fails closed" do
    item = %{
      "candidate_id" => "x",
      "source" => "wiktionary",
      "revision" => %{"table" => "sense_revisions"},
      "meaning_ids" => ["m"],
      "spans" => [%{"evidence_id" => "a"}]
    }

    seat = %{votes: %{"x" => %{"meaning" => "m", "evidence_ids" => ["a"]}}}
    assert Journal.matching_revision?(item, [seat])
    refute Journal.matching_revision?(%{item | "source" => "guardian"}, [seat])
    refute Journal.matching_revision?(%{item | "meaning_ids" => ["wrong"]}, [seat])

    refute Journal.matching_revision?(put_in(item, ["spans"], [%{"evidence_id" => "changed"}]), [
             seat
           ])

    now = ~U[2026-12-17 10:00:00Z]
    items = %{"x" => %{"expires_at" => "2026-12-17T10:00:10Z"}}
    assert Journal.refresh(items, now) == 9
    assert_raise MatchError, fn -> Journal.refresh(items, DateTime.add(now, 10)) end
  end
end
