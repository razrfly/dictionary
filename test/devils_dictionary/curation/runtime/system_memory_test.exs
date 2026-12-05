defmodule DevilsDictionary.Curation.Runtime.SystemMemoryTest do
  use ExUnit.Case, async: true
  alias DevilsDictionary.Curation.Runtime.System, as: Host

  test "byte accounting separates reclaimable estimate from raw free and overlapping categories" do
    vm = """
    Mach Virtual Memory Statistics: (page size of 16384 bytes)
    Pages active: 20.
    Pages inactive: 20.
    Pages speculative: 0.
    Pages wired down: 10.
    Pages occupied by compressor: 10.
    Pages purgeable: 2.
    File-backed pages: 20.
    """

    assert {:ok, %{total_bytes: 1_638_400, available_bytes: 1_015_808}} =
             Host.memory_bytes(vm, "1638400\n")
  end

  test "missing counters and malformed totals remain unavailable" do
    assert {:error, :unavailable} = Host.memory_bytes("page size of 16384 bytes", "1638400")
    assert {:error, :unavailable} = Host.memory_bytes("bad", "unknown")
  end
end
