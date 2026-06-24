# SPDX-FileCopyrightText: 2026 Ben Youngblood
#
# SPDX-License-Identifier: Apache-2.0

defmodule STK31862.Calc do
  @moduledoc false
  # Conversion between raw counts and lux.
  #
  # The datasheet (section 6.3.1) only tabulates lux-per-count at the special
  # 128x gain, indexed by the long integration time IT_ALS[3:0]. For other gains
  # the lux-per-count scales inversely with gain, so we divide the 128x value by
  # the gain ratio.
  #
  # NOTE: the ALS-channel table in datasheet rev 0.9.4 is internally
  # inconsistent for integration times >= 25 ms (each entry is half of the value
  # implied by the geometric pattern the C channel follows). The values below are
  # reproduced verbatim from the datasheet; calibrate against a reference source
  # for accurate absolute lux.

  # ALS channel lux per count at GAIN_ALS_DX128 = 128x (datasheet section 6.3.1)
  @als_lux_per_count_128x %{
    it_3_125ms: 0.0448,
    it_6_25ms: 0.0224,
    it_12_5ms: 0.0112,
    it_25ms: 0.0028,
    it_50ms: 0.0014,
    it_100ms: 0.0007,
    it_200ms: 0.00035,
    it_400ms: 0.000175
  }

  # C channel lux per count at GAIN_C_DX128 = 128x (datasheet section 6.3.1)
  @c_lux_per_count_128x %{
    it_3_125ms: 0.0064,
    it_6_25ms: 0.0032,
    it_12_5ms: 0.0016,
    it_25ms: 0.0008,
    it_50ms: 0.0004,
    it_100ms: 0.0002,
    it_200ms: 0.0001,
    it_400ms: 0.00005
  }

  @gain_ratios %{
    gain_1x: 1,
    gain_4x: 4,
    gain_16x: 16,
    gain_64x: 64,
    gain_128x: 128
  }

  @doc """
  Converts a raw 16-bit count to lux given the lux-per-count resolution.

  ## Examples

      iex> STK31862.Calc.raw_to_lux(2, 0.5)
      1.0

      iex> STK31862.Calc.raw_to_lux(1000, 0.0896)
      89.6
  """
  @spec raw_to_lux(0..0xFFFF, number) :: float
  def raw_to_lux(raw_count, lux_per_count)
      when is_integer(raw_count) and is_number(lux_per_count) do
    raw_count * lux_per_count * 1.0
  end

  @doc """
  ALS-channel lux per count for the given integration time and gain.

  ## Examples

      iex> STK31862.Calc.als_lux_per_count(:it_100ms, :gain_128x)
      0.0007

      iex> STK31862.Calc.als_lux_per_count(:it_100ms, :gain_1x)
      0.0896
  """
  @spec als_lux_per_count(atom, atom) :: float
  def als_lux_per_count(integration_time, gain) do
    Map.fetch!(@als_lux_per_count_128x, integration_time) * 128 /
      Map.fetch!(@gain_ratios, gain)
  end

  @doc """
  C-channel lux per count for the given integration time and gain.

  ## Examples

      iex> STK31862.Calc.c_lux_per_count(:it_100ms, :gain_128x)
      0.0002
  """
  @spec c_lux_per_count(atom, atom) :: float
  def c_lux_per_count(integration_time, gain) do
    Map.fetch!(@c_lux_per_count_128x, integration_time) * 128 /
      Map.fetch!(@gain_ratios, gain)
  end
end
