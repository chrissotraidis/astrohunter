# Your first hour with AstroHunter

AstroHunter helps you look for earthworks and other remains that may not be on record yet, in open lidar: laser scans that see the ground through the trees. An AI agent does the slow work and writes down every step. You decide what each find is, and you decide whether to tell anyone. Nothing is ever called new: a find that matches nothing in the sources read is "no match in the sources read", and the people who keep the official record are the ones who can say more.

## What you need

- A Mac with Apple silicon (M1 or later) and macOS 14 or later, or a 64-bit PC with Windows 10 or 11.
- A ChatGPT account that can use Codex. Searches use your account's models and its usage.
- An internet connection. A search downloads a few megabytes of ground for each square km.

## Which account

| You have | Searches in the app | Second opinions | What it costs |
|---|---|---|---|
| A ChatGPT plan that includes Codex | Yes | GPT-6 Luna on the same account, by default | Measured on a Pro plan only: about 1.6% of the account's usage an hour of searching. Not measured on other plans; expect a session to stop sooner where the plan allows less. |
| An OpenAI API key | Yes: press **Use an OpenAI API key instead** at sign-in | The same models, billed to the key | Billed per use by OpenAI. Not measured. |
| A Claude plan | From Claude Code: choose **A Claude account** in the welcome guide, then ask Claude Code to search. The chat inside the app runs through Codex, so it needs one of the two rows above | Yes, with Claude Code signed in (Settings, Account and models, Claude) | Uses your Claude plan's usage. |
| Claude Code or Codex, without the app | The tools run in either, on any computer with Python ([SETUP.md](SETUP.md#if-you-use-claude)) | Ask the agent | Your plan's usage. |

AstroHunter watches the account it searches with: second opinions wait while less than 20% of its usage is left, and a search closes, saving its record, below 10%. The [OpenCodex](https://github.com/lidge-jun/opencodex) router is optional; it adds other makers' models and lets every tile be looked at in bulk, which is a few times faster.

## Install it

**On a Mac.** Download `AstroHunter-<version>.dmg` from the [latest release](https://github.com/chrissotraidis/astrohunter/releases/latest), open it and drag AstroHunter to Applications. It is signed and notarized by Apple, so it opens like any app you download.

**On Windows.** Download `AstroHunterApp-win-Setup.exe` from the [latest release](https://github.com/chrissotraidis/astrohunter/releases/latest) and open it.

1. The file is not signed yet, so Windows may say "Windows protected your PC". Click **More info**, then **Run anyway**.
2. AstroHunter installs for you alone and opens. It is in the Start menu as **AstroHunter** from then on.
3. To remove it, open Settings, Apps, Installed apps, and uninstall **AstroHunter**. Your projects and settings stay.

To build it yourself instead, see [SETUP.md](SETUP.md).

## The first launch

AstroHunter opens on a guide of three steps:

1. **Welcome.** What AstroHunter does. While you read, it fetches what it runs on: OpenAI's Codex engine from its GitHub releases, into AstroHunter's own folder, if your computer has none, and its archaeology tools. The first time takes a few minutes: on a Windows PC with nothing installed it downloaded about 330 MB and took about five minutes. Get started can be pressed while it works. A downloaded AstroHunter carries everything the tools need.
2. **Set up.** Give it a model to think with. Press **Sign in with ChatGPT** and sign in in your browser (AstroHunter never sees your password), or paste an OpenAI API key. Then pick the model that runs the search. It must be able to read images. With a Claude plan and Claude Code, press **Use Claude Code** instead: Claude Code gets AstroHunter's tools and runs the search, and you decide the finds in the app.
3. **First search.** **Start the guided search** takes you through one real search at Serpent Mound, a step at a time.

## Your first search

There are two good first steps.

- **The first project at Serpent Mound**, about ten minutes, one step at a time: get the ground, look at it, open a find, read its record and decide what it is.
- **Find something.** Press it on Home and choose how long (an hour is a good start). The agent picks a region with open lidar and little on record, preferring one where a site register is open, names a project after it, and searches it area by area. Every tile is looked at in bulk by a low-cost model, then the agent looks closely where something showed, measures each find, checks open maps and the records, and searches what is published. You can watch, steer or stop it at any point.

At the top of every project, a line says what a search there can do:

- **Can find and check**: open lidar, and an official site register AstroHunter reads in full (Norway; Denmark once its free token is set). Each find is checked against it.
- **Can find, not fully check**: open lidar, but the official record is closed or partial (the United States; England and Navarre, whose open lists hold protected sites only; most other places). A find there can only be checked against open lists, so the office that keeps the record is the one to ask.
- **No open lidar yet**: AstroHunter cannot search there.

## Deciding

What needs you waits on Home under **Waiting for you**, across every project. Press **Decide**:

- **Needs you** shows one find at a time: where it is, a close view, the whole tile, a slice through the ground, and what the agent and a second model think. Return (Enter on Windows) agrees; a letter picks another decision and asks for your reason. **Ask the agent about it** puts a question about the find in a new chat for you to send.
- **Agree in bulk** shows routine finds as a grid; untick any that look wrong.
- **Done** lists what you decided, with Undo.

Measured rises and shapes the bulk look pointed at that nothing else supports stay on the map instead of being put to you. You can raise any of them.

On the Map, the pin-and-circle button marks what you see yourself: click a spot and it becomes a find with the usual checks, or drag a box and the agent looks closely at the tiles under it.

## If something looks real

- **Do not post the location anywhere public, and do not dig or remove anything.** In most countries that needs a permit, and a published location invites looting.
- Mark it **Worth reporting** in Decide.
- In the project's Data tab, **A question for the records office** drafts a short letter asking whether it is already recorded, where the official record is closed. It holds the location, so it is kept under `private/`. **A report for the heritage authority** drafts a report to the body AstroHunter names for that country. You read both and send them yourself.

## What stays on your computer

- Every project is a folder of Markdown records with its own history, in the `AstroHunter` folder in your home folder (`~/AstroHunter` on a Mac, `%USERPROFILE%\AstroHunter` on Windows). Locations live only under its `private/` folder, which never leaves your computer or goes into its history.
- The models see pictures of the ground and the project's records, through your ChatGPT account (and through Claude Code or the OpenCodex router, if you use them).
- Downloads are kept in `~/.cache/astrohunter` on a Mac and `%LOCALAPPDATA%\AstroHunter\cache` on Windows, so a second look at the same ground is quick. Laser points no project uses are kept up to 10 GB, oldest dropped first; a project's own points are never dropped.
- **Publish to GitHub** checks that no location would leave your computer before it makes a private repository.
- **New versions.** Once a day AstroHunter asks GitHub for the number of its latest release and says on Home when a newer one is out. Nothing is downloaded. Turn it off in Settings, About.
- **Space.** Settings, Data and keys, shows what takes the space, part by part and project by project, and clears the downloads that can be fetched again.

## When something goes wrong

- **Sleep.** While a search or second opinions run, AstroHunter keeps the computer from going to sleep on its own; the screen can still turn off. On a Mac, closing the lid on battery still puts it to sleep. AstroHunter sends a notification when a search reports back, a session ends or second opinions are in, if you let it.
- **A search is slow.** Looking at tiles in bulk needs a direct line to a model, through the [OpenCodex](https://github.com/lidge-jun/opencodex) router. Without it the agent looks at every tile itself, which takes a few times longer.
- **Second opinions from the same maker.** By default the second opinion is GPT-6 Luna on your ChatGPT account, the lowest-cost choice, and the record says when it comes from the same maker as the agent. With Claude Code or OpenCodex you can choose Claude Sonnet in Settings, Account and models, which finds more of the known features and uses your Claude account instead.
- **Second opinions wait.** They pause while less than 20% of your account's usage is left and carry on when it resets; a search closes, saving its record, below 10%.
- **Denmark's ground needs a token.** Get a free one from Dataforsyningen and paste it in Settings, Data and keys.
- **A data service does not answer.** National services go down for a while now and then. The search says which, carries on with the rest, and the check can be run again later.
- **Something else.** [SETUP.md](SETUP.md) covers where projects and chats are kept and more fixes.
- **Report a problem.** Settings, About, **Report…** opens a new issue on GitHub with the versions filled in and locations taken out. Read it, say what happened, and send it.
- **Still stuck.** Ask in **astrohunter-help** on [Discord](https://discord.gg/xwHfUD2bxW): when you join, pick **AstroHunter (lidar archaeology)**. Leave out anything that shows where a find is.
