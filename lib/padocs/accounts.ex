defmodule Padocs.Accounts do
  @moduledoc """
  The accounts, and the ways of signing in to them: a password, a link sent by
  email ("magic link"), or a GitHub or GitLab account. Signing in gives a
  session token (see `Padocs.Accounts.UserToken`).

  An account registered with a password can be used at once; a link is sent to
  confirm its address, used signed in to the account. Using a sign-in link or a
  password reset link also confirms it, as does GitHub or GitLab for the
  addresses they verified.

  The address must be confirmed within 7 days: after that, the password no
  longer signs in to the account, and a password reset (which confirms it) is
  the way back. Whoever registered with an address that is not theirs does not
  keep the account.

  Administrators are accounts whose address is listed in `ADMIN_EMAILS` and
  confirmed (see `admin?/1` and ADR 0017). The role is never stored: it is
  checked on each request against the configuration read at start.
  """
  import Ecto.Query

  require Logger

  alias Ecto.Changeset
  alias Padocs.Accounts.{User, UserIdentity, UserNotifier, UserToken}
  alias Padocs.SqliteRepo, as: Repo

  ## Users

  def get_user_by_email(email) when is_binary(email), do: Repo.one(User.by_email_query(email))

  @confirmation_delay_in_days 7

  @doc "The user of `email`, if `password` is theirs."
  def get_user_by_email_and_password(email, password)
      when is_binary(email) and is_binary(password) do
    user = get_user_by_email(email)
    if User.valid_password?(user, password), do: user
  end

  @doc """
  When the password stops signing in to the account of `user` if its address
  is still unconfirmed: `nil` once it is confirmed.
  """
  def confirmation_deadline(%User{confirmed_at: nil, inserted_at: %DateTime{} = inserted_at}),
    do: DateTime.add(inserted_at, @confirmation_delay_in_days, :day)

  def confirmation_deadline(%User{}), do: nil

  @doc "Whether the delay to confirm the address of `user` is over."
  def confirmation_expired?(%User{} = user, now \\ DateTime.utc_now()) do
    case confirmation_deadline(user) do
      nil -> false
      deadline -> DateTime.compare(now, deadline) != :lt
    end
  end

  @doc "The users of the given ids, e.g. the authors of comments."
  def list_users_by_ids(ids) when is_list(ids) do
    case for(id <- ids, {:ok, id} <- [Ecto.UUID.cast(id)], do: id) do
      [] -> []
      ids -> Repo.all(from u in User, where: u.id in ^ids)
    end
  end

  ## Registration with a password

  @doc "An empty registration form's changeset."
  def change_registration(attrs \\ %{}) do
    %User{} |> User.email_changeset(attrs) |> User.password_changeset(attrs)
  end

  @doc """
  Registers a user with an email address and a password, and sends them the
  link confirming the address, built by `confirm_url` from its token.
  """
  def register_user(attrs, confirm_url) do
    with {:ok, user} <- Repo.insert(change_registration(attrs)) do
      deliver_confirmation_instructions(user, confirm_url)
      {:ok, user}
    end
  end

  @doc "Sends the link confirming the address of a user who has not confirmed it."
  def deliver_confirmation_instructions(%User{confirmed_at: nil} = user, confirm_url) do
    UserNotifier.deliver_confirmation_instructions(
      user,
      confirm_url.(insert_link_token(user, "confirm"))
    )
  end

  def deliver_confirmation_instructions(%User{}, _confirm_url), do: {:error, :already_confirmed}

  @doc """
  Confirms the address of `user`, the user of a confirmation link.

  Whoever registered may not own the address: the owner of the address, who
  receives the link, must not confirm an account whose password someone else
  chose, and that they would then share. So the link is only used by the
  user signed in to the account; the owner of the address who did not
  register resets the password instead.
  """
  def confirm_user(%User{id: user_id}, token) do
    Repo.transact(fn ->
      with {%User{id: ^user_id} = user, _token} <- get_by_link_token(token, "confirm"),
           {:ok, {user, _expired}} <-
             user
             |> User.confirm_changeset()
             |> update_user_and_delete_tokens_in_tx(["confirm"]) do
        {:ok, user}
      else
        _ -> {:error, :invalid_token}
      end
    end)
    |> case do
      {:ok, user} -> {:ok, user}
      {:error, _} -> :error
    end
  end

  ## Links sent by email

  @doc "The user of a link's token for `context`, if valid."
  def get_user_by_link_token(token, context) do
    case get_by_link_token(token, context) do
      {user, _token} -> user
      nil -> nil
    end
  end

  defp get_by_link_token(token, context) do
    case UserToken.link_user_query(token, context) do
      {:ok, query} -> Repo.one(query)
      :error -> nil
    end
  end

  defp insert_link_token(user, context) do
    {token, user_token} = UserToken.build_link_token(user, context)
    Repo.insert!(user_token)
    token
  end

  ## Sign-in links

  @doc """
  Sends a sign-in link, built by `login_url` from its token, to `email`. An
  unknown address gets an account, confirmed when the link is used.
  """
  def deliver_login_instructions(email, login_url) do
    with {:ok, user} <- get_or_register_by_email(email) do
      UserNotifier.deliver_login_instructions(user, login_url.(insert_link_token(user, "login")))
    end
  end

  defp get_or_register_by_email(email) do
    case get_user_by_email(email) do
      nil -> %User{} |> User.email_changeset(%{email: email}) |> Repo.insert()
      user -> {:ok, user}
    end
  end

  @doc """
  Signs in the user of a sign-in link: `{:ok, {user, expired_tokens}}`. The
  first use of a link confirms the account.

  An unconfirmed account with a password is refused: whoever chose the
  password may not own the address, and would keep access to the account once
  its owner signs in. Its owner confirms it with the link sent at
  registration, or resets the password.
  """
  def login_user_by_magic_link(token) do
    Repo.transact(fn ->
      case get_by_link_token(token, "login") do
        {%User{confirmed_at: nil, hashed_password: hash}, _token} when is_binary(hash) ->
          {:error, :unconfirmed}

        {%User{confirmed_at: nil} = user, _token} ->
          user |> User.confirm_changeset() |> update_user_and_delete_tokens_in_tx(:all)

        {user, user_token} ->
          case Repo.delete_all(from t in UserToken, where: t.id == ^user_token.id) do
            {1, _} -> {:ok, {user, []}}
            _ -> {:error, :not_found}
          end

        nil ->
          {:error, :not_found}
      end
    end)
  end

  ## Password reset

  @doc """
  Sends a password reset link, built by `reset_url` from its token, to the
  user of `email`, if any. The reply does not tell whether there is one.
  """
  def deliver_reset_password_instructions(email, reset_url) do
    if user = get_user_by_email(email) do
      UserNotifier.deliver_reset_password_instructions(
        user,
        reset_url.(insert_link_token(user, "reset"))
      )
    end

    :ok
  end

  def change_password(attrs \\ %{}), do: User.password_changeset(%User{}, attrs)

  @doc """
  Sets the password of the user of a reset link, confirms their account and
  signs out all their sessions: `{:ok, {user, expired_tokens}}`.
  """
  def reset_password(token, attrs) do
    case get_by_link_token(token, "reset") do
      {user, _token} ->
        # Hash the password outside the write transaction so Bcrypt does not
        # hold SQLite's IMMEDIATE write lock.
        password_changeset = User.password_changeset(user, attrs)

        if password_changeset.valid? do
          Repo.transact(fn ->
            case get_by_link_token(token, "reset") do
              {fresh_user, _token} ->
                %{password_changeset | data: fresh_user}
                |> Changeset.change(confirmed_at: fresh_user.confirmed_at || DateTime.utc_now())
                |> update_user_and_delete_tokens_in_tx(:all)

              nil ->
                {:error, :not_found}
            end
          end)
        else
          {:error, %{password_changeset | action: :update}}
        end

      nil ->
        {:error, :not_found}
    end
  end

  ## Sessions

  def generate_user_session_token(user) do
    {token, user_token} = UserToken.build_session_token(user)
    Repo.insert!(user_token)
    token
  end

  @doc "The `{user, inserted_at}` of a session token, or nil."
  def get_user_by_session_token(token), do: Repo.one(UserToken.session_user_query(token))

  def delete_user_session_token(token) do
    Repo.delete_all(from t in UserToken, where: t.token == ^token and t.context == "session")
    :ok
  end

  # Updates the user and deletes their tokens of `contexts` inside the current
  # transaction; the deleted tokens are returned, to disconnect their sessions.
  defp update_user_and_delete_tokens_in_tx(changeset, contexts) do
    with {:ok, user} <- Repo.update(changeset) do
      expired = Repo.all(UserToken.user_tokens_query(user, contexts))
      Repo.delete_all(UserToken.user_tokens_query(user, contexts))
      {:ok, {user, expired}}
    end
  end

  ## GitHub and GitLab

  @doc """
  Signs in, or registers, the owner of a GitHub or GitLab account (`strategy`),
  from what the provider says of it (`user_info`, as given by Assent).

  A returning user is recognised by the account's identifier. Otherwise its
  email address is used, which the provider must have verified: anyone could
  declare someone else's address there, and get here a confirmed account in
  their name. An existing account with that address is only signed in if its
  owner confirmed it: whoever controls the address at the provider would
  otherwise take over an account its owner never validated.
  """
  def sign_in_with_provider(strategy, %{"sub" => sub} = user_info, oauth_tokens)
      when (is_binary(sub) and sub != "") or is_integer(sub) do
    uid = to_string(sub)

    Repo.transact(fn ->
      identity = Repo.get_by(UserIdentity, strategy: strategy, uid: uid)

      with {:ok, user} <- identity_user(identity, user_info),
           {:ok, _identity} <- put_identity(identity, user, strategy, uid, oauth_tokens) do
        {:ok, user}
      end
    end)
  end

  def sign_in_with_provider(_strategy, _user_info, _oauth_tokens), do: {:error, :missing_uid}

  defp identity_user(%UserIdentity{user_id: user_id}, _user_info),
    do: {:ok, Repo.get!(User, user_id)}

  defp identity_user(nil, %{"email_verified" => true, "email" => email}) when is_binary(email) do
    case get_user_by_email(email) do
      nil ->
        %User{}
        |> User.email_changeset(%{email: email})
        |> Changeset.change(confirmed_at: DateTime.utc_now())
        |> Repo.insert()

      %User{confirmed_at: nil} ->
        {:error, :unconfirmed_account}

      user ->
        {:ok, user}
    end
  end

  defp identity_user(nil, _user_info), do: {:error, :unverified_email}

  defp put_identity(identity, user, strategy, uid, oauth_tokens) do
    expires_at =
      case oauth_tokens["expires_in"] do
        seconds when is_integer(seconds) -> DateTime.add(DateTime.utc_now(), seconds)
        _ -> nil
      end

    (identity || %UserIdentity{strategy: strategy, uid: uid, user_id: user.id})
    |> Changeset.change(
      access_token: oauth_tokens["access_token"],
      access_token_expires_at: expires_at,
      refresh_token: oauth_tokens["refresh_token"]
    )
    |> Repo.insert_or_update()
  end

  @doc """
  Keeps `locale` as the language `user` chose, one of
  `PadocsWeb.Locale.locales/0`.
  """
  def put_user_locale(%User{} = user, locale) when is_binary(locale) do
    user |> Ecto.Changeset.change(locale: locale) |> Repo.update()
  end

  ## Administrators

  @doc """
  Whether `user` is an administrator: their address is listed in `ADMIN_EMAILS`
  and confirmed (see ADR 0017). Computed on each request from the loaded
  account, never stored.

  Any future email-change flow must clear `confirmed_at` until the new address
  is confirmed, otherwise changing to a listed address would grant the role.
  """
  def admin?(%User{email: email, confirmed_at: %DateTime{}}) when is_binary(email) do
    User.normalize_email(email) in admin_emails()
  end

  def admin?(_user), do: false

  @doc """
  The valid email addresses configured in `ADMIN_EMAILS`, normalized and
  deduplicated in the order given.
  """
  def admin_emails do
    {valid, _invalid} = parse_admin_emails(Application.get_env(:padocs, :admin_emails))
    valid
  end

  @doc """
  Parses comma-separated addresses (or a list of them) into `{valid, invalid}`,
  normalized, without blanks or duplicates, preserving order.

      iex> Padocs.Accounts.parse_admin_emails(" Ada@Example.com, ,nope,ada@example.com")
      {["ada@example.com"], ["nope"]}
  """
  def parse_admin_emails(value) when is_binary(value),
    do: value |> String.split(",") |> parse_admin_emails()

  def parse_admin_emails(value) when is_list(value) do
    value
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&User.normalize_email/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> Enum.split_with(&User.valid_email_format?/1)
  end

  def parse_admin_emails(_value), do: {[], []}

  @doc """
  Each valid address in `ADMIN_EMAILS` (in the order configured) with the
  status of its account: `:confirmed`, `:unconfirmed`, or `:none`.
  """
  def list_admin_accounts do
    case admin_emails() do
      [] ->
        []

      emails ->
        users_by_email =
          from(u in User, where: u.email in ^emails, select: {u.email, u.confirmed_at})
          |> Repo.all()
          |> Map.new()

        Enum.map(emails, fn email ->
          status =
            case Map.fetch(users_by_email, email) do
              :error -> :none
              {:ok, nil} -> :unconfirmed
              {:ok, %DateTime{}} -> :confirmed
            end

          %{email: email, status: status}
        end)
    end
  end

  @doc """
  Logs a warning when `ADMIN_EMAILS` contains entries that do not match the
  account email format (e.g. semicolon separator or stray quotes), without
  logging raw email addresses or preventing startup. Returns the ignored
  entries.
  """
  def warn_invalid_admin_emails do
    {_valid, invalid} = parse_admin_emails(Application.get_env(:padocs, :admin_emails))

    if invalid != [] do
      Logger.warning(
        "ADMIN_EMAILS contains #{length(invalid)} invalid address(es) that will be ignored (use comma-separated email addresses)"
      )
    end

    invalid
  end
end
