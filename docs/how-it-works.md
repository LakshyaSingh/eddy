# How Eddy works

The details behind the [guide](../README.md): what is counted, where it is read, and what Eddy cannot see.

## Where things are

Breakdown holds Projects, Models and Rhythm. Improve holds Insights, Before & After, Lighter Start and Coach. Each opens on the tab you left it on. Every page is also in the View menu, most with a keyboard shortcut. With the sidebar collapsed, it slides out while the pointer rests at the left edge of the window.

## Trackpad taps

On a trackpad with haptics, a tap always means one of three things. Something settled into place: a tab, a period, a card of your year, the sidebar at the edge, or a new week or month as you press and slide along a chart. You are on the highest bar, the busiest day or the busiest hour, which you also feel by only pointing at it. Or there is no further to go. Everything in between is silent, and clicking and the keyboard never tap. View > Trackpad Taps switches them off.

## How things are counted

| | |
|---|---|
| Inference | What the tokens cost at each provider's API list price. It is not your bill: subscriptions are priced differently. |
| Tokens | Input, cache reads, cache writes and output |
| Turn | One prompt you sent |
| Message | Your prompts plus every reply from the model |
| Favorite model | The model that answered the most requests |
| Project | The folder a session was started in, or moved to |
| On pace for | This month so far, plus the days left at your daily average for the last 30 days |
| Usually by now | The average spent by this time of day over the last 30 days, days off included |

## Where the data comes from

| Agent | Read from |
|---|---|
| Claude Code | `~/.claude/projects` |
| Codex | `~/.codex/sessions` and `~/.codex/archived_sessions` |
| Grok Build | `~/.grok`: `agent-host`, `sessions`, `logs/unified.jsonl` and the older `agent-host-daemon` |

These folders are only read, with one exception that you start yourself: what you switch off in Lighter Start is written to `~/.claude/settings.json`, `~/.codex/config.toml` or `~/.grok/config.toml`. Eddy changes only the lines it needs and first saves a copy of the file in `settings before` in its own folder. `switched-off.json` there remembers how to switch things back on. Eddy keeps its own cache in `~/Library/Application Support/Eddy`, so usage it has already seen stays in the charts after an agent deletes old logs. Deleting that folder resets it, so switch things back on first.

Skills and reports are saved in `library.json` in the same folder.

## Sessions

Every session with its cost. Search looks through titles, projects and everything you typed, in your whole history and not only the chosen period. It does not search the agents' replies. Click a session to see its models, effort, how much context it carried and your prompts, and to copy the command that opens it again. That works as long as the agent still keeps the session's log.

Clicking a day, a model, an effort level or a change in Before & After leads to the sessions behind it.

## Before & After

Compares two periods: the last 7 or 30 whole days with the ones before, this month with the same days of last month, or any dates you pick. Cost is prompts × requests per prompt × tokens per request × price per token, and the page shows how much of the difference each of the four made. Together they are the whole difference. Periods of different lengths are compared per day.

## Lighter Start

Shows how many tokens Claude Code and Codex load before you type anything, how that has grown, and about what it costs to carry along. For Claude Code it also lists what is in there, and the skills and connectors you have not used in 60 days, with how to remove them. Eddy removes nothing itself. The total is exact. The parts are worked out from the length of their text.

## Project icons

Eddy looks in each project's folder for its own icon: app icons, Icon Composer files, and website icons and logos. An installed app with the project's name works too. Without one, the project gets its first letter. Right-click a project to choose another image.

macOS asks before an app looks inside Documents, Desktop or Downloads, so Eddy waits until you press Find Icons. It keeps small copies in its own folder and sends nothing anywhere.

## Limits, notifications and the widget

The Limits page shows how much of each plan you have used and when it starts over. Nothing is sent to a model, so checking uses none of your plan.

| Agent | Where its limits come from |
|---|---|
| Codex | `codex app-server`, the way Codex’s own apps ask. If that does not answer, the last session on this Mac |
| Grok Build | `grok usage` |
| Claude Code | Not shown. Its limits belong to Claude plans, and Eddy works with Claude through API billing only. |

Under each limit Eddy says whether it should last until it resets, if you go on as you have since it began. The mark on the bar is where an even pace would be by now. It is an estimate: one busy hour early in a period can make it look worse than it is.

Two switches, both off at first:

- **Tell me when it resets** sends a notification when a limit starts over, if you had used 90% or more of it. Keep Eddy in an Applications folder, because macOS can refuse notifications from anywhere else.
- **Keep checking while Eddy is closed** adds a job file to `~/Library/LaunchAgents` that keeps a small helper running, which is Eddy without a window. It rests until macOS says that an agent’s session files changed, then asks that agent, at most once a minute. It also asks right after a reset, when your Mac wakes up, and every 15 minutes for what you used elsewhere, or every 30 in Low Power Mode. Turn the switch off before you delete Eddy, and the file goes too.

