# 🪟 freshwindows

A PowerShell script to automate the setup of a clean Windows installation.  
Installs essential tools, applies system tweaks, configures development environments, and sets up VS Code.

---

## ⚙️ What This Script Does

- Runs an external Windows activation script automatically
- Removes bloatware
- Installs:
  - Chocolatey & Winget
  - Browsers, dev tools, virtualization tools
  - Python (via pyenv) and Node.js
  - Docker CLI, Git, Go, and more
- Applies:
  - Windows settings (dark mode, hidden files, etc.)
  - PowerShell 7 with Oh My Posh prompt
  - VS Code with custom settings

---

## 🚀 How to Use (from a fresh Windows install)

1. Review the script and the external scripts it downloads. They run with administrator privileges and can change system settings or remove software.
2. Open **PowerShell as Administrator**
3. Run this one-liner:

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force
irm https://raw.githubusercontent.com/ninizyzz/freshwindows/main/setup.ps1 | iex
```

## Tests

Run `pwsh -NoProfile -File ./tests/setup.tests.ps1` to exercise the setup logic with mocked external commands. The tests do not install software or execute the downloaded scripts; a Windows end-to-end test is still needed.
