# How Barvane works

## Hiding

System Settings › Menu Bar › Allow in the Menu Bar has a switch for every app that has shown a menu bar item. Switching an app off removes its items and nothing else. Barvane hides an app by switching it off there, and shows it again by switching it back on.

CapyBar, on which Barvane is based, first used a private MenuBarAgent "assessment mode" assertion. macOS 27.4 beta 1 refuses it to apps without a private Apple entitlement ([CapyBar #21](https://github.com/stepn1k/CapyBar/issues/21)), so Barvane uses only the switches. They hide only the apps you pick: Focus, Live Activities, Now Playing and the camera and microphone indicator stay, and the clock opens Notification Center as usual.

### The list

The switches live in Control Center's group container:

```
~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist
key: trackedApplications (data: a binary property list)
```

The data is an array that alternates keys and entries. A key names the app System Settings shows (`{bundle: {_0: "<bundle ID>"}}`); its entry holds `isAllowed` and the item locations MenuBarAgent matches items by (`menuItemLocations`), with other fields.

- Barvane writes through CFPreferences with the file's absolute path as the domain, which is what `defaults write <path>` does. That goes through cfprefsd, and MenuBarAgent applies the change within about a second. `UserDefaults(suiteName: "group.com.apple.controlcenter")` would not work: it needs Apple's app-group entitlement and reads another file.
- CFPreferences keeps what it read, and MenuBarAgent adds entries while Barvane runs, so Barvane synchronizes before every read. A list written back from a stale copy would drop those entries.
- MenuBarAgent creates every entry; an entry written from scratch is ignored and replaced. So Barvane only flips `isAllowed` on entries that exist and writes everything else back as it read it, in the same format (`TrackedApplications`).
- An entry is keyed by the app System Settings shows, which is not always the process that draws the item: a helper in `Contents/Library/LoginItems` is listed only among its outer app's item locations. Barvane finds an app's entry by its key or, with none of its own, by a bundle ID among the item locations (a helper listed under an entry Barvane already switches for another hidden app takes no other entry). One entry can switch several processes' items, so they hide and show together: hiding one app in Barvane hides the apps that share its switch too, and every app a switch Barvane turned off covers joins the shelf, also one that turns out to share it later.
- Showing an app or opening its menu targets its own switch. A helper with a single owner uses that owner's switch. If several owners list the helper, clicking it can bring back switches Barvane turned off, but leaves switches you turned off alone.
- The bar follows the order of the apps in settings. Apps in the third row (`neverShownBundleIDs`) are switched off like those in the second, but the bar and its search leave them out. A helper and its single owner use the same position.
- Barvane skips Apple's own entries, its own entry and keys it can't record (empty or longer than 255 bytes). It also skips a key listed twice with different values, unless it already has a record for that key. In that case restoring switches both on. An app listed only under skipped entries gets a note in the panel.
- If the list doesn't decode (not data, not an array of pairs), hiding turns off and the list is never written. If one entry looks different (not a dictionary, no real `isAllowed`), hiding turns off too, and Barvane still switches back on the entries it switched off, writing the odd entry back as read. What it can't switch back on, the panel points to System Settings › Menu Bar for. A missing file or key means MenuBarAgent hasn't made the list yet; opening Menu Bar settings once makes it.

### macOS's own icons

The list doesn't hold the icons macOS draws itself. Each has its own setting, which the checkboxes in System Settings › Menu Bar change too (`SystemItems`): a number in `com.apple.controlcenter`, current host (8 hides, 2 shows or shows when active, 18 always shows, no value means the default), or a Boolean of the app that draws it (Spotlight, Text Input). They need no file access. The keys come from [Chest](https://github.com/boringbar/chest); `Battery` was measured on macOS 27.0.1.

Before changing one, Barvane saves the value it replaces and the value it writes (`systemSwitchRecords`), so quitting puts back exactly what was there, also after a crash. If the setting then holds another value that shows the icon, someone else switched it on, and Barvane shows it again. The settings window lists the icons that are in the menu bar, switched on or hidden by Barvane.

These icons have no readable menu while hidden. Opening one switches it on, waits until it is drawn, presses it, and switches it off once what it opened has closed.

### Showing hidden icons by themselves

`ShowConditions` works out which hidden icons belong in the menu bar now: the bar's icons with an external display connected, and icons with a rule that holds (battery power, or an open app). They stay in their row; only their switch goes on. Barvane reacts to display, power source and app launch notifications, listens only for what a setting or rule needs, and polls nothing. Both are off by default.

### What Barvane keeps

Before every write Barvane records, in its own preferences (`switchedOffEntries`), each entry it is about to switch off or on (write-ahead), and after reading the list back it finalizes the record. It records only entries it found on and switched off itself, so an app you switched off in System Settings is never switched on by Barvane, unless you show that app in Barvane. Opening such an app's menu from the panel may switch it on for a moment; it goes back off when the menu closes (or at Quit) and is never recorded. That loan is kept only in memory: a crash while the menu is open leaves the switch on, and if the app is also hidden in Barvane, the next launch switches it off as Barvane's own, so a later Quit switches it on.

Barvane flushes the record and checks that every planned change to it was saved. It reads the system list again just before writing. If the plan changes, Barvane rolls back the pending record and tries once more with the fresh list. A second conflict leaves the list alone until the next check. Unrelated edits are kept. Another writer can still change the list in the short gap between that last read and the write.

At every launch, and after each event in [Reliability](RELIABILITY.md), Barvane compares the list with the record and what you want:

- An entry it switched off and you still hide stays off; one you no longer hide is switched on.
- When an entry Barvane switched off comes back on, Barvane accepts your choice on the first successful check at launch or after a gap in list access. During normal operation it uses a clue. If System Settings is in front or left the front within the last 5 seconds, Barvane shows the app again. Otherwise it assumes MenuBarAgent re-created the entry with its default value and hides the app again.
- A record whose entry is gone stays, marked `gone`, since MenuBarAgent lists removed entries again. If it lists the entry again on (a new entry is allowed by default), that isn't your choice: an app you still hide is switched off again.
- After switching an entry back on, Barvane marks it `released` until it sees the app or its helper in the bar. If the switch goes off while System Settings is active or within the same 5-second window, Barvane respects that change. Otherwise it treats an early "off" as a stale write from MenuBarAgent and restores the switch.

When you show an app, it stays listed in settings until you close the window. If the write fails, the app stays in the shelf so you can try again.

Quit (also logout, restart, `kill` and the like), **Show All Icons**, an Option-held launch and Uninstall switch back on everything Barvane switched off. A crash or force quit can't be caught: the icons stay hidden until Barvane starts again and puts the list right from its record. Without Barvane, the same switches in System Settings › Menu Bar bring them back.

### Apps macOS hasn't listed yet

An app has an entry once MenuBarAgent lists it, usually as soon as its item first appears. Until then Barvane has nothing to switch and the icon stays visible. Barvane checks again when the list file changes and shortly after a hidden app starts ([timings](RELIABILITY.md)). An app still unlisted after that gets a note in the panel and a **Restart Menu Bar** offer: MenuBarAgent lists apps again when it starts. Barvane never restarts it on its own, since the whole menu bar blinks.

### When the menu bar stops following the list

MenuBarAgent can stop applying changes until it is restarted: the file has the new value and every item stays. A switched-off item has no place left in MenuBarAgent's own windows (a folded one still has), so 1.5 s after switching apps off Barvane asks MenuBarAgent through Accessibility which processes still have one. If a switched-off app does, the panel offers **Restart Menu Bar**. Only a click on it restarts MenuBarAgent; launchd starts it again at once. MenuBarAgent can also just be slow, so Barvane looks a second time before it warns, and a warning ends by itself at the next scan that finds every such icon gone.

A stalled MenuBarAgent can also leave an icon hidden when its switch says "on", then write the old value back on its next save. Barvane checks for the icon 1.5 seconds after restoring the switch. A place in the bar counts even if the icon is folded behind the overflow arrow. If the app publishes an item with no place in the bar, the panel offers **Restart Menu Bar**. If the app is closed, Barvane checks again when it or its helper starts. Opening the panel also checks for returning icons. Hiding another app never confirms a return.

When you quit, Barvane waits for this check if it can check any running apps. If icons are missing, it offers to restart the menu bar. Uninstall stops if icons are missing or a temporary switch change is still outstanding. After logout or `kill` the next launch checks the remaining records.

## Permission

Barvane needs two things: Accessibility, and access to the one list file.

**Accessibility.** Barvane hides icons only with full Accessibility access, and switches back on what it switched off the moment access goes. On macOS 27.0–27.2 it checks `AXIsProcessTrusted()`. macOS 27.3 split the grant into "System & App Protection Override" (every app) and a grant for chosen apps, and `AXIsProcessTrusted()` is true for either. Barvane reads and presses every app's icons, so on 27.3 it also checks the all-applications target with `AXIsProcessTrustedWithOptions`; a grant for some apps only hides nothing. 27.3 also no longer shows the system's request to an app like Barvane, so the panel walks you through adding it to the list by hand.

Barvane hears about changes from the `com.apple.accessibility.api` notification. macOS may post nothing when the list in System Settings changes, so while those steps are on screen Barvane also checks once a second, and stops when access arrives, the panel closes or you switch to another app.

**The list file.** The container is protected (app data protection). Without access, reading it through CFPreferences gives an empty domain, which Barvane takes as "needs access" when the file exists. As soon as this is the only step left, Barvane opens an Open panel by itself, on the file's folder, with that file selected and no other enabled; the user's click on **Allow** lets Barvane read and write that one file, and nothing else in the container. Barvane keeps a security-scoped bookmark of it and renews access from it at launch. Full Disk Access also opens the file, but Barvane never asks for it. If access goes while apps are switched off, Barvane asks for the file again; until then those apps stay off (System Settings › Menu Bar switches them on).

## Opening a hidden item

A switched-off app still holds its item in its own `AXExtrasMenuBar`, with its menu under it. A left click on a hidden item first tries to open that menu without the icon coming back. Barvane reads it at that moment, for that app only (titles, enabled, checkmark, separators, submenus; at most 4 levels and 300 entries, within 1 s). Reading it makes the app update it, as before opening. Barvane shows its own copy at the clicked icon, over the panel. Choosing an entry presses the app's original menu item (`AXPress`), so the app does exactly what its own menu would, and its icon stays hidden. An app whose icon is not hidden gets its real menu at its own icon.

If the app refuses the press, Barvane opens the item as below; a press that times out counts as done (the app may be showing a dialog), so an entry never runs twice. Each click logs the way it took and why (`menu of` in the `controller` category).

An item with nothing readable (a popover or window instead of a menu, or a menu attached only on click) is pressed where it was last drawn, which opens most menus and popovers without the icon coming back. Barvane then waits up to about a second for something to show: a window of the app hanging from the menu bar, a new window of the app elsewhere that covers the menu bar or sits at the menu level (a launcher such as Claude's Quick Entry, which covers the whole screen), or the app coming to the front (`MenuBarGeometry`). Windows that were already on screen, floating panels and windows that show nothing don't count.

If nothing showed, Barvane switches the app on for a moment and waits for MenuBarAgent to draw the icon. Before pressing again it checks the original window list and whether the app came to the front. That catches a popover or launcher that opened late. If needed, Barvane presses the visible icon with `AXPress` or a real click and switches it off again once the menu closes. Each left click starts fresh. A right click goes straight to the visible icon and sends a real right click.

When the bar is full, macOS folds some icons behind an overflow arrow, and their apps publish no status item until the icon is drawn. Barvane finds them through MenuBarAgent's own windows instead: each app with a place in the bar shows up there as an element owned by its process, and Barvane records only that process ID. Such apps stay in the panel and can be hidden like any other. If a hidden app's icon is folded when it is switched on for a moment, Barvane presses the overflow arrow (`AXPress` on MenuBarAgent's element), so the folded icons are drawn and you see which one opens, presses the icon like any other and collapses the arrow again once the menu closes. An arrow you expanded yourself is left as it is. If the icon is still not drawn, Barvane presses the app's own element in its MenuBarAgent slot, which opens the menu where the icon is folded; a right click has no Accessibility form and skips this step. A press that was delivered is never repeated another way, so an icon that acts on a click acts once (`FoldedOpener`). Only if neither works does Barvane say the menu bar has no room. If the icon is drawn but a window lies over it, Barvane doesn't press it and says a window covers it.

The panel shows app icons, not captures of the menu bar glyphs, so Barvane never needs Screen Recording.

## Shortcut and search

The shortcut you record is registered with Carbon's `RegisterEventHotKey`, which delivers only that one combination: no Input Monitoring or Accessibility permission, and no other keystroke is ever seen. While the panel is open, Barvane reads only its own key presses.

Search matches the names in the panel, ignoring case and accents: prefix first, then word starts, then initials ("im" for iStat Menus), then anywhere. When the selected name starts with what you typed, the rest of it shows in grey after the caret, so you see what Return opens. Tab fills it in; with nothing left to fill, Tab moves on to the next part of the panel.

The search field is an ordinary macOS text field, so typing works in every language: input methods compose (Japanese, Chinese, Korean), dead keys put accents on letters, and ⌥ letters type. The panel handles the arrows, Return, Tab and Escape. Space presses the focused row or inserts a space at the caret in a nonempty search. During composition the input method gets these keys first.

## Profiles, files and links

A profile keeps the group of every icon Barvane knew when it was saved. Switching is one write to the list; icons that came later stay where they are. If the write fails, the old groups stay whole. An exported file holds the same groups plus profiles, conditions and options as JSON. It leaves out permissions, the record of switches and opening at login, and everything in it is checked on import.

A profile can be switched to by a change of display or power. It happens once, as the Mac changes, so another profile picked afterwards stays. Barvane looks 1.5 s after the last change, since displays come and go several times while a Mac is docked, and 6 s later for a display that is gone, which may only be slow to wake. While all icons are showing, or an icon is being opened, it waits. It remembers what it saw, so a change while it wasn't running counts at the next launch. If display and power change together, the display decides.

A profile can also belong to an app. It is in use while that app is open, and the groups from before are saved and come back when the app quits. What the user moves meanwhile stays where they moved it, since Barvane compares every icon with where the profile had put it (`AppProfileSession`). If they switch to another profile, that one stays, and the app's profile has had its turn until the app opens again. A change of display or power waits for the app to quit. An export keeps the user's own groups.

Any website can open a `barvane://` link (browsers ask first), so links can only open windows, show or hide the icons for now, and switch to a saved profile.

## Hovering

A tracking area on the Barvane icon reports when the pointer enters. After 250 ms the bar opens as it does for a click, ready for typing. Until a key is pressed, Barvane looks at the pointer every 150 ms, closes the bar once the pointer has been away for 600 ms, and gives the keyboard back to the app in use. With the option off, or the bar closed, nothing runs.

## Updates

Barvane asks GitHub when **Check for Updates…** is chosen, or once a day if that is turned on (`NSBackgroundActivityScheduler`; the result only changes the menu item). It reads the version from the address of the latest release page and the changes from that version's `CHANGELOG.md`. It sends no identifiers.

**Install and Relaunch** downloads `Barvane.zip` of that release and unpacks it next to the installed app. Before anything is replaced, the new copy must have the same bundle ID, the announced version, be newer, be intact, and meet the installed copy's designated requirement, which means the same signing certificate. That also keeps the permissions. Then it takes the old copy's place, Barvane quits (every icon comes back), and the new version starts. A copy signed ad hoc accepts no update; download it from GitHub instead.

## Running from /Applications

Barvane hides nothing unless it runs from `/Applications`; a copy opened anywhere else moves itself there and starts again. One copy owns the switches and their record: while another Barvane runs, this one hides nothing and says so, and Uninstall waits until the other copy quits. A copy that can't hide still switches back on what Barvane switched off (at launch, on an Option-held launch and at Quit), unless the copy in `/Applications` is running: that one keeps the record.

## The place of the Barvane icon

macOS takes `NSStatusItem Preferred Position <name>` (points from the right edge) only the first time it meets a status item's name; after that MenuBarAgent goes by its own record. Barvane saves the position 1 before it creates its icon, which puts it left of Control Center, the furthest right another app's icon can go. Three seconds after launch and whenever the bar closes, Barvane compares its position with those of other apps' visible icons. If one is further right, it creates its icon again under a new name, at most three times per launch.
