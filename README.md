# Jax Configurator

Assign actions to buttons, gestures and events — the idea behind Ryan Petrich's Activator, rebuilt from scratch for rootless jailbreaks (Dopamine, iOS 15–16). Pick an event, pick where it counts (anywhere, the Home Screen, in apps or the Lock Screen), and pick one or more actions to run.

Version 0.2.2. Built and linked against the iOS 16.5 SDK; not yet tried on a device.

## Events

| Group | Events |
| --- | --- |
| Home Button | single press, double press, triple press¹, hold |
| Side Button | hold |
| Volume Buttons | up/down: press, double press, hold; up and down together |
| Status Bar | tap, double tap, hold, swipe left, swipe right (Home Screen, apps and Lock Screen). With Double Tap assigned, a single tap's scroll to the top waits a moment for a possible second tap |
| Home Screen | double tap empty space, pinch in, pinch out |
| Motion | shake |
| Lock & Screen | device locked, device unlocked, screen on, screen off |
| Power & Audio | charger connected/disconnected, headphones connected/disconnected, Ring/Silent switch to silent/ring |

¹ iOS only listens for a triple press of the Home button while an Accessibility Shortcut is set.

When an event has actions assigned where you are, they replace what iOS would normally do (App Switcher, Siri, the power-off slider, changing the volume, scrolling to the top). With nothing assigned, everything behaves as usual.

## Actions

- **System:** Go Home, Lock Device, App Switcher, Control Center, Notification Center, Siri, Take Screenshot, Respring, Do Nothing
- **Toggles:** Flashlight, Wi-Fi, Bluetooth, Airplane Mode, Rotation Lock, Do Not Disturb, Low Power Mode, Dark Mode
- **Media:** Play/Pause, Next Track, Previous Track, Volume Up, Volume Down
- **Screen:** Brightness Up, Brightness Down
- **Scrolling:** Scroll to Top (like tapping the status bar), Scroll to Bottom, in the app in front
- **Apps:** Open App…, Previous App, Close Current App, Quit All Apps (keeps the app playing audio)
- **Custom:** Open URL…, Run Shortcut…, Run Command… (`/bin/sh` as mobile), Post Darwin Notification…
- Actions other tweaks add (see Extensions)

At the Lock Screen, Open App, Open URL and Run Shortcut ask for Touch ID or the passcode first.

## Building

Double-click **Build Jax Configurator.command** (or run `bash build-on-mac.sh`). It uses Xcode and `~/theos`, checks that the tweak and the Settings bundle have both arm64 and arm64e slices and that every file in the package is readable, and puts the `.deb` in `packages/`. The output is also saved to `build.log`.

On GitHub, `.github/workflows/build.yml` builds the same package on a GitHub-hosted Mac and attaches it to a draft release.

The build needs `Shared/JCLicenseSecret.h`, which is kept out of git (see Registration).

Install the `.deb` with Sileo or Filza, then respring. It depends on PreferenceLoader, which Sileo installs if it's missing.

## Using it

**Settings › Jax Configurator**

- **Assign Actions:** Anywhere, At Home Screen, In Apps, At Lock Screen. Each lists the events that make sense there, with what's assigned. Tap one to choose its actions; they run in the order shown, and swiping left removes one. **Run Now** runs them straight away, from SpringBoard, without doing the gesture.
- Anywhere is the fallback: it applies wherever the more specific place has nothing for that event.
- **All Assignments:** everything that's assigned, place by place, on one page. Tap one to change it, or swipe left to remove it.
- **Turned Off in Apps:** Jax Configurator ignores everything while one of these apps is open.
- **Volume Hold Time:** how long a volume button has to be held for Hold (0.3–1.2 s).
- **Diagnostics:** shows a note at the top of the screen for every event Jax Configurator sees and what it ran. Useful for checking what works on your iOS version.
- **Compatibility Check:** asks SpringBoard which events and actions it can do on this iOS version.

Volume buttons: while a volume event is assigned, a short press changes the volume when you let go rather than when you press (Jax Configurator has to wait to tell a press from a double press or a hold). Holding still changes the volume the usual way unless Hold is assigned. Apps that use the volume buttons themselves, like Camera's shutter, get them as usual if SpringBoard says they asked for them; if one doesn't, add it to Turned Off in Apps.

