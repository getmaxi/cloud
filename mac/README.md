<h1 align="center">mAxI.cloud: your cloud, your AI, your sovereignty</h1>

**mAxI.cloud** is a disruptive, beautifully designed, all-in-one cloud & AI platform that makes digital sovereignty effortless.

Think Netflix for Cloud & AI apps: **mAxI.cloud** is a curated catalog of **300+ configured, secured and fully maintained** github or Open Source projects representing more than **10+ million ⭐**.

<p align="center">🚀 <b>mAxI.cloud</b> is ①⓪⓪%&nbsp;&nbsp;🅾🅿🅴🅽 🆂🅾🆄🆁🅲🅴. 🚀</p>

# Content of this folder
`mac` is the app for the Apple Mac, `MaxiCloud.app`. Its only executable is both the window and the command line, with the Linux kernel and an empty disk inside. It downloads one file, `maxi-full-arm64-<version>.img`, the image of the Pi5 made by `firmware.sh -F`, and uses it as it is: the virtual machine opens the system and the apps from inside it, nothing is extracted. A new OS version does not need a new app, the version to download is read from the server:

| `https://downloads.maxi.cloud/releases/` | From `build/img` |
|-|-|
| `<version>/maxi-full-arm64-<version>.img` | `maxi-full-arm64-<version>.img` |
| `maxi-full-arm64-latest.txt` | `maxi-full-arm64-<version>.txt`, to upload after the image. The version is the one of its line `_os_-<version>.img` |

- `prepare.sh`: run it on a Linux machine. This needs to be Linux because it formats an empty ext4 disk. It compiles on a Mac through ssh and creates `build/img/maxi-macos.zip`, which contains `MaxiCloud.app`.
- `build.sh`: the part run on the Mac by `prepare.sh`, with the Command Line Tools only.

Window: open `MaxiCloud.app`. Terminal: `MaxiCloud.app/Contents/MacOS/MaxiCloud --start` (`--help` for the other options).

Closing the window only hides it: maxi.cloud keeps running, with a cloud in the menu bar (green when it is running, red when it is not) to show the window again. Quit (Cmd-Q) powers it off.

# What is changed on the Mac
| Where | What | When |
|-|-|-|
| `~/Library/Application Support/maxi.cloud` | Everything: the image (44 GB), your data (up to 4 GB), kernel, logs | Always, without root |
| `/etc/resolver/<name of your cloud>` | Small text files: this Mac goes straight to the virtual machine | Only if you turn on the direct access, administrator password asked once |

While it is running, the program listens on UDP port 53535 of 127.0.0.1 (direct access) and on TCP ports 80, 443 and 9400 to 9608 for the phones and computers of the local network, without root. `--no-lan` turns these TCP ports off (command line).

To remove maxi.cloud: turn off the direct access, stop, then delete the folder and the app.
