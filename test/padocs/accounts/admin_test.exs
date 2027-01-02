defmodule Padocs.Accounts.AdminTest do
  # mutates Application env (:admin_emails)
  use Padocs.DataCase, async: false

  import ExUnit.CaptureLog

  alias Padocs.{Accounts, Fixtures}
  alias Padocs.Accounts.User

  doctest Padocs.Accounts, only: [parse_admin_emails: 1]

  describe "parse_admin_emails/1" do
    test "returns empty valid and invalid lists for nil, empty, or blank strings" do
      assert Accounts.parse_admin_emails(nil) == {[], []}
      assert Accounts.parse_admin_emails("") == {[], []}
      assert Accounts.parse_admin_emails(" ,  , ") == {[], []}
    end

    test "splits on commas, trims, downcases, drops empties, deduplicates, and preserves order" do
      assert Accounts.parse_admin_emails(
               " Alice@Example.ORG , bob@example.org, alice@example.org, "
             ) ==
               {["alice@example.org", "bob@example.org"], []}
    end

    test "separates invalid entries such as semicolon-separated or malformed strings" do
      assert Accounts.parse_admin_emails("a@example.org; b@example.org, nope, valid@example.org") ==
               {["valid@example.org"], ["a@example.org; b@example.org", "nope"]}
    end

    test "accepts a list of strings" do
      assert Accounts.parse_admin_emails(["Ada@Example.com", nil, "bad"]) ==
               {["ada@example.com"], ["bad"]}
    end
  end

  describe "User.valid_email_format?/1" do
    test "matches the email changeset rules including max length and non-binaries" do
      assert User.valid_email_format?("ada@example.com")
      refute User.valid_email_format?("ada@example.com,bob@example.com")
      refute User.valid_email_format?("ada@example.com;bob@example.com")
      refute User.valid_email_format?("ada")
      refute User.valid_email_format?(String.duplicate("a", 150) <> "@example.com")
      refute User.valid_email_format?(nil)
    end
  end

  describe "admin?/1" do
    test "returns true for a confirmed user listed in ADMIN_EMAILS regardless of case or spaces" do
      admin = Fixtures.confirmed_user("admin@example.org")
      Fixtures.put_admin_emails("  Admin@Example.ORG , other@example.org ")

      assert Accounts.admin?(admin)
      assert Accounts.admin?(%{admin | email: "ADMIN@EXAMPLE.ORG"})
    end

    test "returns false for unconfirmed users, unlisted users, nil, or empty config" do
      unconfirmed = Fixtures.register_user("pending@example.org")
      other = Fixtures.confirmed_user("other@example.org")
      Fixtures.put_admin_emails("pending@example.org")

      refute Accounts.admin?(unconfirmed)
      refute Accounts.admin?(other)
      refute Accounts.admin?(nil)

      Fixtures.put_admin_emails(nil)
      refute Accounts.admin?(Fixtures.confirmed_user("anyone@example.org"))
    end

    test "revokes the role when the address is removed from ADMIN_EMAILS" do
      admin = Fixtures.admin_user("admin@example.org")
      assert Accounts.admin?(admin)

      Fixtures.put_admin_emails("other@example.org")
      refute Accounts.admin?(admin)
    end

    test "grants admin to accounts confirmed via OAuth or sign-in link, never unverified OAuth" do
      Fixtures.put_admin_emails("oauth@example.org, unverified@example.org, magic@example.org")

      assert {:error, :unverified_email} =
               Accounts.sign_in_with_provider(
                 "github",
                 %{
                   "sub" => "gh-unverified",
                   "email" => "unverified@example.org",
                   "email_verified" => false
                 },
                 %{"access_token" => "tok"}
               )

      assert Accounts.get_user_by_email("unverified@example.org") == nil

      {:ok, oauth_user} =
        Accounts.sign_in_with_provider(
          "github",
          %{"sub" => "gh-123", "email" => "oauth@example.org", "email_verified" => true},
          %{"access_token" => "tok"}
        )

      assert Accounts.admin?(oauth_user)

      token_ref = :ets.new(:magic_token, [:set, :public])

      {:ok, _email} =
        Accounts.deliver_login_instructions("magic@example.org", fn token ->
          :ets.insert(token_ref, {:token, token})
          "/magic_link/#{token}"
        end)

      [{:token, token}] = :ets.lookup(token_ref, :token)
      :ets.delete(token_ref)

      # Unconfirmed before using the sign-in link
      refute Accounts.admin?(Accounts.get_user_by_email("magic@example.org"))

      {:ok, {magic_user, _expired}} = Accounts.login_user_by_magic_link(token)
      assert Accounts.admin?(magic_user)
    end

    test "unconfirmed impersonation does not grant admin; password reset by owner confirms it" do
      Fixtures.put_admin_emails("owner@example.org")

      squatter_account = Fixtures.register_user("owner@example.org")
      refute Accounts.admin?(squatter_account)

      token_ref = :ets.new(:reset_token, [:set, :public])

      :ok =
        Accounts.deliver_reset_password_instructions("owner@example.org", fn token ->
          :ets.insert(token_ref, {:token, token})
          "/password-reset/#{token}"
        end)

      [{:token, token}] = :ets.lookup(token_ref, :token)
      :ets.delete(token_ref)

      {:ok, {recovered, _expired}} =
        Accounts.reset_password(token, %{
          password: "new-strong-password",
          password_confirmation: "new-strong-password"
        })

      assert Accounts.admin?(recovered)
    end
  end

  describe "list_admin_accounts/0" do
    test "returns valid configured addresses in order with their account status" do
      Fixtures.confirmed_user("confirmed@example.org")
      Fixtures.register_user("unconfirmed@example.org")

      Fixtures.put_admin_emails(
        "missing@example.org, Unconfirmed@Example.org, nope, confirmed@example.org"
      )

      assert Accounts.list_admin_accounts() == [
               %{email: "missing@example.org", status: :none},
               %{email: "unconfirmed@example.org", status: :unconfirmed},
               %{email: "confirmed@example.org", status: :confirmed}
             ]
    end

    test "returns empty list when ADMIN_EMAILS is unset" do
      Fixtures.put_admin_emails(nil)
      assert Accounts.list_admin_accounts() == []
    end
  end

  describe "warn_invalid_admin_emails/0" do
    test "returns invalid entries, logs a warning without leaking addresses, and stays silent for valid ones" do
      Fixtures.put_admin_emails("valid@example.org, a@x.org; b@y.org, notanemail")

      log =
        capture_log(fn ->
          assert Accounts.warn_invalid_admin_emails() == ["a@x.org; b@y.org", "notanemail"]
        end)

      assert log =~ "ADMIN_EMAILS contains 2 invalid address(es)"
      refute log =~ "a@x.org"
      refute log =~ "valid@example.org"

      Fixtures.put_admin_emails("valid@example.org, second@example.org")

      assert capture_log(fn -> assert Accounts.warn_invalid_admin_emails() == [] end) == ""
    end
  end
end
