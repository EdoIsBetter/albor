---
title: Voice & accessibility
kicker: Chapter 11
lede: Albor's words sound like a person, plainly helpful, never cute and never corporate. And everything it draws can be read, seen and used by everyone.
summary: How Albor writes, feature copy, and its accessibility rules.
---

## Who we are talking to

Someone who uses Safari or Chrome every day and has never thought about browsers (owner, 22 Dec 2026). They are clever and busy. If a word needs a developer to explain it, it doesn't belong in the app.

The line, wherever one is needed: **A calm browser that feels like yours.** Use it as it is. Don't claim "human" in words; let the writing show it.

## Voice

- **Plain words, short sentences.** "Copy link", "Open anyway", "Connect Claude".
- **Say what happened and what to do.** A toast names what just happened out of sight and offers one action.
- **No jargon.** "Sign in", not "authenticate"; "site", not "origin".
- **No exclamation marks, no cuteness.** The light is the brand's warmth; the words stay calm.
- **"Albor"** in text, lowercase **"albor"** only in the wordmark.

## Feature copy

Every feature explained in the app follows one shape:

1. **The name**: two or three words.
2. **One line on how it makes life easier.**
3. **Numbered steps**, one action each, never buried in a sentence.

<div class="grid g2"><div class="do"><b>Do</b><br><b>Split View</b><br>Two pages side by side, without juggling windows.<br>1. Drag a tab onto the page.<br>2. Drop it on the left or right half.</div><div class="dont"><b>Don't</b><br>Split View allows you to seamlessly view multiple web pages simultaneously by dragging tabs, which can be dropped onto either side of the current page to create a split layout.</div></div>

### The first time

Explain Albor's own words once, in one line, where they first appear.

| Word | One line |
|---|---|
| Space | A set of tabs with its own colour, such as Work or Home. |
| Favourite | A site that stays at the top of the sidebar. Spelt with a u: Favourites (owner, 23 Dec 2026) |
| Sleep | A tab you aren't using rests, and loads again when you open it. |
| Split View | Two pages side by side. |
| Albor AI | A free assistant that runs on this Mac. |
| Your AI | Claude, ChatGPT or Gemini, on the plan you already have. |

## Words to avoid

| Don't write | Write |
|---|---|
| API key | Leave it out: "No extra cost." |
| Prompt | What to do, Instructions |
| Provider | The company's name, or "the AI you choose" |
| CLI, install the tool | "Albor sets it up for you" |
| Agent, for Albor AI or Your AI | AI, or its own name. "Agent" is only for an outside AI controlling Albor: the Agent space and Developer settings |
| Workspace, profile | Space |
| Unload | Sleep (owner, 23 Dec 2026) |
| This site is safe, Secure site | "Connection is encrypted" |
| Favorites | Favourites |

Developer settings may use developer words. Nothing else may.

## Labels

| Write | Not |
|---|---|
| Sign in | Log in, Authenticate |
| Site | Origin, Domain (unless it is a domain) |
| Space | Workspace, Profile |
| Main action names the result: "Create Space" | "OK", "Submit" |
| Keep / Discard | Yes / No |

## Accessibility

| Rule | How |
|---|---|
| Contrast | 4.5:1 text and icons, 3:1 lines and graphics, computed in code (`readable`, `onAction`, toast scrim) |
| Colour is never alone | an icon or a word with every status colour |
| Reduce Motion | every motion becomes an instant change or a short fade; also Albor's Reduce animations and Low Power Mode (`Motion.isReduced`); the separator wave becomes a spinner; First light a 1.2 s fade |
| Reduce Transparency | glass becomes the solid floating surface; the chrome becomes opaque |
| Increase Contrast | tab titles can be primary (Settings › Tabs › Stronger tab titles) |
| Keyboard | every control has a shortcut or is reachable by Tab; tooltips show the shortcut |
| VoiceOver | controls carry labels; icons inside buttons are hidden from it |
| Hover-only | nothing important exists only on hover: the close button also has ⌘W, the edge chip its menu |
