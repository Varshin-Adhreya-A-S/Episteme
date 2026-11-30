# Episteme

**Personalized news. Scheduled delivery. Local storage.**

Episteme is a single-user Android application built with Flutter and Dart that collects news from user-selected sources, filters it according to chosen topics, and generates concise AI-assisted news snapshots. It is designed to help users stay informed without continuously browsing multiple news platforms or consuming an endless news feed.

The name *Episteme* comes from an Ancient Greek philosophical term referring to justified, intellectually certain knowledge or understanding.

## Problem Statement

Manually searching multiple news platforms is time-consuming and repetitive. General news feeds often contain information that is irrelevant to a user's interests, making it difficult to remain informed without experiencing information overload or news fatigue.

## Proposed Solution

Episteme lets users define their preferred news sources, domains, collection intervals, daily report times and maximum number of snapshots. The application collects news automatically, uses a selected AI service to filter and summarize relevant articles, and delivers the resulting snapshots at the configured report time. Users retain control over their data and its storage location. No shared application server or user account is required.

## Features

- **Personalized news:** Select one or more of ten domains — Economics, Finance, Technology, AI, Science, Health, World, Politics, Medicine and Culture.
- **News source selection:** 264 built-in source entries (12 original international sources and 252 Indian or India-focused candidates), with search, category/language filtering and custom HTTPS RSS/Atom feeds.
- **Automatic collection:** Configure intervals in minutes, hours or days, with background scheduling through WorkManager.
- **Scheduled reports:** Set a daily report time using separate hour and minute controls and AM/PM selection.
- **AI-assisted processing:** Filter collected news and generate short summaries using the selected AI provider and model.
- **Controlled news consumption:** Limit each configuration to 1–20 snapshots per report.
- **Snapshot management:** View, bookmark, edit and delete snapshots, and open source links. Each snapshot includes a headline, summary, timestamp, source and domain.
- **Configuration management:** Create, edit, enable, disable and delete independent news configurations.
- **Search monitoring:** View start and completion timestamps, actual duration, status and next scheduled search.
- **Local notifications:** Receive notifications when collection starts, completes, a report is ready or an error occurs.
- **Quota handling:** Reduce duplicate processing, limit AI request size, defer searches during rate-limit cooldowns and retry transient service errors.
- **User-selected storage:** Choose and change a local directory using the Android system folder picker, with verified data migration and no silent fallback to another location.
- **Settings:** Manage API credentials, models, notifications, appearance and local data. The original dark-and-gold interface is retained, with a light-mode option.

## Application Screens

| Screen | Purpose |
| --- | --- |
| Today | View delivered news snapshots and collection status. |
| Saved | Access bookmarked snapshots for later reading. |
| Configs | Create and manage news configurations and monitor scheduled searches. |
| Settings | Manage AI providers, model selection, notifications, appearance and storage. |

## Supported AI Providers

| Provider | Selection |
| --- | --- |
| Google Gemini | Automatic detection for recognizable keys or manual selection |
| OpenAI | Automatic detection for recognizable keys or manual selection |
| Anthropic Claude | Automatic detection for recognizable keys or manual selection |
| Groq | Automatic detection for recognizable keys or manual selection |
| OpenRouter | Automatic detection for recognizable keys or manual selection |
| DeepSeek | Manual provider selection when ambiguous |
| Mistral AI | Manual provider selection when ambiguous |
| xAI (Grok) | Automatic detection for recognizable keys or manual selection |
| Custom OpenAI-compatible service | Manual selection and trusted HTTPS base URL |

The application retrieves the models available from the selected provider and prefers suitable lightweight models when possible. An API key alone cannot uniquely identify every provider or model. A listed model is not necessarily available under a user's free-tier quota. API credentials and article text are sent only to the configured AI service for the relevant operation; use trusted endpoints. Provider charges and usage limits may apply.

## Technology Stack

| Component | Technology |
| --- | --- |
| Mobile platform | Android |
| Application framework | Flutter |
| Programming languages | Dart, Java (native storage plugin) |
| User interface | Material UI (`material_ui`), Material Design |
| State management | Provider |
| News collection | RSS/Atom, HTTP, XML |
| AI integration | Provider-specific REST APIs and OpenAI-compatible APIs |
| Database operations | SQLite and Drift (in-memory working database) |
| Persistent data | Checksummed JSON generations in a user-selected directory |
| Folder access | Android Storage Access Framework (SAF) |
| Secure credentials | Flutter Secure Storage |
| Background scheduling | WorkManager |
| Notifications | Flutter Local Notifications |
| External links | URL Launcher |
| Testing | Flutter Test and Integration Test tooling |
| Development tools | VS Code / Android Studio, Git and GitHub |

