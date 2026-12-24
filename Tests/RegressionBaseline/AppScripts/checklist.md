# Finder, Go to Directory, Google Chrome, Safari and Music

Each Plugin controls its App with its own App Scripts. macOS asks once per App
before Spinnet may control it. Commands marked "opens the App" start it in the
background when it is not running; the others say it is not running.

## Finder (`com.spinnet.finder`)

| Command | What happens |
| --- | --- |
| `finder.copy-path`, `finder.copy-name` | Copies the paths or names of the selection, one per line |
| `finder.open-in-terminal` | Opens the front folder in the chosen App, Terminal by default |
| `finder.open-with` | Opens the selection, at most 20 items, with the chosen App |
| `finder.new-folder`, `finder.get-info`, `finder.quick-look`, `finder.hidden-files` | Presses Finder's own shortcut, only while Finder is in front |

## Go to Directory (`com.spinnet.go-to-directory`)

| Command | What happens |
| --- | --- |
| `go-to-directory.go` | Takes the Open or Save panel in front, in any App, to the chosen directory (needs Accessibility); otherwise shows it in the front Finder window |
| `go-to-directory.copy-path` | Copies the paths of the Finder selection, or of the current folder |
| `go-to-directory.path-bar` | Shows or hides Finder's path bar, only while Finder is in front |

Try the first Command in an Open panel, an Open sheet that takes only folders
(such as Visual Studio Code's Open Folder) and a Save panel, once with a
Chinese input method selected. No file is opened or saved.

## Google Chrome (`com.spinnet.google-chrome`) and Safari (`com.spinnet.safari`)

| Command | What happens |
| --- | --- |
| `chrome.copy-link`, `safari.copy-link` | Copies the front page's link |
| `chrome.copy-markdown-link`, `safari.copy-markdown-link` | Copies it as a Markdown link |
| `chrome.open-in-browser`, `safari.open-in-browser` | Opens the front web page in the chosen browser |
| `chrome.new-tab`, `safari.new-tab` | Opens a tab; opens the App |
| `chrome.new-incognito-window` | Opens an incognito window; opens the App |
| `chrome.duplicate-tab`, `safari.duplicate-tab` | Opens the front page in another tab |
| `chrome.reload`, `chrome.back`, `chrome.forward` | Acts on the front tab |
| `chrome.reopen-tab`, `safari.reopen-tab`, `safari.new-private-window`, `safari.reload`, `safari.back`, `safari.forward`, `safari.reader` | Presses the browser's own shortcut, only while it is in front |
| `safari.add-to-reading-list` | Adds the front web page to the Reading List |

## Music (`com.spinnet.music`)

| Command | What happens |
| --- | --- |
| `music.toggle` | Plays or pauses; opens the App |
| `music.previous`, `music.next` | Changes the track and names the new one |
| `music.volume-up`, `music.volume-down`, `music.volume` | Changes Music's volume and says what it is now |
| `music.mute` | Sets the volume to 0, or back to what it was |
| `music.shuffle`, `music.repeat` | Changes the setting and says what it is now |
| `music.favorite` | Adds or removes the current track |
| `music.add-to-library` | Adds the current track, or says it is already there or was refused |

## Adding to the Menu

- A Plugin without its access, or with an App not yet connected (Spotify), is
  added at once. An alert then names what is missing and leads to Plugin
  Permissions, Plugin Settings, Privacy & Permissions or macOS Automation.

## Errors and repair routes

- App not installed → unavailable: "Install *App* to use *App* Commands".
- Automation denied → "Allow Spinnet to control *App* in System Settings >
  Privacy & Security > Automation, then try again".
- Nothing to act on (no selection, page or track) → the Command says so and the
  clipboard is left alone.
