defmodule Padocs.Document.UpdateWriterTest do
  use Padocs.DataCase

  import ExUnit.CaptureLog

  alias Padocs.Fixtures

  alias Padocs.Document
  alias Padocs.Document.{Update, UpdateWriter}
  alias Padocs.SqliteRepo, as: Repo

  setup do
    owner = Fixtures.register_user()
    # its own, written only on sync: the timer does not fire during a test
    writer = start_supervised!({UpdateWriter, name: nil, interval_ms: :timer.hours(1)})

    %{
      writer: writer,
      first: Fixtures.create_document!(owner, %{title: "First"}),
      second: Fixtures.create_document!(owner, %{title: "Second"})
    }
  end

  defp update(text) do
    doc = Yex.Doc.new()
    doc |> Yex.Doc.get_text("t") |> Yex.Text.insert(0, text)
    Yex.encode_state_as_update!(doc)
  end

  defp append(writer, document, text) do
    now = DateTime.utc_now()
    UpdateWriter.append(writer, document.id, update(text), now, now)
  end

  defp texts(document) do
    from(u in Update, where: u.document_id == ^document.id, order_by: u.id, select: u.data)
    |> Repo.all()
    |> Enum.map(fn data ->
      doc = Yex.Doc.new()
      Yex.apply_update(doc, data)
      doc |> Yex.Doc.get_text("t") |> Yex.Text.to_string()
    end)
  end

  test "appending does not write until the next write", %{writer: writer, first: first} do
    append(writer, first, "a")
    assert texts(first) == []

    assert UpdateWriter.sync(writer) == :ok
    assert texts(first) == ["a"]
  end

  test "writes the updates of all the documents, in their order",
       %{writer: writer, first: first, second: second} do
    test_pid = self()
    handler_id = "update-writer-test-#{inspect(test_pid)}"

    :telemetry.attach(
      handler_id,
      [:padocs, :update_writer, :stop],
      fn _event, measurements, _metadata, _config -> send(test_pid, {:written, measurements}) end,
      nil
    )

    on_exit(fn -> :telemetry.detach(handler_id) end)

    append(writer, first, "a")
    append(writer, second, "x")
    append(writer, first, "b")

    assert UpdateWriter.sync(writer) == :ok
    assert texts(first) == ["a", "b"]
    assert texts(second) == ["x"]
    # one write for all of them
    assert_received {:written, %{rows: 3, failed: 0}}
  end

  test "drops the updates of a document deleted meanwhile, and writes the others",
       %{writer: writer, first: first, second: second} do
    append(writer, first, "a")
    append(writer, second, "x")
    Repo.delete!(%Document.Document{id: first.id})

    log =
      capture_log(fn ->
        assert UpdateWriter.sync(writer) == :ok
      end)

    assert log =~ "Dropped 1 updates of deleted documents"
    assert texts(second) == ["x"]
    assert Repo.aggregate(from(u in Update, where: u.document_id == ^first.id), :count) == 0
  end

  test "writes what is left when stopped", %{first: first} do
    writer =
      start_supervised!({UpdateWriter, name: nil, interval_ms: :timer.hours(1)}, id: :other)

    append(writer, first, "a")

    stop_supervised!(:other)

    assert texts(first) == ["a"]
  end

  test "isolates a poison row after max_retries so other documents are still saved", %{
    first: first,
    second: second
  } do
    writer =
      start_supervised!(
        {UpdateWriter, name: nil, interval_ms: :timer.hours(1), max_retries: 2},
        id: :poison_writer
      )

    now = DateTime.utc_now()
    # nil data violates NOT NULL even though the document exists
    UpdateWriter.append(writer, first.id, nil, now, now)
    append(writer, second, "kept")

    log =
      capture_log(fn ->
        assert UpdateWriter.sync(writer) == :error
        # Isolating drops the poison row and writes the valid one, but still
        # reports :error because one update was lost.
        assert UpdateWriter.sync(writer) == :error
        # Nothing pending left: subsequent sync succeeds.
        assert UpdateWriter.sync(writer) == :ok
      end)

    assert log =~ "Dropped 1 unwriteable document updates"
    assert texts(second) == ["kept"]
  end

  test "keeps valid updates for retry across transient database outages", %{
    first: first
  } do
    flag = :atomics.new(1, [])
    :atomics.put(flag, 1, 1)

    insert_fun = fn rows ->
      if :atomics.get(flag, 1) == 1 do
        raise DBConnection.ConnectionError, message: "database busy"
      else
        Repo.insert_all(Update, rows)
      end
    end

    writer =
      start_supervised!(
        {UpdateWriter,
         name: nil, interval_ms: :timer.hours(1), max_retries: 2, insert_fun: insert_fun},
        id: :transient_writer
      )

    append(writer, first, "survives outage")

    capture_log(fn ->
      assert UpdateWriter.sync(writer) == :error
      # Even after hitting max_retries, transient DB errors keep rows pending.
      assert UpdateWriter.sync(writer) == :error
    end)

    assert texts(first) == []

    :atomics.put(flag, 1, 0)
    assert UpdateWriter.sync(writer) == :ok
    assert texts(first) == ["survives outage"]
  end

  test "stops isolation on the first transient failure after subdivision and keeps the suffix in order",
       %{first: first} do
    calls = :atomics.new(1, [])

    insert_fun = fn rows ->
      case :atomics.add_get(calls, 1, 1) do
        # Batch attempts 1 & 2 fail transiently, triggering isolation.
        n when n in [1, 2] ->
          raise DBConnection.ConnectionError, message: "database busy"

        # Isolation attempt on the 2-row chunk fails permanently to force binary subdivision.
        3 ->
          raise %Exqlite.Error{message: "FOREIGN KEY constraint failed"}

        # The subdivided left single-row attempt fails transiently; the right suffix
        # must stay queued and not be attempted until recovery.
        4 ->
          assert length(rows) == 1
          raise DBConnection.ConnectionError, message: "database busy"

        _ ->
          Repo.insert_all(Update, rows)
      end
    end

    writer =
      start_supervised!(
        {UpdateWriter,
         name: nil, interval_ms: :timer.hours(1), max_retries: 2, insert_fun: insert_fun},
        id: :ordered_transient_writer
      )

    append(writer, first, "first")
    append(writer, first, "second")

    capture_log(fn ->
      assert UpdateWriter.sync(writer) == :error
      # Isolation subdivides, hits transient error on "first", and stops without writing "second".
      assert UpdateWriter.sync(writer) == :error
    end)

    assert texts(first) == []

    assert UpdateWriter.sync(writer) == :ok
    assert texts(first) == ["first", "second"]
  end
end
