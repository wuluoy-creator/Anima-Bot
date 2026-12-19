# Anima-Bot Flutter app

The app targets Android and Windows. FVM installs the Flutter fork pinned in
`.fvmrc` at `.fvm/flutter_sdk`. Use that SDK for app commands and configure your
IDE to use the same path.

From `apps/flutter/app`:

```powershell
fvm install --skip-pub-get
fvm flutter pub get --enforce-lockfile
fvm flutter analyze
```
