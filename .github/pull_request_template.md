## Summary

<!-- What changed and why, in one paragraph. Link the issue if there is one. -->

## Test plan

- [ ] `nix fmt` leaves no diff
- [ ] `nix flake check` passes (formatting + VM tests)
- [ ] Every affected host evaluates (`nix eval --raw .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath`)
- [ ] Activated on the real machine (`nh os switch`), and the changed behavior works
- [ ] Kernel or sleep change: `systemctl hibernate` and suspend-then-hibernate tested
- [ ] `CHANGELOG.md` updated
- [ ] `CLAUDE.md` / `README.md` / `INSTALL.md` updated if an option, component, or command changed
- [ ] No secrets, no unrelated formatting churn

## Risks / rollback

<!-- What could go wrong, and how to revert (`sudo nixos-rebuild --rollback switch` + `git revert`). -->
