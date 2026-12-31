# Clasp user guide

Clasp puts a PIN lock screen over KOReader. When the Kindle wakes up, or after a while without use, you type your PIN on a keypad before you can get back to your book.

Clasp is a casual privacy lock. It keeps someone from opening your current book by picking up your Kindle. It is not real security; see [Limitations](#limitations).

## Installing and updating

1. Download `clasp.koplugin-v<version>.zip` from the project's Releases page and unzip it. You get a folder named `clasp.koplugin`.
2. Connect the Kindle to your computer with USB.
3. Copy the `clasp.koplugin` folder into `koreader/plugins/` on the Kindle.
4. Eject the Kindle and restart KOReader.
5. Clasp asks you to choose a PIN straight away. Type it, then type it again. Until you finish, it keeps asking.

To update, tap **Check for update** in the Clasp menu (this turns on Wi-Fi if needed). If a newer version exists, tap **Install**: Clasp downloads it, swaps it in and offers to restart KOReader. If the download or install fails, your current version stays as it was. Your PIN and settings are always kept, because they live in a separate file.

You can also update by hand: download the new zip and replace the old `clasp.koplugin` folder, as above.

Updates come from the project's GitHub page over HTTPS and are not signed. Only update if you trust that page.

Clasp needs a touchscreen. On a Kindle without one, it stays switched off.

## Finding the Clasp menu

Open the KOReader top menu, tap the Tools tab (the wrench), then **More tools**, then **Clasp**.

## Setting, changing and removing a PIN

- **Set PIN**: type a new PIN of 4 to 12 digits, then type it again to confirm. Clasp is on as soon as a PIN is saved. On a fresh install Clasp asks for this by itself.
- **Change PIN**: the same menu entry once a PIN exists. You type your current PIN first, then the new one twice.
- **Remove PIN**: type your current PIN. Clasp is then off and never locks until you set a PIN again.

If the two new PINs don't match, or the current PIN is wrong, nothing is changed.

## When Clasp locks

Clasp only locks while a PIN is set.

- **Sleep cover closed** or **power button pressed**: the lock screen is waiting when the Kindle wakes up. Turn this off with **Lock on suspend** (on by default).
- **Idle timeout**: tap **Lock when idle** and choose how many minutes without any touch or button press before Clasp locks. 0 turns it off (the default). Any tap or button press restarts the count.
- **Lock now**: locks straight away.

Clasp does not lock while you are in the middle of setting, changing or removing your PIN.

## The frontlight and sleep

With **Frontlight off on suspend** (on by default), Clasp turns the frontlight off when the Kindle goes to sleep (cover closed or power button pressed) and turns it back on when it wakes, at the same brightness as before. Without this the light stays on under the closed cover and slowly drains the battery.

It does nothing on a Kindle without a frontlight, and nothing while no PIN is set.

## The lock screen

The keypad sits in a white box in the middle of the screen. Behind it, Clasp shows the image from your last KOReader sleep screen (the book cover or image you picked under Settings > Screen > Sleep screen > Wallpaper). If the sleep screen is not set to an image, or the Kindle has not slept yet, the background is plain white. Choose **Keypad size** (Small, Medium or Large) in the Clasp menu to show more or less of the image.

At the top of the white box, a small battery icon shows the charge level from when the lock appeared. Under it, **Enter PIN**, and under that a star appears for each digit you type; at most 12 stars are shown, even if you type more.

| Button | What it does |
|---|---|
| 0 to 9 | Types a digit |
| Left arrow (bottom left) | Deletes the last digit |
| Check mark (bottom right) | Tries what you typed. Not shown in Auto confirm mode |

A wrong PIN shows **Wrong PIN** for a moment and clears what you typed. After 5 wrong PINs in a row, the keypad stops responding for 10 seconds.

Swipe up anywhere on the lock screen to brighten the frontlight and swipe down to dim it. A longer swipe changes it more. This does nothing on a Kindle without a frontlight, or during the 10-second wait.

While the lock screen is up, nothing else on the Kindle's screen reacts: no page turns, menus or other gestures. The power button still puts the Kindle to sleep.

## Lockgate

Lockgate is off by default. Turn it on in the Clasp menu.

With Lockgate on, you can type any digits you like, and Clasp unlocks as soon as your PIN appears somewhere in them, in order and without gaps.

Example: your PIN is `131366`. You type `19191919131366191919`. That contains `131366`, so it unlocks. Someone watching sees a long random-looking string and can't easily tell which part is the PIN.

Clasp remembers the last 32 digits you typed. Older digits drop off the front, so you can keep typing as long as you like.

**The trade-off:** Lockgate makes your PIN much easier to guess. A long string of digits tries many PINs at once, so someone typing at random gets lucky far sooner than with Lockgate off. Use a longer PIN if you turn it on.

## Manual and Auto confirm

Set this under **Confirm** in the Clasp menu.

- **Manual** (default): type, then press the check mark.
- **Auto**: there is no check mark. Clasp checks after every digit.

| | Lockgate off | Lockgate on |
|---|---|---|
| **Manual** | Check mark unlocks only if what you typed is exactly the PIN. Otherwise **Wrong PIN**. | Check mark unlocks if the PIN appears anywhere in what you typed. Otherwise **Wrong PIN**. |
| **Auto** | Once you have typed as many digits as the PIN has, it unlocks, or shows **Wrong PIN** and clears. | Unlocks the moment your last digits form the PIN. Never shows **Wrong PIN** and never clears; just keep typing. |

## Forgot your PIN

You reset Clasp by deleting its settings file over USB. This removes the PIN and puts all Clasp options back to their defaults.

1. Restart the Kindle so it starts on the normal Kindle home screen, not in KOReader.
2. Connect the Kindle to your computer with USB and open its drive.
3. Open the `koreader` folder, then `settings`.
4. Delete the file `clasp.lua`.
5. Eject the Kindle and start KOReader. Clasp asks you to choose a new PIN, just like a fresh install.

## Limitations

- **Clasp only locks KOReader, not the Kindle.** Anyone who leaves KOReader for the normal Kindle home screen, restarts the Kindle, or connects it to a computer gets past it.
- **Restarting KOReader opens it unlocked.** Clasp locks on wake, on idle or on demand, not when KOReader starts. This is on purpose: if something goes wrong, you can always get back in.
- **If Clasp itself fails**, it opens instead of locking you out.
- It is not a security boundary. Don't rely on it to protect anything sensitive.

## FAQ and troubleshooting

**The lock didn't appear after I closed the cover.**
Check that a PIN is set and **Lock on suspend** is on. Check that the Kindle itself is set to sleep when the cover closes; some covers or settings don't send that signal. Clasp also skips locking if you closed the cover while a PIN dialog was open.

**After unlocking, the sleep screen is still showing.**
If KOReader's sleep screen is set to stay until you tap, the lock appears on top of it. Tap once more after unlocking.

**The lock screen is white instead of my wallpaper.**
Clasp only reuses the sleep screen when it shows an image: under Settings > Screen > Sleep screen > Wallpaper, pick a book cover or an image, and set its border fill to black or white, not "No fill". The image appears after the Kindle has slept once. In landscape the background stays white.

**Keypad taps feel slow.**
E-ink screens are slow to redraw. Clasp only redraws the row of stars on each tap to keep it quick. Tap one digit, wait for its star, then go on. The full screen is cleaned up when the lock opens.

**In Auto mode with Lockgate on, I typed the wrong PIN and nothing happened.**
That's expected: this combination never shows **Wrong PIN**. Just type the PIN; it unlocks as soon as the last digits match.

**The keypad doesn't respond.**
After 5 wrong PINs, the keypad pauses for 10 seconds. The top line tells you to wait.

**Clasp isn't in the menu.**
Check that the folder is named exactly `clasp.koplugin` and sits directly inside `koreader/plugins/`, then restart KOReader. Also check that Clasp is ticked under Tools > More tools > Plugin management. On Kindles without a touchscreen, Clasp switches itself off.
