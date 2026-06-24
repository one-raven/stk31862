# SPDX-FileCopyrightText: 2026 Ben Youngblood
#
# SPDX-License-Identifier: Apache-2.0

defmodule STK31862.CommTest do
  use ExUnit.Case
  alias CircuitsSim.Device.STK31862, as: SimDevice
  alias STK31862.Comm
  doctest STK31862.Comm

  @bus "i2c-1"
  @address 0x45

  setup do
    {:ok, transport} = Comm.init_transport(@bus, @address, [])
    # Each test starts from the datasheet defaults.
    :ok = Comm.soft_reset(transport)
    {:ok, transport: transport}
  end

  test "reads the default configuration", %{transport: transport} do
    assert {:ok,
            %{
              gain: :gain_1x,
              integration_time: :it_100ms,
              persistence: :persistence_1,
              c_gain: :gain_1x
            }} = Comm.read_config(transport)
  end

  test "writes and reads back a configuration", %{transport: transport} do
    {:ok, config} =
      Comm.write_config(transport, gain: :gain_16x, integration_time: :it_200ms)

    assert config.gain == :gain_16x
    assert config.integration_time == :it_200ms

    assert {:ok, %{gain: :gain_16x, integration_time: :it_200ms}} = Comm.read_config(transport)
  end

  test "selects 128x gain through the DX128 bit", %{transport: transport} do
    {:ok, _} = Comm.write_config(transport, gain: :gain_128x)
    assert {:ok, %{gain: :gain_128x}} = Comm.read_config(transport)
  end

  test "rejects invalid configuration", %{transport: transport} do
    assert {:error, {:invalid_gain, :gain_2x}} = Comm.write_config(transport, gain: :gain_2x)

    assert {:error, {:invalid_integration_time, :it_999ms}} =
             Comm.write_config(transport, integration_time: :it_999ms)

    assert {:error, {:invalid_config_key, :foo}} = Comm.write_config(transport, foo: 1)
  end

  test "enables and disables ALS sensing", %{transport: transport} do
    :ok = Comm.set_als_enabled(transport, true)
    assert {:ok, %{als_enabled?: true}} = Comm.read_state(transport)

    :ok = Comm.set_als_enabled(transport, false)
    assert {:ok, %{als_enabled?: false}} = Comm.read_state(transport)
  end

  test "reads channel data and builds a measurement", %{transport: transport} do
    SimDevice.set_state(@bus, @address, als_raw: 0x1234, c_raw: 0x0567)

    assert {:ok, {0x1234, 0x0567}} = Comm.read_data(transport)

    lux_per_count = Comm.als_lux_per_count(%{integration_time: :it_100ms, gain: :gain_1x})
    {:ok, measurement} = Comm.read_measurement(transport, lux_per_count)

    assert measurement.als_raw == 0x1234
    assert measurement.c_raw == 0x0567
    assert measurement.light_lux == 0x1234 * lux_per_count
    refute measurement.saturated?
  end

  test "reports saturation from the FLAG register", %{transport: transport} do
    # bit 2 = FLG_ALS_SAT
    SimDevice.set_state(@bus, @address, flag: 0x04)
    assert {:ok, %{saturated?: true}} = Comm.read_flags(transport)
  end

  test "writes and reads out-of-window thresholds", %{transport: transport} do
    :ok = Comm.write_thresholds(transport, 1000, 50_000)
    assert {:ok, %{low: 1000, high: 50_000}} = Comm.read_thresholds(transport)
  end

  test "enables the window and data-ready interrupts", %{transport: transport} do
    :ok = Comm.set_window_interrupt(transport, true)
    # INTCTRL1 bit 3 = EN_ALS_INT
    assert {:ok, 0x08} = Comm.read_register(transport, :int_control1)

    :ok = Comm.set_data_ready_interrupt(transport, true)
    # INTCTRL2 bit 1 = EN_ALS_DR_INT
    assert {:ok, 0x02} = Comm.read_register(transport, :int_control2)
  end

  test "clears the out-of-window interrupt flag", %{transport: transport} do
    # bit 5 = FLG_ALS_INT
    SimDevice.set_state(@bus, @address, flag: 0x20)
    :ok = Comm.clear_interrupt(transport)
    assert {:ok, %{interrupt?: false}} = Comm.read_flags(transport)
  end

  test "reads the product ID", %{transport: transport} do
    SimDevice.set_state(@bus, @address, product_id: 0x42)
    assert {:ok, 0x42} = Comm.read_product_id(transport)
  end
end
