defmodule Padocs.Files.Sweeper do
  @moduledoc """
  Deletes, every `:interval_ms` (15 minutes by default):

    * the files without document older than `:max_age_ms` (an hour): the
      images of imports that stopped in the browser before creating their
      documents (see `Padocs.Files.delete_pending/1`);
    * the files no version of their document uses any more, in documents
      left for `:unused_after_ms` (a day), long after an undo could bring an
      image back (see `Padocs.Files.delete_unused_files/2`).

  On every node: deleting them twice is harmless, and a document is claimed
  before its files are checked. Without `:interval_ms` (`nil`, as in the
  tests), it never runs by itself.
  """
  use GenServer

  require Logger

  alias Padocs.Files

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "Deletes them now: `%{pending: count, unused: count}`, the numbers deleted."
  def sweep, do: GenServer.call(__MODULE__, :sweep)

  @impl true
  def init(opts) do
    state = %{
      interval_ms: Keyword.get(opts, :interval_ms, :timer.minutes(15)),
      max_age_ms: Keyword.get(opts, :max_age_ms, :timer.hours(1)),
      unused_after_ms: Keyword.get(opts, :unused_after_ms, :timer.hours(24))
    }

    schedule(state)
    {:ok, state}
  end

  @impl true
  def handle_call(:sweep, _from, state), do: {:reply, run(state), state}

  @impl true
  def handle_info(:sweep, state) do
    run(state)
    schedule(state)
    {:noreply, state}
  end

  defp run(state) do
    now = DateTime.utc_now()

    pending = Files.delete_pending(DateTime.add(now, -state.max_age_ms, :millisecond))
    if pending > 0, do: Logger.info("Deleted #{pending} files of imports never done")

    unused = Files.delete_unused_files(DateTime.add(now, -state.unused_after_ms, :millisecond))
    if unused > 0, do: Logger.info("Deleted #{unused} files no version uses")

    %{pending: pending, unused: unused}
  end

  defp schedule(%{interval_ms: nil}), do: :ok
  defp schedule(%{interval_ms: interval}), do: Process.send_after(self(), :sweep, interval)
end
