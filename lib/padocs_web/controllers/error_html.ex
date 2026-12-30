defmodule PadocsWeb.ErrorHTML do
  @moduledoc """
  Renders styled HTML error pages matching Padocs' brutalist theme without
  relying on LiveView or database access.
  """
  use PadocsWeb, :html

  def render("404.html", assigns) do
    error_page(
      Map.merge(assigns, %{
        code: "404",
        title: gettext("Page not found"),
        message: gettext("The page you are looking for does not exist or was moved.")
      })
    )
  end

  def render("500.html", assigns) do
    error_page(
      Map.merge(assigns, %{
        code: "500",
        title: gettext("Something went wrong"),
        message: gettext("An unexpected error occurred. Try again in a moment.")
      })
    )
  end

  def render(template, assigns) do
    code = String.trim_trailing(template, ".html")

    error_page(
      Map.merge(assigns, %{
        code: code,
        title: Phoenix.Controller.status_message_from_template(template),
        message: nil
      })
    )
  end

  defp error_page(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang={Gettext.get_locale(Padocs.Gettext)}>
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>{@code} · {@title} · Padocs</title>
        <link rel="stylesheet" href={~p"/assets/css/app.css"} />
      </head>
      <body class="flex min-h-dvh flex-col bg-base-100 text-base-content">
        <%!-- the bar of the other pages (see Layouts.app), the user unknown here --%>
        <header class="navbar h-12 min-h-12 border-b border-(--color-border) bg-(--color-chrome) px-2.5 sm:px-3.5">
          <div class="flex-1">
            <Layouts.logo />
          </div>
        </header>
        <main class="flex flex-1 items-center justify-center px-4 py-12">
          <section class="w-full max-w-md border-2 border-base-content bg-base-100 p-6 shadow-hard">
            <p class="inline-block border-2 border-base-content bg-base-300 px-2 py-0.5 text-xs font-medium tabular-nums">
              {@code}
            </p>
            <h1 class="mt-3 text-xl uppercase">{@title}</h1>
            <p :if={@message} class="mt-2 text-sm text-base-content/75">
              {@message}
            </p>
            <div class="mt-6">
              <a href={~p"/documents"} class="btn btn-primary btn-sm">
                <.icon name="hero-arrow-left-micro" class="size-4" /> {gettext(
                  "Back to the documents"
                )}
              </a>
            </div>
          </section>
        </main>
      </body>
    </html>
    """
  end
end
