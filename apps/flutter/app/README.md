# Anima-Bot Flutter app

The app targets Android and Windows. Prepare the pinned Flutter SDK as described
in the [build instructions](../../../BUILDING.md#local-build-tools), then point
your IDE at `.fvm/flutter_sdk`.

From `apps/flutter/app` on Windows:

```powershell
& ./.fvm/flutter_sdk/bin/flutter.bat pub get --enforce-lockfile
& ./.fvm/flutter_sdk/bin/flutter.bat analyze
```
