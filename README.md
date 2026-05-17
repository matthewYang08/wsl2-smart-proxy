# wsl2-smart-proxy

Shell-level proxy environment manager for WSL2.

wsl2-smart-proxy helps compatible CLI tools in a WSL2 shell selectively bypass a Windows-host proxy for chosen domains while routing the rest through that proxy.

It is designed for users who work in WSL2, rely on a Windows-side proxy tool such as Clash Verge, and need tighter control over proxy environment variables without pretending to offer system-wide transparent routing.

## What it is

- A current-shell proxy environment manager
- A diagnostic helper for checking whether WSL can reach a Windows-host proxy
- A safer wrapper around `http_proxy`, `https_proxy`, and `no_proxy`
- An optional Git proxy backup and restore helper

## What it is not

- Not a system-wide transparent proxy solution
- Not a Clash rule editor
- Not a browser proxy manager
- Not a guarantee that every program will obey `no_proxy`
- Not geographic routing based on "China" vs "overseas"

This project only affects the current shell session and tools that respect proxy environment variables.

## Why this exists

A common WSL2 workflow looks like this:

- GitHub or other overseas resources need a Windows-host proxy
- Some chosen API domains should bypass that proxy
- Users want a reversible, testable setup instead of manually exporting variables every time

The goal of this project is to make that shell-level workflow explicit, diagnosable, and recoverable.

## Features

- Current-shell on/off workflow
- Conservative `no_proxy` profiles loaded from files in `profiles/`
- Proxy reachability diagnostics for WSL2 -> Windows host
- TCP validation for the selected HTTP proxy host and port
- Optional Git proxy backup, apply, and restore flow
- `print-env` mode for automation-friendly output
- Honest boundaries and failure messages

## Project status

Working prototype.

The current version includes:

- Real `doctor` checks for WSL detection, profile presence, and TCP reachability
- Real state persistence in `~/.config/wsl2-smart-proxy/state.env`
- Real profile loading from `profiles/*.env`
- Real Git proxy backup/apply/restore when `--git on` is used
- Guardrails that stop `on` when the selected HTTP proxy endpoint is unreachable, unless `--skip-connectivity-check` is explicitly used

## Quick start

Clone the repo, then use the script from the project root.

Check diagnostics:

```bash
bash bin/smart-proxy.sh doctor
```

Example output when the Windows proxy port is not reachable:

```text
WSL detected: yes
default gateway candidate: 172.31.192.1
selected profile: minimal
profile file: /path/to/repo/profiles/minimal.env
state file: /home/you/.config/wsl2-smart-proxy/state.env (absent)
selected proxy host: 172.31.192.1
selected HTTP proxy port: 7897
effective no_proxy: localhost,127.0.0.1,::1
HTTP proxy TCP reachability: unreachable

Doctor note: WSL could not open a TCP connection to 172.31.192.1:7897.
Possible causes: Windows proxy app not running, wrong port, allow-lan disabled, or firewall blocking access.
Doctor verdict: prerequisite failures detected. Fix the notes above before using `on`.
```

Print environment exports without changing the current shell:

```bash
bash bin/smart-proxy.sh print-env --profile china-api --proxy-host 172.31.192.1 --http-port 7897
```

Example output:

```bash
export http_proxy="http://172.31.192.1:7897"
export https_proxy="http://172.31.192.1:7897"
export HTTP_PROXY="http://172.31.192.1:7897"
export HTTPS_PROXY="http://172.31.192.1:7897"
export no_proxy="localhost,127.0.0.1,::1,.deepseek.com"
export NO_PROXY="localhost,127.0.0.1,::1,.deepseek.com"
```

Enable proxy variables for the current shell:

```bash
source bin/smart-proxy.sh on --profile china-api --proxy-host 172.31.192.1 --http-port 7897
```

If you know the host and port are correct but the TCP check is not useful for your scenario, you can bypass it explicitly:

