---
name: adb-wifi
description:
  Connect to the user's Android phone and Wear OS watch over wireless debugging with the
  `adb-wifi` command, without knowing their IP or port, then install apps, read logs, take
  screenshots or run Flutter on them. This skill should be used when a task needs a real Android
  device — "push it to my phone", "install on the watch", "check logcat", "screenshot the phone",
  "run it on the device", `adb` failing with "no devices" or "No route to host" — or when the user
  asks to connect, pair or list their devices.
---

# adb-wifi

`adb-wifi` (in `~/.local/bin`, source in `~/.dotfiles/.local/bin/adb-wifi`) finds devices by
their wireless-debugging mDNS announcement, so it needs no IP or port, and the port changes every
time wireless debugging restarts. It clears sessions stuck as `offline` and falls back to macOS's
own Bonjour (`dns-sd`) when adb's mDNS listener comes back empty.

```bash
adb-wifi                    # connect everything announced, then list: kind, model, serial
adb-wifi phone              # connect, print the phone's serial (exit 1 if none)
adb-wifi watch -w 60        # the same for the watch, waiting up to 60s for it to appear
adb-wifi list               # list connected devices only
adb-wifi pair               # pair a new device (interactive 6-digit code: the user runs it)
```

## The adb server must not be started from the agent's shell

Every `adb` command (and `flutter run`, `flutter install`, `flutter devices`, `adb-wifi`) starts
the adb server on port 5037 if none is running, and all clients share that one server. A server
started from the agent's sandboxed shell is denied local-network access by macOS: mDNS sees
nothing and `adb connect` fails with "No route to host", even though `nc` reaches the device —
and it stays broken for the user's terminal too until it is killed.

So before the first adb-using command in a session, check that a server already runs:

```bash
nc -z 127.0.0.1 5037 && echo running || echo 'not running'
```

- **running** → use `adb-wifi` and `adb` freely; the client only talks to localhost.
- **not running** → do not run anything that starts it. Ask the user to run `adb-wifi` in their
  own terminal app (not through Claude), then continue once it lists the device.

If `adb-wifi` reports "answers, but the adb server can't reach the local network", the running
server was started from a sandbox: ask the user to run `adb kill-server && adb-wifi` in their own
terminal. If adb stays broken after that, a reboot of the Mac fixes it.

## Using a device

Resolve the serial with `adb-wifi`, then pin every command to it with `-s` or `ANDROID_SERIAL`;
with both devices connected, a bare `adb` command fails with "more than one device".

```bash
phone=$(adb-wifi phone -w 60)
adb -s "$phone" install -r build/app/outputs/flutter-apk/app-release.apk
adb -s "$phone" logcat -d -t 300 '*:W'                      # recent warnings and errors
adb -s "$phone" exec-out screencap -p > <scratchpad>/phone.png  # then Read the image
adb -s "$phone" shell monkey -p <package> -c android.intent.category.LAUNCHER 1   # launch
flutter run -d "$phone"
```

Use the session's scratchpad directory for screenshots. Projects may wrap this already (for
example `tool/push.sh` in time_track builds and installs to phone and watch through `adb-wifi`);
prefer the project's script when one exists.

## When no device is found

`adb-wifi phone|watch` explains the failure on stderr; relay the step it names to the user:

| Message                                        | Ask the user to                                      |
| ---------------------------------------------- | ---------------------------------------------------- |
| announced but not answering                    | wake and unlock the device, then retry with `-w 60`  |
| no phone/watch found                           | turn on Developer options → Wireless debugging, same Wi-Fi as the Mac |
| answers, but the adb server can't reach …      | run `adb kill-server && adb-wifi` in their terminal  |

A device never paired with this Mac needs `adb-wifi pair` once, run by the user (it prompts for
the code shown on the device under "Pair device with pairing code").
