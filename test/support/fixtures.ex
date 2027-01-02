defmodule Padocs.Fixtures do
  @moduledoc "Users and sessions for the tests."

  alias Padocs.Accounts

  @password "a-long-password"

  def password, do: @password

  @doc "A user registered with a password, its address unconfirmed."
  def register_user(email \\ "user-#{System.unique_integer([:positive])}@example.com") do
    {:ok, user} =
      Accounts.register_user(
        %{email: email, password: @password, password_confirmation: @password},
        &"/confirm_new_user/#{&1}"
      )

    user
  end

  @doc "A user registered with a password, its address confirmed."
  def confirmed_user(email \\ "user-#{System.unique_integer([:positive])}@example.com") do
    email
    |> register_user()
    |> Ecto.Changeset.change(confirmed_at: DateTime.utc_now())
    |> Padocs.SqliteRepo.update!()
  end

  @doc """
  The bytes of an image of `test/fixtures/images`: `plain.*` hold no
  metadata, `photo.*` a GPS position, a camera, an author (and for the JPEG
  an orientation, 6).
  """
  def image(name), do: File.read!(Path.join([__DIR__, "../fixtures/images", name]))

  @doc "A document of `owner`."
  def create_document!(owner, attrs \\ %{}) do
    {:ok, document} = Padocs.Document.create_document(owner, attrs)
    document
  end

  @doc "Shares `document`, of `owner`, with `user` as `role`."
  def share!(owner, document, user, role) do
    {:ok, member} =
      Padocs.Document.share_document(owner, document.id, %{email: user.email, role: role})

    member
  end

  @doc "`conn` signed in as `user`."
  def log_in(conn, user) do
    Phoenix.ConnTest.init_test_session(conn, %{
      user_token: Accounts.generate_user_session_token(user)
    })
  end

  @doc """
  Sets `:admin_emails` for the current test and restores the previous value on
  exit. Callers must run with `async: false`.
  """
  def put_admin_emails(value) do
    previous = Application.get_env(:padocs, :admin_emails)
    Application.put_env(:padocs, :admin_emails, value)
    ExUnit.Callbacks.on_exit(fn -> Application.put_env(:padocs, :admin_emails, previous) end)
    :ok
  end

  @doc """
  A confirmed user whose address is added to `:admin_emails` for the current
  test (restored on exit). Callers must run with `async: false`.
  """
  def admin_user(email \\ "admin-#{System.unique_integer([:positive])}@example.com") do
    user = confirmed_user(email)
    put_admin_emails(user.email)
    user
  end

  @doc "The Yjs state of a BlockNote document holding one paragraph of `text`."
  def yjs_state(text) do
    doc = Yex.Doc.new()

    doc
    |> Yex.Doc.get_xml_fragment("document-store")
    |> Yex.XmlFragment.push(
      Yex.XmlElementPrelim.new("blockGroup", [
        Yex.XmlElementPrelim.new("blockContainer", [
          Yex.XmlElementPrelim.new("paragraph", [Yex.XmlTextPrelim.from(text)])
        ])
      ])
    )

    Yex.encode_state_as_update!(doc)
  end
end
