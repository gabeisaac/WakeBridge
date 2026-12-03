# <img src="Images/wakebridge.png" alt="" width="38" height="38" align="absmiddle"> WakeBridge

WakeBridge is a macOS menu bar app, with a sideloaded iPhone app of the same name. It asks a Linux machine on your home network (the bridge) to send a Wake-on-LAN packet, then checks whether the computer came online.

A password is used once to install a login key and is not saved. Later wakes use that key. Nothing is sent anywhere except through SSH to the bridge you configure.

## Download

The Mac app needs macOS 13 or later. The latest build is a zip on the [GitHub releases page](https://github.com/gabeisaac/WakeBridge/releases/latest). Unzip it and move `WakeBridge.app` to `/Applications` if you turn on Launch at Login. The app is ad-hoc signed. It is not sandboxed, because it has to launch `/usr/bin/ssh` and read the key it creates.

The iPhone app is installed from [Shrimpweb Repo](https://shrimpweb.com/altstore/), an AltStore and SideStore source:

- [Add to AltStore](altstore://source?url=https%3A%2F%2Fshrimpweb.com%2Faltstore%2Fapps.json)
- [Add to SideStore](sidestore://source?url=https%3A%2F%2Fshrimpweb.com%2Faltstore%2Fapps.json)

The latest Mac build is on the GitHub releases page. The iPhone app on Shrimpweb Repo is WakeBridge 1.0.9, and that file is also attached to the 1.0.9 GitHub release.

## Before the first wake

Open Settings and choose Connect. A password there is used once to install a login key and is not saved. If the bridge is missing `wakeonlan`, Connect installs it with `apt-get`. If that fails, Connect tells you what to do, and the next Connect tries again. Later wakes use the key. Trust host key and Replace saved host key are under Advanced, for when the host key is new or has changed.

The computer you want to wake needs Wake-on-LAN enabled in its firmware, and it needs to be on the same LAN as the bridge. The magic packet goes to `192.168.0.255` unless you set another broadcast address on that device.

## Using it

Click the bolt in the menu bar to open the menu.

<img src="Images/menu.png" width="340" alt="The WakeBridge menu">

Open WakeBridge… shows the computers in a window.

<img src="Images/devices.png" width="720" alt="The WakeBridge Devices window">

Right-click wakes every computer included in Wake All, unless Settings says it wakes the favorite. The favorite is the starred computer, or the first one if none is starred. The shortcut starts as Control-Option-W and wakes the favorite from anywhere; Settings can change or clear it. `open wakebridge://wake/Office-PC` does the same for a named computer: the URL stays on this Mac and WakeBridge still sends the packet over SSH. A wake sends three magic packets, one second apart, unless Settings changes the count. While a wake is waiting, Wake becomes Stop. Stop ends the wait. A packet that already left may still turn the computer on, and that row is not reported as a failure. macOS notifies you when a wake comes online or fails. A computer that was already on stays quiet unless that notification is turned on. Wake All wakes every included computer, and each one keeps its own status, so several can run together.

Appearance follows the Mac, or you can choose Light or Dark in Settings. A circled question mark next to a setting explains that row. Hold the pointer over it, or click it. WakeBridge checks GitHub when it opens and once a day if it stays open. A newer Mac release puts an Update button on the title bar and at the top of the menu. The button asks first, then downloads, installs, and restarts. Check for Updates does that from Settings without waiting. The iPhone app is updated from Shrimpweb Repo in AltStore or SideStore.

The dot next to a device is:

- grey until it has been checked
- orange, with a spinner, while a wake is in progress
- green when it is online, or after it wakes
- red when the wake fails, the bridge cannot be reached, or a status check finds it offline

Opening the menu does not contact the bridge. Turn on “Check devices when the menu opens” in Settings to refresh statuses then, and again every 60 seconds while the menu stays open. The app does not poll in the background. After this Mac sleeps, green results are cleared and checked again when it wakes, so a stale “online” does not stick around.

Open WakeBridge… opens one window. Devices and Settings are tabs in that window: the device list is where you add, edit, remove, drag to reorder, and wake. WakeBridge is a menu bar app. Closing the window, or quitting its Dock icon, removes the icon and leaves the menu bar item running. That is part of the app, so it holds on any Mac, including ones where another utility quits apps after their last window closes. Quit in the WakeBridge menu is what actually quits.

The first SSH connection has to trust the bridge host key. Settings has Trust host key, which saves a new key, and Replace saved host key, which drops the old one and saves the current one. Ordinary wakes still refuse a key this Mac has not accepted. Forget bridge login signs in once more, removes WakeBridge’s public key from that account, and clears the saved login. A key you chose yourself stays on this Mac.

The first launch starts with no devices and an empty bridge. Devices and settings live in:

```text
~/Library/Application Support/WakeBridge/store.json
```

## Build and run

Open `WakeBridge.xcodeproj` in Xcode 16 or later, or from the `WakeBridge` directory:

```sh
xcodebuild -project WakeBridge.xcodeproj -scheme WakeBridge -destination 'platform=macOS' -derivedDataPath build build
open build/Build/Products/Debug/WakeBridge.app
```

Add `--args --show-window` to that `open` command if you also want the device window on launch.

Run the tests:

```sh
xcodebuild -project WakeBridge.xcodeproj -scheme WakeBridge -destination 'platform=macOS' -derivedDataPath build test
```

`xcodebuild` comes with the full Xcode app. If `xcode-select -p` points at Command Line Tools only, point it at Xcode:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

The same sources are also a Swift package. With a Swift 6 toolchain you can test and build without opening the project:

```sh
swift test
swift build
```

The package build is a bare executable. Use the Xcode build above when you want the menu bar app bundle, the icon, and the login item.

Copy a build to `/Applications` if you turn on Launch at Login. macOS may ask you to approve that in System Settings → General → Login Items.

## iPhone

The phone app is the same wake, installed from [Shrimpweb Repo](https://shrimpweb.com/altstore/) with AltStore or SideStore. It does not use the Mac’s `ssh` program. The phone speaks SSH itself, stores its own key, and keeps its own device list. A password is still used once and then forgotten.

The iPhone has to be on Tailscale, or on the same network as the bridge, before Connect will work. Keep the app open while a wake is waiting. iOS can suspend it if you leave.

To build it yourself, open the project, choose the WakeBridgePhone scheme, and plug in the iPhone. Under Signing & Capabilities, set the team to your Apple ID and switch the phone target to Automatically manage signing. Run. A free Apple ID install lasts about a week, then you run it from Xcode again. Nothing here is an App Store build.

The phone’s list is separate from the Mac’s. Add the computer again on the phone. Host, user, and Connect are on the Settings tab. Appearance is at the top of Settings. Refresh checks the computers and does not wake them. Deleting a computer asks first, from the edit screen or from a swipe. Forget bridge login removes the key WakeBridge installed on that bridge. A key you chose yourself stays on the phone.

Test connection runs `echo ok` on the bridge and then `command -v wakeonlan`.

## Layout

`WakeBridgeCore` is the part with no user interface: address checks, the exact `ssh` arguments, the wake state machine, and the JSON store. `SSHExecuting` is the seam the tests replace. The app target is the menu bar, the window, and settings.

A wake does this, on a background process, one device at a time but with other devices free to run alongside it:

1. Mark the row working.
2. Ask the bridge whether the computer answers ping, remote desktop, or SSH. A reply means it is already online.
3. Read the bridge's IPv4 addresses. If the saved broadcast is still `192.168.0.255` and it is not locked, and one of those addresses covers the device, use that broadcast. An address you changed is left alone.
4. Send three `wakeonlan` packets, one second apart.
5. Check again every 3 seconds until it answers or the device timeout (90 seconds unless you change it) runs out. A timeout says whether the bridge is on a different subnet.

IPs and MAC addresses are checked with a strict pattern before they are placed in a command. `ssh` is `/usr/bin/ssh` with separate arguments, not a shell on this Mac. `-i` is added only when a key path is set.
