# R Multi-Version Installation & Setup Summary (R 4.5.3 & R 4.6.2)

## Overview

This document summarizes the installation and configuration of **R 4.5.3** alongside **R 4.6.2** on Ubuntu 24.04 (Noble), managed seamlessly via **`rig` (The R Installation Manager)** in user mode without requiring `sudo` privileges.

---

## 1. Installed Versions & Locations

| Component | Version | Installation Path | Executable Link |
| :--- | :--- | :--- | :--- |
| **R (Default)** | `4.6.2` | `~/.local/share/rig/r/4.6.2` | `~/.local/bin/R` / `~/.local/bin/R-4.6.2` / `~/.local/bin/R-4.6` |
| **R (Secondary)** | `4.5.3` | `~/.local/share/rig/r/4.5.3` | `~/.local/bin/R-4.5.3` / `~/.local/bin/R-4.5` |
| **Rscript** | Dual | Linked to current active default | `~/.local/bin/Rscript`, `Rscript-4.5.3`, `Rscript-4.6.2` |
| **Rig Manager** | `0.11.1` | `~/.local/bin/rig-real` | `~/.local/bin/rig` (user-mode wrapper) |

---

## 2. Actions Performed

### Step 1: `rig` Installation & Configuration
- Downloaded and installed `rig` v0.11.1 into `~/.local/bin`.
- Created a wrapper script at `~/.local/bin/rig` ensuring `RIG_MODE=user` by default.
- Added `export RIG_MODE=user` to `~/.bashrc`.

### Step 2: R 4.5.3 Installation
- Executed `rig add --user 4.5.3`.
- Installed precompiled standalone R 4.5.3 binary runtime, fontconfig fonts, SSL CA certificates, and the `pak` package manager.
- Preserved existing user library access (`~/R/x86_64-pc-linux-gnu-library/4.5`).

### Step 3: R 4.6.2 Installation & Default Configuration
- Executed `rig add --user 4.6`.
- Set default active version to R 4.6.2 via `rig default 4.6.2`.
- Verified execution:
  - `R-4.5.3 --version` -> `R version 4.5.3 (2026-03-11)`
  - `R-4.6.2 --version` -> `R version 4.6.2 (2026-10-29)`
  - `R --version` -> `R version 4.6.2 (2026-10-29)`

### Step 4: Convenience Symlinks Created in `~/.local/bin`
The following shortcuts were linked for fast command-line switching:
- `R-4.5` & `R-4.5.3`
- `R-4.6` & `R-4.6.2`
- `Rscript-4.5` & `Rscript-4.5.3`
- `Rscript-4.6` & `Rscript-4.6.2`

### Step 5: Application Code Updates (`main.js`)
Updated [main.js](file:///home/mamou/Desktop/v3/main.js):
1. **Startup Environment**:
   - Automatically prepends `~/.local/bin` to `process.env.PATH` if not already present.
   - Sets `process.env.RIG_MODE = 'user'` at startup.
2. **`getInstalledRVersions`**:
   - Queries `rig list --json` with `RIG_MODE=user`, with a fallback to `['list', '--user', '--json']`.
   - Populates installed versions (`4.6.2` and `4.5.3`) with their respective `R` and `Rscript` absolute paths.
   - Preserves system R detection if applicable.
3. **`setSelectedRVersion`**:
   - When a version is selected via the app's top-bar UI, `rig default <version>` is automatically invoked so that terminal and GUI environments stay in sync.

---

## 3. How to Use & Switch Versions

### From the Graphical App (Top Bar)
1. In the IDE header, click the **R [version]** button.
2. Select either **R 4.6.2** or **R 4.5.3** from the dropdown menu.
3. The app immediately routes all analysis workers, preflight checks, and console sessions to the chosen version.

### From the Terminal

- **Check installed versions**:
  ```bash
  rig list
  ```

- **Switch global default version**:
  ```bash
  rig default 4.5.3
  # or
  rig default 4.6.2
  ```

- **Run specific version directly**:
  ```bash
  R-4.5.3
  R-4.6.2
  Rscript-4.5.3 script.R
  Rscript-4.6.2 script.R
  ```

---

## 4. Verification Tests Executed

- `R --slave -e 'cat("R 4.6.2 OK\n")'` -> Passed.
- `R-4.5.3 --slave -e 'cat("R 4.5.3 OK\n")'` -> Passed.
- `node --check main.js` -> Passed (syntax clean).
- Electron dev environment running smoothly.
