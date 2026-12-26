# Ask Your Mac

Describe a task on your iPhone or iPad and watch your Mac do it. MacDeck shows the plan, asks before each action, and pauses the moment you touch the trackpad.

The work is done by [NOCA](https://github.com/NVIDIA/NOCA), NVIDIA's open-source computer agent. It is a separate install with its own license (Apache 2.0), and MacDeck only runs its `noca` command.

## Before you start

- **It is experimental.** It makes mistakes, and it can't undo what it has done.
- **It can be tricked.** A web page, email or file can contain instructions meant for it. Read what it asks to do before you allow it.
- **It uses an AI model you choose.** Screenshots and text from the desktop it works on go to that model's provider, who may charge for them.
- **Start with a separate desktop.** Option A gives it a virtual machine with none of your files. Option B lets it use your own Mac, with your accounts and everything in them.
- **Its helpers listen on your network.** They accept connections on ports 8000 to 8002 from any network your Mac joins, and refuse any request without their private token. NOCA's gateway also listens on every network, on port 8080.

You need an Apple silicon Mac and [Homebrew](https://brew.sh). If you use Docker Desktop, leave out `docker`, `colima` and the two lines about Colima below.

## 1. Install NOCA

In Terminal:

```bash
brew install docker colima cosign
colima start
export DOCKER_HOST="unix://$HOME/.colima/default/docker.sock"
export NOCA_TAG=v0.0.1
curl -fsSL "https://github.com/NVIDIA/NOCA/releases/download/$NOCA_TAG/install.sh" | NOCA_INSTALL_VERSION="$NOCA_TAG" sh
export PATH="$HOME/.local/bin:$PATH"
noca gateway start
```

## 2. Connect a model

Follow [Configure the model endpoint](https://github.com/NVIDIA/NOCA/blob/main/hosted_docs/docs/quickstart/index.mdx#3-configure-the-model-endpoint) in NVIDIA's guide. Enter your key in Terminal only. MacDeck never asks for it and never sees it.

Skip `noca router start` there if you do step 5, which starts it for you.

## 3. Choose where it works

**Option A: a separate desktop (recommended).** You won't see it in MacDeck's picture, but the plan, questions and results appear as usual.

```bash
brew install --cask multipass
noca vm create --service-tag "$NOCA_TAG"
noca vm list
```

**Option B: this Mac.** This needs Google Chrome or Chromium.

```bash
noca vm add local --name local --service-tag "$NOCA_TAG"
```

Then allow `computer_controller` under Screen Recording and Accessibility in System Settings → Privacy & Security, and run `noca vm services restart local`. macOS won't ask for this by itself. In each list, click +, press ⌘⇧G and enter `~/.noca/services/0.0.1/computer_controller`, because the folder is hidden.

## 4. Link it

Replace `local` with the name from `noca vm list` if you chose option A.

```bash
noca sandbox create --name macdeck --base-tag "$NOCA_TAG" --pull-policy always
noca sandbox link macdeck local
noca router probe macdeck
```

Reconnect MacDeck on your device and tap the sparkles. If you set up more than one desktop, you can pick one for each task.

## 5. Keep it running

`noca router start` reads the key from the Terminal window it runs in, so on its own it would need starting again after every restart. This keeps an NVIDIA key in your Mac's Keychain instead, and starts everything when you log in:

```bash
scripts/ask-your-mac.sh key
scripts/ask-your-mac.sh login on
```

`scripts/ask-your-mac.sh status` shows what's running, `login off` undoes the second command, and `forget` removes the key. Set `MACDECK_NOCA_TARGET` if your desktop isn't called `local`.

## What it may do

- Looking at the screen and reading files needs no permission. Everything else asks.
- You can allow clicks and typing, or the web browser, for the rest of one task. It could then send, buy or delete things without asking. Commands always ask.
- **Stop** works from any device, and from MacDeck's panel on the Mac. An action that has already begun may still finish.
- Pausing MacDeck pauses the task too.
