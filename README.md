# Keep Warm

A menu bar app that keeps your MacBook's palm rest at the temperature you choose.

## Install

```sh
brew tap noisyqubits/noisyqubits
brew trust noisyqubits/noisyqubits   # required once
brew install --cask keep-warm
open -a "Keep Warm"
```

The app is ad hoc signed, not notarized. If macOS blocks the first launch, allow it in System Settings > Privacy & Security with "Open Anyway".

To build it yourself (Apple Silicon, macOS 15+, Xcode):

```sh
./build.sh && open "build/Keep Warm.app"
```

## Use

Click the flame to set two targets: 28 to 34°C on the charger (default 30°C) and 28 to 31°C on battery (default 29°C). To use "Open at login", move the app to `/Applications` first.

"Match the weather" sets both targets for you: 33°C when it is 18°C or colder outside, falling to 28°C at 30°C, and never above 31°C on battery. It needs location permission, and sends coordinates rounded to about 10 km to [Open-Meteo](https://open-meteo.com) once an hour. Without the weather it uses your sliders.

## How it protects the battery

- On battery it uses less power, stops at 50% charge, and pauses in Low Power Mode. Untick "On battery" to heat only on the charger.
- In battery mode it aims for at most 12 W for the whole Mac, against about 6 W idle, so full heating roughly halves light-use runtime. It uses less once the palm rest nears the target.
- Heating fades out from 33.5°C battery temperature and is off at 35°C, whatever the target is.
- Power fades as the chip passes 75°C and is off at 90°C.
- If the battery drains while on the charger, heating stops for 10 minutes.
- It also stops when the lid is closed, the screen is off, the Mac is under thermal pressure, or a sensor can't be read.
- If the control loop hangs, the heater turns itself off within 20 seconds.

The battery sits under the palm rest and runs about 2°C warmer than it. A warmer battery ages slightly faster, so a lower target is gentler. In a cool room the highest targets may not be reachable.

## How it works

CPU work makes the heat. Every 5 seconds the app reads the sensors and adjusts the amount until the whole Mac draws the wanted power (up to 20 W on the charger). Heat from your own work counts, so it adds less when the Mac is busy. Sensor access is read-only and needs no admin password.

Tested on a MacBook Air M5. Macs without the same sensors show a message and never heat.

```sh
swift test
"build/Keep Warm.app/Contents/MacOS/KeepWarm" --status
```
