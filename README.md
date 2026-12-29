# nix-config

Nix flake repository for composing hosts, features, and user environments.

## Screenshots

*(It won't be necessary, probably, yeah.)*

## Structure

- `hosts/` — complete machine assemblies
- `profiles/` — shared system profiles
- `features/` — reusable system capabilities
- `users/` — user-level NixOS and Home Manager modules
- `packages/` — local package definitions
- `lib/` — composition and naming helpers
- [AGENTS.md](AGENTS.md) — project goals, architecture, maintenance notes, and agent guidelines

## Host Notes

- [Yuri-Sherbet: Raspberry Pi 4 mainline kernel](hosts/sherbet.md) — official-cache
  kernel verification, Argon ONE support, and first-boot hardware checks.
