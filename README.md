<p align="center"><img src="docs/banner.png" alt="RAM Relief: free memory and close what is eating it, from the keyboard"></p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-Windows%2011-444?style=flat-square" alt="Platform: Windows 11">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-444?style=flat-square" alt="License: MIT"></a>
  <a href="https://github.com/xScropy/ram-relief"><img src="https://img.shields.io/github/stars/xScropy/ram-relief?style=flat-square" alt="Stars"></a>
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#features">Features</a> ·
  <a href="#keys">Keys</a> ·
  <a href="#what-happens-when-it-closes-an-app">Is it safe?</a>
</p>

# RAM Relief

When Windows gets slow, you want two things: some memory back, and to know what took it. RAM Relief does both in a dark, `htop`-style window that opens with **Ctrl+Alt+R**.

It waits next to the clock using about 1 MB of RAM. It never cleans or closes anything by itself.

<p align="center">
  <img src="docs/screenshot.png" alt="RAM Relief with sample data">
</p>

## Features

- **Light clean** gives back memory that programs are not using. Nothing closes, and no admin rights are needed.
- **Full clean** also clears the Windows file cache.
- **Close several apps at once**, after you check the list.
- **Suggestions** for updaters and helpers running without a window.
- **A list of apps you dislike**, closed together with one key.
- **Nothing hidden.** It is plain text you can read before you run it, using the PowerShell that comes with Windows.

## Install

1. [Download the ZIP](https://github.com/xScropy/ram-relief/archive/refs/heads/main.zip) and extract it.
2. Double-click `Install.cmd`. No admin rights are needed.
3. Press **Ctrl+Alt+R**, or click the green bars next to the clock. If you do not see them, look under the **^** arrow.

**Only want to try it?** Double-click `RamRelief.cmd`. It runs without installing.

Windows may warn you the first time because the file came from the internet. The code is in `RamRelief.ps1`, `RamReliefTray.cs` and `Setup.ps1`.

## How to use it

### Free some RAM

- **Light clean (F2)** asks running programs to give back memory they are not using. Nothing is closed and no admin rights are needed. Start with this one.
- **Full clean (F3)** does the same, then clears the Windows file cache. It asks for admin rights and reopens the window to do it.

### Close the apps you don't need

1. Click an app to tick it, or select it and press Space.
2. Press **F9** and check the list it shows you.
3. Choose **Close them**.

### Let it suggest

Press **F4** to tick known updaters and helpers that are running without a window. Review them, then press **F9**.

### Keep a list of apps you dislike

1. Tick the apps and press **F6**. The list is saved.
2. From then on, press **F8** to close every one of them that is running.

To take an app off the list, tick it and press **F6** again.

## Keys

| Key | Action |
|---|---|
| F2 | Light clean |
| F3 | Full clean (admin) |
| F4 | Tick suggested apps |
| F5 | Refresh and sort by RAM |
| F6 | Add ticked apps to the disliked list, or remove them |
| F8 | Close disliked apps |
| F9 | Close ticked apps |
| F10 | Quit |
| Space | Tick the selected app |

The buttons above the list filter it: All, Open, Background, Suggested, Disliked.

## What happens when it closes an app

- Nothing is closed until you confirm the list.
- **Open apps** are asked to close normally, so they can still ask you to save. If one stays open, you are asked again before it is forced. Forcing loses unsaved work.
- **Background apps** are ended right away once you confirm.
- Programs in the Windows folder, and any the tool cannot identify, are never listed.

## Good to know

- More free RAM does not always mean a faster PC. Programs take back the memory they need as you use them.
- After a full clean, apps may open a little slower the first time, because Windows has to rebuild its cache.
- RAM per app is an estimate.
- Some apps start again by themselves after being closed.

## Install details

`Install.cmd` copies the tool to `%LOCALAPPDATA%\Programs\RAM Relief`, builds the icon program with the C# compiler that comes with Windows, and adds shortcuts to the Start menu and to startup. Run it again to update; your disliked list is kept.

To remove everything, including the disliked list, run `Uninstall.cmd` from that folder. To only stop it from starting when you sign in, turn off RAM Relief in **Settings > Apps > Startup**.

## Customize

- The suggestions come from `$suggestedNames` in `RamRelief.ps1`.
- The disliked list is saved in `RamRelief.disliked.txt` next to the script, one process name per line.

## Contributing

Bug reports and ideas are welcome in [Issues](https://github.com/xScropy/ram-relief/issues). For code, open a pull request that does one thing and says how you tested it.

If this is useful to you, a star helps other people find it.

## License

[MIT](LICENSE) © xScropy
