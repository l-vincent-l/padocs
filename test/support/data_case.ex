defmodule Padocs.DataCase do
  @moduledoc """
  This module defines the setup for tests requiring
  access to the application's data layer.

  You may define functions here to be used as helpers in
  your tests.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. If you are using
  PostgreSQL, you can even run database tests asynchronously
  by setting `use Padocs.DataCase, async: true`, although
  this option is not recommended for other databases.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      alias Padocs.SqliteRepo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import Padocs.DataCase
    end
  end

  setup tags do
    Padocs.DataCase.setup_sandbox(tags)
    :ok
  end

  @doc """
  Sets up the sandbox based on the test tags.
  """
  def setup_sandbox(tags) do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Padocs.SqliteRepo, shared: not tags[:async])
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
    # run first: the updates the test's DocServers handed over are written
    # before its data is rolled back, rather than failing a later test's write
    on_exit(fn -> Padocs.Document.UpdateWriter.sync() end)
    # the same for the documents the test changed: indexed while they are
    # still in the database
    on_exit(fn -> Padocs.Document.SearchIndex.sync() end)
    # run before them: the DocServers the test started through a channel
    # (not supervised by the test) would otherwise stop 5 s after their last
    # client, during a later test, through its connection or none
    unless tags[:async], do: on_exit(&stop_doc_servers/0)
  end

  # Stops the DocServers, which save their document as they stop. Only after
  # a test that is not async: none runs beside it, whose DocServers would be
  # stopped too.
  defp stop_doc_servers do
    for {_id, pid, _type, _modules} <-
          DynamicSupervisor.which_children(Padocs.Document.DocServerSupervisor),
        is_pid(pid) do
      DynamicSupervisor.terminate_child(Padocs.Document.DocServerSupervisor, pid)
    end
  end

  @doc """
  A helper that transforms changeset errors into a map of messages.

      assert {:error, changeset} = Accounts.create_user(%{password: "short"})
      assert "password is too short" in errors_on(changeset).password
      assert %{password: ["password is too short"]} = errors_on(changeset)

  """
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
