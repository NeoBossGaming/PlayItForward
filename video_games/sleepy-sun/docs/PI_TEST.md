# Trying the cabinet on a Raspberry Pi 5

Goal: see whether a Pi 5 runs the game smoothly, with no network and no
Midtrans. Nothing here touches the backend.

## Why it needs no network

- The project already uses the **Compatibility** renderer
  (`project.godot`: `gl_compatibility`), which is what Godot recommends for
  low-end boards like the Pi. No Vulkan is needed.
- `ApiConfig.resolved_mode()` picks the backend: `--api=` launch argument,
  then `user://api.cfg`, then **mock in a debug build**, http in a release
  build. The Pi preset is therefore a *debug* export: it uses `MockApi`.
- **F9** marks the current order as paid, but only in debug builds
  (`payment_screen.gd`). A release export would try the real backend and
  offer no way to pay. Debug is right for a hardware trial; it is slightly
  slower than release, so a good result here is a conservative one.

## 1. Export on the Mac (once templates are installed)

1. Open Godot, Editor > Manage Export Templates > Download and Install
   (needs the 4.7 templates, ~1 GB).
2. `cd video_games/sleepy-sun && tools/export_pi.sh`
   (or Project > Export > "Raspberry Pi 5 ..." > Export Project, tick
   "Export With Debug").
3. Result: `build/pi/sleepy-sun.arm64` (a single file, pck embedded).

## 2. Copy to the Pi and run

    scp build/pi/sleepy-sun.arm64 pi@<pi-address>:~/
    # on the Pi, in the desktop session (not over plain ssh):
    chmod +x sleepy-sun.arm64
    ./sleepy-sun.arm64 --print-fps

Use Raspberry Pi OS (64-bit, Bookworm or newer) with the desktop. Without a
network, copy with a USB stick instead of scp.

## 3. Walking the game offline

Attract screen -> Start -> name (or skip) -> price -> payment screen ->
press **F9** (= paid) -> pick a game -> play. Boards and totals are fake and
reset each launch. `-- --api=mock` is not needed but harmless.

## 4. Is it performing well?

- `--print-fps` prints frames per second in the terminal. The game is 480x270
  scaled x3, so 60 fps should hold; note the worst moments (many leaves /
  particles, results card).
- Watch `top` or `htop` in a second terminal: CPU and temperature
  (`vcgencmd measure_temp`). Without a cooler/fan the Pi 5 throttles around
  80-85 C, which shows up as stutter after some minutes.
- Play for 15-20 minutes: look for stutter, audio crackle, input lag.
- Test the real joystick + buttons if you have them; they must arrive as
  keyboard-like input (see `[input]` in `project.godot`: Space = act,
  Enter / 1 = start, Esc = back, F9 = debug pay).
- If it fails to start or shows a black window, try
  `./sleepy-sun.arm64 --rendering-driver opengl3` and note any error text.
  Forum reports exist of Vulkan breaking after Pi OS updates; Compatibility
  avoids Vulkan, but verify on the real board.

## Not covered

Real payments (Midtrans/QRIS), the network, and kiosk auto-start on boot.
