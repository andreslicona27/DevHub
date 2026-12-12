# DevHub

A personal native macOS workspace launcher. SwiftUI, charcoal panels, red accents, and local project storage. Requires macOS 14+ and Swift 6 tools; no third-party dependencies.

## Run

```sh
./scripts/build-app.sh
open dist/DevHub.app
```

Keep the app in a stable location before granting permissions (for example, copy it to Applications). Enable DevHub in **System Settings → Privacy & Security → Accessibility** to control windows. macOS also asks for Automation permission when opening Safari or Terminal.

If Accessibility is enabled but DevHub still reports missing permission after an update, quit DevHub, replace the copy in Applications, remove the old DevHub entry from Accessibility using the minus button, and add the Applications copy again. Enable it and reopen DevHub. The build uses a stable local signing requirement for subsequent rebuilds.

## Configure a project

Choose **New project**, give it a name, and add resources:

- **Application:** choose an installed `.app`, optionally with a project folder or file. For VS Code, select Visual Studio Code and your repository folder.
- **Website:** enter a web URL or a supported deep link (such as a Notion page). Web links open a new Safari window by default. You can choose another application, but it may reuse a window or tab.
- **Terminal:** enter a shell command and optionally select its working directory. Each resource runs in a new Terminal window. Commands execute as your user; enter commands you trust.

Click a project name or choose Edit project from its menu to edit it. Drag its move handle beside the three-dot menu onto another project to move it directly to that position. The Open, Hide/Show, and Save & Close buttons control its windows.

Choose a connected monitor and a window position. Small floating window opens a compact, centered window; applications can enforce a larger minimum size, and it does not stay above other windows. Fill screen uses the visible display area rather than entering macOS full-screen mode. Disconnected monitor selections fall back to the first display.

**Open** launches resources and positions new accessible windows. Open is disabled while a project session is active to prevent duplicate launches. Hide changes to Show after hiding windows. Show only restores tracked windows; it never launches resources again. End the session with Save & Close before opening a fresh session. **Hide** and **Save & Close** check whether tracked windows still exist before acting. **Save & Close** requests each application’s standard Save command, then normal window closure. Save As, conflicts, and unsaved documents can still require your input; Save applies only to Application resources with an enabled standard Save command, excluding Terminal even if chosen as an application. Terminal resources and Website links never receive Save. Save applies to the current document in each tracked window, not every background tab. The project menu also has **Save open windows**.

For Terminal sessions created during this DevHub session, Save & Close verifies the session identity, sends SIGTERM to its foreground process group, and closes its window. If other tabs have been added to the same window, the command is stopped but the window is left open to preserve those tabs. Terminal may still ask for confirmation. Background or detached processes are not guaranteed to stop. Unrelated terminal sessions are excluded.

The dashboard starts at 640 × 520 and can shrink to 380 × 300. The top statistics strip shows total projects, active projects, connected displays, and total configured resources. Active projects refresh when returning to DevHub. The original charcoal panels, red accents, logo, styled cards, and rounded typography are retained in a compact layout. The smaller header hides automatically below 400 pixels in height, and the sidebar has been removed. Window discovery checks only the target application, immediately and then every 50 ms, with a maximum wait of about three seconds per resource.

## Current limits

- Spaces enumeration and movement are not implemented: macOS does not provide a supported public Spaces management API. With one display, layouts share the current desktop; create and assign Spaces manually in Mission Control.
- Tracking is journaled for conservative reconnection after restarting DevHub (see v0.6 below). Existing windows are excluded; if an application reuses a window, DevHub reports that it cannot take control of that window. Browser tabs are not individually tracked.
- New windows are identified in the target application during launch. Avoid manually opening other windows in the same application while a launch is in progress.
- Some applications impose minimum window sizes or do not expose Accessibility controls. DevHub reports positioning failures.
- Terminal termination and document saving depend on application support. Check any remaining prompts; DevHub does not force-kill unresponsive processes or discard unsaved work.
- Projects are stored in `~/Library/Application Support/DevHub/projects.json`. No cloud service or account is used.
- Display selection currently uses monitor order, so review layouts after rearranging or reconnecting displays.

## Development

