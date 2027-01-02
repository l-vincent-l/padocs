defmodule PadocsWeb.ReturnTo do
  @moduledoc """
  The page a signed-out user wanted, kept in the session (`:return_to`) to
  come back to once signed in (see `PadocsWeb.UserAuth.log_in_user/3`): never
  in the address, where anyone could put any destination.

  Only a local path, among those that need an account: a document
  (`/documents…`), a link to write (`/w/<token>`), the confirmation of an
  address (`/confirm_new_user/<token>`).
  """

  @prefixes ["/documents", "/w/", "/confirm_new_user/"]

  @doc "`path` if it is a local path signing in may go back to, else `nil`."
  def safe(path) when is_binary(path) do
    local? =
      String.starts_with?(path, "/") and not String.starts_with?(path, "//") and
        not String.contains?(path, ["\\", "\r", "\n", "\t", "\0"])

    if local? and Enum.any?(@prefixes, &prefix?(path, &1)), do: path
  end

  def safe(_path), do: nil

  # "/documents" as a whole segment: not "/documentsX".
  defp prefix?(path, "/documents" = prefix),
    do: path == prefix or String.starts_with?(path, [prefix <> "/", prefix <> "?"])

  defp prefix?(path, prefix), do: String.starts_with?(path, prefix)
end
