# Plan: Albor AI (browser assistant) + Your AI (Yab-style, on your own plan)

Status: mostly built; what is left is in "What's left" at the end (21 Dec 2026). Updated 2026-12-19: owner chose **Yab's approach** for the
heavy-lifting AI instead of the Firefox-style web panel.
Source to port: github.com/yetanotherbrowser/yab (Swift, **Apache-2.0**, can go into GPL-3.0
Albor; keep Yab's NOTICE + file headers). Local clone for reading:
`/private/tmp/claude-501/s/832759646184/scratchpad/yab-src` (scratch, may be wiped).

## The split
| | **Albor AI** | **Your AI** (Claude / ChatGPT / Gemini) |
|---|---|---|
| Role | Assistant for the browser: tabs, navigation, settings, short summaries | Heavy lifting: research, writing, long documents, multi-step errands in tabs |
| Runs on | Apple's on-device model (existing `AppleIntelligenceProvider`) | The vendor's own CLI (Claude Code, Codex, Gemini's `agy`) signed in with the user's plan |
| Cost | Free, private | User's subscription limits, no API credits |

Albor AI hands off when a request is too big ("Send to Claude?").

## Decisions so far (owner)
- Providers: Claude, ChatGPT, Gemini by default + custom.
- Remove Ask Albor (palette Ask toggle, top-bar Ask, `AlborAskPage.swift`, `AlborFeatures.askAlbor`).
- Albor AI is purely functional: find/organise tabs, navigate, find emails, settings in chat,
  summarise pages and emails.
- Remove Darken light pages (unreliable).
- Accessibility settings are a main focus (Part 4).
- Superseded: Firefox web panel + generic auto-fill (kept below only as a possible fallback,
  see open question 1).

---

## Part 1 — How Yab connects (what we port)

**Connect** (Yab `AgentPlans.swift` 96 lines, `AgentLaunch.swift` 140, `AgentConnect.swift`):
one table of plans with install command + sign-in arguments:
- Claude Code: install `curl -fsSL https://claude.ai/install.sh | bash`, sign-in `claude auth login --claudeai`.
- Codex: `npm install -g @openai/codex`, sign-in `codex login`.
- Gemini: Antigravity CLI `agy`.
The user signs in inside the vendor's own tool; Albor never sees the login. If installing
fails, show the command to run in Terminal.

**Run Claude** (Yab `Agents.swift` `claudeArgs` ~L2380): one long-lived process per chat:
```
claude -p --input-format stream-json --output-format stream-json --verbose
  --replay-user-messages --include-partial-messages
  --mcp-config '{"mcpServers":{"albor-browser":{"command":"<Albor binary>","args":["mcp"]}}}'
  --strict-mcp-config --tools "" --allowedTools mcp__albor-browser
  --append-system-prompt <Albor brief> [--resume ID] [--model M]
```
`--tools ""` removes Claude Code's file and shell tools: it can only use Albor's browser tools.
Albor will **not** use Yab's optional `--permission-mode bypassPermissions` mode.

**Warm start** (Yab `WarmClaude.swift` 405): keep one small Haiku process ready so short jobs
(tab group names, form drafts) answer in ~1 s instead of 5–10 s; quits when idle.

**Run Codex** (Yab `CodexServer.swift` 404): `codex app-server` (JSON-RPC per line:
`initialize`, `turn/start`, steer, resume), browser tools via `-c mcp_servers.albor-browser...`,
`sandbox_mode="read-only"`, `approval_policy="never"` (Albor asks the user itself).

**Run Gemini** (Yab `GeminiRunner.swift` 908): `agy --input-format stream-json
--output-format stream-json ...` with its file and command tools denied. Yab only gives Gemini
browser tools once proven to work — same here.

**Chat stream** (Yab `ChatItem.swift` 724): every vendor's events become one item type
(message, thinking, tool, plan, card…). Albor's chat panel renders these.

**Browser tools** (Yab `Mcp.swift` + `McpTool*.swift`): Albor's own binary runs as a small
stdio MCP server (`Albor mcp`) that forwards each tool call over a Unix socket to the running
browser. Tools are rewritten against Albor's tab model; reuse the existing
`BrowserTools.swift` set where it overlaps. Each tool is marked read / change / risky.

**Plan fallback** (Yab `PlanAccounts.swift`): read the CLI's rate-limit events; when one plan
runs out, the same chat continues on the other connected plan.

**Ported as-is or nearly:** AgentPlans, AgentLaunch, WarmClaude, CodexServer, ChatItem,
the MCP stdio + socket layer. **Rewritten for Albor:** tool handlers, connect UI (Albor
style), sessions (Yab's `Agents.swift` is 5,600 lines tied to Yab), approvals UI.

## Part 2 — Safety (from Yab)
- Approvals are Albor's own: sending, paying, deleting, uploading and signing in wait for a
  card on the tab (Yab `Asks.swift`, `docs/approvals.md`).
- Passwords are filled by Albor and never shown to the model (Yab `sign_in` tool,
  `AgentSecrets.swift`): no access to password pages, extension vaults, wallet pages.
- After the AI reads mail, it asks again before visiting new sites (Yab's mail taint rule).
- Settings the AI may change are classified (Yab `NativeActions.swift`); privacy, passwords
  and AI consent can never be changed by the AI.
- Global AI switch: On / Only when asked / Off (Yab `AIUseGate.swift`, 75 lines).

## Part 3 — Albor AI as the browser assistant (on-device)
- **Settings index** (port Yab `SettingsIndex.swift` idea: id, page, title, search words for
  every row) → `findSettings` / `openSettings`; answers show the **real setting row** in chat
  (AlborSettingsKit), bound to the same preference. Also powers Settings search.
- **Find tabs** across all spaces and history; **organise tabs** with preview + Apply/Undo
  (Yab `TidyTabs.swift`: titles in, group names out — on-device model, or warm Haiku when a
  plan is connected).
- **Find emails** by opening the webmail search page and reading the results.
- **Summarise** pages and emails (chunked; very long → hand off to Your AI).
- Remove `executeJavaScript` from Albor AI; `clickElement` / `fillField` need confirmation.

## Part 4 — Accessibility settings (Settings › AI › Accessibility)
Apply to both chats (Albor AI and Your AI share one chat panel).
- **Reading:** chat text size (85–200%), follow macOS text size + Bold Text, panel width 320–600.
- **Speech:** read answers aloud (macOS voices, speed); dictation button in the chat box.
- **Keyboard:** rebindable shortcut to open the panel; focus into the chat box on open and back
  to the page on close; Esc closes (switchable); larger buttons (32→44 pt); focus never moves
  on hover; approval cards answerable with Return / Esc.
- **VoiceOver:** labels on every control; announce "Claude is working / done"; tool steps
  and approval cards read as real controls; setting rows in chat operable.
- **macOS display:** Increase Contrast, Reduce Transparency (solid instead of glass), Reduce Motion
  (no streaming shimmer).
- **Clarity:** "What the AI will see" pills above the chat box (this page, selection, other
  tabs, files) that can be removed before sending; show each step the AI takes in plain words;
  stop button always visible; confirm before acting.
- **Privacy:** send page address/title on/off; never in private windows; AI switch On/Only when asked/Off.

## Steps
1. Remove Ask Albor, Darken light pages and the API key agent.
2. Port the connect layer (plans table, launch, install/sign-in UI) and the Claude runner; chat
   panel renders ChatItem stream. Test with the owner's Claude login.
3. Albor MCP server + socket + first tools (tabs, open, snapshot, text, click, type) + approvals.
4. Codex runner, then Gemini; plan fallback; warm Haiku.
5. Albor AI: settings index + settings in chat, tab finding/organising, emails, summaries, hand-off.
6. Multiple panels; web-panel fallback.
7. Accessibility settings + VoiceOver pass; spacing check on every new control; licence notices.
   Done 20 Dec 2026: Settings › AI › Accessibility (text size, bold,
   larger buttons, Esc closes, cursor to the chat box and back, shortcut link, VoiceOver announcements,
   page address/title on/off); Ramble mic in both chat boxes; Return answers a card only when the card
   has the keyboard. Voice is Yab's way (owner): no read-aloud of Albor's own (the Mac's Speak
   Selection reads), macOS Dictation and dictation apps type into the chat box, Ramble's mic kept. Not built: the "Only when asked" AI mode and the Clarity pills (owner to decide).
8. Saved chats (Yab's way; owner 20 Dec 2026: both kinds, list inside the panel, private never
   saved, archive after a month). One JSON file per chat in `<AppSupport>/<bundleID>/Chats/`,
   debounced atomic writes (Yab `Chat.swift` `Chats.keep/save`). A chat keeps id, kind (Albor AI or
   a plan), title (first message to 60 chars, or rename), dates, pinned, archived, entries, and the
   plan's resume id (Claude `session_id` via `--resume`, Codex thread via `thread/resume`, agy
   `--conversation`). Reopening shows the transcript; the next message resumes the vendor's
   conversation, else carries the text over (`AlborBrief.carryOver`). Albor AI gets separate
   chats instead of one global conversation. Panel header: a Chats button swaps the panel to the
   list (New Chat pencil, Archived section; right-click Pin, Rename, Archive, Delete with
   confirm). Untouched for 30 days and not pinned moves to Archived; nothing is deleted.
   Private-window chats are never written.
   Done 20 Dec 2026, tested in Albor Debug: Claude and ChatGPT reopen and remember (ChatGPT across a
   restart, via `thread/resume`); a lost Claude conversation falls back to carry-over; private-window
   chats (Albor AI and Your AI) are not written; 30-day archive keeps pinned chats. New Chat replaces
   the old Clear button in the header. Not built: search in the list. Gemini resume untested (off).
9. Memory (Yab's `Memory.swift`; owner 20 Dec 2026: saves automatically but shown in the chat,
   Yab's files, both AIs with Albor AI reading a short note only, on by default with a first-time
   note). Plain Markdown in `<AppSupport>/<bundleID>/Memory/`: `USER.md` (about you), `MEMORY.md`
   (how to work for you), `TAXONOMY.md`, pages in `people/ companies/ projects/ sites/ concepts/`,
   `episodic/YYYY-MM-DD.md` (add-only). Yab's limits: 64 KB a file, 4 MB in all, brief 6000 chars.
   Your AI gets USER.md + MEMORY.md + page names in its brief (Claude `--append-system-prompt`,
   Codex `developerInstructions`, agy first message) and tools `memory_search`, `memory_read`,
   `remember` on Albor's tool server. Every `remember` shows "Remembered: …" in the chat with
   Forget. Secrets (card numbers, codes, passwords) are refused in code, not just by prompt; memory
   read back is wrapped as data, not instructions. A daily quiet pass (once a day, after 5 new log
   entries, on the plan last used) files the log into pages and the two notes. Albor AI (on-device)
   gets USER.md clipped to fit (about 600 chars on macOS 26) and never writes. Private windows
   never read or write. Settings › AI › Memory: switch, the notes grouped, edit, Forget one, Forget
   everything, Show in Finder; findable in settings search. Gemini can read but not save (agy has
   no Albor tools).
   Done 20 Dec 2026, tested in Albor Debug: Claude and ChatGPT keep facts (a new person gets a page
   in people/), each shown as "Remembered: …" in the chat; Forget removes the write, its page and its
   log line; the next chat knows what was kept; Albor AI answers from "About you"; card numbers,
   passwords, one-time codes and keys are refused; private windows get no memory; the daily pass ran
   on its own and tidied the notes. Not tested: Gemini reading memory (off), Settings editor saving.
10. More tools for Your AI (Yab's `McpTools*.swift`; owner 20 Dec 2026). **Control level** in
   Settings › AI (`albor.ai.controlLevel`): Read only · Ask for every change · Ask for risky (default,
   Yab's split) · Don't ask (Undo after). Clicks that send, pay, buy or delete (AlborRisk) ask,
   except where the person set a rule for that button on that site, or a payment limit (AlborSiteRules, 23 Dec 2026).
   Approval cards say exactly what will happen ("Delete bookmark “X”", "Close 12 tabs",
   "Sidebar position: Left → Right"), never the model's own words.
   Pass 1: `screenshot` (current tab, 1200 px JPEG as MCP image; never in private windows, extension
   pages, or a page with a filled password or card field); bookmarks (`bookmarks`, `bookmark_add`,
   `bookmark_update`, `bookmark_move`, `bookmark_folder_create`, `bookmark_delete`, this space);
   `tidy_tabs` (reorganizeTabs: plan card Apply/Cancel, Undo button in the chat, closing allowed);
   settings (`settings_find` with current values, `setting_change` with before → after,
   `setting_undo`; AI and privacy settings never changeable by the AI).
   Pass 2: `save_page` (PDF, Markdown, HTML, PNG to Downloads › Albor › <chat>, shown under the
   answer with Show in Finder); `files_search` / `files_read` (Downloads and files dropped into the
   chat only; no hidden files, keys or app data, symlinks resolved, 100 MB cap, 20,000 characters,
   pictures as images; file text is data); dropping files into the chat box.
   Done 20 Dec 2026, tested in Albor Debug: Claude and ChatGPT both see screenshots; the password
   block, bookmark folder delete (card, refused without `recursive`), settings change and undo,
   tab rename/close cards, Read only and Ask-for-every-change levels; save_page PDF/MD/HTML/PNG and
   save_file (path and type refusals); files_search by content and files_read, with links, /etc and
   ~/Library refused; a dropped file read in a real Claude chat. Fixed: the file listing walked
   depth-first and missed top-level files in a big Downloads; now level by level.

## Decided 2026-12-19 (owner answers)
1. **Fallback kept:** without Claude Code / Codex / Gemini CLI or a paid plan, Your AI uses the
   Firefox-style web panel (claude.ai / chatgpt.com / gemini + custom, mobile layout, `?q=`
   for short prompts, generic auto-fill for long ones, never presses Send, clipboard if unsure).
2. **API key agent removed:** Settings › AI "Your own agent" (`AlborAgent.swift`,
   `AnthropicProvider` / OpenAI / Gemini key providers, `AlborAgentConnect.swift`, onboarding
   AgentStage, `AlborAgentRouter`). Connect = CLI sign-in or web panel only.
3. **Albor installs the CLIs** for the user (vendor install scripts, like Yab), with the
   Terminal command shown if it fails.
4. **One panel with a switch** (Albor AI | Claude | ChatGPT | Gemini) **and more than one panel
   can be open**: e.g. Albor AI and Claude side by side, or two chats at once. Each panel has
   its own switch and chat; opening another panel splits the side column (widths resizable).
   Accessibility: each panel is its own VoiceOver group, ⌃Tab-style key to move focus between panels.

## 11. Selection commands (done 20 Dec 2026)

Owner choices: right-click "Albor AI" submenu only; executors like Yab (improve, fix, translate,
summarize on the on-device model, explain on Your AI, changeable per command); results like Yab
(replace in text boxes with Undo, a card by the selection elsewhere, Copy and Continue in chat);
Yab's five on, shorter/longer/formal/friendlier/define switchable, custom commands in Settings › AI.
Code: App/Albor/Selection/. Tested in Albor Debug: menu list, private window (Your AI command
disabled), password fields give no menu (page script), fix/summarize/translate on-device, explain on
Claude, replace + Undo in a textarea, card placed below a real selection, Continue in chat seeded
Albor AI, settings entry found and locked against the AI. Fixed along the way: Claude Code's
"rejected" rate-limit event with overage in use was read as "plan out of room" (also in the chat).
Not seen: the Settings section itself, a real right-click, drag-to-reorder.

## What's left (21 Dec 2026, in this order)

Orb design: `design/header-obsidian.html`. Panel layout: `design/panel-layout.html` (both approved by the owner).

1. **New panel layout** with the orb in the conversation; errors show the orb as stuck. Built; left: message
   bubbles as in the mockup, the reason and Try Again on an error, light mode, narrow panel, chat list and picker checks.
2. **The picked model and effort reach the runner** (Claude `--model`/`--effort`, Codex `turn/start`).
   Model tested 21 Dec 2026 (Haiku and GPT-6 Luna, read from each CLI's own record). Not tested: switching inside a
   chat, effort. Gemini ignores the pick.
3. **Stop really stops Albor AI**, not only its display. Built; stop then send again works. Not confirmed: that the
   text stops growing at once.
4. **Plan usage**: how much of each plan is used and when it resets. Claude `rate_limit_event`, Codex
   `account/rateLimits/updated`, into Yab's `PlanAccounts`, which the picker already shows ("No usage yet" now).
5. **Context left in this chat**. Codex `thread/tokenUsage/updated` (tokens and window); Claude the message `usage`
   and the result's `modelUsage` window; Albor AI from its own context size. Shown in the panel.
6. **Compact this chat** by hand, beside the context reading, and say when a plan compacts by itself. Codex
   `thread/compact/start`; Claude `/compact`. To check: Albor starts Claude with `--disable-slash-commands`, which may
   block it. Albor AI: summarise the older messages.
7. **Carry on with another plan at the limit**: the old panel's offer (`acceptOffer`) in the new panel.
8. **Accessibility settings in the new panel**: text size, bold, larger buttons, Esc closes.
9. **Albor AI hands over big jobs** ("Send to Claude?").
10. **Search in the chat list**: check whether Yab's list already has it.
11. Owner to decide: "Only when asked" AI mode; "What the AI will see" pills.
12. **Tests**: approvals, private window, attached screenshots, website chats and click-outside in the picker, a real
    right-click for selection commands and reordering them; Gemini (memory, reopening) once it is on.
13. **Before release**: remove the old panel code, spacing and VoiceOver pass, notices, commit.
