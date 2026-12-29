# MyLife OS 0.1.0
One App. One Life. Complete Control.

## Status
**Not yet compiled or run.** It was written without a Flutter SDK. The CI
workflow is the first real build; `python3 tools/verify.py` checks only the
schema SQL and translation keys.

| Area | State |
|---|---|
| Navigation, light/dark theme, English/Sinhala/Japanese | Written |
| Tasks: add, edit, delete, complete, priority, category, due date, search, filter | Written |
| Dashboard: date, time, greeting, pending, overdue, today | Written |
| Theme and language settings | Written |
| Events, calendar views, recurring tasks, reminders, dashboard customisation | Not built |
| Authentication, app lock, encryption, backup, export | Not built |
| All other modules | Placeholder marked "Not built yet" |

Task data is stored **unencrypted** in the app's private storage. Do not enter
identity numbers or other secrets. Sinhala and Japanese wording needs review by
a native reader.

## Build on GitHub
1. Put these files at the root of a repository, including the `.github` folder.
2. Open Actions, then the `build` run.
3. Download the `mylife-os-debug-apk` artifact and install the APK.

This is a debug build. CI runners create a new debug key each time, so a newer
APK may require uninstalling the old one, **which erases its data**. A stable
release key (kept in GitHub Secrets) fixes this and is needed before real use.

## Build locally (Flutter 3.44)
    flutter create --platforms=android --org com.mylifeos --project-name mylife_os .
    rm test/widget_test.dart
    flutter pub get
    dart run build_runner build
    flutter test
    flutter run

For a local build, also set `android:allowBackup="false"` in the manifest.

## Using the app
Planner > Add task. Tap a task to edit or delete it. Change theme and language
under More > Settings.
