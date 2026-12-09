defmodule Padocs.Files.Metadata do
  @moduledoc """
  Removes the metadata of an uploaded image before it is stored: a photo's
  EXIF holds where it was taken (GPS), when, with which camera, and is
  readable by every reader of the document, or by anyone with its public
  link. The image itself is not decoded: only the blocks holding metadata
  are dropped, the others kept byte for byte.

    * JPEG: the APP1 segments (EXIF, XMP), APP13 (IPTC, Photoshop) and the
      comments. The EXIF orientation, which tells how to turn a phone's
      photo, is kept in a minimal EXIF of its own.
    * PNG: the `eXIf`, `tEXt`, `zTXt`, `iTXt` and `tIME` chunks, and
      anything after `IEND`.
    * WebP: the `EXIF` and `XMP ` chunks, and their flags in `VP8X`.
    * GIF: kept as is.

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
  def strip(data, "image/gif"), do: {:ok, data}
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
  # Fill bytes before a marker.
  defp jpeg_segments(<<0xFF, 0xFF, rest::binary>>, acc, oriented?),
    do: jpeg_segments(<<0xFF, rest::binary>>, acc, oriented?)

  # The start of the scan, or the end: the rest is image data, kept as is.
  defp jpeg_segments(<<0xFF, marker, _::binary>> = rest, acc, _oriented?)
       when marker in [0xDA, 0xD9],
       do: {:ok, Enum.reverse([rest | acc])}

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
end
