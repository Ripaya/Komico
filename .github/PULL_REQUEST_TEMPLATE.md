## Summary
<!-- Describe the change and link any related issue -->

## Scope
- [ ] `app/` (Flutter client: `ripe.komara` / `ripe.komara.clean`)
- [ ] `edge-python/` (Cloudflare Python Worker + D1)
- [ ] `.github/workflows/` (CI / daily D1 snapshot)

## Verification Checklist
- [ ] Zero Node.js dependencies introduced
- [ ] Clean default state preserved (zero pre-installed extension repos)
- [ ] Strict 4-tab navigation preserved (`Home`, `Shelf`, `Browse`, `Settings`)
- [ ] Incognito privacy isolation verified (zero history / tracker / social writes)
- [ ] `python3 -m unittest discover -s edge-python/tests -v` passes
- [ ] `flutter analyze`, `flutter test`, and `flutter build apk --debug` (`github` + `playstore`) pass
