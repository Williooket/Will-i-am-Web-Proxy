<p align="center">
  <img src="public/logo.png" alt="Will i am proxy logo" width="130">
</p>

<h1 align="center">Will i am proxy</h1>

<p align="center">A self-hosted web proxy with a built-in games library and an AI assistant. Built as a learning project to explore service workers and web proxies.</p>

---

## What's inside

- **Browser** built on Scramjet 2, with tabs that go to sleep in the background to save memory
- **Games** button that opens DuckMath as one full-screen page, with a Back to menu button
- **Verity AI** that talks to Claude, ChatGPT or Gemini using your own API keys
- **Dark dashboard** with a big live clock (24 or 12-hour), plus light mode, tabs, shortcuts and history
- **Your own name** for the proxy (in Settings), shown in the sidebar, home page and browser tab
- **Blank tab mode** (in Settings) that opens the proxy inside an about:blank tab, so the address bar shows about:blank instead of the site's address
- **Quick exit key** (in Settings, ` by default) that leaves the proxy instantly and opens a site you choose
- **P and N buttons** at the bottom of the home page that open Pokémon games or Neal.fun as one full-screen page, with a Back to menu button
- **Safety built in**: adult sites are blocked (on the server, so ads and redirects can't get around it), SafeSearch is always on, and ads, pop-ups and redirects always stay inside the proxy instead of taking over your tab. To change the block list, edit `blockedHosts` and `blockAdult` in `config.json`.
- **Light on slow computers**: built to run smoothly on Chromebooks, and reconnects by itself after sleep

---

## Run it on your own computer

You need [Node.js](https://nodejs.org) 20 or newer.

**1. Download the code**
Click the green **Code** button on this page, then **Download ZIP**, and unzip it.

**2. Install and start**
Open a terminal in the unzipped folder and run:

```bash
npm install --legacy-peer-deps
npm start
```

**3. Open it**
Go to **http://localhost:8080** in your browser.

> The page may reload itself once the first time. That's normal.

---

## Host it for other people

To let others use it, run it on a server you rent, such as a small VPS. Use the same two commands as above, then put it behind HTTPS (service workers only work on HTTPS or localhost).

Please check your hosting provider's rules first: some don't allow proxies. Don't host it on GitHub Codespaces. Codespaces is only for developing and testing code, not for running public sites.

---

## Extras (optional)

**Turn on Verity AI**
Make a file called `.ai-keys.json` in the main folder and paste in the key for each AI you want. Leave the others empty.

```json
{
  "claude": { "key": "", "model": "claude-sonnet-5-5" },
  "chatgpt": { "key": "", "model": "chat-latest" },
  "gemini": { "key": "", "model": "gemini-3.8-flash" },
  "dailyLimit": 300
}
```

Get keys from [Google AI Studio](https://aistudio.google.com/apikey) (Gemini), [OpenAI](https://platform.openai.com/api-keys) (ChatGPT) or [Anthropic](https://console.anthropic.com) (Claude). AI providers charge for use, so keep your keys secret and never upload this file.

---

## Something not working?

| Problem | Fix |
| --- | --- |
| `npm install` shows a version error | Run `npm install --legacy-peer-deps` again. |
| A site won't load | In **Settings**, try the other connection type. |
| Google sign-in fails | Some sites, like Google, block sign-ins through any proxy. |

---

## Use it responsibly

Only use this where you're allowed to. Follow your school's, workplace's and network's rules, and the terms of any site you visit or host on.

<p align="center">Built with Scramjet, Wisp and Fastify · AGPL-3.0</p>
