# Release and website publishing

This covers how the downloadable builds and the landing page are produced and published. The
game ZIPs are **GitHub Release assets**; they are never committed to Git. The landing page lives
in `site/` and is deployed to GitHub Pages by `.github/workflows/pages.yml`.

## 1. Build the release ZIPs

Since v1.0.1 both ZIPs contain a self-contained voice runtime (the `backend/` service built with
PyInstaller), so players need no Python, launcher or terminal. Each platform's runtime must be
built on that platform: Windows on a Windows PC, macOS on GitHub's macOS runners.

### Windows (Windows PC)

Requirements:

- Godot **4.7.2 Standard** and the official **4.7.2 export templates**
  (`Godot_v4.7.2-stable_export_templates.tpz` from the official `godot-builds` release, installed to
  `%APPDATA%\Godot\export_templates\4.7.2.stable`).
- The NobodyWho **13.0.0** Windows DLL in `addons/nobodywho/` (`Run_Game.bat`/`setup.ps1` installs it).
- CPython **3.12** to build the voice runtime (pinned in `tools/release/voice/requirements-*.txt`).

```powershell
powershell -ExecutionPolicy Bypass -File tools\release\build_release.ps1 `
  -Godot "C:\Program Files\Godot_v4.7.2-stable_win64_console.exe" -Python "C:\path\to\python.exe"
```

It builds `build/voice-runtime/dist/genie-voice/` (and runs its `--self-test`), exports the
`Windows Desktop` preset into `exports/windows/` and writes `dist/v<version>/`:

| File | Contents |
|---|---|
| `Aladdin_Battle_of_Agrabah_Windows_x64.zip` | `AladdinBattleOfAgrabah.exe` + `.pck`, NobodyWho DLL, `voice/genie-voice/` (native voice runtime), `README.txt`, `LICENSES/` (incl. `voice-runtime/`) |
| `SHA256SUMS.txt` | SHA-256 of the ZIPs in the folder |

### macOS (GitHub Actions)

`.github/workflows/macos-release.yml` runs on a push to `automatic-voice-runtime` or by hand
(**Actions → macOS release build → Run workflow**). It only produces workflow artifacts; it never
creates a release or deploys anything.

1. `voice-runtime` (matrix `macos-15` arm64, `macos-15-intel` x86_64): backend tests, native
   PyInstaller build, architecture and minimum-macOS checks, real transcription of `say` samples.
2. `package`: Godot 4.7.2 + templates and the NobodyWho dylibs (all checksum-pinned), Universal
   export, `tools/release/macos/package_macos.py` inserts both runtimes, ad-hoc signs (microphone
   entitlement), verifies and zips.
3. `validate` (both architectures): `tools/release/macos/validate_macos.sh` runs the packaged app:
   first launch with model downloads, voice transcription, offline relaunch, repeated starts,
   crash recovery.

Download the `macos-release` artifact and add it next to the Windows ZIP:

```powershell
python -I tools\release\package_release.py --project . --version 1.0.1 `
  --mac-package <artifact>\Aladdin_Battle_of_Agrabah_macOS.zip --out dist\v1.0.1
python -I tools\release\update_site_release.py --version 1.0.1 --dist dist\v1.0.1 `
  --mac-info <artifact>\macos-release-info.json
```

The second command writes the real sizes, checksums, minimum macOS versions and `v1.0.1` links into
`site/index.html` and `tools/release/RELEASE_NOTES_v1.0.1.md`.

Neither ZIP contains the models, Python environments, `backend/.env`, tests, tools or caches. On
first launch the game downloads the speech model (486 MB) into `user://voice/models` and then the
Genie model (1.12 GB) into `user://models`.

## 2. Publish the GitHub Release (repository owner or a collaborator with write access)

Publish only when **both** ZIPs are built and validated. GitHub release assets may be up to 2 GiB
each. Leave the previous release (`v1.0.0`) in place.

Web UI: **Releases → Draft a new release → tag `v1.0.1` (target `master`) → title
"Aladdin: Battle of Agrabah v1.0.1"**. Paste `tools/release/RELEASE_NOTES_v1.0.1.md`, attach the
three files from `dist/v1.0.1/`, and publish.

Or with the GitHub CLI:

```powershell
gh release create v1.0.1 dist\v1.0.1\Aladdin_Battle_of_Agrabah_Windows_x64.zip dist\v1.0.1\Aladdin_Battle_of_Agrabah_macOS.zip dist\v1.0.1\SHA256SUMS.txt `
  --repo Mohamad-husain/AlaaddinAdventuregame --target master `
  --title "Aladdin: Battle of Agrabah v1.0.1" --notes-file tools\release\RELEASE_NOTES_v1.0.1.md
```

The website's download buttons point to
`https://github.com/Mohamad-husain/AlaaddinAdventuregame/releases/download/v1.0.1/<file>`, so the
tag and file names must match exactly. Deploy the updated site only after the release is published.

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
