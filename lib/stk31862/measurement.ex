# SPDX-FileCopyrightText: 2026 Ben Youngblood
#
# SPDX-License-Identifier: Apache-2.0

defmodule STK31862.Measurement do
  @moduledoc """
  One sensor measurement report.

  * `light_lux` - the ALS channel converted to lux
  * `als_raw` - the raw 16-bit ALS (human-eye response) channel count
  * `c_raw` - the raw 16-bit C (clear/unfiltered) channel count
  * `saturated?` - `true` when the ALS channel saturated; `light_lux` is then
    invalid and the gain or integration time should be reduced
  * `timestamp_ms` - `System.monotonic_time(:millisecond)` when read
  """

  defstruct [:light_lux, :als_raw, :c_raw, :saturated?, :timestamp_ms]

  alias STK31862.Calc

  @type t :: %__MODULE__{
          light_lux: float,
          als_raw: 0..0xFFFF,
          c_raw: 0..0xFFFF,
          saturated?: boolean,
          timestamp_ms: integer
        }

  @spec new(0..0xFFFF, 0..0xFFFF, number, boolean) :: t()
  def new(als_raw, c_raw, als_lux_per_count, saturated?)
      when is_integer(als_raw) and is_integer(c_raw) and is_number(als_lux_per_count) and
             is_boolean(saturated?) do
    %__MODULE__{
      light_lux: Calc.raw_to_lux(als_raw, als_lux_per_count),
      als_raw: als_raw,
      c_raw: c_raw,
      saturated?: saturated?,
      timestamp_ms: System.monotonic_time(:millisecond)
    }
  end
end
