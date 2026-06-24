# SPDX-FileCopyrightText: 2026 Ben Youngblood
#
# SPDX-License-Identifier: Apache-2.0

defmodule STK31862.Comm do
  @moduledoc false
  # Register-level and composed operations for the STK31862.

  import Bitwise

  alias STK31862.Calc
  alias STK31862.Measurement
  alias STK31862.Register
  alias STK31862.Transport

  @doc "Opens the I2C bus to the STK31862."
  @spec init_transport(binary, Transport.address(), keyword) ::
          {:error, any} | {:ok, Transport.t()}
  def init_transport(bus_name, address, options \\ []) do
    Transport.open(bus_name, address, options)
  end

  ## STATE (0x00)

  @spec read_state(Transport.t()) ::
          {:error, any} | {:ok, %{als_enabled?: boolean, wait_enabled?: boolean}}
  def read_state(transport) do
    with {:ok, byte} <- read_register(transport, :state) do
      {:ok, Register.decode_state(byte)}
    end
  end

  @doc "Enables or disables the ALS sensing function (EN_ALS)."
  @spec set_als_enabled(Transport.t(), boolean) :: {:error, any} | :ok
  def set_als_enabled(transport, enabled?) do
    update_register(transport, :state, fn byte ->
      %{wait_enabled?: wait?} = Register.decode_state(byte)
      Register.encode_state(enabled?, wait?)
    end)
  end

  ## ALSCTRL1 (0x02) + GAINCTRL (0x4E)

  @doc """
  Reads the current ALS configuration.

  The effective ALS/C gain is resolved across the GAIN_ALS/GAIN_C bits and the
  GAIN_*_DX128 bits, so a gain of `:gain_128x` is reported when DX128 is set.
  """
  @spec read_config(Transport.t()) :: {:error, any} | {:ok, STK31862.config()}
  def read_config(transport) do
    with {:ok, ctrl1} <- read_register(transport, :als_control1),
         {:ok, gainctrl} <- read_register(transport, :gain_control) do
      als = Register.decode_als_control1(ctrl1)
      gain = Register.decode_gain_control(gainctrl)

      {:ok,
       %{
         gain: effective_gain(als.gain, gain.als_dx128?),
         integration_time: als.integration_time,
         persistence: als.persistence,
         c_gain: effective_gain(gain.c_gain, gain.c_dx128?)
       }}
    end
  end

  @doc """
  Updates the ALS configuration.

  `changes` is a keyword list or map that may set `:gain`, `:integration_time`,
  `:persistence` and `:c_gain`. Unspecified fields keep their current value.
  Returns the resulting full configuration.
  """
  @spec write_config(Transport.t(), keyword | map) :: {:error, any} | {:ok, STK31862.config()}
  def write_config(transport, changes) do
    changes = Map.new(changes)

    with :ok <- validate_config(changes),
         {:ok, current} <- read_config(transport) do
      config = Map.merge(current, changes)
      {als_gain_bits, als_dx128?} = split_gain(config.gain)
      {c_gain_bits, c_dx128?} = split_gain(config.c_gain)

      ctrl1 =
        Register.encode_als_control1(config.persistence, als_gain_bits, config.integration_time)

      gainctrl = Register.encode_gain_control(c_gain_bits, c_dx128?, als_dx128?)

      with :ok <- write_register(transport, :als_control1, ctrl1),
           :ok <- write_register(transport, :gain_control, gainctrl) do
        {:ok, config}
      end
    end
  end

  @doc "The ALS lux-per-count resolution implied by a configuration."
  @spec als_lux_per_count(STK31862.config()) :: float
  def als_lux_per_count(%{integration_time: it, gain: gain}) do
    Calc.als_lux_per_count(it, gain)
  end

  ## DATA_ALS (0x13/0x14) + DATA_C (0x15/0x16) + FLAG (0x10)

  @doc "Reads the raw 16-bit ALS and C channel counts as `{als, c}`."
  @spec read_data(Transport.t()) :: {:error, any} | {:ok, {0..0xFFFF, 0..0xFFFF}}
  def read_data(transport) do
    # DATA1/2_ALS and DATA1/2_C are four consecutive registers, high byte first.
    # A single sequential read latches a coherent sample via the shadow register.
    case Transport.write_read(transport, <<Register.address(:data_als)>>, 4) do
      {:ok, <<als::big-16, c::big-16>>} -> {:ok, {als, c}}
      {:error, error} -> {:error, error}
    end
  end

  @doc "Reads a full measurement, including lux conversion using `als_lux_per_count`."
  @spec read_measurement(Transport.t(), number) :: {:error, any} | {:ok, Measurement.t()}
  def read_measurement(transport, als_lux_per_count) do
    with {:ok, {als, c}} <- read_data(transport),
         {:ok, flags} <- read_flags(transport) do
      {:ok, Measurement.new(als, c, als_lux_per_count, flags.saturated?)}
    end
  end

  @spec read_flags(Transport.t()) ::
          {:error, any}
          | {:ok, %{data_ready?: boolean, interrupt?: boolean, saturated?: boolean}}
  def read_flags(transport) do
    with {:ok, byte} <- read_register(transport, :flag) do
      {:ok, Register.decode_flag(byte)}
    end
  end

  @doc "Clears the ALS out-of-window interrupt flag (FLG_ALS_INT)."
  @spec clear_interrupt(Transport.t()) :: {:error, any} | :ok
  def clear_interrupt(transport) do
    set_bit(transport, :flag, 5, false)
  end

  ## Thresholds (0x0A..0x0D)

  @spec read_thresholds(Transport.t()) ::
          {:error, any} | {:ok, %{low: 0..0xFFFF, high: 0..0xFFFF}}
  def read_thresholds(transport) do
    with {:ok, high} <- read_u16(transport, :als_threshold_high),
         {:ok, low} <- read_u16(transport, :als_threshold_low) do
      {:ok, %{low: low, high: high}}
    end
  end

  @spec write_thresholds(Transport.t(), 0..0xFFFF, 0..0xFFFF) :: {:error, any} | :ok
  def write_thresholds(transport, low, high)
      when low in 0..0xFFFF and high in 0..0xFFFF do
    with :ok <- write_u16(transport, :als_threshold_low, low) do
      write_u16(transport, :als_threshold_high, high)
    end
  end

  ## Interrupt enables (INTCTRL1 0x04 bit3, INTCTRL2 0xA5 bit1)

  @doc "Enables or disables the ALS out-of-window interrupt (EN_ALS_INT)."
  @spec set_window_interrupt(Transport.t(), boolean) :: {:error, any} | :ok
  def set_window_interrupt(transport, enabled?) do
    set_bit(transport, :int_control1, 3, enabled?)
  end

  @doc "Enables or disables the ALS data-ready interrupt (EN_ALS_DR_INT)."
  @spec set_data_ready_interrupt(Transport.t(), boolean) :: {:error, any} | :ok
  def set_data_ready_interrupt(transport, enabled?) do
    set_bit(transport, :int_control2, 1, enabled?)
  end

  ## Misc

  @doc "Reads the product ID register (PDT_ID)."
  @spec read_product_id(Transport.t()) :: {:error, any} | {:ok, 0..0xFF}
  def read_product_id(transport) do
    read_register(transport, :product_id)
  end

  @doc "Triggers a software reset (writes the SOFT_RESET register)."
  @spec soft_reset(Transport.t()) :: {:error, any} | :ok
  def soft_reset(transport) do
    write_register(transport, :soft_reset, 0x00)
  end

  ## Generic register access

  @spec read_register(Transport.t(), atom | 0..0xFF) :: {:error, any} | {:ok, 0..0xFF}
  def read_register(transport, name) when is_atom(name) do
    read_register(transport, Register.address(name))
  end

  def read_register(%Transport{} = transport, addr) when is_integer(addr) do
    case Transport.write_read(transport, <<addr>>, 1) do
      {:ok, <<byte>>} -> {:ok, byte}
      {:error, error} -> {:error, error}
    end
  end

  @spec write_register(Transport.t(), atom | 0..0xFF, 0..0xFF) :: {:error, any} | :ok
  def write_register(transport, name, byte) when is_atom(name) do
    write_register(transport, Register.address(name), byte)
  end

  def write_register(%Transport{} = transport, addr, byte)
      when is_integer(addr) and byte in 0..0xFF do
    Transport.write(transport, <<addr, byte>>)
  end

  # Reads a 16-bit value from two consecutive registers, high byte first.
  @spec read_u16(Transport.t(), atom) :: {:error, any} | {:ok, 0..0xFFFF}
  def read_u16(transport, name) when is_atom(name) do
    case Transport.write_read(transport, <<Register.address(name)>>, 2) do
      {:ok, <<value::big-16>>} -> {:ok, value}
      {:error, error} -> {:error, error}
    end
  end

  # Writes a 16-bit value to two consecutive registers, high byte first.
  @spec write_u16(Transport.t(), atom, 0..0xFFFF) :: {:error, any} | :ok
  def write_u16(transport, name, value) when value in 0..0xFFFF do
    addr = Register.address(name)

    with :ok <- write_register(transport, addr, value >>> 8 &&& 0xFF) do
      write_register(transport, addr + 1, value &&& 0xFF)
    end
  end

  ## helpers

  # Read-modify-write a single register through a function.
  defp update_register(transport, name, fun) do
    with {:ok, byte} <- read_register(transport, name) do
      write_register(transport, name, fun.(byte))
    end
  end

  defp set_bit(transport, name, position, set?) do
    update_register(transport, name, fn byte ->
      if set?, do: byte ||| 1 <<< position, else: byte &&& bnot(1 <<< position)
    end)
  end

  defp effective_gain(_gain_bits, true), do: :gain_128x
  defp effective_gain(gain_bits, false), do: gain_bits

  defp split_gain(:gain_128x), do: {:gain_1x, true}
  defp split_gain(gain), do: {gain, false}

  defp validate_config(changes) do
    Enum.find_value(changes, :ok, fn {key, value} ->
      cond do
        key == :integration_time and value not in Register.integration_times() ->
          {:error, {:invalid_integration_time, value}}

        key in [:gain, :c_gain] and value not in [:gain_128x | Register.gains()] ->
          {:error, {:invalid_gain, value}}

        key == :persistence and value not in Register.persistences() ->
          {:error, {:invalid_persistence, value}}

        key not in [:gain, :c_gain, :integration_time, :persistence] ->
          {:error, {:invalid_config_key, key}}

        true ->
          nil
      end
    end)
  end
end
