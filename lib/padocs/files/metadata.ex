defmodule Padocs.Files.Metadata do
  @moduledoc """
  Removes the metadata of an uploaded image before it is stored: a photo's
  EXIF holds where it was taken (GPS), when, with which camera, and is
  readable by every reader of the document, or by anyone with its public
  link. The image itself is not decoded: only the blocks holding metadata
  are dropped, the others kept byte for byte.

    * JPEG: the APP1 segments (EXIF, XMP), APP13 (IPTC, Photoshop) and the
      comments (including between progressive scans), and anything after `EOI`.
      The EXIF orientation, which tells how to turn a phone's photo, is kept in
      a minimal EXIF of its own.
    * PNG: the `eXIf`, `tEXt`, `zTXt`, `iTXt` and `tIME` chunks, and
      anything after `IEND`.
    * WebP: the `EXIF` and `XMP ` chunks, and their flags in `VP8X`.
    * GIF: comment extensions, metadata application extensions (e.g. XMP), and
      anything after the trailer (`0x3B`), keeping animation controls and
      `NETSCAPE2.0` / `ANIMEXTS1.0` loop extensions.

  An image whose structure cannot be read is refused rather than stored with
  its metadata.
  """
  import Bitwise

  @doc """
  `data`, an image of `content_type`, without its metadata: `{:ok, data}` or
  `{:error, :unsupported_type}`.
  """
  def strip(data, "image/jpeg"), do: strip_jpeg(data)
  def strip(data, "image/png"), do: strip_png(data)
  def strip(data, "image/webp"), do: strip_webp(data)
  def strip(data, "image/gif"), do: strip_gif(data)
  def strip(_data, _content_type), do: {:error, :unsupported_type}

  ## JPEG

  # APP1 (EXIF, XMP), APP13 (IPTC), COM
  @jpeg_dropped [0xE1, 0xED, 0xFE]

  defp strip_jpeg(<<0xFF, 0xD8, rest::binary>>) do
    case jpeg_segments(rest, [], false) do
      {:ok, iodata} -> {:ok, IO.iodata_to_binary([<<0xFF, 0xD8>> | iodata])}
      :error -> {:error, :unsupported_type}
    end
  end

  defp strip_jpeg(_data), do: {:error, :unsupported_type}

  # `oriented?`: the minimal EXIF has been written, or there was none to keep.
  # Skip any run of 0xFF fill bytes before a marker in one linear pass without
  # copying the remaining suffix.
  defp jpeg_segments(<<0xFF, 0xFF, _::binary>> = data, acc, oriented?) do
    marker_pos = skip_ff_fill(data, 2)

    if marker_pos >= byte_size(data) do
      :error
    else
      # Leave the single 0xFF immediately preceding the marker byte.
      rest = binary_part(data, marker_pos - 1, byte_size(data) - (marker_pos - 1))
      jpeg_segments(rest, acc, oriented?)
    end
  end

  # End of image: anything following EOI is dropped.
  defp jpeg_segments(<<0xFF, 0xD9, _trailing::binary>>, acc, _oriented?),
    do: {:ok, Enum.reverse([<<0xFF, 0xD9>> | acc])}

  # Start of scan: keep the SOS header and its entropy-coded data, then resume
  # parsing markers (progressive JPEGs have multiple scans and may carry
  # metadata between them, or trailing bytes after EOI).
  defp jpeg_segments(<<0xFF, 0xDA, length::16, rest::binary>>, acc, oriented?)
       when length >= 2 and byte_size(rest) >= length - 2 do
    <<header::binary-size(^length - 2), scan_rest::binary>> = rest

    case jpeg_scan(scan_rest, 0) do
      {:ok, scan_data, after_scan} ->
        jpeg_segments(
          after_scan,
          [scan_data, <<0xFF, 0xDA, length::16, header::binary>> | acc],
          oriented?
        )

      :error ->
        :error
    end
  end

  # Markers without length
  defp jpeg_segments(<<0xFF, marker, rest::binary>>, acc, oriented?)
       when marker == 0x01 or marker in 0xD0..0xD7,
       do: jpeg_segments(rest, [<<0xFF, marker>> | acc], oriented?)

  defp jpeg_segments(<<0xFF, marker, length::16, rest::binary>>, acc, oriented?)
       when length >= 2 and byte_size(rest) >= length - 2 do
    <<payload::binary-size(^length - 2), rest::binary>> = rest

    cond do
      marker == 0xE1 and not oriented? and match?(<<"Exif", 0, 0, _::binary>>, payload) ->
        <<"Exif", 0, 0, tiff::binary>> = payload
        jpeg_segments(rest, [orientation_segment(tiff) | acc], true)

      marker in @jpeg_dropped ->
        jpeg_segments(rest, acc, oriented?)

      true ->
        jpeg_segments(rest, [<<0xFF, marker, length::16, payload::binary>> | acc], oriented?)
    end
  end

  defp jpeg_segments(_data, _acc, _oriented?), do: :error

  # Finds the next non-stuffed, non-restart marker ending an entropy scan.
  defp jpeg_scan(data, pos) when pos < byte_size(data) do
    case :binary.match(data, <<0xFF>>, scope: {pos, byte_size(data) - pos}) do
      :nomatch ->
        :error

      {ff_pos, 1} ->
        marker_pos = skip_ff_fill(data, ff_pos + 1)

        if marker_pos >= byte_size(data) do
          :error
        else
          marker = :binary.at(data, marker_pos)

          if marker == 0x00 or marker in 0xD0..0xD7 do
            jpeg_scan(data, marker_pos + 1)
          else
            # Start after_scan at the last 0xFF directly before `marker` so
            # jpeg_segments/3 never re-walks fill bytes.
            marker_start = marker_pos - 1

            {:ok, binary_part(data, 0, ff_pos),
             binary_part(data, marker_start, byte_size(data) - marker_start)}
          end
        end
    end
  end

  defp jpeg_scan(_data, _pos), do: :error

  defp skip_ff_fill(data, pos) when pos < byte_size(data) do
    if :binary.at(data, pos) == 0xFF, do: skip_ff_fill(data, pos + 1), else: pos
  end

  defp skip_ff_fill(_data, pos), do: pos

  # An EXIF holding the orientation only, or nothing when it is the default.
  defp orientation_segment(tiff) do
    case orientation(tiff) do
      orientation when orientation in 2..8 ->
        payload =
          <<"Exif", 0, 0, "MM", 42::16, 8::32, 1::16, 0x0112::16, 3::16, 1::32, orientation::16,
            0::16, 0::32>>

        <<0xFF, 0xE1, byte_size(payload) + 2::16, payload::binary>>

      _ ->
        []
    end
  end

  # The orientation tag (0x0112) of the first IFD of a TIFF header, or nil.
  defp orientation(<<"II", 42::little-16, ifd::little-32, _::binary>> = tiff),
    do: ifd_orientation(tiff, ifd, :little)

  defp orientation(<<"MM", 42::big-16, ifd::big-32, _::binary>> = tiff),
    do: ifd_orientation(tiff, ifd, :big)

  defp orientation(_tiff), do: nil

  defp ifd_orientation(tiff, ifd, endian) when byte_size(tiff) >= ifd + 2 do
    <<_::binary-size(^ifd), count::binary-2, entries::binary>> = tiff
    count = uint16(count, endian)

    entries
    |> binary_part(0, min(count * 12, div(byte_size(entries), 12) * 12))
    |> chunk_every(12)
    |> Enum.find_value(fn <<tag::binary-2, type::binary-2, _count::binary-4, value::binary-2,
                            _::binary-2>> ->
      if uint16(tag, endian) == 0x0112 and uint16(type, endian) == 3,
        do: uint16(value, endian)
    end)
  end

  defp ifd_orientation(_tiff, _ifd, _endian), do: nil

  defp uint16(<<value::little-16>>, :little), do: value
  defp uint16(<<value::big-16>>, :big), do: value

  defp chunk_every(<<>>, _size), do: []

  defp chunk_every(binary, size) do
    <<chunk::binary-size(^size), rest::binary>> = binary
    [chunk | chunk_every(rest, size)]
  end

  ## PNG

  @png_signature <<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A>>
  @png_dropped ["eXIf", "tEXt", "zTXt", "iTXt", "tIME"]

  defp strip_png(<<@png_signature, rest::binary>>) do
    case png_chunks(rest, []) do
      {:ok, iodata} -> {:ok, IO.iodata_to_binary([@png_signature | iodata])}
      :error -> {:error, :unsupported_type}
    end
  end

  defp strip_png(_data), do: {:error, :unsupported_type}

  defp png_chunks(<<length::32, type::binary-4, rest::binary>>, acc)
       when byte_size(rest) >= length + 4 do
    <<data::binary-size(^length), crc::binary-4, rest::binary>> = rest
    chunk = <<length::32, type::binary, data::binary, crc::binary>>

    cond do
      # Anything after the end is dropped
      type == "IEND" -> {:ok, Enum.reverse([chunk | acc])}
      type in @png_dropped -> png_chunks(rest, acc)
      true -> png_chunks(rest, [chunk | acc])
    end
  end

  defp png_chunks(_data, _acc), do: :error

  ## WebP

  @webp_dropped ["EXIF", "XMP "]
  # The EXIF and XMP flags of VP8X
  @vp8x_metadata 0x08 ||| 0x04

  defp strip_webp(<<"RIFF", size::little-32, "WEBP", rest::binary>>)
       when size >= 4 and byte_size(rest) >= size - 4 do
    case webp_chunks(binary_part(rest, 0, size - 4), []) do
      {:ok, iodata} ->
        body = IO.iodata_to_binary(iodata)
        {:ok, <<"RIFF", byte_size(body) + 4::little-32, "WEBP", body::binary>>}

      :error ->
        {:error, :unsupported_type}
    end
  end

  defp strip_webp(_data), do: {:error, :unsupported_type}

  defp webp_chunks(<<>>, acc), do: {:ok, Enum.reverse(acc)}

  defp webp_chunks(<<fourcc::binary-4, length::little-32, rest::binary>>, acc)
       when byte_size(rest) >= length do
    <<data::binary-size(^length), rest::binary>> = rest
    padding = if rem(length, 2) == 1 and byte_size(rest) > 0, do: 1, else: 0
    <<_::binary-size(^padding), rest::binary>> = rest

    if fourcc in @webp_dropped do
      webp_chunks(rest, acc)
    else
      data = if fourcc == "VP8X", do: clear_vp8x_flags(data), else: data
      pad = if rem(length, 2) == 1, do: <<0>>, else: <<>>
      webp_chunks(rest, [[fourcc, <<length::little-32>>, data, pad] | acc])
    end
  end

  defp webp_chunks(_data, _acc), do: :error

  defp clear_vp8x_flags(<<flags, rest::binary>>),
    do: <<flags &&& bnot(@vp8x_metadata) &&& 0xFF, rest::binary>>

  defp clear_vp8x_flags(data), do: data

  ## GIF

  @gif_kept_apps ["NETSCAPE2.0", "ANIMEXTS1.0"]

  defp strip_gif(<<header::binary-6, lsd::binary-7, rest::binary>>)
       when header in ["GIF87a", "GIF89a"] do
    <<_w::16, _h::16, packed, _bg, _aspect>> = lsd
    gct_size = gif_color_table_size(packed)

    if byte_size(rest) >= gct_size do
      <<gct::binary-size(^gct_size), blocks::binary>> = rest

      case gif_blocks(blocks, [gct, lsd, header]) do
        {:ok, iodata} -> {:ok, IO.iodata_to_binary(iodata)}
        :error -> {:error, :unsupported_type}
      end
    else
      {:error, :unsupported_type}
    end
  end

  defp strip_gif(_data), do: {:error, :unsupported_type}

  # Trailer: anything after 0x3B is dropped.
  defp gif_blocks(<<0x3B, _trailing::binary>>, acc), do: {:ok, Enum.reverse([<<0x3B>> | acc])}

  # Image descriptor + optional local color table + LZW image data.
  defp gif_blocks(<<0x2C, desc::binary-9, rest::binary>>, acc) do
    <<_left::16, _top::16, _w::16, _h::16, packed>> = desc
    lct_size = gif_color_table_size(packed)

    if byte_size(rest) >= lct_size + 1 do
      <<lct::binary-size(^lct_size), lzw_min, sub_blocks::binary>> = rest

      case gif_sub_blocks(sub_blocks, []) do
        {:ok, sub_iodata, rest} ->
          gif_blocks(rest, [sub_iodata, <<lzw_min>>, lct, desc, <<0x2C>> | acc])

        :error ->
          :error
      end
    else
      :error
    end
  end

  # Comment extension: dropped.
  defp gif_blocks(<<0x21, 0xFE, rest::binary>>, acc) do
    case gif_sub_blocks(rest, []) do
      {:ok, _dropped, rest} -> gif_blocks(rest, acc)
      :error -> :error
    end
  end

  # Application extension: keep animation loop extensions only, drop XMP and others.
  defp gif_blocks(<<0x21, 0xFF, 11, app_id::binary-11, rest::binary>>, acc) do
    case gif_sub_blocks(rest, []) do
      {:ok, sub_iodata, rest} ->
        acc =
          if app_id in @gif_kept_apps do
            [sub_iodata, app_id, <<0x21, 0xFF, 11>> | acc]
          else
            acc
          end

        gif_blocks(rest, acc)

      :error ->
        :error
    end
  end

  # Graphic Control (0xF9) and Plain Text (0x01) extensions: kept.
  defp gif_blocks(<<0x21, label, rest::binary>>, acc) when label in [0xF9, 0x01] do
    case gif_sub_blocks(rest, []) do
      {:ok, sub_iodata, rest} -> gif_blocks(rest, [sub_iodata, <<0x21, label>> | acc])
      :error -> :error
    end
  end

  # Other unknown extensions: dropped.
  defp gif_blocks(<<0x21, _label, rest::binary>>, acc) do
    case gif_sub_blocks(rest, []) do
      {:ok, _dropped, rest} -> gif_blocks(rest, acc)
      :error -> :error
    end
  end

  defp gif_blocks(_data, _acc), do: :error

  defp gif_sub_blocks(<<0, rest::binary>>, acc), do: {:ok, Enum.reverse([<<0>> | acc]), rest}

  defp gif_sub_blocks(<<size, rest::binary>>, acc) when size > 0 and byte_size(rest) >= size do
    <<chunk::binary-size(^size), rest::binary>> = rest
    gif_sub_blocks(rest, [<<size, chunk::binary>> | acc])
  end

  defp gif_sub_blocks(_data, _acc), do: :error

  defp gif_color_table_size(packed) do
    if band(packed, 0x80) != 0, do: 3 * (1 <<< (band(packed, 0x07) + 1)), else: 0
  end
end
