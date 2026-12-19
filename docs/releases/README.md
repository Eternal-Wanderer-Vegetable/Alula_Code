# Release workflow

GitHub Actions packages the Flutter desktop bundle and the Rust editor core for Windows x64, Linux x64, Linux ARM64, macOS Apple Silicon, and macOS Intel. A pull request touching the release workflow or these release notes also builds and smoke-tests the archives.

1. Update `app/pubspec.yaml` to the intended version and merge it into the default branch. Use a commit that passed CI.
2. For a preview, push an annotated tag `vX.Y.Z-preview` or `vX.Y.Z-preview.N` on that commit. For example, with app version `0.2.0`:

   ```bash
   git fetch origin main
   git tag -a v0.2.0-preview origin/main -m "Alula Code 0.2.0 Preview"
   git push origin refs/tags/v0.2.0-preview
   ```

3. The [Release workflow](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/workflows/release.yml) verifies the source commit and version. Each runner launches the extracted archive and checks that the application window and bundled Rust core load. After each package passes, the publish job uploads all five archives and `SHA256SUMS.txt` to [GitHub Releases](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/releases).
4. Add `docs/releases/<tag>.md` before tagging if the release needs custom notes. Otherwise GitHub generates them. A preview tag publishes a pre-release. A plain `vX.Y.Z` tag publishes a regular release, subject to the [project milestone criteria](../03-里程碑计划与验收标准.md#n3-完整复刻的最终出口).

The preview archives are portable packages. Windows uses a ZIP and the Visual C++ x64 runtime. Linux uses a `tar.gz` and needs GTK 3 and libmpv at runtime. macOS uses a ZIP containing an ad hoc signed `alula_app.app`. Developer ID signing and Apple notarization are pending.

## Build macOS archives for an existing release

Run the Release workflow manually on the default branch and provide the existing tag as `source_tag`:

```bash
gh workflow run release.yml --ref main -f source_tag=v0.1.0-preview
```

The workflow checks out that exact tagged commit and uploads the two tested macOS archives to the Actions run. Verify the archives and their SHA-256 values before attaching them to the existing GitHub Release. For a backfill, publish a separate `SHA256SUMS-macos.txt`. New tag releases have a single SHA-256 manifest.
