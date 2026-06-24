# SPDX-FileCopyrightText: 2026 Ben Youngblood
#
# SPDX-License-Identifier: Apache-2.0

defmodule CircuitsSim.Device.STK31862 do
  @moduledoc """
  Sensortek STK31862 ambient light sensor simulation.

  The STK31862 has a flat map of 8-bit registers. 16-bit values (channel data
  and thresholds) live in two consecutive registers, high byte first, and are
  read with an auto-incrementing sequential read.

  Use `set_state/3` to seed register values for tests, e.g.

      CircuitsSim.Device.STK31862.set_state("i2c-1", 0x45, als_raw: 0x1234, c_raw: 0x0567)
  """
  alias CircuitsSim.I2C.I2CDevice
  alias CircuitsSim.I2C.I2CServer

  # Power-on / reset register defaults (datasheet section 7).
  @default_registers %{
    0x00 => 0x00,
    0x02 => 0x05,
    0x04 => 0x00,
    0x05 => 0x00,
    0x0A => 0xFF,
    0x0B => 0xFF,
    0x0C => 0x00,
    0x0D => 0x00,
    0x10 => 0x01,
    0x4E => 0x00,
    0xA1 => 0x1F,
    0xA5 => 0x00,
    0xFF => 0x00
  }

  defstruct registers: %{}

  @type t() :: %__MODULE__{registers: %{optional(0..0xFF) => 0..0xFF}}

  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(args) do
    device = __MODULE__.new()
    I2CServer.child_spec_helper(device, args)
  end

  @spec new(keyword) :: t()
  def new(_options \\ []) do
    %__MODULE__{registers: @default_registers}
  end

  @spec set_state(String.t(), Circuits.I2C.address(), keyword()) :: :ok
  def set_state(bus_name, address, kv) do
    I2CServer.send_message(bus_name, address, {:set_state, kv})
  end

  ## protocol implementation

  defimpl I2CDevice do
    import Bitwise
    alias CircuitsSim.Device.STK31862, as: Device

    @soft_reset_register 0x80

    @impl I2CDevice
    def read(state, count) do
      {{:ok, :binary.copy(<<0>>, count)}, state}
    end

    @impl I2CDevice
    def write(state, <<reg, data::binary>>) when byte_size(data) >= 1 do
      write_bytes(state, reg, data)
    end

    def write(state, _), do: state

    @impl I2CDevice
    def write_read(state, <<reg>>, read_count) do
      {{:ok, read_bytes(state, reg, read_count)}, state}
    end

    def write_read(state, _to_write, read_count) do
      {{:ok, :binary.copy(<<0>>, read_count)}, state}
    end

    @impl I2CDevice
    def snapshot(state), do: state

    @impl I2CDevice
    @spec handle_message(struct, {:set_state, keyword}) :: {:ok, struct}
    def handle_message(state, {:set_state, kv}) do
      {:ok, apply_set_state(state, kv)}
    end

    # Writes consecutive registers, auto-incrementing the address.
    defp write_bytes(state, _reg, <<>>), do: state

    defp write_bytes(_state, @soft_reset_register, _data) do
      Device.new()
    end

    defp write_bytes(state, reg, <<byte, rest::binary>>) do
      state
      |> put_register(reg, byte)
      |> write_bytes(reg + 1, rest)
    end

    # Reads consecutive registers, high byte first.
    defp read_bytes(state, reg, count) do
      for offset <- 0..(count - 1), into: <<>> do
        <<Map.get(state.registers, reg + offset, 0)>>
      end
    end

    defp apply_set_state(state, kv) do
      Enum.reduce(kv, state, fn
        {:als_raw, value}, acc -> put_u16(acc, 0x13, value)
        {:c_raw, value}, acc -> put_u16(acc, 0x15, value)
        {:flag, value}, acc -> put_register(acc, 0x10, value)
        {:product_id, value}, acc -> put_register(acc, 0x3E, value)
        {:registers, map}, acc -> %{acc | registers: Map.merge(acc.registers, map)}
        _other, acc -> acc
      end)
    end

    defp put_u16(state, addr, value) do
      state
      |> put_register(addr, value >>> 8 &&& 0xFF)
      |> put_register(addr + 1, value &&& 0xFF)
    end

    defp put_register(state, addr, byte) do
      %{state | registers: Map.put(state.registers, addr, byte)}
    end
  end

  defimpl String.Chars do
    def to_string(state) do
      als = Map.get(state.registers, 0x13, 0) * 256 + Map.get(state.registers, 0x14, 0)
      "STK31862 ALS raw output: #{als}"
    end
  end
end
