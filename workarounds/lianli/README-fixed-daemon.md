# Retired: the patched lian-li-linux daemon

**You don't need a patched daemon any more.** This page used to describe how to
build one for two bugs in lian-li-linux 1.1.2 and older. Both fixes shipped in
**1.1.3** (24 September 2026):

| What you saw | Upstream |
| --- | --- |
| Changes took minutes to land or never did, and the daemon's memory kept growing | issue #219, fixed by PR #220 |
| No pump RPM or coolant temperature from a HydroShift II OLED Curve (`0416:8051`) | issue #222, fixed by PR #223 |

If you see either, update lian-li-linux.

## If you set one up

Remove its drop-in. It points the service at your own binary, so the old
daemon keeps running however often you upgrade the package, without the
wireless, brightness and screen fixes made since.

Check first that the installed package is 1.1.3 or newer:

```bash
pacman -Q | grep lianli-linux
```

Then switch back to the packaged daemon. The lights and screens go through a
short restart:

```bash
rm ~/.config/systemd/user/lianli-daemon.service.d/zz-fixed-binary.conf
systemctl --user daemon-reload
systemctl --user restart lianli-daemon
```

The daemon should now report the package's version:

```bash
echo '{"method":"GetDaemonInfo"}' | socat - UNIX-CONNECT:$XDG_RUNTIME_DIR/lianli-daemon.sock | jq -r .data.version
```

You can then delete your own binary (`~/.local/lib/pc-lights/lianli-daemon-fixed`,
or wherever you put it). Run `lumenaire detect` to clear the note from the
hardware profile.
