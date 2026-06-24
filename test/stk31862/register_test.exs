# SPDX-FileCopyrightText: 2026 Ben Youngblood
#
# SPDX-License-Identifier: Apache-2.0

defmodule STK31862.RegisterTest do
  use ExUnit.Case, async: true
  alias STK31862.Register
  doctest STK31862.Register

  test "address/1 maps names to datasheet addresses" do
    assert Register.address(:state) == 0x00
    assert Register.address(:als_control1) == 0x02
    assert Register.address(:flag) == 0x10
    assert Register.address(:data_als) == 0x13
    assert Register.address(:data_c) == 0x15
    assert Register.address(:gain_control) == 0x4E
    assert Register.address(:soft_reset) == 0x80
  end

  test "ALSCTRL1 round trips through encode/decode" do
    for persistence <- Register.persistences(),
        gain <- Register.gains(),
        integration_time <- Register.integration_times() do
      byte = Register.encode_als_control1(persistence, gain, integration_time)
      assert byte in 0..0xFF

      assert Register.decode_als_control1(byte) == %{
               persistence: persistence,
               gain: gain,
               integration_time: integration_time
             }
    end
  end

  test "GAINCTRL round trips through encode/decode" do
    for c_gain <- Register.gains(), c_dx128? <- [true, false], als_dx128? <- [true, false] do
      byte = Register.encode_gain_control(c_gain, c_dx128?, als_dx128?)

      assert Register.decode_gain_control(byte) == %{
               c_gain: c_gain,
               c_dx128?: c_dx128?,
               als_dx128?: als_dx128?
             }
    end
  end

  test "STATE round trips through encode/decode" do
    for als? <- [true, false], wait? <- [true, false] do
      byte = Register.encode_state(als?, wait?)
      assert Register.decode_state(byte) == %{als_enabled?: als?, wait_enabled?: wait?}
    end
  end

  test "FLAG decodes the status bits" do
    assert Register.decode_flag(0x00) == %{
             data_ready?: false,
             interrupt?: false,
             saturated?: false
           }

    assert Register.decode_flag(0xFF).data_ready?
    assert Register.decode_flag(0xFF).interrupt?
    assert Register.decode_flag(0xFF).saturated?
  end

  test "default ALSCTRL1 (0x05) decodes to the datasheet defaults" do
    assert Register.decode_als_control1(0x05) == %{
             persistence: :persistence_1,
             gain: :gain_1x,
             integration_time: :it_100ms
           }
  end
end
