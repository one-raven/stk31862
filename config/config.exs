# SPDX-FileCopyrightText: 2026 Ben Youngblood
#
# SPDX-License-Identifier: Apache-2.0

import Config

# https://github.com/elixir-circuits/circuits_sim
#
# The simulated STK31862 device lives in `test/support` so it is only compiled
# in the `:dev` and `:test` environments.
if config_env() in [:dev, :test] do
  config :circuits_sim,
    config: [
      {CircuitsSim.Device.STK31862, bus_name: "i2c-1", address: 0x45}
    ]

  config :circuits_i2c, default_backend: CircuitsSim.I2C.Backend
end
