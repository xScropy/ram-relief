# RAM Relief

A small Windows tool that frees RAM and closes the apps that eat it, with a dark, `htop`-style interface. It can wait next to the clock using about 1 MB of RAM, or run without installing anything.

![RAM Relief window with sample data](docs/screenshot.png)

## Get started

1. Click **Code > Download ZIP** on this page and extract it. Or clone it:
   ```
   git clone https://github.com/xScropy/ram-relief.git
   ```
2. Double-click `Install.cmd`. No admin rights are needed.
3. Press **Ctrl+Alt+R**, or click the green bars icon next to the clock. If you don't see it, look under the **^** arrow and drag it out.

To use it without installing, double-click `RamRelief.cmd` instead.

Windows may show a security warning the first time, because the file came from the internet. All of the code is here in plain text (`RamRelief.ps1`, `RamReliefTray.cs` and `Setup.ps1`) if you want to read it before running it.

Made for Windows 11, using the Windows PowerShell 5.1 that comes with it.

## The icon next to the clock

- **Click it** or press **Ctrl+Alt+R** to open the window. Closing the window ends it completely; only the icon stays.
- **Right-click it** for Light clean, Full clean and Quit.
- **Point at it** to see how much RAM is in use.

It starts when you sign in. It does nothing until you use it, and never cleans or closes anything by itself.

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
