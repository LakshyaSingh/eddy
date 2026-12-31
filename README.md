<p align="center">
  <img src="docs/icon.png" width="128" alt="Eddy icon: blue water in a round glass">
</p>

<h1 align="center">Eddy</h1>

<p align="center">
  <b>See where your AI coding goes, and get more out of it.</b><br>
  A Mac app for people who build with Claude Code, Codex and Grok Build.
</p>

<p align="center">
  <a href="https://github.com/LakshyaSingh/eddy/releases/latest/download/Eddy.dmg"><b>Download for Mac</b></a> &nbsp;·&nbsp; <a href="https://eddy-website-theta.vercel.app"><b>See the website</b></a><br>
  <sub>Free and open source. Needs macOS 26 or later.</sub>
</p>

![Overview: what you used each day, this month so far, and where it went](docs/overview.jpg)

## Why Eddy

Coding agents are easy to start and hard to keep track of. You run out in the middle of something. One project quietly eats most of your usage. You type the same instructions every day. And the great session from last week is somewhere, but where?

The answers are already on your Mac, in the files your agents keep. Eddy reads them and shows you what matters. No account, no API key, nothing to set up.

## What it does for you

### Don't run out halfway

Eddy shows how much of each limit is used and whether it should last at the pace you are going. It can tell you the moment a limit starts over.

![Limits: how much of each limit is used, and whether it should last](docs/limits.jpg)

### Keep an eye on it from the menu bar

Today's spend, this month's pace, your limits and your last sessions, one click away while you work. Keep only the parts you want: open •••, then Customize.

![The menu bar panel, in light and dark](docs/menubar.jpg)

### Find that session again

Search every session by title, project or anything you typed. See what each message cost, then continue in Terminal right where you left off.

![Sessions: every session with its project, model, turns and cost](docs/sessions.jpg)

### Know why it went up

Open Improve and compare two weeks, two months or any dates. Eddy tells you what made the difference: more prompts, more work per prompt, longer conversations or a pricier model.

![Before & After: two weeks side by side, and what made the difference](docs/compare.jpg)

### Stop paying for what you don't use

Every session carries skills and connectors along, used or not. Eddy shows what loads before you type a word, what that costs, and what you haven't touched in 60 days. Go through the list, pick what you don't need, and Eddy switches it off in Claude Code, Codex or Grok Build. Nothing is deleted, and one click brings it all back.

![Lighter Start: a list of what you could switch off, with what each thing does and how much it loads](docs/start.jpg)

### Teach it once

Eddy finds the instructions you keep repeating and can turn them into skills your agents remember. Coach shows where you often had to ask twice, and how to ask so it works the first time. These are the only parts that use an AI, and you see exactly what is sent before it goes.

### Get to know how you work

Your best hours, your streaks, your favorite models, and a small look back when the year ends.

![Rhythm: when you work, by hour, weekday and day of the year](docs/rhythm.jpg)

<sub>All pictures show made-up data.</sub>

## Install

1. [Download Eddy](https://github.com/LakshyaSingh/eddy/releases/latest/download/Eddy.dmg) and open the file.
2. Drag Eddy to Applications.
3. Open Eddy. The first time, macOS says it could not check it. Click **Done**, go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

Step 3 is needed once. Apple only checks apps from paid developer accounts, and Eddy does not have one yet. If you would rather not skip that check, you can read the code and [build it yourself](docs/building.md).

After that, Eddy keeps itself current: it looks for a new version once a day and installs it when you say so.

## Your data stays yours

- Your sessions are read on your Mac and stay there. Eddy never changes them.
- Eddy changes your agents' settings only when you pick something in Lighter Start and press Switch Off. It keeps a copy of the settings first.
- By itself, Eddy only downloads a public price list and checks for new versions. Both can be turned off.
- Your prompts go to an AI only if you press Analyze, to the one you choose, after you can read the whole request.

## Good to know

**Is the dollar amount my bill?** No. It is what your usage would cost at each provider's API prices. If you have a subscription, read it as how much you get out of it.

**Which agents work?** Claude Code, Codex and Grok Build. Limits show for Codex and Grok Build. Claude's are left out, because they belong to Claude plans and Eddy works with Claude through API billing only.

**Can I use it without the menu bar?** Yes. Choose Nothing under Appearance, at the bottom of the sidebar.

**Where are my projects and models?** Under Breakdown, together with Rhythm, which shows when you work.

**Is there a widget?** Yes. Right-click the desktop, choose Edit Widgets and search for Eddy. The big one shows all three agents, and there is a small one for each.

**How do I remove it?** In Limits, turn off **Keep checking while Eddy is closed**. Quit Eddy and move it to the Trash. To delete what it saved as well, including your skills, delete `~/Library/Application Support/Eddy`. Skills you installed stay with your agents until you uninstall them in Skills.

More: [how it works and what it cannot see](docs/how-it-works.md), [building it yourself](docs/building.md).

## Independence

Eddy is an independent project. It is not affiliated with, endorsed by or sponsored by Anthropic, OpenAI, Google, xAI, Cursor or any other company named here. Product and model names are trademarks of their owners and are used only to say what Eddy works with.

## License

[MIT](LICENSE). Eddy uses no third-party code. Prices come from [models.dev](https://models.dev).
