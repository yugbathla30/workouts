<p align="center"><img src="docs/images/workouts-icon.png" alt="Workouts app icon" width="128"></p>

<h1 align="center">Workouts</h1>

<p align="center">My first gym log for iPhone. It remembers the last session and sets the next target.<br>
<b>Predecessor of <a href="https://github.com/yugbathla30/lift-coach">Lift Coach</a></b></p>

<p align="center">SwiftUI · SwiftData · Swift Charts · iOS 17+ · no third-party packages</p>

<table>
<tr>
<td width="33%" align="center"><img src="docs/images/calendar.png" alt="Calendar screen with a month view and targets for the next workout" width="240"></td>
<td width="33%" align="center"><img src="docs/images/home.png" alt="Home screen showing the next workout and the five-day split" width="240"></td>
<td width="33%" align="center"><img src="docs/images/log.png" alt="Logging screen with sets, targets and a rest timer" width="240"></td>
</tr>
<tr>
<td align="center"><b>Calendar</b><br>Last time next to this time</td>
<td align="center"><b>Home</b><br>The next day in the split</td>
<td align="center"><b>Log</b><br>Tick off sets, then rest</td>
</tr>
</table>

<sub>Illustrations drawn from the app's own layout and colours, with sample data.</sub>

## Overview

Workouts is a personal iOS app I built strictly for my own training and growth. It holds my 5-day split, shows what I lifted last time and tells me what to aim for today.

**No login, no accounts, no cloud backend.** Open it and log. The app makes no network requests, and everything stays in a local database on the phone. If I want a copy elsewhere, I choose a folder and it writes a JSON backup there.

- **Calendar:** pick a date, pick a day of the split and see last time next to this time for every exercise. Past days can be filled in later.
- **Split:** five editable days, followed in order or tied to weekdays. A gap is a rest day, never a "missed" workout.
- **Logging:** weight, reps and reps in reserve (RIR), or time and distance for holds and cardio, with a rest timer on screen.
- **History:** charts for top weight, total reps and average RIR, plus a best estimated one-rep max for each exercise.
- **Backup:** export, restore, and an automatic copy to a folder I choose.

### How the next target is chosen

```mermaid
flowchart LR
    A[Last session] --> B{Reps in every set?}
    B -->|Top of the range| C[Add weight,<br>back to the lowest reps]
    B -->|Inside the range| D[Same weight,<br>one more rep]
    B -->|Below the range| E{Stalled twice?}
    E -->|No| F[Repeat the weight]
    E -->|Yes| G[Go lighter<br>and rebuild]
```

## Two Iterations (Workouts vs Lift Coach)

<table>
<tr>
<td align="center" width="50%"><img src="docs/images/workouts-icon.png" alt="" width="72"><br><b>Workouts</b> (this repo)<br>Predecessor</td>
<td align="center" width="50%"><a href="https://github.com/yugbathla30/lift-coach"><img src="docs/images/lift-coach-icon.png" alt="" width="72"></a><br><b><a href="https://github.com/yugbathla30/lift-coach">Lift Coach</a></b><br>Successor</td>
</tr>
</table>

Workouts is the first iteration, about 3,300 lines of Swift with 23 tests. It answers one question: what did I do last time, and what should I do now?

