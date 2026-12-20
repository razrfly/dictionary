Code.require_file("../../scripts/phase4b/reasons.ex", __DIR__)

defmodule DevilsDictionary.PrivateReasonsTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.PrivatePilot.Reasons
  alias DevilsDictionary.Curation.Digest

  @tag :tmp_dir
  test "packet integrity and reconnection", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "r") |> Path.relative_to_cwd()
    socket = Reasons.listen(path)

    start_supervised!(
      {Task, fn -> Reasons.serve(socket, System.system_time(:second) + 60, %{}) end}
    )

    assert Reasons.ready?(path)

    rows = [
      %{decision: :yes, id: "a", reason: "A private observation."},
      %{decision: :unselected, id: "b"}
    ]

    votes = [
      %{
        "decision" => "yes",
        "id" => "a",
        "reason_hash" => Digest.sha256("A private observation.")
      }
    ]

    assert Reasons.put!("packet", "seat", rows, path)
    refute Reasons.ready?(path)
    assert_raise MatchError, fn -> Reasons.put!("packet", "seat", [], path) end
    assert_raise MatchError, fn -> Reasons.read!("different", "seat", votes, path) end

    assert_raise MatchError, fn ->
      Reasons.read!("packet", "seat", [Map.put(hd(votes), "reason_hash", "invalid")], path)
    end

    assert Reasons.read!("packet", "seat", votes, path) == %{"a" => "A private observation."}
  end

  @tag :tmp_dir
  test "expired cache closes without serving", %{tmp_dir: dir} do
    path = Path.join(dir, "r") |> Path.relative_to_cwd()
    socket = Reasons.listen(path)
    Reasons.serve(socket, System.system_time(:second) - 1, %{})
    assert_raise MatchError, fn -> Reasons.ready?(path) end
  end
end
