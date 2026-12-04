# PredatorControl

<img src="app/icon-preview.png" width="128" alt="PredatorControl icon">

**English** · [Português](README.pt-BR.md) · [Español](README.es.md)

What PredatorSense and Acer Care Center do on Windows, for the **Acer Predator Helios 300
(PH315-53)** running macOS on a Hackintosh: keyboard lighting, fans, the turbo key and battery
health, from the menu bar. No password prompts. (Formerly PredatorRGB.)

### Performance and fans
- Profiles: **Quiet** (custom fan curve), **Balanced** (firmware automatic, as in Windows) and
  **Turbo** (fans at maximum, turbo key lit), plus your own profiles with a fixed fan speed or a
  custom curve you draw by dragging points (or with steppers, which VoiceOver can use)
- The **turbo key** works: switch to a profile and back (Turbo by default), cycle through
  profiles, or do nothing. An on-screen overlay shows the profile name
- Safety: with custom speeds, if the CPU reaches 95 °C the fans go to maximum until it is below
  85 °C. If the app quits or crashes, the driver puts the fans back on automatic
- Fan speed and temperature readings, with charts of the last hour
- Optional CPU temperature in the menu bar and a notification if the CPU stays very hot

### Keyboard lighting
- Static color for all zones or one color per zone
- Built-in effects (keyboard firmware): Breath, Neon, Wave, Shifting, Zoom (speed, brightness, direction)
- Animated effects (driven by the app): Rainbow, Rainbow wave, Color cycle, Multi-color breathing,
  Strobe, Police, Aurora, Fire, Candle, Ocean, Sunset, Lava lamp, Heartbeat, Scanner, Sparkle,
  Ping-pong, CPU load meter, Battery meter, Time of day
- Music effects (macOS 14.2+): spectrum, bass pulse, rainbow beat, VU meter. They react to any
  sound playing on the Mac. macOS asks for **System Audio Recording** permission only the first
  time you choose one of them; audio is analyzed live and never saved
- Presets, which can be linked to performance profiles
- Low overhead: static and built-in modes send one command and use 0% CPU; animations only send
  zones that changed, with adjustable frame rate

