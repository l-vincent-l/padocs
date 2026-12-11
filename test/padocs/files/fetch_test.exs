defmodule Padocs.Files.FetchTest do
  use ExUnit.Case, async: true

  alias Padocs.Files.Fetch
  alias Padocs.{Fixtures, ImageSite}

  # The site of the tests is on the loopback, which the guard refuses: only
  # it is let through.
  defp loopback_only({127, 0, 0, 1}), do: true
  defp loopback_only(address), do: Fetch.public_address?(address)

  defp get(url, opts \\ []), do: Fetch.get(url, [allowed_address?: &loopback_only/1] ++ opts)

  describe "public_address?" do
    test "refuses the private, loopback, link-local and reserved addresses" do
      for address <- [
            {127, 0, 0, 1},
            {10, 1, 2, 3},
            {172, 16, 0, 1},
            {172, 31, 255, 255},
            {192, 168, 1, 1},
            {169, 254, 169, 254},
            {100, 64, 0, 1},
            {0, 0, 0, 0},
            {224, 0, 0, 1},
            {255, 255, 255, 255},
            {192, 0, 2, 1},
            {0, 0, 0, 0, 0, 0, 0, 1},
            {0, 0, 0, 0, 0, 0, 0, 0},
            {0xFC00, 0, 0, 0, 0, 0, 0, 1},
            {0xFD12, 0x3456, 0, 0, 0, 0, 0, 1},
            {0xFE80, 0, 0, 0, 0, 0, 0, 1},
            {0xFF02, 0, 0, 0, 0, 0, 0, 1},
            {0x2001, 0x0DB8, 0, 0, 0, 0, 0, 1},
            {0x2001, 0x0002, 0, 0, 0, 0, 0, 1},
            {0x2001, 0x0010, 0, 0, 0, 0, 0, 1},
            {0x3FFF, 0, 0, 0, 0, 0, 0, 1},
            {0xFEC0, 0, 0, 0, 0, 0, 0, 1},
            {0x0100, 0, 0, 0, 0, 0, 0, 1},
            {0x4000, 0, 0, 0, 0, 0, 0, 1},
            # ::ffff:127.0.0.1, ::ffff:169.254.169.254, ::ffff:0:93.184.216.34,
            # 64:ff9b::10.0.0.1, 64:ff9b:1::93.184.216.34
            {0, 0, 0, 0, 0, 0xFFFF, 0x7F00, 0x0001},
            {0, 0, 0, 0, 0, 0xFFFF, 0xA9FE, 0xA9FE},
            {0, 0, 0, 0, 0xFFFF, 0, 0x5DB8, 0xD822},
            {0x64, 0xFF9B, 0, 0, 0, 0, 0x0A00, 0x0001},
            {0x64, 0xFF9B, 1, 0, 0, 0, 0x5DB8, 0xD822},
            {0x2002, 0x7F00, 0x0001, 0, 0, 0, 0, 1}
          ] do
        refute Fetch.public_address?(address), inspect(address)
      end
    end

    test "lets the public ones through" do
      for address <- [
            {93, 184, 216, 34},
            {172, 32, 0, 1},
            {8, 8, 8, 8},
            {0x2606, 0x4700, 0, 0, 0, 0, 0, 0x1111},
            {0, 0, 0, 0, 0, 0xFFFF, 0x5DB8, 0xD822}
          ] do
        assert Fetch.public_address?(address), inspect(address)
      end
    end
  end

  describe "get, guarded" do
    test "only http and https URLs" do
      for url <- [
            "ftp://example.com/a.png",
            "file:///etc/passwd",
            "javascript:alert(1)",
            "http://93.184.216.34:99999/a.png",
            "http://93.184.216.34:0/a.png",
            "/files/x",
            "",
            nil
          ] do
        assert Fetch.get(url) == {:error, :invalid_url}, inspect(url)
      end
    end

    test "never connects to an internal address, by IP or by name" do
      for url <- [
            "http://127.0.0.1/a.png",
            "http://169.254.169.254/latest/meta-data/",
            "http://[::1]/a.png",
            "http://[::ffff:127.0.0.1]/a.png",
            "http://10.0.0.1/a.png",
            "http://localhost/a.png"
          ] do
        assert Fetch.get(url) == {:error, :forbidden_address}, url
      end
    end

    test "nor through a redirect" do
      site = ImageSite.start()

      assert get("#{site}/redirect?to=http://169.254.169.254/latest/meta-data/") ==
               {:error, :forbidden_address}

      assert get("#{site}/redirect?to=#{URI.encode_www_form("http://[::1]:1/")}") ==
               {:error, :forbidden_address}
    end

    test "a host that does not resolve" do
      assert Fetch.get("http://padocs-nowhere.invalid/a.png") == {:error, :unreachable}
    end

    test "times out before DNS resolution when no time budget remains" do
      assert Fetch.get("http://padocs-nowhere.invalid/a.png", timeout_ms: 0) ==
               {:error, :timeout}
    end

    test "bounds a hanging DNS resolver to the remaining time budget" do
      hanging_lookup = fn _host, _family, _timeout ->
        receive do
          :never -> :ok
        end
      end

      assert Fetch.get("http://slow-dns.invalid/a.png", timeout_ms: 50, lookup: hanging_lookup) ==
               {:error, :timeout}
    end
  end

  describe "get" do
    setup do
      %{site: ImageSite.start()}
    end

    test "the bytes of the file", %{site: site} do
      assert get("#{site}/plain.png") == {:ok, Fixtures.image("plain.png")}
    end

    test "follows a few redirects", %{site: site} do
      assert get("#{site}/redirect?to=/plain.png") == {:ok, Fixtures.image("plain.png")}

      assert get("#{site}/loop") == {:error, :too_many_redirects}
    end

    test "stops past the largest size", %{site: site} do
      assert get("#{site}/large", max_bytes: 50_000) == {:error, :too_large}
    end

    test "stops past the time given", %{site: site} do
      assert get("#{site}/slow", timeout_ms: 200) == {:error, :timeout}
    end

    test "an error status", %{site: site} do
      assert get("#{site}/missing") == {:error, {:http_status, 404}}
    end
  end
end
