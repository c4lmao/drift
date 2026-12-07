# Drift

A simple iPhone location changer. Search a place, type coordinates or tap the map, then press **Teleport here**. Every app on the phone sees the new location until you press **Stop**.

After a one-time setup from a computer, it runs on the phone by itself, with no cable needed.

## How it works

Drift is a personal fork of [StikDebug](https://github.com/StephenDev0/StikDebug) (AGPL-3.0). Its location engine comes from StikDebug and the [idevice](https://github.com/jkcoxson/idevice) library. It uses Apple's developer location-simulation service through a pairing file and the free LocalDevVPN app. Drift adds its own simplified interface in `StikDebug/Features/Drift/`.

## License

AGPL-3.0, the same as StikDebug. See `LICENSE`. The source must stay available, which this public repository does.
