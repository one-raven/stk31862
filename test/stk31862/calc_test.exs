# SPDX-FileCopyrightText: 2026 Ben Youngblood
#
# SPDX-License-Identifier: Apache-2.0

defmodule STK31862.CalcTest do
  use ExUnit.Case, async: true
  alias STK31862.Calc
  doctest STK31862.Calc

  test "lux scales inversely with gain at a fixed integration time" do
    at_1x = Calc.als_lux_per_count(:it_100ms, :gain_1x)
    at_4x = Calc.als_lux_per_count(:it_100ms, :gain_4x)
    at_128x = Calc.als_lux_per_count(:it_100ms, :gain_128x)

    assert_in_delta at_1x / at_4x, 4.0, 1.0e-9
    assert_in_delta at_1x / at_128x, 128.0, 1.0e-9
  end

  test "C channel resolution differs from the ALS channel" do
    refute Calc.als_lux_per_count(:it_100ms, :gain_1x) ==
             Calc.c_lux_per_count(:it_100ms, :gain_1x)
  end

  test "raw_to_lux multiplies count by resolution" do
    assert Calc.raw_to_lux(0, 0.5) == 0.0
    assert Calc.raw_to_lux(100, 0.25) == 25.0
  end
end
