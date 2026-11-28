# Provenance: tlania-storage

Not legal advice. Facts are taken from the local clone; unknown values are NOASSERTION.

| Item | Value | Evidence |
|---|---|---|
| Upstream project | IssabelFoundation/storage (https://github.com/IssabelFoundation/storage) | tlania-distro `docs/legal/PROVENANCE.md` section 2. The clone has no upstream remote, so the link is not verifiable offline; NOASSERTION beyond that record |
| Local remote | https://github.com/tlaniapbx/tlania-storage.git | `git remote -v` |
| Upstream branch | NOASSERTION | not derivable offline |
| Fork-point commit | NOASSERTION | not derivable offline; history was rewritten once (filter-repo), so dates are indicative |
| First local commit | 2018-12-01 (52 commits in this clone) | `git log --reverse` |
| Original license | By file header text: Elastix/Issabel notice "subject to the General Public License (GPL) Version 2" (6 files, read as GPL-2.0-only per S19); the remaining files carry no statement | file headers; `REUSE.toml` |
| Repository `LICENSE` file | GPL version 3 (29 June 2007), kept unchanged | `LICENSE` |

Tlania changes: Debian 13 packaging (`debian/`), CI (`.github/`), regression tests (`tests/`), the
mechanical Issabel-to-Tlania rename, Spanish translations of the module pages and bug fixes, made by
Evert Daniel Romero Garrido <tlaniapbx@gmail.com>; the modified files carry a `Modifications Copyright (C) 2026`
block. Original notices are preserved.
