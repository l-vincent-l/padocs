defmodule PadocsWeb.AuthHTML do
  @moduledoc "The pages of AuthController."
  use PadocsWeb, :html

  # One address for every way of signing in: the password, or a link sent to
  # the address (the second button of the same form), then the providers
  # configured. A failed attempt keeps the address and says why next to the
  # fields.
  def sign_in(assigns) do
    ~H"""
    <.auth_page
      flash={@flash}
      title={gettext("Sign in")}
      sign_in_link={false}
      link_notice?={@link_notice?}
    >
      <.form for={@form} id="password-sign-in" action={~p"/sign-in"} class="flex flex-col">
        <p
          :if={@error}
          id="sign-in-error"
          role="alert"
          class="mb-4 flex items-start gap-2 rounded-[3px] border border-error/40 bg-error/8 px-3 py-2 text-sm text-base-content"
        >
          <.icon name="hero-exclamation-circle-mini" class="mt-0.5 size-4 shrink-0 text-error" />
          {@error}
        </p>
        <.input
          field={@form[:email]}
          type="email"
          label={gettext("Email")}
          autocomplete="username"
          autofocus={!@error}
          required
        />
        <.input
          field={@form[:password]}
          type="password"
          label={gettext("Password")}
          autocomplete="current-password"
          autofocus={!!@error}
          aria-invalid={@error && "true"}
          aria-describedby={@error && "sign-in-error"}
        />
        <div class="-mt-1 mb-3 flex flex-wrap items-center justify-between gap-x-3">
          <%!-- Checked at first; after a failed attempt, as it was sent --%>
          <.input
            field={@form[:remember_me]}
            type="checkbox"
            label={gettext("Remember me")}
            value="true"
            checked={@form[:remember_me].value in [nil, "true"]}
          />
          <.link id="forgot-password" href={~p"/reset"} class="link mb-2 text-sm">
            {gettext("Forgot your password?")}
          </.link>
        </div>
        <.button variant="primary" class="btn btn-primary w-full">{gettext("Sign in")}</.button>

        <div class="divider my-4 text-xs text-base-content/70">{gettext("or")}</div>

        <div class="flex flex-col gap-2">
          <button
            id="magic-link-submit"
            type="submit"
            formaction={~p"/magic-link"}
            class="btn h-auto min-h-10 w-full py-2 leading-snug"
          >
            <%!-- the label alone on a phone, where the icon made it wrap --%>
            <.icon name="hero-envelope" class="hidden size-5 shrink-0 sm:block" />
            {gettext("Email me a sign-in link")}
          </button>
          <a
            :if={"github" in @providers}
            id="sign-in-github"
            href={~p"/auth/user/github"}
            class="btn w-full"
          >
            <svg viewBox="0 0 24 24" aria-hidden="true" class="size-5 shrink-0 fill-current">
              <path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12" />
            </svg>
            {gettext("Sign in with %{provider}", provider: "GitHub")}
          </a>
          <a
            :if={"gitlab" in @providers}
            id="sign-in-gitlab"
            href={~p"/auth/user/gitlab"}
            class="btn w-full"
          >
            <img src={~p"/images/gitlab.svg"} alt="" class="size-5 shrink-0" />
            {gettext("Sign in with %{provider}", provider: "GitLab")}
          </a>
        </div>
      </.form>
      <:footer>
        {gettext("No account yet?")}
        <.link id="register-link" href={~p"/register"} class="link font-medium whitespace-nowrap">
          {gettext("Create an account")}
        </.link>
      </:footer>
    </.auth_page>
    """
  end

  def register(assigns) do
    ~H"""
    <.auth_page flash={@flash} title={gettext("Register")} link_notice?={@link_notice?}>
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
        <.button variant="primary" class="btn btn-primary mt-1 w-full">
          {gettext("Register")}
        </.button>
      </.form>
      <:footer>
        {gettext("Already have an account?")}
        <.link id="sign-in-link" href={~p"/sign-in"} class="link font-medium whitespace-nowrap">
          {gettext("Sign in")}
        </.link>
      </:footer>
    </.auth_page>
    """
  end

  def reset(assigns) do
    ~H"""
    <.auth_page flash={@flash} title={gettext("Reset your password")}>
      <p class="text-sm text-base-content/80">
        {gettext("We will send a link to this address to choose a new password.")}
      </p>
      <.form for={@form} id="reset" action={~p"/reset"} class="flex flex-col gap-1">
        <.input
          field={@form[:email]}
          type="email"
          label={gettext("Email")}
          autocomplete="username"
          required
        />
        <.button variant="primary" class="btn btn-primary mt-1 w-full">
          {gettext("Send a reset link")}
        </.button>
      </.form>
      <:footer>
        <.link id="sign-in-link" href={~p"/sign-in"} class="link font-medium">
          {gettext("Back to sign in")}
        </.link>
      </:footer>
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
  attr :sign_in_link, :boolean, default: true, doc: "see `PadocsWeb.Layouts.app/1`"

  attr :link_notice?, :boolean,
    default: false,
    doc: "whether the user comes from a link to write a document, which needs an account"

  slot :inner_block, required: true
  slot :footer, doc: "the way to the other pages (an account, signing in), under the sheet's rule"

  # A sheet on the desk, as a document is: the title, the form, and a foot
  # set apart for going to another of these pages.
  defp auth_page(assigns) do
    ~H"""
    <Layouts.app flash={@flash} sign_in_link={@sign_in_link}>
      <section class="auth-sheet mx-auto w-full max-w-sm overflow-hidden rounded-[4px] border border-(--color-border-strong) bg-base-100 shadow-sheet">
        <div class="flex flex-col gap-4 px-6 pt-6 pb-5 sm:px-7 sm:pt-7">
          <h1 class="text-2xl font-semibold tracking-tight text-balance">{@title}</h1>
          <p
            :if={@link_notice?}
            id="link-notice"
            class="flex items-start gap-2 rounded-[3px] border border-primary/40 bg-primary/8 px-3 py-2 text-sm text-base-content"
          >
            <.icon name="hero-pencil-square" class="mt-0.5 size-4 shrink-0 text-primary" />
            {gettext("Sign in or create an account to edit this document.")}
          </p>
          {render_slot(@inner_block)}
        </div>
        <footer
          :if={@footer != []}
          class="border-t border-(--color-border) bg-(--color-surface-subtle) px-6 py-3.5 text-sm text-base-content/80 sm:px-7"
        >
          {render_slot(@footer)}
        </footer>
      </section>
    </Layouts.app>
    """
  end
end
