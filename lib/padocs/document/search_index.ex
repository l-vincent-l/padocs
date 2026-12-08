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
  - every `:interval_ms` (5 s by default), it indexes again the documents
    that changed, in one transaction;
  - `sync/0` does it at once.

  The index is shared by the nodes sharing the database: the node where a
  document changed indexes it. A failed update is logged and tried again at
  the next one.
  """
  use GenServer

  require Logger

  alias Padocs.Document.Search

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Tells that the document of `id` changed, to index it again at the next
  update.
  """
  def changed(id), do: GenServer.cast(__MODULE__, {:changed, id})

  @doc """
  Indexes the documents changed so far: `:ok`, or `:error` if it failed
  (they are kept for the next update).
  """
  def sync, do: GenServer.call(__MODULE__, :sync, :infinity)

  @impl true
  def init(opts) do
    state = %{
      pending: MapSet.new(),
      interval_ms: Keyword.get(opts, :interval_ms, 5_000),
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
    {:noreply, %{state | pending: MapSet.put(state.pending, id), timer: timer}}
  end

  @impl true
  def handle_info(:update, state) do
    {_result, state} = update(%{state | timer: nil})
    {:noreply, state}
  end

  @impl true
  def handle_call(:sync, _from, state) do
    if state.timer, do: Process.cancel_timer(state.timer)
    {result, state} = update(%{state | timer: nil})
    {:reply, result, state}
  end

  defp update(state) do
    if Enum.empty?(state.pending) do
      {:ok, state}
    else
      ids = MapSet.to_list(state.pending)

      result =
        try do
          Search.index_documents(ids)
        rescue
          error -> {:error, error}
        end

      case result do
        :ok ->
          {:ok, %{state | pending: MapSet.new()}}

        error ->
          Logger.warning("Search index not updated, tried again later: #{inspect(error)}")
          timer = Process.send_after(self(), :update, state.interval_ms)
          {:error, %{state | timer: timer}}
      end
    end
  end
end
