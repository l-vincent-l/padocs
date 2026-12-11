defmodule Padocs.SqliteRepo.Migrations.LowercaseUserEmails do
  @moduledoc """
  Normalizes stored email addresses (and matching token `sent_to` values) to
  lowercase so SQLite's case-sensitive `users_unique_email_index` enforces
  case-insensitive uniqueness and can be used directly by email lookups.
  """
  use Ecto.Migration

  def up do
    # Normalize in Elixir with `String.downcase/1` (matching User.email_changeset/2)
    # rather than SQLite's ASCII-only `lower()`, and check for collisions first.
    %{rows: rows} = repo().query!("SELECT id, email FROM users", [])

    collisions =
      rows
      |> Enum.group_by(fn [_id, email] -> String.downcase(email) end)
      |> Enum.filter(fn {_down, group} -> length(group) > 1 end)

    if collisions != [] do
      emails = Enum.map_join(collisions, ", ", &elem(&1, 0))

      raise "Cannot lowercase user emails: case-insensitive duplicate(s) exist for #{emails}"
    end

    for [id, email] <- rows,
        downcased = String.downcase(email),
        downcased != email do
      # Update token recipients matching the user's current email first so
      # existing confirmation, login and reset links remain valid.
      repo().query!(
        "UPDATE users_tokens SET sent_to = ? WHERE user_id = ? AND sent_to = ?",
        [downcased, id, email]
      )

      repo().query!("UPDATE users SET email = ? WHERE id = ?", [downcased, id])
    end

    :ok
  end

  def down, do: :ok
end