## Registration

The free version runs one action: one event, in one place, running one action. A registration code unlocks the full version, with as many as you like. Codes are the same kind as Jax Cadence's: `JAX-` and 16 letters and digits, made from the customer's email address, and they only work with that address.

- **Registering:** Settings › Jax Configurator › Unlock Full Version (**Registration** once registered). Enter the email address and the code, then **Save and Activate**. Saving with both left blank goes back to the free version. Over SSH: `configuratorctl register <email> <code>`.
- **Making codes:** the JAX License Generator. Pick **Jax Configurator** as the product, type the customer's email address and copy the code.
- **Without a code**, Settings doesn't add a second action. It offers to use the new one instead of the one that's assigned, to enter a code, or to buy one on OpenTipJar. If more than one is assigned anyway (say, after the registration is removed), only the first runs: Anywhere first, then At Home Screen, In Apps and At Lock Screen, each in the order its events are listed.

Codes are made with a 32-byte secret that only this tweak and the generator have (`Shared/JCLicenseSecret.h` here, `JaxConfiguratorLicense.swift` in the generator). Anyone who has it can make codes, so it's kept out of git. It isn't Jax Cadence's secret: a code for one never unlocks the other, and nothing in this tweak can be used to make Cadence codes.

- Building on another Mac: copy `Shared/JCLicenseSecret.h` over. The build stops if it's missing.
- Building on GitHub: add a repository secret named `JC_LICENSE_SECRET` (Settings › Secrets and variables › Actions) with the 64 hex characters at the top of `Shared/JCLicenseSecret.h`. The workflow writes the file from it.
- A new secret makes every code made so far stop working.

## configuratorctl

A command-line tool for NewTerm or SSH (as mobile or root):

```
configuratorctl events                              list the events
configuratorctl actions                             list the actions
configuratorctl list                                show what's assigned
configuratorctl send home.double app                do what an event would (in a mode)
configuratorctl run flashlight                      run an action now
configuratorctl run app:com.apple.camera
configuratorctl assign volup.hold lockscreen nexttrack
configuratorctl clear volup.hold                    remove an event's actions everywhere
configuratorctl check                               which events and actions work on this iOS version
configuratorctl register ann@mail.com JAX-…         unlock the full version
configuratorctl unregister                          back to the free version
```

## Extensions

Another tweak can add events and actions with a plist in `/var/jb/Library/JaxConfigurator/Extensions/` — nothing to link against. See `Examples/MyTweak.plist`.

- An **action** names a Darwin notification. When it runs, Jax Configurator posts that notification; the tweak listens with `notify_register_dispatch`.
- An **event** names a Darwin notification too. The tweak posts it (`notify_post`) when the thing happens, and Jax Configurator runs what's assigned to it.

## How it works

Nearly everything runs inside SpringBoard (`Tweak/`). SpringBoard already tells Home and side button presses apart (`SBHomeHardwareButtonActions`, `SBLockHardwareButtonActions`); volume presses are held back where SpringBoard's own volume handling starts (`SBVolumeHardwareButtonActions`) and handed to iOS when they turn out to be ordinary presses. Since iOS 13 SpringBoard draws the status bar over apps as well, so gesture recognizers on SpringBoard's status bars cover every app; SpringBoard's own scroll-to-top waits for them. Settings and configuratorctl talk to SpringBoard through the settings file (cfprefsd) and Darwin notifications (`Shared/`).

Scrolling happens inside the app in front, which SpringBoard can't reach: `Apps/` is a small second dylib loaded into apps that listens for a Darwin notification with its app's bundle id in the name, and scrolls the biggest scroll view on screen (in a sheet, if one is open). Scroll to Bottom looks again after scrolling, since lists measure their rows as they come on screen and some pages load more at the end. Apps that were already open when it was installed need to be closed and opened again first.

Private methods change between iOS versions. Each one is looked up before it's used, with fallbacks where iOS has more than one way to do something, so a method that isn't there makes that event or action unavailable (Compatibility Check lists them) rather than crashing SpringBoard.

Not included (yet): screen-edge swipes, Spotlight, icon gestures, reboot and Safe Mode actions, and Activator's `libactivator` API for other tweaks.

## Credits

Inspired by Activator by Ryan Petrich. None of its code is used.
