defmodule Padocs.Accounts.UserNotifier do
  @moduledoc """
  The emails sent to users: links to confirm, sign in, reset a password. In
  their language (see `PadocsWeb.Locale`).
  """
  use Gettext, backend: PadocsWeb.Gettext
  import Swoosh.Email

  alias Padocs.Mailer

  def deliver_confirmation_instructions(user, url) do
    in_locale(user, fn ->
      intro = gettext("Click this link to confirm your email address:")
      escaped_url = escape(url)

      deliver(
        user.email,
        gettext("Confirm your email address"),
        """
        <p>#{escape(intro)}</p>
        <p><a href="#{escaped_url}">#{escaped_url}</a></p>
        """,
        """
        #{intro}

        #{url}
        """
      )
    end)
  end

  def deliver_login_instructions(user, url) do
    in_locale(user, fn ->
      intro_html =
        gettext("Hello, %{email}! Click this link to sign in:", email: escape(user.email))

      intro_text = gettext("Hello, %{email}! Click this link to sign in:", email: user.email)
      escaped_url = escape(url)

      deliver(
        user.email,
        gettext("Your sign-in link"),
        """
        <p>#{intro_html}</p>
        <p><a href="#{escaped_url}">#{escaped_url}</a></p>
        """,
        """
        #{intro_text}

        #{url}
        """
      )
    end)
  end

  def deliver_reset_password_instructions(user, url) do
    in_locale(user, fn ->
      intro = gettext("Click this link to reset your password:")
      escaped_url = escape(url)

      deliver(
        user.email,
        gettext("Reset your password"),
        """
        <p>#{escape(intro)}</p>
        <p><a href="#{escaped_url}">#{escaped_url}</a></p>
        """,
        """
        #{intro}

        #{url}
        """
      )
    end)
  end

  # In the language the user chose, else the one of the request that sends it
  # (the page they are on).
  defp in_locale(%{locale: locale}, fun) when is_binary(locale),
    do: Gettext.with_locale(PadocsWeb.Gettext, locale, fun)

  defp in_locale(_user, fun), do: fun.()

  defp escape(value), do: value |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

  defp deliver(recipient, subject, html, text) do
    email =
      new()
      |> from({"noreply", "noreply@example.com"})
      |> to(recipient)
      |> subject(subject)
      |> html_body(html)
      |> text_body(text)

    with {:ok, _metadata} <- Mailer.deliver(email), do: {:ok, email}
  end
end
