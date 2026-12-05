defmodule DevilsDictionary.Curation.Runtime.LifecycleTest do
  use DevilsDictionary.DataCase, async: false
  @moduletag :unboxed
  alias DevilsDictionary.Curation.Runtime.{Lifecycle, Bench}

  setup do
    opts = DevilsDictionary.RuntimeFixtures.bind!(service_key: "lifecycle-shared")
    %{opts: opts}
  end

  test "separate workers cannot unload or switch during the active operation", c do
    parent = self()
    supervisor = start_supervised!(Task.Supervisor)

    {:ok, pid} =
      Task.Supervisor.start_child(supervisor, fn ->
        Process.put(:"$callers", [parent])
        Ecto.Adapters.SQL.Sandbox.checkout(DevilsDictionary.Repo, sandbox: false)

        result =
          Lifecycle.with_slot(c.opts, fn ->
            send(parent, :active)

            receive do
              :finish -> :ok
            end
          end)

        send(parent, {:finished, result})
      end)

    monitor = Process.monitor(pid)
    assert_receive :active, 5000

    assert {:refused, :slot_busy} =
             Lifecycle.with_slot(c.opts, fn -> flunk("overlapping load") end)

    assert {:refused, :slot_busy} = Bench.unload(%{model_name: "foreign"}, c.opts)
    send(pid, :finish)
    assert_receive {:finished, :ok}, 5000
    assert_receive {:DOWN, ^monitor, :process, ^pid, :normal}, 5000
    assert :ok = Lifecycle.with_slot(c.opts, fn -> :ok end)
  end

  test "exception releases operation lock; foreign authority never enters", c do
    assert_raise RuntimeError, fn ->
      Lifecycle.with_slot(c.opts, fn -> raise "synthetic failure" end)
    end

    assert :ok = Lifecycle.with_slot(c.opts, fn -> :ok end)

    assert {:refused, :foreign_authority} =
             Lifecycle.with_slot(Keyword.put(c.opts, :service_key, "other-task"), fn ->
               flunk("foreign authority")
             end)
  end
end