```sh
./scripts/build-app.sh
swiftc -parse-as-library -swift-version 5 Sources/DevHub/Models.swift Sources/DevHub/ProjectUtilities.swift Sources/DevHub/Backups.swift Sources/DevHub/SessionJournal.swift Sources/DevHub/Shortcuts.swift Tests/ModelChecks.swift -o /tmp/devhub-checks
/tmp/devhub-checks
```

`Package.swift` can also be opened in a compatible Xcode installation. The build script uses the compiler directly to avoid a PackageDescription library mismatch in some Command Line Tools installations. The packaging script creates a locally ad-hoc signed application; it is not a notarized distribution build.

## Project organization (v0.2)

Use a project's **…** menu to **Archive project**, **Delete project**. Archived configurations stay in the **Archived** tab and can be restored. Archiving and deleting configurations leave running windows and source files untouched. Delete requires confirmation. Manual ordering is saved, works separately within each tab, and is available when search is clear.

The project editor offers twelve project icons. Each resource has an **Active** checkbox: unchecked resources keep their settings but are skipped by Open, Hide, Save, and Save & close, including any already-running window for that resource. Re-enable the resource to manage it again.

Show restores each tracked active resource independently. Already visible windows keep their position and focus; minimized windows are restored and hidden applications are unhidden. Show does not relaunch missing resource windows. Session metadata is saved for conservative reconnection after DevHub restarts; see v0.6 below.

Problems appear as inline explanations with suggested recovery steps rather than raw system errors or modal error alerts. Failed saves leave the previous saved configuration intact. If the saved file cannot be read, writes are blocked until it is repaired or restored, protecting the original data. App-owned dialogs (for example, a terminal confirmation or a save prompt) still belong to the other application.

## Layouts and session controls (v0.3)

Drag a card by its move handle beside the three-dot menu and drop it on another card to move to that position. The order is saved on drop, and works in search results too; archived and current projects stay in their own collections. Drag the move handle on the right to reorder cards; no extra move actions are shown in the menu.

Position now includes left/center/right thirds, top/middle/bottom thirds, and left/right/top/bottom two-thirds layouts. The preview shows the selected region. Applications may enforce minimum window sizes.

Active status belongs to the session opened through DevHub, independent of temporary macOS Accessibility failures during screen lock or wake. It remains active until Save & Close finishes; pending save dialogs, inaccessible windows, and disabled resources with running windows keep the session active. Manually closing a window does not re-enable Open: finish the session through Save & Close. Session activity is saved for reconnection after DevHub restarts; see v0.6 below.

GitHub access is independent of the desktop app. If the saved CLI login has expired, run `gh auth login --hostname github.com --git-protocol https --web`, finish authorization, then run `gh auth setup-git` and `git push origin main`. No access token should be stored in this repository.

## Layout capture, shortcuts, and backups (v0.4)

**Capture current layout:** open a project through DevHub, arrange its windows manually, and choose **… → Capture current layout** on the project card. DevHub saves the display and exact visible-area bounds for each enabled resource with one tracked, non-minimized window. Captured geometry scales with the display's available size; portions outside the display are clipped. Missing, minimized, or ambiguous windows are skipped and listed in the notice, preserving their previous settings. The editor shows a captured-layout preview; choose another preset or **Clear capture** to return to preset positioning. Capture does not enumerate untracked app windows or change Spaces.

**Settings:** use the gear in the dashboard or **DevHub → Settings…** (Command-comma). Choose modifier keys and a key, then press **Assign**. Shortcuts are unassigned by default. Only three general actions are available: next open project, previous open project, and current-project Hide/Show. There are no project-specific shortcuts. They are registered as global hotkeys while DevHub is running; window actions still need Accessibility permission. Keys refer to physical key positions with US-layout labels. Include Command or Control. Duplicate assignments and unavailable system combinations show an explanation, preserving the old binding. **Remove** unregisters a shortcut. Legacy project-specific assignments are removed automatically.

Switching hides the last open project you interacted with in DevHub and shows the next or previous active project in dashboard order, wrapping around at either end. Inactive projects are skipped and never launched. With one active project, the shortcut shows that project; with none, it displays an explanation. Active archived projects remain eligible until closed. Switching does not terminate processes or save and close the previous project. If hiding fails, switching stops with a description; an inaccessible target produces a description instead of launching a replacement. Secure keyboard entry or macOS-reserved shortcuts may prevent global shortcuts in some contexts.