```bash
source bin/smart-proxy.sh on --profile china-api --proxy-host 172.31.192.1 --http-port 7897 --skip-connectivity-check
```

Disable proxy variables for the current shell:

```bash
source bin/smart-proxy.sh off
```

Show current status:

```bash
bash bin/smart-proxy.sh status
```

Example output after enabling once:

```text
project root: /path/to/repo
state file: /home/you/.config/wsl2-smart-proxy/state.env
current profile: china-api
http_proxy: http://172.31.192.1:7897
https_proxy: http://172.31.192.1:7897
no_proxy: localhost,127.0.0.1,::1,.deepseek.com
last saved profile: china-api
last saved proxy host: 172.31.192.1
last saved HTTP port: 7897
last saved no_proxy: localhost,127.0.0.1,::1,.deepseek.com
last saved git mode: off
git http.proxy: <unset>
git https.proxy: <unset>
```

Enable proxy variables and also apply the same HTTP proxy to global Git config with backup:

```bash
source bin/smart-proxy.sh on --proxy-host 172.31.192.1 --http-port 7897 --git on
```

Restore previously backed up Git proxy settings:

```bash
source bin/smart-proxy.sh restore
```

## Command model

The command set is intentionally small:

- `on` — export proxy environment variables into the current shell
- `off` — unset proxy environment variables from the current shell
- `status` — inspect current environment, saved state, and Git proxy settings
- `doctor` — diagnose WSL presence, profile loading, and host reachability
- `print-env` — print shell exports for use with `eval` or inspection
- `restore` — restore backed up Git proxy configuration from state

## Source vs bash

This distinction is critical:

- Use `source bin/smart-proxy.sh on`, `off`, or `restore` when you want to modify the current shell or perform an explicit restore action
- Use `bash bin/smart-proxy.sh status`, `doctor`, or `print-env` when you only want output

Running `bash bin/smart-proxy.sh on` will not persist changes in your current shell. That is expected shell behavior, not a bug.

## Conservative no_proxy policy

This project intentionally avoids over-claiming `no_proxy` compatibility.

Default profiles prefer:

- `localhost`
- `127.0.0.1`
- `::1`
- Explicit hostnames
- Domain suffixes like `.deepseek.com` when the client supports them

This project does not assume that patterns such as `*.example.com`, `10.*`, `172.*`, or CIDR ranges will behave consistently across all tools.

## Profiles

Current built-in profiles:

- `profiles/minimal.env`
- `profiles/china-api.env`

The project prefers minimal defaults over large built-in bypass lists.

## Intended compatibility

Usually worth testing with:

- `curl`
- `git`
- Shell-based developer workflows
- Some Python CLI and library workflows

Not guaranteed for:

- Browsers
- Docker daemon
- systemd services
- GUI apps
- Any client that ignores proxy environment variables

## Failure philosophy

A request succeeding is not enough evidence that routing happened as intended.

This project aims to distinguish:

- Can WSL reach the Windows-host proxy?
- Are the environment variables set in the current shell?
- Is Git using an explicit proxy override?
- Is a chosen host likely to bypass proxy based on the configured environment?

It avoids claiming true network-path verification unless there is actual evidence.

## Repository layout

```text
wsl2-smart-proxy/
  README.md
  bin/
    smart-proxy.sh
  profiles/
    minimal.env
    china-api.env
  docs/
    design.md
```

## Roadmap

### v0.1

- Stable command structure
- Accurate README and scope
- Real `doctor`, `status`, `print-env`, `on`, `off`, and `restore`
- State directory layout and backup file conventions
- Profile file loading

### v0.2

- Better host candidate detection beyond default gateway
- More structured exit codes
- Optional SOCKS support with separate detection
- Smoke tests and compatibility matrix
- Installation helper

## Design principles

- Be explicit about scope
- Prefer reversible actions
- Default to minimum side effects
- Keep `no_proxy` conservative
- Treat diagnostics as a product feature
- Never fake success

## License

Choose your preferred license before publishing. MIT is a practical default for a utility like this.
