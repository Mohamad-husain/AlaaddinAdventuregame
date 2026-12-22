# Release and website publishing

This covers how the downloadable builds and the landing page are produced and published. The
game ZIPs are **GitHub Release assets**; they are never committed to Git. The landing page lives
in `site/` and is deployed to GitHub Pages by `.github/workflows/pages.yml`.

## 1. Build the release ZIPs (Windows PC)

Requirements:

- Godot **4.7.2 Standard** and the official **4.7.2 export templates**
  (`Godot_v4.7.2-stable_export_templates.tpz` from the official `godot-builds` release, installed to
  `%APPDATA%\Godot\export_templates\4.7.2.stable`).
- NobodyWho **13.0.0** native libraries in `addons/nobodywho/`. `Run_Game.bat`/`setup.ps1` installs
  the Windows DLL. For macOS also copy `libnobodywho-godot-x86_64-apple-darwin-release.dylib` and
  `libnobodywho-godot-aarch64-apple-darwin-release.dylib` from the official release ZIP
  (`nobodywho-godot-nobodywho-godot-v13.0.0.zip`). These libraries are gitignored.
- Python 3 (any recent version) for the packaging script.

```powershell
powershell -ExecutionPolicy Bypass -File tools\release\build_release.ps1 `
  -Godot "C:\Program Files\Godot_v4.7.2-stable_win64_console.exe" -Python "C:\path\to\python.exe"
```

This exports both presets (`Windows Desktop`, `macOS`) into `exports/` and assembles:

| File | Contents |
|---|---|
| `dist/Aladdin_Battle_of_Agrabah_Windows_x64.zip` | `AladdinBattleOfAgrabah.exe` + `.pck`, NobodyWho DLL, `Play_With_Voice.bat` + `voice/` (launcher and local speech service sources), `README.txt`, `LICENSES/` |
| `dist/Aladdin_Battle_of_Agrabah_macOS.zip` | Universal `.app` (ad-hoc signed by Godot's built-in signer, both NobodyWho dylibs in `Contents/Frameworks`), `Start with Voice.command` (mode 0755), `voice/service`, `README.txt`, `LICENSES/` |
| `dist/SHA256SUMS.txt` | SHA-256 of both ZIPs |

Neither ZIP contains the language model, Python environments, `backend/.env`, tests, tools, or caches.
The model downloads on first launch into the user's data folder (`user://models`).

## 2. Publish the GitHub Release (repository owner or a collaborator with write access)

GitHub release assets may be up to 2 GiB each; both ZIPs are far below that.

Web UI: **Releases → Draft a new release → tag `v1.0.0` (target `master`) → title
"Aladdin: Battle of Agrabah v1.0.0"**. Paste the release notes
(`tools/release/RELEASE_NOTES_v1.0.0.md`), attach the three files from `dist/`, and publish.

Or with the GitHub CLI:

```powershell
gh release create v1.0.0 dist\Aladdin_Battle_of_Agrabah_Windows_x64.zip dist\Aladdin_Battle_of_Agrabah_macOS.zip dist\SHA256SUMS.txt `
  --repo Mohamad-husain/AlaaddinAdventuregame --target master `
  --title "Aladdin: Battle of Agrabah v1.0.0" --notes-file tools\release\RELEASE_NOTES_v1.0.0.md
```

The website's download buttons point to
`https://github.com/Mohamad-husain/AlaaddinAdventuregame/releases/download/v1.0.0/<file>`, so the
tag and file names must match exactly.

## 3. Enable GitHub Pages (repository owner, once)

1. Merge the branch containing `site/` and `.github/workflows/pages.yml` into `master`.
2. **Settings → Pages → Build and deployment → Source: GitHub Actions.**
3. Run **Actions → Deploy landing page → Run workflow** (or push a change under `site/`).
4. The site is served at `https://mohamad-husain.github.io/AlaaddinAdventuregame/`. All asset paths
   are relative, so it works under the repository subpath.

## 4. Verify

- Open both download URLs and check that the sizes and SHA-256 values match `SHA256SUMS.txt`.
- Open the Pages URL on a desktop and a phone and play both videos.

## 5. Preview the site locally

Double-click `Preview_Website.bat` in the repository root (or run
`python tools/preview/serve_site.py --open`). It serves `site/` on `http://127.0.0.1:8080/` (the
next free port if 8080 is busy) and opens it in your default browser.

Before the GitHub release exists, the download buttons would show GitHub's "Not Found" page. The
preview server therefore also serves exactly three files from `dist/` (both ZIPs and
`SHA256SUMS.txt`) under `/downloads/`, and publishes `/local-release.json`. Only when that file
exists, on `127.0.0.1` or `localhost`, does `main.js` point the download links at the local
copies and show a small "Local preview" notice. The published site has no such file, so its
GitHub Releases links never change. The server listens on 127.0.0.1 only and refuses dotfiles,
directory listings and anything outside `site/` and those three files.

## 6. Re-record the website videos (optional)

`tools/media/record_demo.gd` drives the real game scenes under Godot's Movie Maker. Player 1 is
the game's own `BotController`; captions are added on screen. See the header of that file for the
commands. The AI demo needs the verified local model installed; start the local voice service
first (and pass `--voice-port=N` after `--`) if the Genie panel should show voice as ready. The
recording hides only the model file name in the Genie side panel. Encode the AVI output to H.264 MP4
with ffmpeg (`-crf 27/28 -movflags +faststart`) into `site/assets/video/`.
