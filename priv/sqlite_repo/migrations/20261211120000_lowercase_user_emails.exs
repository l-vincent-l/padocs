defmodule Padocs.SqliteRepo.Migrations.LowercaseUserEmails do
  @moduledoc """
  Normalizes stored email addresses to lowercase so SQLite's case-sensitive
  `users_unique_email_index` enforces case-insensitive uniqueness and can be
  used directly by email lookups.
  """
  use Ecto.Migration

  def up do
    execute "UPDATE users SET email = lower(email) WHERE email != lower(email)"
  end

  def down, do: :ok
end