### Battery
- **Limit charging to 80%** (Acer's battery health mode): when plugged in for long periods the
  battery stays at 80% and the laptop runs from the power adapter, which slows battery wear
- Guided battery calibration
- Charge, maximum capacity compared with the original, and temperature

### Automations
- Profile by power source (for example Quiet on battery, Balanced on the power adapter)
- Profile while an app is open (for example Turbo while a game or Xcode is running)
- Keyboard lights off when idle or when the display sleeps; dimmed lights on battery

### And also
- A real menu bar menu (readings, profiles, lighting presets, Settings… ⌘,) and a Settings
  window with General, Lighting, Performance, Automations, Battery and About panes
- The menu bar icon can be hidden; open the app again from Applications to reach Settings
- Works with Shortcuts and scripts through URLs, for example
  `open predatorcontrol://profile/Quiet`, `predatorcontrol://turbo`,
  `predatorcontrol://lights/off`, `predatorcontrol://lights/<preset name>`
- English, Portuguese (Brazil) and Spanish (follows the system language)
- Re-applies your lighting and profile at login and after sleep
- Command line tool `predatorctl`

Tested on: **Predator PH315-53, macOS 26 (Tahoe), OpenCore**. Other Acer Predator/Nitro laptops
with a 4-zone keyboard that expose the same WMI interface will probably work: the driver looks
for the interface itself, not for a model name. Please open an issue with your model and result.

## How it works

Acer laptops expose these features through WMI interfaces in ACPI (gaming GUID
`7A4DDFE7-5B5D-40B4-8595-4408E0CC7F56`, battery GUID `79772EC5-04B1-4BFD-843C-61E7F77B6CC9`,
events GUID `676AA15E-6A47-4D9F-A2CC-1E6D18D14026`). macOS has no WMI support, so:

- **`PredatorWMI.kext`** attaches to the ACPI WMI device (`PNP0C14`) whose `_WDG` table lists
  those GUIDs, finds the method objects at runtime (no DSDT patching), forwards the turbo key
  event to the app and exposes a small user client. It only accepts an allowlist of methods:
  lighting, sensors, fan modes and speeds, battery health and calibration, and a read-only
  query of the platform profiles. Overclocking and the rest are refused. A watchdog puts the
  fans back on automatic if the program that set custom speeds stops responding or exits.
- **PredatorControl.app** (SwiftUI, menu bar) and **`predatorctl`** (CLI) send the commands.

## Requirements

- macOS 13 or later, Intel (x86_64)
- SIP with **Kext Signing disabled** (unsigned kext). Most Hackintosh setups already have it,
  e.g. `csr-active-config` = `03000000`. Check with `csrutil status`.

## Install

Download the latest release (or build it, see below), open Terminal in that folder and run:

```
sudo ./install.sh
```

Then:

1. **System Settings → Privacy & Security → Security**: click **Allow** for the PredatorWMI
   (or "unknown developer") system extension.
2. **Restart.**
3. Open **PredatorControl** from Applications. Its icon (a key with a sparkle) appears in the menu bar.
4. Optional: in **Settings → General**, turn on **Open at login**.

Updating from PredatorRGB: the installer removes the old app and command, and your lighting
and presets are kept.

The driver lives in `/Library/Extensions`, not in your EFI, so it never touches your
OpenCore config. Updating the driver requires allowing it again and restarting; app updates don't.

### Uninstall

```
sudo ./uninstall.sh
```

and restart. If the driver ever prevents a normal boot, start in Safe Mode and delete
`/Library/Extensions/PredatorWMI.kext`.

### Alternative: inject with OpenCore (advanced)

You can instead copy `PredatorWMI.kext` to `EFI/OC/Kexts` and add it to `Kernel → Add`
(`ExecutablePath` `Contents/MacOS/PredatorWMI`, `PlistPath` `Contents/Info.plist`). No approval
prompt is needed this way, but a mistake in `config.plist` can stop your machine from booting:
keep a backup of your EFI.

## Command line

```
predatorctl info                                  # read-only status
predatorctl static 255 0 0                        # all zones red
predatorctl static 0 0 255 2                      # zone 2 blue
predatorctl zones 255,0,0 0,255,0 0,0,255 160,0,255
predatorctl effect 3 5 100                        # wave, speed 5, brightness 100
predatorctl effect 1 4 100 1 0 255 0              # green breath
predatorctl off
predatorctl sensors                               # fan RPM and temperatures
predatorctl fans auto|max
predatorctl battery                               # charge limit and calibration status
predatorctl battery limit on|off                  # stop charging at 80%
predatorctl battery calibrate on|off
```

Modes: 1 breath, 2 neon, 3 wave, 4 shifting, 5 zoom.
Direction: 1 right to left, 2 left to right. Color applies to breath, shifting and zoom.
Custom fan speeds and profiles are only in the app: the driver returns the fans to automatic
as soon as the program that set them exits.

## Build

Requires Xcode (Kernel.framework headers and Swift).

```
make
```

Outputs `build/PredatorWMI.kext`, `build/PredatorControl.app` and `build/predatorctl`.

## Welcome to the club

If you are reading this, you are probably a member already: your PH315-53's dedicated GPU died,
your gaming laptop got demoted to "the work PC", and in a moment of
faith you thought: *"well, if it can't game anymore, it might as well be a Mac"*.

The GPU may be dead, but **the RGB must never die**. It is the last sign of life of the gamer
inside. And since everyone knows RGB adds FPS, your laptop is still a proud **work gamer**:
spreadsheets on ultra, emails at 144 Hz and video calls with the lights maxed out.

Welcome to the club.

## Credits

The WMI protocols come from Linux projects, based on the kernel `acer-wmi` driver:
[acer-predator-turbo-and-rgb-keyboard-linux-module](https://github.com/JafarAkhondali/acer-predator-turbo-and-rgb-keyboard-linux-module)
by JafarAkhondali and contributors (lighting), the mainline `acer-wmi` driver (fans and sensors)
and [acer-wmi-battery](https://github.com/frederik-h/acer-wmi-battery) by Frederik Harwath
(battery health). No code was copied; this project is released under the GPL.

## License

GPL-3.0. See [LICENSE](LICENSE).

No warranty: this talks to your laptop's embedded controller through ACPI, using the same
commands PredatorSense and Acer Care Center use, with safety limits. Use it at your own risk.
