# Jax Configurator

Assign actions to buttons, gestures and events on your iPhone. It's the idea behind Activator, rebuilt from scratch for rootless jailbreaks.

Pick an event, choose where it counts (anywhere, the Home Screen, in apps or the Lock Screen), and give it one or more actions to run.

## Install

1. In Sileo or Zebra, add the repo **https://alienjax.github.io/repo/**
2. Install **Jax Configurator**, then respring.
3. Open **Settings › Jax Configurator**.

Requirements:
- An iPhone with a rootless jailbreak (Dopamine) on iOS 15 or 16
- PreferenceLoader, which Sileo installs for you if it's missing

It's been tested on an iPhone SE (3rd generation) running iOS 16.3.1.

## Events

| Group | Events |
| --- | --- |
| Home Button | single press, double press, triple press¹, hold |
| Side Button | hold |
| Volume Buttons | up or down: press, double press, hold; up and down together |
| Status Bar | tap, double tap, hold, swipe left, swipe right |
| Home Screen | double tap empty space, pinch in, pinch out |
| Finger Swipes | two, three or four fingers, left or right |
| Motion | shake |
| Lock & Screen | device locked, device unlocked, screen on, screen off |
| Power & Audio | charger connected or disconnected, headphones connected or disconnected, Ring/Silent switch |
| App Opened | any app you pick, each time it comes to the screen |

¹ iOS only listens for a triple press of the Home button while an Accessibility Shortcut is set.

When an event has actions where you are, they replace what iOS would normally do: the App Switcher, Siri, the power-off slider, changing the volume or scrolling to the top. With nothing assigned, everything works as usual.

## Actions

- **System:** Go Home, Lock Device, App Switcher, Control Center, Notification Center, Siri, Take Screenshot, Set Clipboard… (replaces the clipboard with your text, or clears it if you leave the text empty), Respring, Do Nothing
- **Toggles:** Flashlight, Wi-Fi, Bluetooth, Airplane Mode, Rotation Lock, Do Not Disturb, Low Power Mode, Dark Mode
- **Media:** Play/Pause, Next Track, Previous Track, Volume Up, Volume Down
- **Screen:** Brightness Up, Brightness Down
- **Scrolling:** Scroll to Top and Scroll to Bottom, in the app you're using
- **Apps:** Open App…, Previous App, Close Current App, Quit All Apps (keeps the app playing audio)
- **Custom:** Open URL…, Run Shortcut…, Run Command… (`/bin/sh` as mobile), Post Darwin Notification…
- Actions that other tweaks add (see [For tweak developers](#for-tweak-developers))

On the Lock Screen, Open App, Open URL and Run Shortcut ask for Touch ID or your passcode first.

## Settings

Everything is in **Settings › Jax Configurator**.

- **Assign Actions:** Anywhere, At Home Screen, In Apps and At Lock Screen. Each one lists the events that make sense there, with what's assigned to them. Tap an event to choose its actions. They run in the order shown, and you can swipe left on one to remove it.
- **Anywhere** is the fallback: it covers any place that has nothing of its own for that event.
- **Run Now** runs an event's actions straight away, so you can try them without doing the gesture.
- **App Opened** is at the bottom of Anywhere. Tap **Add App…**, pick the app, then its actions. They run each time the app comes to the screen: from its icon, the App Switcher, a notification or a link. They don't run while the phone is locked, or when you unlock back into the app you were using.
- **All Assignments** shows everything that's assigned on one page.
- **Turned Off in Apps:** Jax Configurator leaves everything alone while one of these apps is open.
- **Swipes Take Over** (on by default): a finger swipe with actions only runs them, so pages, lists and photos under your fingers stay put. Turn it off to let them move with the swipe as well.
- **Volume Hold Time** is how long a volume button has to be held for Hold.
- **Diagnostics** shows a note at the top of the screen for every event Jax Configurator sees and what it ran.
- **Compatibility Check** lists which events and actions work on your iOS version.

## Free and full version

The free version runs one assignment: one event, in one place, with one action. A registration code unlocks everything.

To unlock it, go to **Settings › Jax Configurator › Unlock Full Version** and enter your email address and code. You can also buy a code from there. Each code only works with the email address it was made for.

## Good to know

- **Volume buttons:** while a volume event has actions, a short press changes the volume when you let go rather than when you press. Jax Configurator has to wait to tell a press from a double press or a hold. Apps that use the volume buttons themselves, like Camera's shutter, still get them. If one doesn't, add it to Turned Off in Apps.
- **Home button:** its events need an iPhone that has one.
- **Three-finger swipes:** iOS also uses them to undo and redo while you're editing text.
- **After installing or updating:** close and reopen any app that was already open, before using Scroll to Top, Scroll to Bottom, status bar taps or finger swipes in it.
- **Not included yet:** screen-edge swipes, Spotlight, icon gestures, reboot and Safe Mode actions, and Activator's `libactivator` API. Tweaks that plug into Activator won't show up in Jax Configurator.

## configuratorctl

A command-line tool for NewTerm or SSH, as mobile or root:

```
configuratorctl events                              list the events
configuratorctl actions                             list the actions
configuratorctl list                                show what's assigned
configuratorctl send home.double app                do what an event would (in a place)
configuratorctl run flashlight                      run an action now
configuratorctl run app:com.apple.camera
configuratorctl assign volup.hold lockscreen nexttrack
configuratorctl assign app.opened:com.apple.mobilesafari anywhere dnd
configuratorctl clear volup.hold                    remove an event's actions everywhere
configuratorctl check                               which events and actions work on this iOS version
configuratorctl register <email> <code>             unlock the full version
configuratorctl unregister                          back to the free version
```

## For tweak developers

Your tweak can add its own events and actions to Jax Configurator with a plist in `/var/jb/Library/JaxConfigurator/Extensions/`. Make the plist readable by everyone (`chmod 644`). There's nothing to link against, because everything goes through Darwin notifications.

- **Actions:** when one runs, Jax Configurator posts its notification. Your tweak listens for it with `notify_register_dispatch`.
- **Events:** your tweak posts the notification (`notify_post`) when the thing happens, and Jax Configurator runs whatever is assigned to it.
- `modes` is optional. It limits where an event can be assigned, using `anywhere`, `homescreen`, `app` and `lockscreen`.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>group</key>
	<string>My Tweak</string>
	<key>actions</key>
	<array>
		<dict>
			<key>id</key>
			<string>com.example.mytweak.toggle</string>
			<key>title</key>
			<string>Toggle My Tweak</string>
			<key>notification</key>
			<string>com.example.mytweak/toggle</string>
		</dict>
	</array>
	<key>events</key>
	<array>
		<dict>
			<key>id</key>
			<string>com.example.mytweak.three-finger-tap</string>
			<key>title</key>
			<string>Three-Finger Tap</string>
			<key>notification</key>
			<string>com.example.mytweak/three-finger-tap</string>
			<key>modes</key>
			<array>
				<string>anywhere</string>
				<string>app</string>
			</array>
		</dict>
	</array>
</dict>
</plist>
```

## What's new

- **0.4.2:** leave Set Clipboard's text empty to clear the clipboard.
- **0.4.1:** new Set Clipboard action in System.
- **0.4.0:** two-, three- and four-finger swipes, left and right, plus the Swipes Take Over option.
- **0.3.0:** new App Opened event, which runs actions each time an app you pick comes to the screen.

## Feedback

Found a bug or want a feature? Open an [issue](https://github.com/alienjax/Jax-Configurator/issues).

## Credits

Inspired by Activator by Ryan Petrich. None of its code is used.
