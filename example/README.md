# flutter_smart_unused_assets_check example

Demo app that classifies sample assets as **used**, **reference-only**, or **unused**.

```bash
cd example
flutter pub get
flutter run
```

From the package root, scan this example’s assets with the CLI:

```bash
dart run flutter_smart_unused_assets_check \
  --project example \
  --assets assets/images \
  --assets assets/svgs
```
