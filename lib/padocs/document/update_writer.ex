defmodule Padocs.Document.UpdateWriter do
  @moduledoc """
  Appends the updates of all the documents being edited to their logs (see
  `Padocs.Document.History`), in one multi-row `INSERT` about every second,
  rather than one per document: the DocServers no longer wait on the
  database, and on libSQL one HTTP round trip carries the edits of all of
  them.

  - `append/4` hands over an update, without waiting: the DocServer goes on
    serving its clients;
  - every `:interval_ms` (1 s by default), the updates received are written,
    in the order received, so that those of a document keep their order;
  - `sync/0` writes them at once, e.g. before a DocServer folds its log into
    its snapshot when it stops;
  - on shutdown, it writes what is left: it is started before the DocServers'
    supervisor, so stopped after it, once they have all handed over their
    last edits.

  A failed write (e.g. the database busy) is logged and tried again at the
  next one; the updates of documents deleted meanwhile are dropped. After a
  crash of the node, the edits of the last second or two are missing from
  the database; the Yjs clients send them again when they resync.
  """
  use GenServer

  require Logger

  import Ecto.Query

  alias Padocs.Document.{Document, Update}
  alias Padocs.SqliteRepo, as: Repo

  # SQLite allows 32,766 parameters per statement, 4 per row
  @chunk_size 1_000
  @slow_ms 200
  @max_retries 5

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc """
  Hands over `data`, an update of the content of the document of `id` made
  between `started_at` and `ended_at`, to be appended at the next write.
  """
  def append(server \\ __MODULE__, id, data, started_at, ended_at) do
    GenServer.cast(server, {:append, id, data, started_at, ended_at})
  end

  @doc """
  Writes the updates received so far: `:ok`, or `:error` if the write
  failed (they are kept for the next one).
  """
  def sync(server \\ __MODULE__) do
    GenServer.call(server, :sync, :infinity)
  end

  @impl true
  def init(opts) do
    # to write what is left on shutdown
    Process.flag(:trap_exit, true)
    interval = Keyword.get(opts, :interval_ms, 1_000)
    max_retries = Keyword.get(opts, :max_retries, @max_retries)
    insert_fun = Keyword.get(opts, :insert_fun, &Repo.insert_all(Update, &1))
    schedule(interval)

    {:ok,
     %{
       interval: interval,
       max_retries: max_retries,
       insert_fun: insert_fun,
       retries: 0,
       pending: []
     }}
  end

  @impl true
  def handle_cast({:append, id, data, started_at, ended_at}, state) do
    row = %{document_id: id, data: data, started_at: started_at, ended_at: ended_at}
    {:noreply, %{state | pending: [row | state.pending]}}
  end

  @impl true
  def handle_call(:sync, _from, state) do
    {status, state} = write(state)
    {:reply, status, state}
  end

  @impl true
  def handle_info(:write, state) do
    {_status, state} = write(state)
    schedule(state.interval)
    {:noreply, state}
  end

  @impl true
  def terminate(_reason, state) do
    {_status, state} = write(state)

    if state.pending != [] do
      Logger.error("#{length(state.pending)} document updates not saved on stopping")
    end
  end

  defp schedule(interval), do: Process.send_after(self(), :write, interval)

  defp write(%{pending: []} = state), do: {:ok, state}

  defp write(state) do
    rows = Enum.reverse(state.pending)
    start = System.monotonic_time()
    left = insert(rows, state.insert_fun)

    {status, left, dropped, retries} =
      cond do
        left == [] ->
          {:ok, [], 0, 0}

        state.retries + 1 >= state.max_retries ->
          # Isolate poison rows so one persistently invalid update cannot wedge
          # every other document forever, while preserving rows that fail for
          # transient DB/lock reasons (ADR 0009).
          {kept, dropped} = isolate_and_write(left, state.insert_fun)
          status = if(kept == [] and dropped == 0, do: :ok, else: :error)
          {status, kept, dropped, 0}

        true ->
          {:error, left, 0, state.retries + 1}
      end

    duration = System.monotonic_time() - start
    failed = length(left) + dropped
    written = length(rows) - failed

    :telemetry.execute(
      [:padocs, :update_writer, :stop],
      %{duration: duration, rows: written, failed: failed},
      %{}
    )

    duration_ms = System.convert_time_unit(duration, :native, :millisecond)

    if duration_ms >= @slow_ms do
      {:message_queue_len, queue} = Process.info(self(), :message_queue_len)

      Logger.warning(
        "Slow write of #{length(rows)} document updates: #{duration_ms} ms " <>
          "(#{queue} messages waiting)"
      )
    end

    {status, %{state | pending: Enum.reverse(left), retries: retries}}
  end

  defp isolate_and_write(rows, insert_fun) do
    {kept, dropped} = do_isolate(rows, insert_fun, 0)

    if dropped > 0 do
      Logger.error("Dropped #{dropped} unwriteable document updates")
    end

    {kept, dropped}
  end

  # Subdivides failing batches via binary splitting so a large backlog recovers
  # in batched writes after an outage rather than 1 write per row, while still
  # isolating poison rows and stopping at the first transient failure to
  # preserve per-document ordering.
  defp do_isolate([], _insert_fun, dropped), do: {[], dropped}

  defp do_isolate([row], insert_fun, dropped) do
    try do
      insert_fun.([row])
      {[], dropped}
    rescue
      error ->
        if permanent_row_error?(error) do
          Logger.error(
            "Dropping document update for #{inspect(row.document_id)} after repeated failures: " <>
              Exception.format(:error, error, __STACKTRACE__)
          )

          {[], dropped + 1}
        else
          Logger.error(
            "Keeping 1 document update after transient failure on #{inspect(row.document_id)}: " <>
              Exception.format(:error, error, __STACKTRACE__)
          )

          {[row], dropped}
        end
    end
  end

  defp do_isolate(rows, insert_fun, dropped) when length(rows) > @chunk_size do
    {chunk, rest} = Enum.split(rows, @chunk_size)

    case do_isolate(chunk, insert_fun, dropped) do
      {[], dropped} -> do_isolate(rest, insert_fun, dropped)
      {kept_chunk, dropped} -> {kept_chunk ++ rest, dropped}
    end
  end

  defp do_isolate(rows, insert_fun, dropped) do
    try do
      insert_fun.(rows)
      {[], dropped}
    rescue
      error ->
        if permanent_row_error?(error) do
          {left, right} = Enum.split(rows, div(length(rows), 2))

          case do_isolate(left, insert_fun, dropped) do
            {[], dropped} -> do_isolate(right, insert_fun, dropped)
            {kept_left, dropped} -> {kept_left ++ right, dropped}
          end
        else
          Logger.error(
            "Keeping #{length(rows)} document updates after transient failure: " <>
              Exception.format(:error, error, __STACKTRACE__)
          )

          {rows, dropped}
        end
    end
  end

  # Only permanent schema/constraint violations justify dropping an update;
  # lock, connection, ETS/repo-restart, or storage outages must keep the row
  # for retry (ADR 0009).
  defp permanent_row_error?(%Ecto.ConstraintError{}), do: true
  defp permanent_row_error?(%Ecto.ChangeError{}), do: true

  defp permanent_row_error?(error) do
    message = error |> Exception.message() |> String.downcase()

    String.contains?(message, "constraint failed") or
      String.contains?(message, "datatype mismatch")
  end

  # The rows not written, in order: those of the chunk that failed and after,
  # less those of documents deleted meanwhile.
  defp insert([], _insert_fun), do: []

  defp insert(rows, insert_fun) do
    rows
    |> Enum.chunk_every(@chunk_size)
    |> Enum.reduce_while(0, fn chunk, written ->
      try do
        insert_fun.(chunk)
        {:cont, written + length(chunk)}
      rescue
        error ->
          Logger.error(
            "Writing #{length(chunk)} document updates failed: " <>
              Exception.format(:error, error, __STACKTRACE__)
          )

          {:halt, written}
      end
    end)
    |> then(fn written ->
      left = Enum.drop(rows, written)
      kept = if left == [], do: [], else: existing(left)

      # fewer: those of deleted documents made it fail, tried again without
      if length(kept) < length(left), do: insert(kept, insert_fun), else: kept
    end)
  end

  # `rows` less those whose document no longer exists, which would fail the
  # whole statement again; all of them if that cannot be told.
  defp existing(rows) do
    ids = rows |> Enum.map(& &1.document_id) |> Enum.uniq()
    found = Repo.all(from d in Document, where: d.id in ^ids, select: d.id) |> MapSet.new()
    {kept, dropped} = Enum.split_with(rows, &MapSet.member?(found, &1.document_id))

    if dropped != [] do
      Logger.warning("Dropped #{length(dropped)} updates of deleted documents")
    end

    kept
  rescue
    _ -> rows
  end
end
