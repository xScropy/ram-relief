# RAM Relief

A small Windows tool that frees RAM and closes the apps that eat it, with a dark, `htop`-style interface. It is a single PowerShell script, so there is nothing to install.

![RAM Relief window with sample data](docs/screenshot.png)

## Get started

1. Click **Code > Download ZIP** on this page and extract it. Or clone it:
   ```
   git clone https://github.com/xScropy/ram-relief.git
   ```
2. Double-click `RamRelief.cmd`. Keep it in the same folder as `RamRelief.ps1`.

Windows may show a security warning the first time, because the file came from the internet. The whole tool is in `RamRelief.ps1` if you want to read it before running it.

Made for Windows 11, using the Windows PowerShell 5.1 that comes with it.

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

## Customize

- The suggestions come from `$suggestedNames` in `RamRelief.ps1`.
- The disliked list is saved in `RamRelief.disliked.txt` next to the script, one process name per line.