[Lift Coach](https://github.com/yugbathla30/lift-coach) is the successor and the one I use now. It grew out of this code and adds coaching between sets, a Progress tab, weekly volume targets, recovery check-ins, deloads, supersets and an exercise library.

Both can be on the same phone, each with its own data. To move over, use **Workouts → Backup → Export backup file…** here, then **Restore from backup…** in Lift Coach.

## Why It's Not on the App Store

I'm broke. Shipping on the App Store needs a paid Apple Developer membership at 99 USD a year, and I'm not paying that to put a personal app on my own phone. A free Apple ID does the job, with the limits listed below.

## How to Put It on an iPhone (Free Apple ID)

You need a Mac with Xcode 16 or later and an iPhone on iOS 17 or later.

### 1. Xcode (Direct from MacBook)

1. Open `WorkoutTracker.xcodeproj`. The project, target and scheme are all called WorkoutTracker; the app on the phone is called **Workouts**.
2. In **Xcode → Settings → Accounts**, add your Apple ID. A free one shows up as a **Personal Team**.
3. Connect the iPhone by cable, unlock it and tap **Trust**.
4. Select the **WorkoutTracker** target, open **Signing & Capabilities** and turn on **Automatically manage signing**. Choose your Personal Team; the repo leaves this empty on purpose.
5. Change the **Bundle Identifier** to something only you would use, such as `com.yourname.workouts`. Keep it the same from then on, because it decides which data the app opens.
6. On the iPhone, turn on **Settings > Privacy & Security > Developer Mode** and restart when asked. If the option is missing, press Run once from Xcode with the phone connected and look again.
7. Choose the iPhone as the run destination and press **Cmd + R**.
8. If iOS says the developer is untrusted, go to **Settings > General > VPN & Device Management**, tap your Apple ID and trust it.

To renew the app, connect the phone and press **Cmd + R** again. The logs stay.

### 2. SideStore (On-Device / Wireless Refresh)

SideStore re-signs apps on the phone itself, so the weekly renewal doesn't need the Mac.

**Build the `.ipa`.** Run this from the root of the repo. The file is unsigned, because SideStore signs it with your Apple ID when it installs it.

```bash
xcodebuild -project WorkoutTracker.xcodeproj -scheme WorkoutTracker \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath build/derived CODE_SIGNING_ALLOWED=NO build

mkdir -p build/ipa/Payload
cp -R build/derived/Build/Products/Release-iphoneos/WorkoutTracker.app build/ipa/Payload/
(cd build/ipa && zip -qry ../Workouts.ipa Payload)
```

**Set up SideStore (once, with a computer).** The tools change often, so follow the [official guide](https://docs.sidestore.io/docs/installation/prerequisites). In short:

1. Install the VPN app the guide names on the iPhone. It only connects the phone to itself.
2. Install iloader on the Mac, connect the iPhone and use it to install SideStore.
3. Trust the developer profile and turn on Developer Mode, as in the Xcode steps above.
4. Open SideStore, sign in with the same Apple ID and refresh SideStore itself once.

**Install the app.** Copy `build/Workouts.ipa` to the phone with AirDrop or iCloud Drive. With the VPN on, open **My Apps** in SideStore, tap **+** and pick the file.

**Refresh before the 7 days are up.** With Wi-Fi and the VPN on, open SideStore and refresh all apps. SideStore also tries in the background, but don't rely on that. Refresh SideStore along with everything else, because it expires too.

## Free Apple ID, Xcode & SideStore Limits / Common Fuckups

| What goes wrong | Why | What to do |
|---|---|---|
| **7-day expiration** | Free provisioning profiles last 7 days. After that the app refuses to launch until it is signed again. | Press **Cmd + R** or refresh in SideStore every week. The app warns when it is close to expiring. |
| **3 active app limit** | A free Apple ID allows 3 sideloaded apps per phone, and **SideStore itself takes 1 of the 3**. | Plan on 2 apps next to SideStore. Remove one before adding another. |
| **10 App IDs per 7 days** | Each new bundle identifier uses one, and every widget, extension or watch target needs its own. | Don't keep renaming the bundle identifier. Used ones free up after 7 days. |
| **Bundle ID collisions** | An identifier can belong to only one team, so a generic or already used one fails to sign. | Use your own prefix. The `com.yug.*` identifiers in this repo are mine. |
| **Untrusted or expired certificate** | Trust lasts until the last app from that developer is deleted. iOS can also ask to verify again after a reboot or once signing has lapsed. | Go online, then trust or verify in **Settings > General > VPN & Device Management**. |
| **SideStore and Xcode fighting over the certificate** | A free account gets 1 active signing certificate. When SideStore creates a new one, the old one is revoked and Xcode installs can stop opening. | Pick one method per Apple ID and stick with it. |
| **Lapsed refresh** | Once SideStore has expired it can't refresh anything, itself included. | You're back to plugging into a computer: reinstall it over the top, then refresh. |
| **Data loss on bad reinstalls** | Deleting the app deletes its local database, and every workout with it. | Never delete an expired app. Install over it with the same bundle identifier. |
| **Empty app after switching methods** | SideStore adds your Team ID to the bundle identifier, so iOS sees a different app with its own data. | Export a backup first, then restore it in the new install. |

The best insurance is **Workouts → Backup**: choose a folder in iCloud Drive and the app saves a copy after every workout.

## License & Rights

**All Rights Reserved — Copyright (c) 2026 Yug Bathla.**

This project exists for my personal growth. No one may copy, modify or redistribute it, in whole or in part, without my permission. See [LICENSE](LICENSE).

The icons inside the illustrations come from [Lucide](https://lucide.dev) (ISC licence).
