# <img src="Images/wakebridge.png" alt="" width="38" height="38" align="absmiddle"> WakeBridge

WakeBridge turns a computer on from your Mac menu bar or your iPhone. A Linux machine you already have on the network sends the wake signal, then WakeBridge watches until that computer comes online.

The Linux machine is the bridge. The computers you want to wake need Wake-on-LAN turned on, and they need to be on the same network as the bridge. A password for the bridge is used once to install a login key and is not saved. Later wakes use the key.

<img src="Images/devices.png" width="720" alt="WakeBridge with three computers, a favorite, and a Wake button on each row">

## What you can do with it

- Wake one computer, or every computer you include in Wake All.
- Star a favorite. The keyboard shortcut wakes that one from anywhere, and starts as Control-Option-W.
- See which computers are already on. The dot is grey until checked, orange while a wake is in progress, green when it is online, and red when it fails.
- Stay in the menu bar. Closing the window leaves WakeBridge running. Quit in the menu is what actually quits.
- Use the same wake on iPhone. The phone keeps its own list and its own key.
- Add another bridge when a computer is on a different network. Each one wakes through the bridge that can reach it.

Click the bolt in the menu bar for the list.

<img src="Images/menu.png" width="340" alt="The WakeBridge menu bar menu, with three computers and Wake All">

## Download

The Mac app needs macOS 13 or later. Download [WakeBridge 1.0.13](https://github.com/gabeisaac/WakeBridge/releases/latest), unzip it, and move `WakeBridge.app` to Applications if you turn on Launch at Login. The app is ad-hoc signed.

The iPhone app needs iOS 17 or later. Install WakeBridge 1.0.13 from [Shrimpweb Repo](https://shrimpweb.com/altstore/) with AltStore or SideStore. That file is also attached to the GitHub release.

- [Add to AltStore](altstore://source?url=https%3A%2F%2Fshrimpweb.com%2Faltstore%2Fapps.json)
- [Add to SideStore](sidestore://source?url=https%3A%2F%2Fshrimpweb.com%2Faltstore%2Fapps.json)

The phone has to be on Tailscale, or on the same network as the bridge, before Connect will work. Keep WakeBridge open while a wake is waiting.

On the Mac, WakeBridge checks GitHub when it opens and once a day if it stays open. A newer Mac release puts Update on the title bar and at the top of the menu. The button asks first, then downloads, installs, and restarts. The iPhone app updates from Shrimpweb Repo.

## Before the first wake

Open Settings and choose Connect. If the bridge is missing `wakeonlan`, Connect installs it. The computer you want to wake needs Wake-on-LAN enabled in its firmware.

Right-click the menu bar icon wakes every computer included in Wake All. macOS notifies you when a computer comes online or a wake fails. A computer that was already on stays quiet unless you turn that notification on. Opening the menu does not contact the bridge unless you turn on "Check devices when the menu opens." The menu bar icon stays quiet when a computer is offline unless you turn that on in Settings.

Appearance follows the Mac, or you can choose Light or Dark in Settings. A circled question mark next to a setting explains that row.

## Build and run

Open `WakeBridge.xcodeproj` in Xcode 16 or later, or from the `WakeBridge` directory:

```sh
xcodebuild -project WakeBridge.xcodeproj -scheme WakeBridge -destination 'platform=macOS' -derivedDataPath build build
open build/Build/Products/Debug/WakeBridge.app --args --show-window
```

Run the tests:

```sh
xcodebuild -project WakeBridge.xcodeproj -scheme WakeBridge -destination 'platform=macOS' -derivedDataPath build test
```

`xcodebuild` comes with the full Xcode app. If `xcode-select -p` points at Command Line Tools only, point it at Xcode:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

The same sources are also a Swift package. With a Swift 6 toolchain:

```sh
swift test
swift build
```

The package build is a bare executable. Use the Xcode build when you want the menu bar app. Copy that build to Applications if you turn on Launch at Login.

The iPhone app is the WakeBridgePhone scheme. Plug in an iPhone, set the team to your Apple ID, and turn on Automatically manage signing for that target. A free Apple ID install lasts about a week. The phone's list is separate from the Mac's, so add the computers again there. Refresh checks whether they are on and does not wake them.

`WakeBridgeCore` is the shared part: address checks, the SSH command, and the saved list. A password is never an argument. Connect uses it once to install the login key.

All rights reserved. You can read this source and use the apps yourself. Selling WakeBridge, or a product that includes this source, needs permission from Gabe Isaac. See `LICENSE`.
