# 2.6.32 common_init LED diagnostic

Date: 2026-05-08

## Observed marker

Hardware result from the LED-marker build:

- `2x amber then off`
- This corresponds to marker `3.1`, i.e. start of `common_init()`.
- Marker `3.2` after `spitz_init_spi()` was not reached.

So the boot is currently stuck in this interval:

```c
/* marker 3.1: common_init start */
machine_is_spitz/akita/borzoi NAND partition if/else
PMCR = 0x00
PWER/PFER/PRER/PGSR0..2 writes
PCFR |= PCFR_OPDE
pxa2xx_mfp_config(spitz_pin_config)
gpio_direction_input(SPITZ_GPIO_HSYNC)
spitz_init_spi()
/* marker 3.2 should happen here */
```

## Comparison with neighbouring kernels

### 2.6.29

2.6.29 has:

- `PMCR = 0x00`
- `PCFR |= PCFR_OPDE`
- `pxa2xx_mfp_config(ARRAY_AND_SIZE(spitz_pin_config))`
- `spitz_init_spi()`

2.6.29 does **not** write:

- `PWER`
- `PFER`
- `PRER`
- `PGSR0`
- `PGSR1`
- `PGSR2`

2.6.29 also does **not** call:

- `gpio_direction_input(SPITZ_GPIO_HSYNC)` after MFP config

### 2.6.32 current test tree

Our current 2.6.32 has extra code not present in 2.6.29 or 2.6.39:

```c
PWER  = 0x00000002;
PFER  = 0x00000000;
PRER  = 0x00000002;
PGSR0 = 0x0158C000;
PGSR1 = 0x00FF0080;
PGSR2 = 0x0001C004;
```

and:

```c
gpio_direction_input(SPITZ_GPIO_HSYNC);
```

This block was added as a 2.4-era compatibility guess, but it is now suspicious because both 2.6.29 and 2.6.39 avoid it.

### 2.6.39

2.6.39 has a cleaner split:

- `PMCR = 0x00`
- `PCFR |= PCFR_OPDE`
- `pxa2xx_mfp_config(ARRAY_AND_SIZE(spitz_pin_config))`
- separate `spitz_spi_init()`
- separate platform init functions for scoop, keypad, LEDs, MMC, PCMCIA, IrDA, UHC, LCD, NOR, NAND, I2C

2.6.39 also does **not** write PWER/PFER/PRER/PGSR in `spitz_init()`.

## Current suspicion ranking

1. `PWER/PFER/PRER/PGSR0..2` block: highest suspicion. It exists only in our 2.6.32 test line, not in 2.6.29 or 2.6.39.
2. `pxa2xx_mfp_config(spitz_pin_config)`: second suspicion. It is common to all versions, but our 2.6.32 table is not identical to 2.6.39.
3. `gpio_direction_input(SPITZ_GPIO_HSYNC)`: third suspicion. This is another local compatibility guess absent from 2.6.29/2.6.39.
4. `spitz_init_spi()`: less suspicious by content, because in 2.6.32 it only adjusts Akita LCD GPIOs, then calls `pxa2xx_set_spi_info()` and `spi_register_board_info()`.

## How to interpret the next markers

The marker build currently contains additional probes:

- `3.1B`: after `pxa2xx_mfp_config`
- `3.1C`: after `gpio_direction_input(SPITZ_GPIO_HSYNC)`
- `3.2`: after `spitz_init_spi`

Interpretation:

- If only `3.1` appears: hang is before or inside `pxa2xx_mfp_config`, with the PWER/PGSR block as top suspect.
- If `3.1B` appears but not `3.1C`: hang is around `gpio_direction_input(SPITZ_GPIO_HSYNC)`.
- If `3.1C` appears but not `3.2`: hang is inside `spitz_init_spi()`.
- If `3.2` appears: this interval is cleared; move markers after `platform_add_devices()`.

## Recommended next build if only 3.1 appears

Build one test that removes the local 2.4-era PM register block and HSYNC override while keeping the LED markers:

- remove `PWER/PFER/PRER/PGSR0..2`
- remove `gpio_direction_input(SPITZ_GPIO_HSYNC)`
- keep `PMCR = 0x00`
- keep `PCFR |= PCFR_OPDE`
- keep `pxa2xx_mfp_config`

This matches the 2.6.29/2.6.39 pattern more closely and is the least speculative correction.
