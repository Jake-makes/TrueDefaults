<pre>
 _____                        ____          __                _  _
|_   _| _ __  _   _   ___    |  _ \   ___  / _|  __ _  _   _ | || |_  ___
  | |  | '__|| | | | / _ \   | | | | / _ \| |_  / _` || | | || || __|/ __|
  | |  | |   | |_| ||  __/   | |_| ||  __/|  _|| (_| || |_| || || |_ \__ \
  |_|  |_|    \__,_| \___|   |____/  \___||_|   \__,_| \__,_||_| \__||___/
</pre>

**An interactive PowerShell script that makes a fresh Windows install a little less unlikable.**

These are settings I personally take care of for every Windows install I make, and I thought it would be good to automate them and share these small tweaks. It won't replace things like Tiny11, but it makes Windows less unlikable.

<sub>(These are scripts I mashed together using AI, the ASCII art and the prompts were generated as well.)</sub>

## What it does

It kills telemetry, AI features and ad tracking, removes the junk apps, and tweaks a few settings so Windows feels snappier.

At every prompt you can answer:

- `y` apply this tweak
- `n` (or just Enter) skip it
- `a` apply this one and all remaining tweaks
- `q` quit and show the summary

## Usage

1. Download `TrueDefaults.ps1`.
2. Open Windows PowerShell 5.1 as Administrator.
3. Run:

```powershell
powershell -ExecutionPolicy Bypass -File .\TrueDefaults.ps1
```

Everything is logged to `True-Defaults-<date>.log` on your Desktop.

## Disclaimer

This modifies system settings and removes apps. It comes with absolutely no warranty.

## License

Released under the GNU General Public License v3.0. See [LICENSE](LICENSE) for details.
