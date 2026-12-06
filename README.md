# Grass Scroll

A macOS menu bar utility for scrolling. It brings Windows-style auto-scrolling to macOS, and sets the scrolling direction separately for each trackpad, mouse and app.

Grass Scroll combines [Scrollapp](https://github.com/fromis-9/scrollapp) by fromis-9 (GPL-3.0) with the scrolling direction feature of [Scroll Reverser](https://github.com/pilotmoon/Scroll-Reverser) by Nicholas Moore (Apache 2.0), rewritten in Swift. See [NOTICE](NOTICE).

<img src="img/grassscroll-icon.png" width="100" alt="Grass Scroll Icon">

## Features

- **Auto-scrolling**: Activate with configurable mouse/key combinations, move cursor to control scrolling
- **8 Activation Methods**: Choose from middle-click, hold, modified clicks, side buttons, or double-click
- **Trackpad Support**: Option+Scroll activation for trackpad users
- **Adjustable Sensitivity**: Slider control from 0.1x to 3.0x speed with exponential slow-speed scaling
- **Constant Speed**: Start scrolling immediately at 1, 2, 4, 8, 16, 32, 64, or 128 pixels per second
- **Scroll Indicator**: A black dot marks where auto-scroll started, with one black arrow, out of eight, for the direction it is scrolling, diagonals included. The mouse pointer always stays visible.
- **Optional Horizontal Scrolling**: Move left or right for sideways scrolling
- **Optional Diagonal Scrolling**: Also scroll up-left, up-right, down-left and down-right. Off by default, so auto-scroll follows one axis at a time
- **Customizable Direction**: Option to invert the auto-scroll direction based on preference
- **Reverse Vertical and Horizontal Scrolling**: Two separate switches, and a separate vertical and horizontal direction for each source
- **Scrolling Direction per Device**: Natural, Classic or Unchanged for each trackpad and mouse, including Universal Control devices, and Reversed or Unchanged for apps that post scrolling
- **Ignored Apps**: Two separate lists of apps where auto-scroll doesn't start, and where scrolling isn't reversed
- **Scroll Wheel Step Size**: 1 to 30 lines per wheel step, for each mouse
- **Launch at Login**: Optional automatic startup
- **Menu Bar Integration**: Quick access via status menu in the menu bar

## Installation

1. Download `GrassScroll-v….dmg` from the [latest release](https://github.com/grass12d2/grass-scroll/releases/latest), or build the app from source (see [Building from Source](#building-from-source)). Drag Grass Scroll into **Applications**.
   The app isn't notarized by Apple, so the first time, Control-click it in Applications and choose **Open**, then **Open** again. On macOS Sequoia or later, open it once, then click **Open Anyway** in **System Settings → Privacy & Security**.
2. Grant **Accessibility** access when prompted. On macOS Ventura or later, go to **System Settings → Privacy & Security → Accessibility**. On Monterey, go to **System Preferences → Security & Privacy → Privacy → Accessibility**.
3. If macOS also prompts for **Input Monitoring**, enable Grass Scroll in that section. You can check both permissions from **Settings → Permissions…** in the Grass Scroll menu. Quit and reopen Grass Scroll after changing permissions.

## How to Use

### Activating Auto-scroll

**With Mouse (Configurable):**
Choose your preferred activation method from the menu bar:
- **Middle Click** (default)
- **Middle Click (Hold)**
- **Shift + Middle Click**
- **Cmd + Middle Click**
- **Option + Middle Click**
- **Mouse Button 4** (side button)
- **Mouse Button 5** (side button)
- **Double Middle Click**

Use your chosen method to toggle auto-scroll on and off. Pressing any key, such as Esc, also stops it. Clicking another mouse button also stops scrolling, except that a left click can keep it running when **Keep Scrolling on Left Click** is enabled. As on Windows, a click that starts or stops auto-scroll only does that: the app under the pointer doesn't receive it, so stopping with a left click doesn't also click a button or link.
With **Middle Click (Hold)**, press and hold the middle button to scroll, then release it to stop.
A middle click without a modifier (**Middle Click**, **Middle Click (Hold)** and **Double Middle Click**) on a link opens the link instead of starting auto-scroll, in Safari, Chromium browsers such as Chrome, Brave and Edge, and other apps that expose links through macOS Accessibility.

To keep auto-scroll out of an app altogether, add it to **Ignored Apps… → Auto-Scroll**. A middle click there then does what the app does with it.

**With Trackpad:**
- Hold Option key and perform a two-finger scroll to activate auto-scroll
- Turn off **Activation Method → Option + Scroll** to leave Option-scroll gestures to the current app
- When **Horizontal Scrolling** is enabled, an Option + two-finger sideways gesture also activates it
- Right-click or choose **Stop Auto-Scroll** in the menu bar to exit auto-scroll mode

### Scroll Mode

**Follow Pointer**

Choose **Scroll Mode → Follow Pointer** to steer with the mouse.

Auto-scroll stops when you leave the current window, enter the menu bar, switch apps, or switch desktops.

- Move cursor **up** to scroll **up**
- Move cursor **down** to scroll **down**
- Enable **Horizontal Scrolling** to scroll left or right, and **Diagonal Scrolling** to scroll on both axes at once
- Move further from the starting point for faster scrolling
- Near the starting point, use small movements to adjust speed and direction
- After moving farther away, move about 16 points back to reverse from your current position
- Near the edge of a display, full speed takes less pointer travel

**Constant speed**

Choose a preset like **Scroll Mode → 8 px/s** (8 pixels per second). Use your activation shortcut to start scrolling down immediately, even with the pointer still. To scroll up, enable **Settings → Invert Scrolling Direction**. Use the same shortcut or choose **Stop Auto-Scroll** to stop. With **Middle Click (Hold)**, release the button to stop.

### Customization

**Pointer Sensitivity**

- Use the sensitivity slider in the menu (0.1x to 3.0x). It appears in **Follow Pointer** mode.
- Speeds below 1.0x use exponential scaling for fine control
- Real-time adjustment with immediate feedback

**Activation Method:**
- Choose from 8 different mouse/key combinations
- Avoid conflicts with browser middle-click link opening
- Supports modifier keys (Shift, Cmd, Option) and side buttons

### Scrolling Direction

Turn on **Reverse Vertical Scrolling**, **Reverse Horizontal Scrolling** or both in the menu, then choose **Scroll Direction Settings…** (⌘,). Each trackpad, mouse and app appears in the table the first time it scrolls, with the most recently used at the top.

- **Vertical** and **Horizontal**: For devices, **Natural** or **Classic** whatever the macOS setting is, or **Unchanged**. For apps that post their own scrolling, **Reversed** or **Unchanged**. Each column applies only while its switch is on.
- **Step size**: For scroll wheels, the number of lines each step scrolls.
- **Details** (gear button): rename the source, and see its identifier, system direction and how far it has scrolled.
- **Test Scrolling…** opens a window with a large pattern to try the settings.
- Hold **Option** in the menu to show **Scroll Direction Debug Console…**, which logs every scroll event while it's open.

To leave an app's scrolling alone, add it to **Ignored Apps… → Reverse Scrolling**: scrolling over its windows is neither reversed nor given a step size.

New sources start, in both directions, as Natural for trackpads, Classic for other devices and Unchanged for apps. Grass Scroll's own auto-scrolling is never reversed: use **Settings → Invert Scrolling Direction** for that.

AppleScript can switch both directions at once: `tell application "Grass Scroll" to set reverse scrolling to true`.

### Menu Options

Access additional options from the menu bar icon:
- **Start Auto-Scroll** or **Stop Auto-Scroll** - Manual toggle with an active menu bar indicator
- **Reverse Vertical Scrolling** and **Reverse Horizontal Scrolling** - Turn the per-device scrolling direction settings on or off for each direction
- **Scroll Direction Settings…** - The sources table (hold Option for the debug console)
- **Ignored Apps…** - The apps auto-scroll and reverse scrolling each leave alone
- **Pointer Sensitivity** - Sensitivity slider in Follow Pointer mode
- **Scroll Mode** - Choose **Follow Pointer** or a constant speed in pixels per second
- **Activation Method** - Choose a mouse shortcut or toggle **Option + Scroll**
- **Settings**
  - **Horizontal Scrolling** - Enable sideways scrolling
  - **Diagonal Scrolling** - Scroll on both axes at once (off by default; needs Horizontal Scrolling)
  - **Invert Scrolling Direction** - Reverse scrolling on both axes
  - **Show Auto-Scroll Indicators** - Show the click-through indicator while scrolling
  - **Keep Scrolling on Left Click** - Left-click while auto-scroll continues
  - **Hide Menu Bar Icon** - Reopen Grass Scroll from Finder or Spotlight to bring the menu back until you dismiss it
  - **Launch at Login** - Automatic startup option
  - **Permissions…** - Check Accessibility and Input Monitoring and open the corresponding macOS settings
- **About Grass Scroll** - View the installed version, a quick guide to Scroll Mode, and a link to GitHub
- **View Latest Release…** - Open the latest GitHub release in your browser

## System Requirements

- macOS 12.0 (Monterey) or later
- Mouse with middle button, side buttons, or trackpad support
- Compatible with both Intel and Apple Silicon Macs

## Privacy & Security

- **Permissions**. Grass Scroll uses Accessibility to send scroll events, detect links and change the direction of scrolling. Input Monitoring lets it observe mouse and trackpad gestures in other apps when macOS requires it.
- **Data**. Grass Scroll processes mouse and trackpad input on your Mac. **View Latest Release…** opens GitHub Releases in your browser.

## License

[GNU General Public License v3.0](LICENSE). The scrolling direction code is adapted from Scroll Reverser under the [Apache License 2.0](LICENSE-APACHE-2.0); see [NOTICE](NOTICE).

## Building from Source

With Xcode installed, clone the repository and run the universal build script.

```bash
git clone https://github.com/grass12d2/grass-scroll.git
cd grass-scroll
bash scripts/build_universal.sh CODE_SIGNING_ALLOWED=NO
```

The build writes `build/universal/Grass Scroll.app` for Intel and Apple silicon. To work in Xcode, open `GrassScroll.xcodeproj` and select the **GrassScroll** scheme. See the [build scripts](scripts/README.md) for signing options and local test packaging.

## Feedback and Contributions

Feedback and contributions are welcome! Please feel free to submit issues or pull requests.
