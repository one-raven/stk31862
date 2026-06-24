# SPDX-FileCopyrightText: 2026 Ben Youngblood
#
# SPDX-License-Identifier: Apache-2.0

defmodule STK31862Test do
  use ExUnit.Case
  alias CircuitsSim.Device.STK31862, as: SimDevice
  alias STK31862.Comm

  @bus "i2c-1"
  @address 0x45

  setup do
    {:ok, transport} = Comm.init_transport(@bus, @address, [])
    :ok = Comm.soft_reset(transport)
    {:ok, transport: transport}
  end

  test "starts, configures the device and polls a measurement" do
    SimDevice.set_state(@bus, @address, als_raw: 1000, c_raw: 500)

    {:ok, pid} =
      STK31862.start_link(
        bus_name: @bus,
        gain: :gain_16x,
        integration_time: :it_100ms,
        poll_interval_ms: 10
      )

    assert {:ok, %{gain: :gain_16x, integration_time: :it_100ms}} = STK31862.get_config(pid)

    measurement = wait_for_measurement(pid)
    assert measurement.als_raw == 1000
    assert measurement.c_raw == 500
    assert measurement.light_lux > 0
    refute measurement.saturated?

    GenServer.stop(pid)
  end

  test "set_config/2 updates the device" do
    {:ok, pid} = STK31862.start_link(bus_name: @bus, poll_interval_ms: 60_000)

    {:ok, config} = STK31862.set_config(pid, gain: :gain_64x, integration_time: :it_200ms)
    assert config.gain == :gain_64x
    assert {:ok, %{gain: :gain_64x, integration_time: :it_200ms}} = STK31862.get_config(pid)

    GenServer.stop(pid)
  end

  test "set_config/2 rejects invalid settings" do
    {:ok, pid} = STK31862.start_link(bus_name: @bus, poll_interval_ms: 60_000)
    assert {:error, {:invalid_gain, :nope}} = STK31862.set_config(pid, gain: :nope)
    GenServer.stop(pid)
  end

  test "thresholds and interrupts" do
    {:ok, pid} = STK31862.start_link(bus_name: @bus, poll_interval_ms: 60_000)

    :ok = STK31862.set_thresholds(pid, 100, 60_000)
    assert {:ok, %{low: 100, high: 60_000}} = STK31862.get_thresholds(pid)

    assert :ok = STK31862.set_window_interrupt(pid, true)
    assert :ok = STK31862.set_data_ready_interrupt(pid, true)

    GenServer.stop(pid)
  end

  test "reset/1 re-applies the managed configuration" do
    {:ok, pid} = STK31862.start_link(bus_name: @bus, gain: :gain_16x, poll_interval_ms: 60_000)

    assert :ok = STK31862.reset(pid)
    assert {:ok, %{gain: :gain_16x}} = STK31862.get_config(pid)

    GenServer.stop(pid)
  end

  defp wait_for_measurement(pid, attempts \\ 50)
  defp wait_for_measurement(_pid, 0), do: flunk("no measurement was produced")

  defp wait_for_measurement(pid, attempts) do
    case STK31862.measure(pid) do
      {:ok, measurement} ->
        measurement

      {:error, :no_measurement} ->
        Process.sleep(10)
        wait_for_measurement(pid, attempts - 1)
    end
  end
end
