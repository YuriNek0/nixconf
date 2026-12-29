# AGENTS.md

## Project goals
This personal Nix flake should let Yuri restore a machine and its user environment from Git with minimal manual setup. Keep changes small, reviewable, and scoped to the machines that need them.

- Share behavior through profiles and focused features to prevent drift. Keep hardware and architecture exceptions close to the host.
- Minimize privileges and system-wide defaults. Isolate security choices such as YubiKey support (`features/yubikey.nix`) and review dependency updates regularly.
- Keep architectural decisions, their rationale, and current maintenance notes here. Update the relevant section when changing a convention or resolving a workaround.

## Repo Shape
- This repo is a Nix flake assembled from code. The root `README.md` is a human overview; this file remains the agent execution guide.
- `flake.nix` follows the [dendritic pattern](https://github.com/mightyiam/dendritic). `import-tree` discovers `lib/`, `features/`, `overlays/`, `profiles/`, `hosts/`, and `users/`. Hosts select the modules they need.
- `flake.nix` host assembly flows through `mkHost`, which takes `hostKey`, `hostname`, and `system`.
- NixOS user profiles embed Home Manager so system and user changes can be verified together. `home-manager.nix` also exports standalone CLI profiles under `homeConfigurations`: `yuri@x86` and `yuri@arm` (full), each with `-min` and `-remote` variants.
- flake-parts is still used for `mkFlake`, `easyOverlay`, and `pkgs-by-name`, but not for the `flakeModules.modules` helper because its two-level class model does not fit this repo's nested namespaces cleanly.

## Module Boundaries
- `hosts/*.nix`: assemble whole machines and hold hardware / host-specific settings.
- `profiles/*.nix`: shared NixOS profiles such as `base` and `desktop`.
- `features/*.nix`: reusable NixOS feature modules such as `docker`, `niri`, `stylix`, and `network`.
- `users/yuri/*.nix`: NixOS-side user profile modules for the `yuri` account.
- `users/yuri/home/*.nix`: Home Manager modules imported by the `yuri` user profiles.

## Module Namespacing Is Wiring
- Use real nested namespaces under `flake.modules`.
- NixOS feature modules export `flake.modules.features.<name>`.
- Shared profiles export `flake.modules.profiles.<name>`.
- Hosts export shorthand keys under `flake.modules.hosts.<hostKey>`; keep these separate from `networking.hostName`.
- `nixosConfigurations` uses the hostname as its output key. The module key stays stable across hostname changes.

  | Module key | Hostname | System |
  |---|---|---|
  | `lemonade` | `Yuri-Lemonade` | `x86_64-linux` |
  | `qemu-aarch64` | `Yuri-NixOS-QEMU-AARCH64` | `aarch64-linux` |
  | `sherbet` | `Yuri-Sherbet` | `aarch64-linux` |

- `flake.modules.users` is generic; do not hard-code usernames in lib option declarations.
- User-specific names belong only in `users/<username>/...` files and call sites that intentionally choose a user.
- User NixOS profiles export `flake.modules.users.<username>.profiles.<profile>`.
- Home Manager user modules export `flake.modules.users.<username>.home.<module>`.
- Host-specific Kanshi layouts export `flake.modules.users.<username>.home.kanshiLayouts.<layoutName>`.
- New `flake.modules` namespace option declarations belong in `lib/moduleNamespaces.nix` and should use raw values so module functions are not called during option merging.
- Do not reintroduce prefix-based names like `host-*`, `profile-*`, `user-yuri-*`, or `yuri-*`.

## User selection
- Keep `lib/lib.nix` limited to the existing generic `flake.lib` option; namespace options and user-selection helpers live in `lib/moduleNamespaces.nix`.
- For host modules, prefer `self.lib.getHostUsers self.modules.users [ ... ]` so the host declares which users belong to it once, then bind them by name, for example:

  ```nix
  let
    users = self.lib.getHostUsers self.modules.users [ "yuri" ];
    inherit (users) yuri;
  in {
    imports = ...
      ++ (with yuri.profiles; [ base desktop ])
      ++ (with yuri.kanshiLayouts; [ lemonade ]);
  }
  ```

- Multi-user host example:

  ```nix
  let
    users = self.lib.getHostUsers self.modules.users [ "yuri" "alice" ];
    inherit (users) yuri alice;
  in {
    imports = ...
      ++ (with yuri.profiles; [ base ])
      ++ (with alice.profiles; [ base ]);
  }
  ```

- `self.lib.getUsers self.modules.users` still exists as the lower-level helper for generic namespace selection outside the host-specific pattern.

- For host-level extra Home Manager modules, extend `imports` with wrapper modules, for example:

  ```nix
  imports = ... ++ (with yuri.homeModules; [ ai-tools devtools ]);
  ```

- This host pattern avoids writing `home-manager.users.<name>` directly in host modules.
- User profile modules may still define `username` once and set `home-manager.users.${username}` internally.
- Kanshi layout selection remains explicit through `user.kanshiLayouts`; do not derive it from `config.networking.hostName`.

## Code and package conventions
- Use kebab-case feature filenames such as `qemu-share-fs.nix`. Keep helpers in `lib/` and avoid dependencies between unrelated layers.
- Declare external inputs in `flake.nix`. Put input-specific overrides in dedicated files under `overlays/`. `overlays/common-inputs.nix` exposes shared packages.
- Repo-local packages live in `packages/<name>/package.nix` and are consumed inside modules as `pkgs.local.<name>` because the overlay sets `local = config.packages`.
- `flake.nix` configures both `x86_64-linux` and `aarch64-linux`. Check package availability on each affected architecture.

## Verification
- Start with `nix flake show` to confirm available outputs.
- For a quick host eval, use `nix eval --raw .#nixosConfigurations.Yuri-Lemonade.config.networking.hostName` or `nix eval --raw .#nixosConfigurations.Yuri-NixOS-QEMU-AARCH64.config.networking.hostName`.
- For real host verification, build the affected system directly: `nix build .#nixosConfigurations.<host>.config.system.build.toplevel`.
- Evaluate embedded Home Manager changes through the owning host's `config.home-manager.users.yuri`. For standalone CLI changes, evaluate the affected profile, e.g. `nix eval --raw '.#homeConfigurations."yuri@x86".activationPackage.drvPath'`.
- `nix flake check --no-build` evaluates every host, so it is broader than a focused host/package check.
- During building and verification, avoid accessing files outside this repository when the answer can be derived from tracked Nix files here.
- If generated Nix outputs must be inspected, prefer `/nix/store` before asking for approval to access other external paths.

## Agent Guardrails (Non-Negotiable)
- Never run `nixos-rebuild` commands in this repository.
- Never run `nh` utilities in this repository.
- Never attempt to activate system configuration (no switch/test/boot-style activation flows).
- If a full-system or otherwise sensitive build command is needed, present the exact command and request fresh explicit user approval immediately before execution.

## Maintenance notes
- Mark temporary upstream workarounds with `# FIX: <description with issue URL>` immediately above the block. During cleanup or dependency updates, check the issue and remove the workaround once the pinned dependency includes the fix.
- `hosts/qemu-aarch64.nix` forces `programs.niri.package = lib.mkForce pkgs.niri` because the `niri` flake input only provides `x86_64` builds; do not switch that host back to the overlay package without checking architecture support.
- `features/qemu-share-fs.nix` assumes host UID 501 and GID 20 in `mkQemuShareBindFS`. Check ownership before reusing it on another host and parameterize the mapping if needed.
- Keep frequently changed Niri bindings and window rules in their focused modules under `users/yuri/home/niri/`.
- `profiles/desktop.nix` selects `dms-greeter`. Verify YubiKey login when changing the greeter; compatibility previously required `regreet`.
