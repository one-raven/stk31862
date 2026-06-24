# SPDX-FileCopyrightText: 2026 Ben Youngblood
#
# SPDX-License-Identifier: Apache-2.0

defmodule STK31862.Register do
  @moduledoc false
  # Register addresses and pure bit-field encode/decode helpers for the STK31862.
  #
  # See section 7 "Control Register Map" of the datasheet. The 16-bit values
  # (data and thresholds) live in two consecutive 8-bit registers, high byte
  # first.

  import Bitwise

  @doc """
  Returns the I2C register address for a name.
  """
  @spec address(atom) :: 0..0xFF
  def address(:state), do: 0x00
  def address(:als_control1), do: 0x02
  def address(:int_control1), do: 0x04
  def address(:wait), do: 0x05
  # ALS out-of-window thresholds (16-bit, high byte at the lower address)
  def address(:als_threshold_high), do: 0x0A
  def address(:als_threshold_low), do: 0x0C
  def address(:flag), do: 0x10
  # 16-bit channel data (high byte at the lower address)
  def address(:data_als), do: 0x13
  def address(:data_c), do: 0x15
  def address(:product_id), do: 0x3E
  def address(:gain_control), do: 0x4E
  def address(:fifo_control1), do: 0x60
  def address(:fifo_wm_level), do: 0x61
  def address(:fifo_control2), do: 0x63
  def address(:fifo_count), do: 0x64
  def address(:fifo_out), do: 0x66
  def address(:fifo_flag), do: 0x67
  def address(:als_control2), do: 0x6F
  def address(:soft_reset), do: 0x80
  def address(:pd_control1), do: 0xA1
  def address(:int_control2), do: 0xA5
  def address(:fifo_control3), do: 0xFF

  ## ALSCTRL1 register (0x02): [7:6] PRST_ALS, [5:4] GAIN_ALS, [3:0] IT_ALS

  @integration_times %{
    it_3_125ms: 0b0000,
    it_6_25ms: 0b0001,
    it_12_5ms: 0b0010,
    it_25ms: 0b0011,
    it_50ms: 0b0100,
    it_100ms: 0b0101,
    it_200ms: 0b0110,
    it_400ms: 0b0111
  }

  # GAIN_ALS[1:0] / GAIN_C[1:0]. The 128x gain is selected by the separate
  # GAIN_*_DX128 bit in the GAINCTRL register, not by these two bits.
  @gains %{
    gain_1x: 0b00,
    gain_4x: 0b01,
    gain_16x: 0b10,
    gain_64x: 0b11
  }

  @persistences %{
    persistence_1: 0b00,
    persistence_2: 0b01,
    persistence_4: 0b10,
    persistence_8: 0b11
  }

  @doc "All valid integration-time setting names."
  @spec integration_times() :: [atom]
  def integration_times, do: Map.keys(@integration_times)

  @doc "All valid gain setting names (excluding the special `:gain_128x`)."
  @spec gains() :: [atom]
  def gains, do: Map.keys(@gains)

  @doc "All valid persistence setting names."
  @spec persistences() :: [atom]
  def persistences, do: Map.keys(@persistences)

  @doc """
  Encodes the ALSCTRL1 register (0x02) byte from setting name atoms.

  ## Examples

      iex> STK31862.Register.encode_als_control1(:persistence_1, :gain_1x, :it_100ms)
      0x05

      iex> STK31862.Register.encode_als_control1(:persistence_8, :gain_64x, :it_400ms)
      0xF7
  """
  @spec encode_als_control1(atom, atom, atom) :: 0..0xFF
  def encode_als_control1(persistence, gain, integration_time) do
    Map.fetch!(@persistences, persistence) <<< 6 |||
      Map.fetch!(@gains, gain) <<< 4 |||
      Map.fetch!(@integration_times, integration_time)
  end

  @doc """
  Decodes the ALSCTRL1 register (0x02) byte to setting name atoms.

  ## Examples

      iex> STK31862.Register.decode_als_control1(0x05)
      %{persistence: :persistence_1, gain: :gain_1x, integration_time: :it_100ms}
  """
  @spec decode_als_control1(0..0xFF) :: %{
          persistence: atom,
          gain: atom,
          integration_time: atom
        }
  def decode_als_control1(byte) do
    %{
      persistence: from_bits(@persistences, byte >>> 6 &&& 0b11),
      gain: from_bits(@gains, byte >>> 4 &&& 0b11),
      integration_time: from_bits(@integration_times, byte &&& 0b1111)
    }
  end

  ## GAINCTRL register (0x4E): [5:4] GAIN_C, [2] GAIN_C_DX128, [1] GAIN_ALS_DX128

  @doc """
  Encodes the GAINCTRL register (0x4E) byte.

  `als_dx128?` and `c_dx128?` select the special 128x gain for the respective
  channel; when set, the channel ignores its `GAIN_*[1:0]` bits.

  ## Examples

      iex> STK31862.Register.encode_gain_control(:gain_1x, false, false)
      0x00

      iex> STK31862.Register.encode_gain_control(:gain_16x, true, true)
      0x26
  """
  @spec encode_gain_control(atom, boolean, boolean) :: 0..0xFF
  def encode_gain_control(c_gain, c_dx128?, als_dx128?) do
    Map.fetch!(@gains, c_gain) <<< 4 |||
      bool_to_bit(c_dx128?) <<< 2 |||
      bool_to_bit(als_dx128?) <<< 1
  end

  @doc """
  Decodes the GAINCTRL register (0x4E) byte.

  ## Examples

      iex> STK31862.Register.decode_gain_control(0x26)
      %{c_gain: :gain_16x, c_dx128?: true, als_dx128?: true}
  """
  @spec decode_gain_control(0..0xFF) :: %{c_gain: atom, c_dx128?: boolean, als_dx128?: boolean}
  def decode_gain_control(byte) do
    %{
      c_gain: from_bits(@gains, byte >>> 4 &&& 0b11),
      c_dx128?: bit_set?(byte, 2),
      als_dx128?: bit_set?(byte, 1)
    }
  end

  ## STATE register (0x00): [2] EN_WAIT, [1] EN_ALS

  @doc """
  Encodes the STATE register (0x00) byte.

  ## Examples

      iex> STK31862.Register.encode_state(true, false)
      0x02
  """
  @spec encode_state(boolean, boolean) :: 0 | 2 | 4 | 6
  def encode_state(als_enabled?, wait_enabled?) do
    bool_to_bit(wait_enabled?) <<< 2 ||| bool_to_bit(als_enabled?) <<< 1
  end

  @doc """
  Decodes the STATE register (0x00) byte.

  ## Examples

      iex> STK31862.Register.decode_state(0x02)
      %{als_enabled?: true, wait_enabled?: false}
  """
  @spec decode_state(0..0xFF) :: %{als_enabled?: boolean, wait_enabled?: boolean}
  def decode_state(byte) do
    %{als_enabled?: bit_set?(byte, 1), wait_enabled?: bit_set?(byte, 2)}
  end

  ## FLAG register (0x10): [7] FLG_ALS_DR, [5] FLG_ALS_INT, [2] FLG_ALS_SAT

  @doc """
  Decodes the FLAG register (0x10) byte.

  * `data_ready?` - an ADC conversion has completed (auto-cleared on data read)
  * `interrupt?` - the ALS out-of-window interrupt fired
  * `saturated?` - the ALS channel saturated and the data is not valid

  ## Examples

      iex> STK31862.Register.decode_flag(0x80)
      %{data_ready?: true, interrupt?: false, saturated?: false}

      iex> STK31862.Register.decode_flag(0xA4)
      %{data_ready?: true, interrupt?: true, saturated?: true}
  """
  @spec decode_flag(0..0xFF) :: %{data_ready?: boolean, interrupt?: boolean, saturated?: boolean}
  def decode_flag(byte) do
    %{
      data_ready?: bit_set?(byte, 7),
      interrupt?: bit_set?(byte, 5),
      saturated?: bit_set?(byte, 2)
    }
  end

  ## helpers

  defp from_bits(table, value) do
    Enum.find_value(table, fn {name, bits} -> if bits == value, do: name end)
  end

  defp bool_to_bit(true), do: 1
  defp bool_to_bit(false), do: 0

  defp bit_set?(byte, position), do: (byte >>> position &&& 1) == 1
end