## How It Works

```mermaid
flowchart TD
    A[Select storage folder and configure AI provider] --> B[Create news configuration]
    B --> C[Scheduled collection becomes due]
    C --> D[Fetch RSS or Atom articles]
    D --> E[Remove duplicates and limit candidates]
    E --> F[AI filtering and summarization]
    F --> G[Store snapshots in selected folder]
    G --> H[Release snapshots when daily report is due]
    H --> I[View or save snapshots]
```

Searches and report delivery are separate operations. For example, with a five-minute collection interval, a search starting at 11:09:04 may complete at 11:09:17. Its next scheduled start is 11:14:04, subject to scheduling and quota restrictions. The search does not need to run for five minutes. Snapshots become visible when the configured report is released.

## Project Structure

```text
episteme_v1/
├── android/
│   └── app/src/main/
│       ├── AndroidManifest.xml
│       └── res/
│           ├── drawable/ic_episteme_notification.xml
│           └── raw/episteme_keep.xml
├── lib/
│   └── main.dart
├── plugins/
│   └── episteme_storage/
│       ├── android/
│       │   ├── build.gradle
│       │   └── src/main/
│       │       ├── AndroidManifest.xml
│       │       └── java/com/episteme/storage/
│       │           └── EpistemeStoragePlugin.java
│       ├── lib/episteme_storage.dart
│       └── pubspec.yaml
├── test/
│   ├── scheduling_test.dart
│   └── storage_and_quota_test.dart
├── Indian_News_Catalogue.csv
├── pubspec.yaml
└── README.md
```

The catalogue CSV is a reference file; the built-in news catalogue is embedded in `main.dart` and does not require the CSV as a Flutter asset. The structure above shows the relevant project files, not every Flutter-generated platform file.

## Getting Started

### Prerequisites

- Flutter SDK compatible with Dart 3.13 or newer (below Dart 4.0), as specified in the current project's `pubspec.yaml`.
- Android SDK and a compatible JDK/Gradle setup. The included storage plugin targets compile SDK 36, minimum SDK 23 and Java 17 compatibility.
- An Android device with Developer Options and USB debugging enabled for development.
- Internet access for news retrieval and AI processing.
- A valid API key for a supported AI provider, with generation access to a compatible model.

Check your environment:

```bash
flutter doctor
flutter devices
```

### Installation

Use the existing Flutter project and copy the Android update files into their corresponding directories. The update ZIP is a source overlay, not a standalone APK or a complete generated Flutter project. Back up existing project files and important application data before applying the update.

Keep the existing dependency versions in `pubspec.yaml` and ensure the local storage plugin is declared under `dependencies`:

```yaml
episteme_storage:
  path: plugins/episteme_storage
```

Ensure `android/app/src/main/AndroidManifest.xml` declares the following permissions outside the `application` element:

```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
```

The current notification implementation uses the named-argument API of `flutter_local_notifications` 23.x. Keep the notification icon and resource-shrinking keep file in their supplied Android resource directories.

Run these commands from the project root:

```bash
flutter pub get
dart fix --apply --code=curly_braces_in_flow_control_structures
dart format lib test
flutter analyze
flutter test
flutter run
```

A full normal run is required after adding the native storage plugin or editing Android resources. `flutter clean` is not required for routine development. Use hot reload (`r`) for ordinary Dart changes and hot restart (`R`) for changes that require Dart initialization to run again.

### First Launch

1. Select a dedicated local directory, such as `Documents/Episteme`, using the Android folder picker.
2. Open **Settings → AI API Key → Edit** and enter your API key.
3. Confirm the detected provider or choose it manually, then save the key.
4. Verify the selected model under **Settings → Model → Change** and confirm that it has generation quota with the provider.
5. Open **Configs → New**, enter a name, select domains and news sources, and configure the collection interval, report time and snapshot limit.
6. Save and enable the configuration. Wait for a due search and report delivery.
7. View the delivered snapshots in **Today** and bookmark important ones in **Saved**.
8. Grant Android notification permission when prompted if you want local notifications.

### Build an Android APK

After verifying the application on a device:

```bash
flutter build apk --release
```

The standard output path is:

```text
build/app/outputs/flutter-apk/app-release.apk
```

No Windows installer or `setup.exe` is required for the mobile application.

## Storage and Privacy

The application uses Android's Storage Access Framework to obtain persistent access to a user-selected local folder. Since a SAF document URI is not a normal SQLite filesystem path, the app performs database operations with SQLite/Drift in memory and saves checksummed logical data exports (`episteme-data-*.json`) in the selected folder. These files are not physical `.sqlite` database files.