**Export / Import:** in Settings, export every project configuration into a JSON backup. It includes resource commands and paths, icons, archive status, manual order, enabled flags, and captured layouts. Source files, installed applications, running sessions, and this Mac's shortcut preferences are not included. Keep backups in a location you trust. Import validates the file and shows a preview before adding projects as copies with new IDs and non-conflicting names. It never replaces existing projects, opens applications, or runs commands. Existing raw `projects.json` files can also be imported. Invalid, unsupported-version, and oversized files are rejected without changing current settings. Review resource paths before opening an imported project on another Mac.

Launch dependencies remain unimplemented. A future version should use bounded, asynchronous readiness checks, show the failed resource and recovery options, and keep cancellation available rather than waiting indefinitely.

## Interface refresh (v0.5)

The dashboard, project editor, and Settings share a charcoal palette, consistent button and field styles, more readable labels, and simplified spacing. Project and archive tabs include counts, the grid adapts to narrow windows, and empty states explain what to do next. The dashboard starts with neutral keyboard focus: neither Settings nor New project is automatically focused. Settings and New project use the standard macOS toolbar. Command-comma still opens Settings. The card's **Close** button continues to perform the same save-and-close operation. The drag handle stays on the right beside the project menu.

## Standard window behaviour (v0.5.2)

DevHub uses the standard macOS title bar and toolbar, with one app title and no extra logo/header row. macOS handles title-bar dragging, double-clicking, and subsequent keyboard focus normally. The dashboard starts without preselecting a control; it does not monitor window activation or intercept title-bar clicks. Settings and New project are available in the native toolbar.

## Reliability improvements (v0.6)

**Resource status:** choose Resource status from a project's menu. Each resource shows whether its window opened, needs attention, or could not be tracked. Retry is offered for failed launches and confirmed closed windows, and targets only that resource. Successfully opened but untracked resources cannot be retried automatically, to avoid duplicate launches. Window status is not a server health check or proof that a terminal command succeeded.

**Restart tracking:** session metadata is saved in `Application Support/DevHub/sessions.json` after workspace operations and before quitting. Reopening DevHub reconnects only when the original process (PID and launch date) and a stable window ID match (or a unique Terminal token). Titles alone are never accepted as proof of ownership. Terminal windows use their project token. It never adopts arbitrary windows or relaunches a recovered project automatically. Changed or ambiguous identities remain untracked with an explanation. This works for sessions opened by v0.6 onward; windows opened by older builds have no journal. Accessibility permission is required for reconnection. After a Mac restart or application restart, old process identities do not match and windows are not adopted.

**Automatic backups:** saves preserve the previous valid configuration in `Application Support/DevHub/Backups` and retain the ten most recent changed versions. Identical saves do not create backups. Settings provides a button to open the folder. Import any backup as copies to recover settings. These are local configuration backups, not backups of project source files, running commands, or installed applications.

Live verification still requires a physical lock/unlock, display disconnect/reconnect, and a controlled terminal close on the installed app with its macOS permissions. Automated checks cover backup retention, journal serialization, retry eligibility, session lifecycle, and existing model behaviour; they do not simulate macOS permission dialogs or physical displays.

## Project tools (v0.7)

- **Duplicate project** in the project menu copies resources, layout, and icon with new project/resource IDs and a unique name. The copy is not running and is not archived; the editor opens so you can change its paths.
- **Open project folder** opens an existing application target folder or terminal working folder in Finder. File targets use their parent directory. When multiple folders are configured, a submenu lets you choose; missing folders are excluded.
- **Resource status** now provides Open/Retry, Show, Hide, and Close for each enabled resource. Actions target only its tracked windows; other resources remain open. Terminal Close asks for confirmation in DevHub. Untracked resources cannot be adopted or reopened automatically.
- **Quick project switcher** is available in the native toolbar and as a configurable general shortcut in Settings. Search open projects and press Return to select the first match, or click a result. It hides the previous project and shows the selected open project without launching inactive projects.
- **Preflight checks** validate enabled resources before a launch: installed application paths, target paths, terminal working folders, nonempty commands, and supported links. If a requested resource fails validation, nothing in that launch request opens. Resource status explains what to fix. These checks do not execute commands, verify a server's health, or guarantee an application's subsequent launch succeeds.