To add a widget, right-click the desktop, choose Edit Widgets and search for Eddy. The widget runs in a sandbox that lets it read one file, the saved limits.

## Your year

A set of cards about the current year, which you can save or share as images. The page appears in the sidebar from December 15 through January 15 and is hidden the rest of the time. In January it shows the year that just ended. It is worked out on your Mac without any AI: the personality and the project types are guesses from the words in your prompts, so take them lightly. Cards never show project names. They do show phrases you use often, so look before you share. The year starts with the oldest session your agents still keep.

## Skills and Coach

| Page | What it does | Uses AI |
|---|---|---|
| Skills | Shows what you keep typing, turns it into full skills, installs them, and lists the skills you already have | Only to make the skills |
| Coach | How often you had to ask for a fix, how to ask so it works the first time, and a skill that lets your agents ask | Only for the advice |

A prompt is something you type each time. A skill is a set of instructions your agent keeps and uses by itself when a task fits, so it can hold far more: what to check first, the right order, your standards and how to prove the work is done.

One analysis fills both pages. It is saved on your Mac and never runs by itself: Eddy tells you how many prompts are new since, and you decide when to update it.

Eddy has no API keys of its own. It runs the `grok`, `claude` or `codex` command-line tool with the account you signed in to there, so Grok and Codex requests count towards your plan. Claude works only with API billing, because Anthropic asks apps not to send requests through Claude plans: sign in with `claude auth login --console`, or use an API key or cloud provider that Claude Code is set up with. The tool runs in an empty folder with its own tools turned off.

Pressing Analyze or Update sends the request. Details, or What Gets Sent in the menu beside Update, shows the exact text first and lets you leave projects out. The request holds what you typed, project and model names, and descriptions of your skills, not the agents' replies or your files. Keys, passwords, emails and phone numbers are removed when Eddy recognizes them. It can miss some.

Copy Request in the same window copies the request for you to paste into any AI yourself. That version asks for a readable answer, which does not come back to Eddy.

Coach can also make a skill named `ask-first` from the lessons in your reports. With it, an agent asks up to three short questions when a request leaves out something only you can decide. Eddy writes it on your Mac without an AI. It holds short excerpts of the prompts behind those lessons, so think twice before you install it in a project you share.

Click a skill to read all of it, or to edit it. It is only a draft until you install it. Install asks which agents should have it, and whether it is for all projects or a single one:

| | All projects | One project |
|---|---|---|
| Claude Code | `~/.claude/skills/` | `.claude/skills/` |
| Codex | `~/.codex/skills/` | `.codex/skills/` |
| Grok Build | `~/.grok/skills/` | `.grok/skills/` |

Grok Build also reads Claude Code's skills, and it uses a project's skills only once you trust that folder. A skill in one project is part of its files, so anyone you share the project with gets it too. Eddy never overwrites a skill it did not write or that changed since, and uninstalling moves it to the Trash.

## How fast new usage shows

macOS tells Eddy when a session file changes. New usage shows within a few seconds while Eddy is the front app, within about ten while it is only visible, and within about 30 while only the menu bar shows it. When there is nothing of Eddy to see, it waits and catches up when you come back.

## What it cannot see

- Claude Code's logs leave out some background requests, such as compaction, so its totals can differ from Claude Code's own.
- Older versions of Grok Build record tokens only in a daemon log. Sessions missing from that log count towards turns and messages but not cost. When several agents run at once, a request can be credited to the wrong session. Newer versions record a total per turn, which Eddy spreads evenly over the turn's requests.
- Codex's fast mode costs more, and Eddy counts that when the session file says it was on.
- Agents have recorded thinking effort only recently, so older usage shows as not recorded.
- Sessions that Codex imported from Claude Code are left out, because they are already counted there.

## Prices

Eddy downloads current API prices from [models.dev](https://models.dev) once a day. In Prices & Sources you can update them now, turn the daily update off, or edit the price of any model you have used. Your own prices always win.

Models missing from that list use built-in prices, checked on December 25, 2026. All usage, old and new, is costed at the current prices.

## Updates

Once a day, and when you choose Check for Updates, Eddy asks GitHub for the newest release. The request says nothing about you or your usage. You can turn the daily check off in the same window.

Nothing is installed until you press Update Now. Eddy then downloads the disk image, compares it with the checksum GitHub made when it was uploaded, checks that the app inside is Eddy and complete, and swaps itself for it. If anything does not match, it installs nothing. A copy you built yourself never replaces itself, so your own changes stay.

## Menu bar

You choose what the panel under it shows: open •••, then Customize, or right-click a part to remove it. Removed parts are remembered on this Mac. Remove the update button and an update that is ready still shows up.

While Eddy stands in the menu bar, closing the window leaves it running without an icon in the Dock. With nothing there, closing the window quits Eddy. Eddy does not start by itself when you log in. When the menu bar shows your tightest limit, the water in the icon stands as high as the part you have used.
