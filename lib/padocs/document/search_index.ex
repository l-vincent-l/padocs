defmodule Padocs.Document.SearchIndex do
  @moduledoc """
  Keeps the search index up to date (see `Padocs.Document.Search`), in the
  database:

  - when started, it indexes the documents changed since they were indexed
    and removes those deleted for good, in the background (unless
    `build: false`, as in the tests, which start without database): what the
    last run had not indexed yet, and the documents deleted with their
    parent;
  - `changed/1` tells it that a document's title or body changed, or that it
    was deleted, without waiting: e.g. its excerpt saved, about every 10 s
    while it is being edited (see `Padocs.Document.History`);
  - every `:interval_ms` (5 s by default), it indexes pending documents in
    bounded batches of up to 100 documents (one transaction per batch,
    rescheduling immediately while more remain; see ADR 0024);
  - `sync/0` drains all pending batches at once.

  The index is shared by the nodes sharing the database: the node where a
  document changed indexes it. A failed update is logged and tried again at
  the next one.
  """
  use GenServer

  require Logger

  alias Padocs.Document.Search

  # Maximum documents prepared and committed per indexing cycle, keeping RAM
  # bounded even when thousands of documents change or are purged at once.
  @batch_size 100

  def start_link(opts) do
    gen_opts =
      case Keyword.get(opts, :name, __MODULE__) do
        nil -> []
        name -> [name: name]
      end

    GenServer.start_link(__MODULE__, opts, gen_opts)
  end

  @doc """
  Tells that the document of `id` changed, to index it again at the next
  update.
  """
  def changed(server \\ __MODULE__, id), do: GenServer.cast(server, {:changed, id})

  @doc """
  Indexes all documents changed so far, in bounded batches of up to
  `#{@batch_size}` documents (one transaction per batch).

  Returns `:ok` once all pending batches have been committed, or `:error` if a
  batch fails. Earlier committed batches stay indexed; the failed batch and any
  remaining pending ids are kept and scheduled for the next update.
  """
  def sync(server \\ __MODULE__), do: GenServer.call(server, :sync, :infinity)

  @impl true
  def init(opts) do
    state = %{
      pending_set: MapSet.new(),
      pending_queue: :queue.new(),
      interval_ms: Keyword.get(opts, :interval_ms, 5_000),
      batch_size: Keyword.get(opts, :batch_size, @batch_size),
      index_fun: Keyword.get(opts, :index_fun, &Search.index_documents/1),
      timer: nil
    }

    if Keyword.get(opts, :build, true),
      do: {:ok, state, {:continue, :build}},
      else: {:ok, state}
  end

  @impl true
  def handle_continue(:build, state) do
    {us, result} = :timer.tc(&Search.index_changed/0)

    case result do
      {:ok, count} ->
        Logger.info("Search index: #{count} documents indexed in #{div(us, 1000)} ms")

      error ->
        Logger.error("Search index not updated: #{inspect(error)}")
    end

    {:noreply, state}
  end

  @impl true
  def handle_cast({:changed, id}, state) do
    timer = state.timer || Process.send_after(self(), :update, state.interval_ms)
    {:noreply, %{enqueue(state, id) | timer: timer}}
  end

  @impl true
  def handle_info(:update, state) do
    {_result, state} = update_batch(%{state | timer: nil})
    {:noreply, state}
  end

  @impl true
  def handle_call(:sync, _from, state) do
    if state.timer, do: Process.cancel_timer(state.timer)
    {result, state} = sync_all(%{state | timer: nil})
    {:reply, result, state}
  end

  defp sync_all(state) do
    if pending_empty?(state) do
      {:ok, state}
    else
      case index_next_batch(state) do
        {:ok, state} -> sync_all(state)
        error -> error
      end
    end
  end

  defp update_batch(state) do
    if pending_empty?(state) do
      {:ok, state}
    else
      case index_next_batch(state) do
        {:ok, state} ->
          timer =
            if pending_empty?(state),
              do: nil,
              else: Process.send_after(self(), :update, 0)

          {:ok, %{state | timer: timer}}

        error ->
          error
      end
    end
  end

  defp index_next_batch(state) do
    {batch, rest_queue} = take_batch(state.pending_queue, state.batch_size, [])

    result =
      try do
        state.index_fun.(batch)
      rescue
        error -> {:error, error}
      end

    case result do
      :ok ->
        pending_set = MapSet.difference(state.pending_set, MapSet.new(batch))
        {:ok, %{state | pending_set: pending_set, pending_queue: rest_queue}}

      error ->
        Logger.warning("Search index not updated, tried again later: #{inspect(error)}")
        timer = Process.send_after(self(), :update, state.interval_ms)
        {:error, %{state | timer: timer}}
    end
  end

  defp enqueue(state, id) do
    if MapSet.member?(state.pending_set, id) do
      state
    else
      %{
        state
        | pending_set: MapSet.put(state.pending_set, id),
          pending_queue: :queue.in(id, state.pending_queue)
      }
    end
  end

  defp pending_empty?(state), do: MapSet.size(state.pending_set) == 0

  defp take_batch(queue, 0, acc), do: {Enum.reverse(acc), queue}

  defp take_batch(queue, n, acc) do
    case :queue.out(queue) do
      {{:value, id}, rest} -> take_batch(rest, n - 1, [id | acc])
      {:empty, queue} -> {Enum.reverse(acc), queue}
    end
  end
end
