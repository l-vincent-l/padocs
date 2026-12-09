defmodule Padocs.SqliteRepo do
  # A local SQLite file, or a libSQL server: see :repo_adapter in
  # config/config.exs.
  use Ecto.Repo,
    otp_app: :padocs,
    adapter: Application.compile_env(:padocs, :repo_adapter, Ecto.Adapters.SQLite3)

  # Transactions take the write lock when they begin, waiting for it: one
  # that read before writing would otherwise fail at once ("Database busy"
  # on SQLite, "database is locked" on libSQL) if another connection wrote
  # in between, as the search index does every few seconds. Here rather than
  # as ecto_sqlite3's :default_transaction_mode, which ecto_hrana ignores.
  @impl true
  def default_options(:transaction), do: [mode: :immediate]
  def default_options(_operation), do: []
end
