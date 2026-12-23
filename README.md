# Picard

A small app launcher and file finder for macOS. Double-tap Command, type a few letters and press Return.

## Install

You need macOS 13 or later and Apple's Command Line Tools (or Xcode, with its license accepted).

```
git clone https://github.com/jimalexc/picard.git
cd picard
bash build-picard.sh
```

This builds the app, installs it as `~/Applications/Picard.app` and opens it, replacing any version already there. Picard lives in the menu bar, under the cup and saucer.

## Use

| Key | Action |
| --- | --- |
| Double-tap Command | Open or close Picard |
| Up and Down | Choose a result |
| Return | Open it |
| Command + Return | Show it in Finder |
| Command + comma | Preferences |
| Escape | Close |

- **Apps** match on part of the name, initials, or letters in order, so `sfr` finds Safari. Apps you open often move up.
- **Files and folders** appear once you type two characters. Every word must be in the name.
- Start with a space to search files only.

## Preferences

- **Folders:** choose which folders to search. By default these are Desktop, Documents, Downloads, Movies, Music, Pictures and `code` in your home folder. Picard rescans when something in them changes.
- **Skipped files:** hidden files are left out, as are folders named `node_modules`, `__pycache__` or `venv`. In git repositories, Picard follows `.gitignore` instead.
- **General:** change the shortcut, the number of results, the prompt, and whether Picard opens at login.

## Privacy

Picard has no networking code. To spot a double tap, it reads which modifier keys are down and how many key presses and clicks there have been, never what was typed.

## Code

| Folder | Contents |
| --- | --- |
| `Sources/App` | The app delegate, split by job, and the icon drawing |
| `Sources/Launcher` | The panel, result rows and double-tap detection |
| `Sources/Search` | Finding apps, matching and ranking |
| `Sources/Files` | Scanning and watching folders |
| `Sources/Preferences` | Saved settings and the Preferences window |

## License

[MIT](LICENSE)
