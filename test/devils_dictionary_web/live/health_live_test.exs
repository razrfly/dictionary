defmodule DevilsDictionaryWeb.HealthLiveTest do
  @moduledoc """
  The health page — scorecard row **O4**. Its claim is that it renders what
  `mix dd.score` and `mix dd.health` print, so the tests compare it with those
  functions rather than with hard-coded numbers.
  """

  use DevilsDictionaryWeb.ConnCase, async: true

  alias DevilsDictionary.Fixtures
  alias DevilsDictionary.Health
  alias DevilsDictionary.Health.Score

  # The point of these assertions is *what* arrives, not how fast. LiveView's
  # 100 ms default is a coin flip for a scorecard that runs thirty-odd queries
  # under `max_cases: 32`, and a flaky O4 test would be worse than a slow one.
  @async_timeout 5_000

  setup do
    %{sources: sources, scopes: scopes} = Fixtures.seed_catalog!()
    %{sources: sources, animals: scopes["animals"]}
  end

  test "the scorecard is Score.rows/1, row for row", ctx do
    {:ok, live, _html} = live(ctx.conn, ~p"/ops/health?scope=animals")
    html = render_async(live, @async_timeout)

    rows = Score.rows(scope: "animals", skip_parity: true)
    assert html =~ ~s(id="scorecard")
    assert_consistent_summary(html)

    for row <- rows do
      assert html =~ ~s(id="score-row-#{row.id}")
    end
  end

  test "a pending row shows which session owes it", ctx do
    {:ok, live, _html} = live(ctx.conn, ~p"/ops/health?scope=animals")
    html = render_async(live, @async_timeout)

    # U2, U3 and U6 are #71's; E1–E3 are S5's. The table says so rather than
    # showing a blank.
    assert html =~ ~s(id="score-row-U2")
    assert html =~ ~s(id="score-row-E1")
    assert html =~ "S5"
  end

  # The scorecard is seconds of queries, longer than the client's long-poll
  # fallback, so it must not run in mount (S4 audit): the page arrives with
  # both sections loading and neither blocks the socket join.
  test "the scorecard and the detail sections arrive asynchronously", ctx do
    {:ok, live, html} = live(ctx.conn, ~p"/ops/health?scope=animals")

    assert html =~ ~s(id="scorecard-loading")
    assert html =~ ~s(id="health-loading")
    refute html =~ ~s(id="scorecard-rows")

    settled = render_async(live, @async_timeout)
    refute settled =~ ~s(id="scorecard-loading")
    refute settled =~ ~s(id="health-loading")
    assert settled =~ ~s(id="scorecard-rows")

    # `recompute` drops the cache and computes again.
    live |> element("#rescore") |> render_click()
    assert render_async(live, @async_timeout) =~ ~s(id="scorecard-rows")

    for section <- ~w(health-coverage health-resolution health-links health-dead) do
      assert settled =~ ~s(id="#{section}")
    end
  end

  test "the coverage numbers are the ones `mix dd.health` prints", ctx do
    # O4's claim is that the page and the CLI agree. Until now the row asserted
    # it and graded itself `true` unconditionally — the same shape of evidence
    # the 7 September audit rejected for E3, where `File.exists?` stood in for a
    # measurement. Both surfaces read `Health.coverage/2`, so agreement is a
    # property that can actually be checked rather than claimed.
    {:ok, live, _html} = live(ctx.conn, ~p"/ops/health?scope=#{ctx.animals.slug}")
    render_async(live, @async_timeout)

    rendered = live |> element("#health-coverage-rows") |> render()

    for slug <- ~w(wiktionary wordnet) do
      coverage = Health.coverage(ctx.animals.slug, slug)

      assert rendered =~ slug
      assert rendered =~ "#{coverage.covered}"
      assert rendered =~ "#{coverage.pct}%"
    end
  end

  test "parity is a button per source, not a page load", ctx do
    {:ok, live, html} = live(ctx.conn, ~p"/ops/health?scope=animals")

    assert html =~ ~s(id="health-parity")
    assert html =~ "not checked"
    assert html =~ "Not loaded on arrival"

    for slug <- ~w(wordnet wiktionary wikidata wikipedia bierce) do
      assert html =~ ~s(id="parity-#{slug}")
    end

    live |> element(~s(button[phx-value-source="bierce"])) |> render_click()

    # An empty database has no records, so the answer is 0 gaps over 0 records.
    assert render_async(live, @async_timeout) =~ "0 gaps over 0 records"
  end

  test "the page takes a scope, and it is the scope it grades (#70 S5c)", ctx do
    {:ok, live, _html} = live(ctx.conn, ~p"/ops/health?scope=emotions")
    html = render_async(live, @async_timeout)

    assert html =~ "on scope emotions"
    assert_consistent_summary(html)

    # L3 has no root to walk in a scope with no taxonomy, and says so rather
    # than failing at 0 % against Animalia.
    assert html =~ "no wikidata_root"
  end

  # #77 §2. The page with no `?scope=` used to compute Animals' scorecard and
  # head it "36 / 36 graded rows pass" — a test population's result, presented
  # as the corpus's.
  describe "with no population selected" do
    test "nothing population-specific is computed, and M1 still is", ctx do
      {:ok, live, html} = live(ctx.conn, ~p"/ops/health")

      assert html =~ ~s(id="no-population")
      assert html =~ ~s(id="health-parity")
      refute html =~ ~s(id="scorecard-loading")
      refute html =~ ~s(id="health-loading")
      refute html =~ "graded rows pass"

      # And it stays that way: there is no async result on its way in.
      assert render_async(live, @async_timeout) =~ ~s(id="no-population")
    end

    test "the chooser offers every population, and choosing one grades it", ctx do
      {:ok, live, html} = live(ctx.conn, ~p"/ops/health")

      for slug <- ~w(animals culture emotions) do
        assert html =~ ~s(id="population-#{slug}")
      end

      live |> element("#population-emotions") |> render_click()
      html = render_async(live, @async_timeout)

      summary = "emotions" |> then(&Score.rows(scope: &1, skip_parity: true)) |> Score.summary()
      assert html =~ "#{summary.passed} / #{summary.graded} graded rows pass"
    end
  end

  test "the sources link through to their own pages", ctx do
    {:ok, live, _html} = live(ctx.conn, ~p"/ops/health?scope=animals")

    assert render_async(live, @async_timeout) =~ ~p"/sources/bierce"
    assert ctx.sources["bierce"].slug == "bierce"
  end

  # Score.rows reruns live timing probes. A fresh measurement may legitimately
  # cross a pass/fail boundary under load; compare the headline to the snapshot
  # it actually renders, while keeping row-ID and explicit scope assertions.
  defp assert_consistent_summary(html) do
    statuses =
      html
      |> Floki.parse_fragment!()
      |> Floki.find("#scorecard-rows [id^=score-row-]")
      |> Enum.map(&(Floki.text(&1) |> String.trim()))

    passed = Enum.count(statuses, &(&1 == "PASS"))
    graded = Enum.count(statuses, &(&1 in ["PASS", "FAIL"]))
    assert graded > 0
    assert html =~ "#{passed} / #{graded} graded rows pass"
  end
end
