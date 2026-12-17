# job_radar_popup

Flutter Web UI for Job Radar: the toolbar popup (`index.html`) and the
options page (`index.html#/settings`).

- `lib/data/` – `ExtensionApi` (storage, worker messages, tabs, permissions)
  and `RadarRepository`. `lib/platform/` implements it over `chrome.*`.
- `lib/features/jobs`, `lib/features/settings` – one bloc + views each.
- `lib/app/strings.dart`, `lib/app/theme.dart` – all text and colours.
- `web/` – CSP-safe shell: no inline scripts, native skeleton until the
  first Flutter frame.

Outside an extension (`flutter run -d chrome`) the app uses an in-memory
demo backend (`lib/data/demo_data.dart`).

```
flutter test
flutter build web --release --no-web-resources-cdn --base-href /popup/
```
