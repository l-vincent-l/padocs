defmodule Padocs.Files.Fetch do
  @moduledoc """
  Downloads a file at a URL a user gave, guarded so that the server cannot
  be made to reach its own network (SSRF, see
  `docs/adr/0018-copy-external-images.md`):

    * only `http` and `https`;
    * the host resolved once, and refused if any of its addresses is
      private, loopback, link-local, multicast or reserved: no internal
      services, no cloud metadata (`169.254.169.254`);
    * the request made to the address resolved, the host only named for the
      `Host` header and TLS: a second resolution cannot point elsewhere (DNS
      rebinding);
    * each redirect checked again, at most 5;
    * at most `:max_bytes`, read as it comes, and `:timeout_ms` in all.

  Through Mint rather than Req: Req connects to an address with a given
  host name only through a pool of its own per host, kept forever.
  """

  @max_redirects 5
  @default_max_bytes 10_000_000

  @doc """
  The bytes at `url`: `{:ok, data}` or `{:error, reason}`, among
  `:invalid_url`, `:forbidden_address`, `:unreachable`, `:too_large`,
  `:timeout`, `:too_many_redirects`, `{:http_status, status}`. Options:

    * `:max_bytes` (default 10 MB);
    * `:timeout_ms` (default 15 s), for the whole, redirects included;
    * `:allowed_address?` - a function telling whether an address may be
      reached, by default `public_address?/1`; for the tests.
  """
  def get(url, opts \\ []) do
    opts =
      opts
      |> Keyword.put_new(:max_bytes, @default_max_bytes)
      |> Keyword.put_new(:allowed_address?, &public_address?/1)
      |> Keyword.put(:deadline, now_ms() + Keyword.get(opts, :timeout_ms, 15_000))

    get(url, opts, 0)
  end

  defp get(_url, _opts, redirects) when redirects > @max_redirects,
    do: {:error, :too_many_redirects}

  defp get(url, opts, redirects) do
    with {:ok, uri} <- parse(url),
         {:ok, address} <- resolve(uri.host, opts),
         {:ok, response} <- request(uri, address, opts) do
      case response do
        {:redirect, location} ->
          get(URI.merge(uri, location) |> URI.to_string(), opts, redirects + 1)

        {:ok, data} ->
          {:ok, data}
      end
    end
  end

  defp parse(url) when is_binary(url) do
    case URI.new(String.trim(url)) do
      {:ok, %URI{scheme: scheme, host: host, port: port} = uri}
      when scheme in ["http", "https"] and is_binary(host) and host != "" and port in 1..65535 ->
        {:ok, uri}

      _ ->
        {:error, :invalid_url}
    end
  end

  defp parse(_url), do: {:error, :invalid_url}

  # The address to connect to: the host's, if all of them may be reached.
  defp resolve(host, opts) do
    host = host |> String.trim_leading("[") |> String.trim_trailing("]")
    charlist = String.to_charlist(host)

    case :inet.parse_address(charlist) do
      {:ok, address} ->
        check_addresses([address], opts[:allowed_address?])

      {:error, _} ->
        with {:ok, addresses} <- lookup_addrs(charlist, opts) do
          check_addresses(addresses, opts[:allowed_address?])
        end
    end
  end

  # `:inet.getaddrs/3` forwards to the native OS resolver by default, which
  # ignores its timeout argument on OTP; isolate the lookup in a killable
  # process so `remaining(opts)` truly bounds DNS wait time.
  defp lookup_addrs(charlist, opts) do
    lookup = opts[:lookup] || (&:inet.getaddrs/3)

    Enum.reduce_while([:inet, :inet6], {:ok, []}, fn family, {:ok, acc} ->
      case remaining(opts) do
        0 ->
          {:halt, {:error, :timeout}}

        timeout ->
          case timed_lookup(lookup, charlist, family, timeout) do
            {:ok, addresses} -> {:cont, {:ok, acc ++ addresses}}
            {:error, :timeout} -> {:halt, {:error, :timeout}}
            {:error, _} -> {:cont, {:ok, acc}}
          end
      end
    end)
  end

  defp timed_lookup(lookup, charlist, family, timeout) do
    caller = self()
    tag = make_ref()

    {pid, ref} =
      spawn_monitor(fn ->
        send(caller, {tag, lookup.(charlist, family, timeout)})
      end)

    receive do
      {^tag, result} ->
        Process.demonitor(ref, [:flush])
        result

      {:DOWN, ^ref, :process, ^pid, _reason} ->
        {:error, :unreachable}
    after
      timeout ->
        Process.exit(pid, :kill)

        receive do
          {:DOWN, ^ref, :process, ^pid, _reason} -> :ok
        end

        receive do
          {^tag, _result} -> :ok
        after
          0 -> :ok
        end

        {:error, :timeout}
    end
  end

  defp check_addresses([], _allowed?), do: {:error, :unreachable}

  defp check_addresses(addresses, allowed?) do
    if Enum.all?(addresses, allowed?),
      do: {:ok, hd(addresses)},
      else: {:error, :forbidden_address}
  end

  defp request(uri, address, opts) do
    scheme = String.to_existing_atom(uri.scheme)
    path = (uri.path || "/") <> if(uri.query, do: "?" <> uri.query, else: "")
    inet6 = tuple_size(address) == 8

    case remaining(opts) do
      0 ->
        {:error, :timeout}

      timeout ->
        with {:ok, conn} <- connect(scheme, address, uri.port, uri.host, inet6, timeout),
             {:ok, conn, ref} <-
               Mint.HTTP.request(
                 conn,
                 "GET",
                 path,
                 [
                   {"user-agent", "Padocs"},
                   {"accept", "image/*"}
                 ],
                 nil
               ) do
          receive_response(conn, ref, %{status: nil, headers: [], data: [], size: 0}, opts)
        else
          {:error, conn, _error} -> close(conn, {:error, :unreachable})
          {:error, %Mint.TransportError{reason: :timeout}} -> {:error, :timeout}
          {:error, _error} -> {:error, :unreachable}
        end
    end
  end

  defp connect(scheme, address, port, host, inet6, timeout) do
    Mint.HTTP.connect(scheme, address, port,
      hostname: host,
      mode: :passive,
      protocols: [:http1],
      transport_opts: [timeout: timeout, inet6: inet6]
    )
  end

  defp receive_response(conn, ref, acc, opts) do
    case Mint.HTTP.recv(conn, 0, remaining(opts)) do
      {:ok, conn, responses} ->
        case Enum.reduce_while(responses, {:cont, acc}, &response(&1, &2, ref, opts)) do
          {:cont, acc} ->
            if remaining(opts) > 0,
              do: receive_response(conn, ref, acc, opts),
              else: close(conn, {:error, :timeout})

          {:done, acc} ->
            close(conn, finish(acc))

          {:error, reason} ->
            close(conn, {:error, reason})
        end

      {:error, conn, %Mint.TransportError{reason: :timeout}, _responses} ->
        close(conn, {:error, :timeout})

      {:error, conn, _error, _responses} ->
        close(conn, {:error, :unreachable})
    end
  end

  defp response({:status, ref, status}, {:cont, acc}, ref, _opts),
    do: {:cont, {:cont, %{acc | status: status}}}

  defp response({:headers, ref, headers}, {:cont, acc}, ref, _opts),
    do: {:cont, {:cont, %{acc | headers: acc.headers ++ headers}}}

  defp response({:data, ref, data}, {:cont, acc}, ref, opts) do
    size = acc.size + byte_size(data)

    if size > opts[:max_bytes],
      do: {:halt, {:error, :too_large}},
      else: {:cont, {:cont, %{acc | data: [acc.data | data], size: size}}}
  end

  defp response({:done, ref}, {:cont, acc}, ref, _opts), do: {:halt, {:done, acc}}
  defp response(_response, state, _ref, _opts), do: {:cont, state}

  defp finish(%{status: status, headers: headers}) when status in [301, 302, 303, 307, 308] do
    case List.keyfind(headers, "location", 0) do
      {_, location} -> {:ok, {:redirect, location}}
      nil -> {:error, {:http_status, status}}
    end
  end

  defp finish(%{status: 200, data: data}), do: {:ok, {:ok, IO.iodata_to_binary(data)}}
  defp finish(%{status: status}), do: {:error, {:http_status, status}}

  defp close(conn, result) do
    Mint.HTTP.close(conn)
    result
  end

  defp remaining(opts), do: max(opts[:deadline] - now_ms(), 0)

  defp now_ms, do: System.monotonic_time(:millisecond)

  @doc """
  Whether `address`, an IPv4 or IPv6 tuple, is a public one: not private,
  loopback, link-local, shared (CGNAT), multicast, reserved or for
  documentation. An IPv6 address mapping or translating an IPv4 one is
  judged by it.
  """
  def public_address?({a, b, c, _d}) do
    not (a == 0 or a == 10 or a == 127 or a >= 224 or
           (a == 100 and b in 64..127) or
           (a == 169 and b == 254) or
           (a == 172 and b in 16..31) or
           (a == 192 and b == 168) or
           (a == 192 and b == 0 and c in [0, 2]) or
           (a == 198 and b in 18..19) or
           (a == 198 and b == 51 and c == 100) or
           (a == 203 and b == 0 and c == 113))
  end

  # ::ffff:a.b.c.d (mapped), 64:ff9b::a.b.c.d (NAT64)
  def public_address?({0, 0, 0, 0, 0, 0xFFFF, ab, cd}), do: public_address?(ipv4(ab, cd))
  def public_address?({0x64, 0xFF9B, 0, 0, 0, 0, ab, cd}), do: public_address?(ipv4(ab, cd))

  # Global Unicast (2000::/3) only, excluding special-purpose sub-ranges:
  # IETF protocol assignments / Teredo / benchmarking / ORCHID (2001::/23),
  # documentation (2001:db8::/32, 3fff::/20) and 6to4 (2002::/16).
  def public_address?({a, b, _, _, _, _, _, _}) do
    Bitwise.band(a, 0xE000) == 0x2000 and
      not ((a == 0x2001 and Bitwise.band(b, 0xFE00) == 0) or
             (a == 0x2001 and b == 0x0DB8) or
             a == 0x2002 or
             (a == 0x3FFF and Bitwise.band(b, 0xF000) == 0))
  end

  def public_address?(_address), do: false

  defp ipv4(ab, cd), do: {div(ab, 256), rem(ab, 256), div(cd, 256), rem(cd, 256)}
end
