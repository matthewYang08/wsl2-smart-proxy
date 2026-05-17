# Design notes for wsl2-smart-proxy

## Goal

Build a shell-level proxy environment manager for WSL2 that is explicit, reversible, and honest about its scope.

## Non-goals

- System-wide transparent routing
- Automatic geographic traffic classification
- Browser proxy management
- Editing Clash rules or Windows proxy application settings

## Core model

The project manages proxy-related environment variables for the current shell only.

Primary variables:
- http_proxy
- https_proxy
- HTTP_PROXY
- HTTPS_PROXY
- no_proxy
- NO_PROXY

Optional future variable:
- all_proxy / ALL_PROXY, only if SOCKS is separately detected and clearly supported

## Command model

Commands that must be sourced:
- on
- off
- restore

Commands that may be executed normally:
- status
- doctor
- print-env

Reason: shell variables exported in a subprocess do not persist back into the parent shell.

## Safety principles

1. Minimum side effects
- Do not modify global Git config unless the user explicitly asks for it.

2. Conservative no_proxy defaults
- Prefer localhost, 127.0.0.1, ::1, explicit hosts, and carefully chosen domain suffixes.
- Do not promise portable support for wildcard or CIDR forms.

3. No fake success
- Successful HTTP requests do not automatically prove that routing happened as intended.

4. Reversible state
- Persist backup state in the user config directory.
- Support restore for Git proxy state.

## State design

Implemented state file:
- $XDG_CONFIG_HOME/wsl2-smart-proxy/state.env
- fallback: ~/.config/wsl2-smart-proxy/state.env

Saved fields:
- SP_STATE_PREVIOUS_GIT_HTTP_PROXY
- SP_STATE_PREVIOUS_GIT_HTTPS_PROXY
- SP_STATE_PROFILE
- SP_STATE_PROXY_HOST
- SP_STATE_HTTP_PORT
- SP_STATE_SOCKS_PORT
- SP_STATE_NO_PROXY
- SP_STATE_GIT_MODE

The saved state intentionally uses SP_STATE_* names so loading state does not clobber current command-line selections.

## Profiles

Implemented profile files:
- profiles/minimal.env
- profiles/china-api.env

Each profile file defines:
- SMART_PROXY_PROFILE_NO_PROXY

Current defaults stay intentionally small.

## Doctor responsibilities

Implemented checks:
- whether the environment looks like WSL
- default gateway candidate
- selected profile and whether its profile file exists
- selected proxy host and HTTP port
- whether the selected HTTP endpoint is reachable over TCP from WSL
- current global Git proxy settings
- whether saved state exists

Doctor emits actionable failure reasons instead of only pass/fail.

## Connectivity model

Current validation is deliberately modest:
- it proves whether WSL can open a TCP connection to the selected host and port
- it does not claim that the endpoint is definitively an HTTP proxy
- it does not claim full path verification for arbitrary clients

This is enough to prevent obvious fake-success scenarios while keeping the implementation simple and honest.

## Current implementation status

Completed in the prototype:
- stable command structure
- profile file loading
- state persistence helpers
- Git proxy backup and restore implementation
- TCP connectivity checks

Still deferred:
- richer host candidate discovery
- optional SOCKS detection and separate SOCKS configuration
- smoke tests and compatibility notes
- installation helper

## Testing direction

At minimum, test:
- script syntax
- sourced vs executed behavior
- print-env output shape
- status output with unset variables
- doctor output in reachable and unreachable host scenarios
- on/off state persistence
- Git backup/apply/restore in an isolated HOME

## Publishing posture

The project should be presented as a reliable engineering utility, not as a "magic smart routing" hack.
