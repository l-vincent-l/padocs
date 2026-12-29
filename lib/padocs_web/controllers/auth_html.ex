defmodule PadocsWeb.AuthHTML do
  @moduledoc "The pages of AuthController."
  use PadocsWeb, :html

  def sign_in(assigns) do
    ~H"""
    <.auth_page flash={@flash} title={gettext("Sign in")}>
      <.form for={@form} id="password-sign-in" action={~p"/sign-in"} class="flex flex-col gap-1">
        <.input
          field={@form[:email]}
          type="email"
          label={gettext("Email")}
          autocomplete="username"
          required
        />
        <.input
          field={@form[:password]}
          type="password"
          label={gettext("Password")}
          autocomplete="current-password"
          required
        />
        <.input
          field={@form[:remember_me]}
          type="checkbox"
          label={gettext("Remember me")}
          value="true"
        />
        <.button variant="primary" class="btn btn-primary w-full">{gettext("Sign in")}</.button>
      </.form>
      <p class="text-sm">
        <.link href={~p"/reset"} class="link">{gettext("Forgot your password?")}</.link>
        · <.link href={~p"/register"} class="link">{gettext("Need an account?")}</.link>
      </p>

      <div class="divider text-xs uppercase text-base-content/60">{gettext("or")}</div>

      <.form for={@form} id="magic-link" action={~p"/magic-link"} class="flex flex-col gap-1">
        <p class="mb-1 text-xs text-base-content/70">
          {gettext("Sign in without a password:")}
        </p>
        <.input
          field={@form[:email]}
          id="magic-link-email"
          type="email"
          label={gettext("Email")}
          autocomplete="username"
          required
        />
        <.button class="btn w-full">{gettext("Email me a sign-in link")}</.button>
      </.form>

      <div :if={@providers != []} class="divider text-xs uppercase text-base-content/60">
        {gettext("or")}
      </div>

      <%!-- only the providers whose OAuth application is configured --%>
      <div :if={@providers != []} class="flex flex-col gap-2">
        <a :if={"github" in @providers} href={~p"/auth/user/github"} class="btn w-full">
          <svg
            viewBox="0 0 24 24"
            aria-hidden="true"
            class="size-5 shrink-0 fill-current"
          >
            <path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12" />
          </svg>
          {gettext("Sign in with %{provider}", provider: "GitHub")}
        </a>
        <a :if={"gitlab" in @providers} href={~p"/auth/user/gitlab"} class="btn w-full">
          <img src={~p"/images/gitlab.svg"} alt="" class="size-5 shrink-0" />
          {gettext("Sign in with %{provider}", provider: "GitLab")}
        </a>
      </div>
    </.auth_page>
    """
  end

  def register(assigns) do
    ~H"""
    <.auth_page flash={@flash} title={gettext("Register")}>
      <.form for={@form} id="register" action={~p"/register"} class="flex flex-col gap-1">
        <.input
          field={@form[:email]}
          type="email"
          label={gettext("Email")}
          autocomplete="username"
          required
        />
        <.input
          field={@form[:password]}
          type="password"
          label={gettext("Password")}
          autocomplete="new-password"
          required
        />
        <.input
          field={@form[:password_confirmation]}
          type="password"
          label={gettext("Password confirmation")}
          autocomplete="new-password"
          required
        />
        <.button variant="primary" class="btn btn-primary w-full">{gettext("Register")}</.button>
      </.form>
      <p class="text-sm">
        <.link href={~p"/sign-in"} class="link">{gettext("Already have an account?")}</.link>
      </p>
    </.auth_page>
    """
  end

  def reset(assigns) do
    ~H"""
    <.auth_page flash={@flash} title={gettext("Reset your password")}>
      <.form for={@form} id="reset" action={~p"/reset"} class="flex flex-col gap-1">
        <.input
          field={@form[:email]}
          type="email"
          label={gettext("Email")}
          autocomplete="username"
          required
        />
        <.button variant="primary" class="btn btn-primary w-full">{gettext("Send a reset link")}</.button>
      </.form>
      <p class="text-sm">
        <.link href={~p"/sign-in"} class="link">{gettext("Back to sign in")}</.link>
      </p>
    </.auth_page>
    """
  end

  def edit_password(assigns) do
    ~H"""
    <.auth_page flash={@flash} title={gettext("Choose a new password")}>
      <.form
        for={@form}
        id="edit-password"
        action={~p"/password-reset/#{@token}"}
        class="flex flex-col gap-1"
      >
        <.input
          field={@form[:password]}
          type="password"
          label={gettext("Password")}
          autocomplete="new-password"
          required
        />
        <.input
          field={@form[:password_confirmation]}
          type="password"
          label={gettext("Password confirmation")}
          autocomplete="new-password"
          required
        />
        <.button variant="primary" class="btn btn-primary w-full">{gettext("Reset the password")}</.button>
      </.form>
    </.auth_page>
    """
  end

  def email_link(assigns) do
    ~H"""
    <.auth_page flash={@flash} title={@title}>
      <p class="text-sm">{@email}</p>
      <.form for={%{}} id="link" action={@action} class="flex flex-col gap-1">
        <.input
          :if={assigns[:remember_me]}
          name="remember_me"
          type="checkbox"
          label={gettext("Remember me")}
          value="true"
        />
        <.button variant="primary" class="btn btn-primary w-full">{@title}</.button>
      </.form>
    </.auth_page>
    """
  end

  attr :flash, :map, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true

  defp auth_page(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <section class="mx-auto flex w-full max-w-sm flex-col gap-4 rounded-[4px] border border-(--color-border-strong) bg-base-100 p-6 shadow-sheet">
        <h1 class="text-xl font-semibold tracking-tight">{@title}</h1>
        {render_slot(@inner_block)}
      </section>
    </Layouts.app>
    """
  end
end
