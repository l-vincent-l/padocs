defmodule Padocs.SqliteRepo.Migrations.LowercaseUserEmails do
  @moduledoc """
  Normalizes stored email addresses (and matching token `sent_to` values) to
  lowercase so SQLite's case-sensitive `users_unique_email_index` enforces
  case-insensitive uniqueness and can be used directly by email lookups.
  """
  use Ecto.Migration

  def up do
    # Update token recipients matching each user's current email first so
    # existing confirmation, login and reset links remain valid.
    execute """
    UPDATE users_tokens
    SET sent_to = lower(sent_to)
    WHERE sent_to IS NOT NULL
      AND sent_to != lower(sent_to)
      AND EXISTS (
        SELECT 1 FROM users
        WHERE users.id = users_tokens.user_id AND users.email = users_tokens.sent_to
      )
    """

    execute "UPDATE users SET email = lower(email) WHERE email != lower(email)"
  end

  def down, do: :ok
end
