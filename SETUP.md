# Canada IEC Tracker: setup

## How it works

```
GitHub Actions (every 30 min, free)  ──reads──▶  ircc.canada.ca official data file + page
        │  confirms any change with a 2nd download, never alerts twice
        ├──▶ ntfy.sh ──push──▶ ntfy app on your iPhone   (works with the app closed)
        └──▶ "data" branch: status.json + history.json ──▶ IEC Tracker app
```

The iPhone app also checks the official site itself whenever you open it (and
occasionally in the background, when iOS allows). Only `ircc.canada.ca` /
`canada.ca` answers count as verified.

## What it costs

| Thing | Cost | Why |
|---|---|---|
| GitHub account + **public** repo + Actions | Free | Public repos get unlimited Actions minutes. The app reads the results from the public repo without a password. Nothing secret is in the repo. |
| ntfy (ntfy.sh + iPhone app) | Free | Delivers the push notifications. |
| Apple Developer Program | **Not needed** ($99/yr) | It would allow Apple push (APNs) directly to this app and remove the 7-day limit below. ntfy does the push job instead. |

## One-time setup

### 1. ntfy on your iPhone
1. Install **ntfy** from the App Store (by Philipp Heckel).
2. On the Mac, open `secrets/ntfy-topic.txt` (in this folder) and copy the topic name. It's your private
   alert channel. Don't share it or post it anywhere.
3. In ntfy: tap **+**, enter `<topic>-all` (your topic with `-all` on the end), keep the server as `ntfy.sh`, then **Subscribe**.
   (To get only some alert types, subscribe to `<topic>-opened`, `-invites`, `-round`, `-programme`, `-stats`, `-health` instead.)
4. Allow notifications for ntfy. For the pool-opening alert, also allow it to break through Focus.

### 2. GitHub
1. Create a free account at github.com if you don't have one.
2. On the Mac, in Terminal: `gh auth login` (choose GitHub.com, then HTTPS, then log in with a web browser).
3. Then the repository has to be created and pushed, the secret added and a first run started.
   Claude can do these for you once you say so:
   ```bash
   gh repo create canada-iec-tracker --public --source . --push
   gh secret set NTFY_TOPIC < secrets/ntfy-topic.txt
   gh workflow run monitor.yml -f test_notification=true
   ```
   You should get "🇨🇦 Canada IEC Tracker test" in ntfy within a few minutes.
   Then run `gh workflow run monitor.yml` once for a real check, which creates the `data` branch.

### 3. The app
Settings tab:
- **Cloud monitor**: type `your-github-username/canada-iec-tracker`, then **Check connection**. It should say "Working".
- **Cloud alerts (ntfy)**: paste the topic (it's stored in the iPhone's Keychain), then **Send a test alert through ntfy**.

## Limits to know about

- **Free Apple signing:** apps installed from Xcode stop opening after **7 days**. Plug in the iPhone and reinstall
  from the Mac (ask Claude). **This doesn't affect alerts.** The cloud monitor and ntfy keep working even when the app has expired.
- **Free signing allows 3 sideloaded apps** per iPhone.
- **GitHub's schedule isn't exact.** Runs are usually a few minutes late and can be ~30 min late at busy times.
  Expect an alert within roughly 30–60 minutes of IRCC publishing.
- **GitHub pauses scheduled workflows after 60 days without repository activity.** It emails you first, and one
  click in the Actions tab turns it back on. The monitor's own pushes to the `data` branch may count as activity, but that
  isn't guaranteed, so watch for that email.
- If the official site is unreachable for 6 checks in a row (~3 hours), you get a "🛠️ IEC monitor status"
  alert, and another when it recovers.
- iOS background refresh is a bonus, not the main path: iOS decides when (often hours apart).

## Testing without waiting for IRCC

- `swift test` runs 37 tests, including the archived 2024 and 2025 official data.
- `iec-monitor --data-url … --page-url …` reads local files instead. Alerts are marked **[TEST]** and are never
  treated as verified.
- Debug builds of the app accept `-IECTestData http://127.0.0.1:8765/` and `-IECTestCloud http://127.0.0.1:8765/cloud/`
  as launch arguments (simulator testing only; release builds ignore them).

## Files

- `Shared/IECCore/`: parsing, pool status, change detection, monitor (shared by the app and the cloud monitor)
- `Monitor/main.swift`: the cloud monitor command
- `.github/workflows/monitor.yml`: the 30-minute schedule. `tests.yml`: runs the tests on every push
- `IECTracker/`: the iPhone app. `IECTracker/Resources/Archive/`: saved official data from past seasons
- `secrets/`: your ntfy topic. **Never committed** (listed in `.gitignore`).
