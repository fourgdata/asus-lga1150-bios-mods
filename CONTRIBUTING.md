# Contributing

The most useful thing you can add is a **board report**: you tried a mod on a real board and wrote down what happened, good or bad.

## Board reports

1. Copy [boards/_template.md](boards/_template.md) to `boards/<board-name>.md` (e.g. `boards/z97-a.md`).
2. Fill it in: BIOS version, CPU, which mod, how you flashed it, the result.
3. Add the output of `scripts/check-image.ps1` on your dump. **Remove your MAC address and serial numbers first.**
4. Open a pull request, or use the "Board report" issue form if you don't use git.

A board is only marked **tested** in [docs/compatibility.md](docs/compatibility.md) once a report confirms it.

## Scripts and docs

- Scripts must run in Windows PowerShell 5.1, with no extra modules.
- Run `tests\run-tests.ps1` before sending script changes. All tests must pass. Add a test for new behaviour.
- Docs: short sentences, and a source for every board-specific claim.

## Never commit

- Asus BIOS files or full dumps (`.CAP`, `.bin`, `.rom`). `.gitignore` blocks them.
- Your MAC address, serial numbers or UUID.