- Configurations, snapshots, bookmarks, settings and duplicate-processing history are persisted in the chosen directory.
- API keys remain in secure storage; Android retains the folder permission URI as private permission metadata.
- Data exports are readable JSON, not encrypted news files. Choose an appropriate private folder and do not edit the exports manually.
- The current data payload safety limit is 30 MB.
- Existing private SQLite data can be migrated after a destination is selected. Changing folders requires a dedicated empty destination; data is copied and verified before old data is removed.
- Interrupted writes can recover from an intact earlier generation in the same folder. If access is lost, the application reports an error rather than silently selecting another directory.
- Clearing application data through Settings also clears the stored API key; the selected folder grant remains.

Local application storage does not mean the entire application operates offline. RSS requests contact external news services, and AI requests transmit selected article content to the configured AI provider. External services may process this data according to their own policies.

## Limitations

- **Background scheduling:** Android WorkManager periodic jobs have a minimum interval of 15 minutes and are inexact. Shorter intervals are best effort while the app is active. Report delivery can be delayed by OS scheduling or battery restrictions.
- **News availability:** The built-in catalogue contains candidate sources, not a verified exhaustive list of every Indian publisher. Some feeds may be blocked, stale or unavailable. Domain-restricted Google News RSS fallback may return intermediary links rather than direct publisher URLs. Custom feeds are fetched directly.
- **AI accuracy and quota:** AI summaries can contain errors and should be checked against original articles. Models and free-tier limits are controlled by providers. The app cannot bypass quota limits; conservative cooldowns and reduced request sizes can delay collection or omit lower-ranked candidates.
- **Storage:** Only supported local Android directories can be selected. Cloud document providers and restricted directories are not supported. Keep backups before migrating important data.
- **Platform:** The current update targets Android; iOS and desktop builds are not part of this release.

## Troubleshooting

| Issue | Suggested action |
| --- | --- |
| Device is unauthorized | Unlock the phone, accept the USB debugging authorization dialog, then run `flutter devices`. |
| `curly_braces_in_flow_control_structures` | Run `dart fix --apply --code=curly_braces_in_flow_control_structures`, then `flutter analyze`. |
| Missing local storage plugin | Check `plugins/episteme_storage/pubspec.yaml`, the path dependency and `flutter pub get`. Stop and relaunch with `flutter run` after native changes. |
| `com.android.library` plugin unavailable | Check the Android settings Gradle file and declare the library plugin using the same AGP version as the application plugin if required. |
| Notification `invalid_icon` | Verify the supplied `ic_episteme_notification.xml` resource, its name in initialization and the keep file. Stop and rebuild normally after resource changes. |
| XML parsing error | Remove duplicate XML declarations or whitespace preceding an XML declaration; verify the source resource, not generated build files. |
| Kotlin Gradle Plugin warning | Check WorkManager and the project's built-in Kotlin migration status; this warning alone does not indicate a failed build. |
| HTTP 429 | Check the selected model's quota, respect the cooldown and try again when quota is available. Saving a new key for the same project may not reset the quota. |
| HTTP 503 | The provider may be temporarily unavailable. The app performs bounded retries for transient server failures. |
| No snapshots available | Check configuration status, provider/model access, feed availability and the configured report time. |
| Storage unavailable | Restore folder access or choose a valid destination through Settings. Do not delete existing data files to resolve permission errors. |

## Testing and Development Status

The Android source update implements the features described above. The supplied tests cover scheduling, storage and quota-related logic. Run `flutter analyze` and `flutter test` locally before generating a release APK.

Device-level verification should cover folder selection and migration, persistence after restarting, live RSS and AI requests, configuration changes, snapshot management, notifications, background scheduling and report delivery. The full updated application has not been independently verified through a complete Android release build or end-to-end device test in the source preparation environment; this README does not claim production readiness.

## References

- [Reuters Institute — Digital News Report 2025](https://reutersinstitute.politics.ox.ac.uk/digital-news-report/2025/dnr-executive-summary)
- [The Conversation — Why 40 per cent of people are avoiding the news](https://theconversation.com/why-40-per-cent-of-people-are-avoiding-the-news-according-to-a-psychologist-282023)
- [Frontline — News consumption 2025](https://frontline.thehindu.com/news/news-consumption-2025-journalism-decline-ai-social-video/article69708926.ece)
- [Flutter documentation](https://docs.flutter.dev/)
- [Android Storage Access Framework](https://developer.android.com/training/data-storage/shared/documents-files)
- [Android WorkManager periodic work](https://developer.android.com/reference/androidx/work/PeriodicWorkRequest)
- [Gemini API rate limits](https://ai.google.dev/gemini-api/docs/rate-limits)
- [Flutter Local Notifications](https://pub.dev/packages/flutter_local_notifications)
