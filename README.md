# Sandboxer

A CLI tool for sandboxing folders into containers using Podman. Perfect for isolating development environments with pre-configured tools like Claude Code, Go, Python, and Bun.

## Features

- Mount any local folder into an isolated container environment
- Pre-built container image with development tools ready to go
- Manage multiple sandbox containers (list, stop, attach, remove)
- Uses Podman for rootless container execution

## Container Image

The included Dockerfile builds an Ubuntu 24.04-based image with:

| Tool | Description |
|------|-------------|
| [Claude Code](https://claude.ai/claude-code) | Anthropic's CLI for Claude |
| [OpenCode](https://opencode.ai) | AI coding assistant |
| [herdr](https://herdr.dev) | Terminal-native agent multiplexer |
| [T3 Code](https://github.com/pingdotgg/t3code) | Web GUI for coding agents (serves on port 3773) |
| [Tailscale](https://tailscale.com) | Mesh VPN, for reaching a sandbox from other devices |
| [uv](https://github.com/astral-sh/uv) | Fast Python package manager |
| [Bun](https://bun.sh) | Fast JavaScript runtime |
| [Node.js](https://nodejs.org) | JavaScript runtime (latest LTS) |
| [Go](https://go.dev) | Go programming language (v1.23.5) |
| [Pyright](https://github.com/microsoft/pyright) | Python type checker |
| [LazyVim](https://lazyvim.org) + [lazygit](https://github.com/jesseduffield/lazygit) | Neovim config and git TUI |
| ripgrep, fd, jq, neovim, tmux | Developer utilities |

The image supports both `amd64` and `arm64` architectures.

## Building the Container Image

```bash
# Build for current architecture
podman build -t sandboxer .

# Build for a specific architecture
podman build --platform linux/amd64 -t sandboxer:amd64 .
podman build --platform linux/arm64 -t sandboxer:arm64 .

# Build multi-arch image and push to registry
podman build --platform linux/amd64,linux/arm64 -t myregistry/sandboxer:latest --manifest sandboxer .
podman manifest push sandboxer docker://myregistry/sandboxer:latest
```

## Installation

### Prerequisites

- [Podman](https://podman.io/docs/installation) installed on your system
- Python 3.12+
- [uv](https://github.com/astral-sh/uv) (recommended) or pip

### Install the CLI

```bash
# Using uv (recommended)
uv pip install .

# Or using pip
pip install .

# For development
uv pip install -e ".[dev]"
```

Alternatively, run the install script which sets up Podman, uv, and Claude Code:

```bash
./install.sh
```

## Usage

### Run a sandbox container

Mount the current directory into an interactive container:

```bash
sandboxer run
```

Mount a specific folder:

```bash
sandboxer run /path/to/project
```

Use a custom container image:

```bash
sandboxer run /path/to/project --image myregistry/custom-image:latest
```

Run in detached mode (background):

```bash
sandboxer run /path/to/project --detach
```

Specify a custom container name:

```bash
sandboxer run /path/to/project --name my-sandbox
```

Run without network access (isolated from the internet):

```bash
sandboxer run /path/to/project --no-internet
```

Run with Claude API access only (blocks all other internet traffic):

```bash
sandboxer run /path/to/project --only-claude
```

Run with Claude API + package manager access (for development):

```bash
sandboxer run /path/to/project --only-dev
```

### Network Restriction Modes

| Flag | Description |
|------|-------------|
| `--no-internet` | Complete network isolation. No internet access at all. |
| `--only-claude` | Only allows connections to the Claude API (api.anthropic.com). Useful for AI-assisted coding without external network access. |
| `--only-dev` | Allows Claude API plus common package registries for development work. |

The `--only-dev` flag allows access to:
- **Claude API**: api.anthropic.com
- **Python (uv/pip)**: pypi.org, files.pythonhosted.org
- **JavaScript (bun/npm)**: registry.npmjs.org, npmjs.com
- **Go**: proxy.golang.org, sum.golang.org, storage.googleapis.com
- **Tool updates**: github.com, api.github.com, objects.githubusercontent.com, raw.githubusercontent.com, astral.sh, bun.sh

Both `--only-claude` and `--only-dev` also disable Claude Code's WebSearch and WebFetch tools automatically.

These flags are mutually exclusive - you can only use one network restriction mode at a time.

Note: Tailscale will not connect under `--only-claude` or `--only-dev`. The allowlist is built by
resolving domain names, and Tailscale's DERP relays are reached by raw IP. Use the default network
mode when you want a sandbox on your tailnet.

### Remote access with Tailscale and T3 Code

Each sandbox can join your tailnet as its own node, so you can drive its agents from a phone, tablet,
or another desktop. Inside a sandbox:

```bash
t3-remote
```

That joins the tailnet (if it isn't already), then starts [T3 Code](https://github.com/pingdotgg/t3code)
and prints the HTTPS endpoint to open, plus a pairing token.

**T3 Code will report `Connection string: http://localhost:3773`.** That is expected and does not mean
Tailscale Serve failed - t3 derives that string from the bind address alone and never uses MagicDNS.
To connect from another device, combine the token it prints with the tailnet name:

```
https://<container-name>.<your-tailnet>.ts.net/pair#token=<TOKEN>
```

`t3-remote` prints that URL template for you. Check the HTTPS endpoint itself with:

```bash
tailscale serve status    # https://<name>.ts.net:443 -> http://127.0.0.1:3773
```

The two steps are also available separately:

```bash
ts-up                          # join the tailnet, then print the node name and IP
t3 serve --tailscale-serve     # serve T3 Code over Tailscale Serve (HTTPS)
```

Notes:

- **No host port mapping is involved.** `tailscaled` runs inside the container, so each sandbox has
  its own `100.x.y.z` address. Several sandboxes can serve port 3773 at the same time without
  conflicting, and `--ports` is only needed for reaching a server from the host without Tailscale.
- The tailnet node name is the container name (`sandboxer-{folder-name}-{hash}`), so each project
  gets a stable MagicDNS name.
- Tailscale Serve HTTPS requires **MagicDNS and HTTPS certificates** enabled in your
  [tailnet admin console](https://login.tailscale.com/admin/dns). Without them, `t3-remote` falls back
  to plain HTTP on port 3773, which works from a desktop client but not from the hosted
  `https://app.t3.codes` (browser mixed-content rules).
- T3 Code needs at least one authenticated agent provider. Claude Code is preinstalled, but you still
  need to log in inside the sandbox.
- To authenticate Tailscale without the interactive login URL, set a
  [reusable or ephemeral auth key](https://tailscale.com/kb/1085/auth-keys) as `TS_AUTHKEY` in the
  container before running `ts-up`.
- `tailscaled` state lives inside the container, and `sandboxer run` recreates containers with
  `--replace`, so re-creating a sandbox means authenticating again.
- `ts-up` prefers kernel TUN networking when `/dev/net/tun` is available (containers run
  `--privileged`, which exposes it) and otherwise falls back to userspace networking. Both work;
  userspace mode just means nothing inside the container can bind the `100.x` address directly, which
  is why `t3-remote` picks the bind address for you.

### List sandbox containers

List all sandboxer-managed containers:

```bash
sandboxer list
```

List only running containers:

```bash
sandboxer list --running
```

### Attach to a running container

```bash
sandboxer attach <container-name-or-id>
```

### Stop a container

```bash
sandboxer stop <container-name-or-id>
```

### Remove a container

```bash
sandboxer rm <container-name-or-id>
```

### Check version

```bash
sandboxer --version
```

## Example Workflow

```bash
# Build the container image (first time only)
podman build -t sandboxer .

# Start a sandbox for your project
sandboxer run ~/projects/my-app --detach --name my-app-sandbox

# List running sandboxes
sandboxer list --running

# Attach to work in the sandbox
sandboxer attach my-app-sandbox

# Inside the container, use Claude Code
claude

# ...or serve the T3 Code web GUI on your tailnet and drive it from your phone
t3-remote

# Exit and stop when done
sandboxer stop my-app-sandbox
sandboxer rm my-app-sandbox
```

## How It Works

Sandboxer uses Podman to create containers with your project folder mounted at `/home/developer/project`. The containers run as a non-root `developer` user with:

- User namespace mapping (`--userns=keep-id`) for proper file permissions
- Labels for tracking sandboxer-managed containers
- The container hostname set to the container name, so Tailscale nodes are named per project
- `--privileged`, which exposes `/dev/net/tun` so Tailscale can use kernel networking

Container names are auto-generated based on the folder path: `sandboxer-{folder-name}-{hash}`.

## License

MIT
