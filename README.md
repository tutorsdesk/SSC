<div align="center">

<img src="website/assets/brand-mark.png" alt="Tutor's Desk logo" width="96" height="96">

# Tutor's Desk

**A question-paper studio and OMR scanner for SSC teachers in Bangladesh.**

Build printable papers from a structured question bank, scan answer sheets with a phone or webcam, and see how every student and question performed.

[![Build APK](https://github.com/tutorsdesk/SSC/actions/workflows/build_apk.yml/badge.svg)](https://github.com/tutorsdesk/SSC/actions/workflows/build_apk.yml)
[![Build Windows](https://github.com/tutorsdesk/SSC/actions/workflows/build_windows.yml/badge.svg)](https://github.com/tutorsdesk/SSC/actions/workflows/build_windows.yml)
[![Website](https://github.com/tutorsdesk/SSC/actions/workflows/deploy_website.yml/badge.svg)](https://github.com/tutorsdesk/SSC/actions/workflows/deploy_website.yml)

[Website](https://tutorsdesk.github.io/SSC/) · [Download](https://tutorsdesk.github.io/SSC/#downloads) · [Report an issue](https://github.com/tutorsdesk/SSC/issues)

</div>

---

## Features

| | |
|---|---|
| **Paper builder** | Pick subjects, chapters and marks, then get a print-ready SSC paper with consistent formatting. |
| **Question bank** | Structured MCQ, short-answer and creative questions, filtered by subject, chapter and format. |
| **OMR scanner** | Scan answer sheets, review detected marks and get results while the class is still fresh. |
| **Class insights** | See which questions students missed and which topics need another lesson. |
| **PDF export** | Export a finished paper for printing or sharing, with a live page preview first. |
| **Saved papers** | Keep finished papers in one place and reopen them for the next class. |
| **AI assistance** | Rewrite or check a question. Every change is reviewed before it enters a paper. |
| **Android and Windows** | One account works on both platforms. |

## Platforms

| Platform | Target | Distribution |
|---|---|---|
| Android | Android 7+ (ARM64 APK) | Direct APK from [GitHub Releases](https://github.com/tutorsdesk/SSC/releases) |
| Windows | Windows 10 / 11, 64-bit (desktop project generated in CI with `flutter create --platforms=windows`) | Installer or portable ZIP from [GitHub Releases](https://github.com/tutorsdesk/SSC/releases) |
| Web | Marketing site | GitHub Pages, from [`website/`](website/) |

## Repository layout

```
.
├── lib/             Flutter app (screens, services, data, widgets)
├── assets/          Bundled fonts, icons and JSON question banks (assets/questions/)
├── android/         Android host project and release signing setup
├── supabase/        Database migrations, RLS tests and edge functions
├── web-admin/       Internal content studio for the question bank
├── website/         Public landing page (static HTML/CSS/JS)
├── test/            Flutter unit and widget tests
├── tool/            Build and CI helper scripts
├── docs/            Engineering notes, release and setup guides
└── .github/         CI workflows (APK, Windows, website, signing checks)
```

## Getting started

### Prerequisites

- Flutter (stable channel) with Dart SDK matching `pubspec.yaml`
- Android SDK and a JDK 17 toolchain for Android builds
- Visual Studio with the Desktop C++ workload for Windows builds

### Run the app

```bash
flutter pub get
flutter run
```

### Run the tests

```bash
flutter test
```

The test suite covers the question bank (integrity, coverage and answer keys), paper layout and export, OMR scanning geometry, subscriptions, sync and backups.

### Run the website locally

The website is plain static files, so any static server works:

```bash
cd website
python3 -m http.server 8000
```

Then open <http://localhost:8000>.

## Question bank

Questions live in `assets/questions/*.json`, listed in `assets/questions/manifest.json`. Each item has an `id`, `type` (`mcq`, `saq` or `cq`), `subjectId`, `chapter`, `source` and a `payload` with the question text, options, correct answer and explanation.

Adding questions and the file format are described in [`docs/ADD-QUESTIONS-FROM-PHONE.md`](docs/ADD-QUESTIONS-FROM-PHONE.md).

## Releases

Releases are published by pushing a `v*` tag. Each tag builds the Android APK and the Windows installer through the workflows in `.github/workflows/`. Release steps and signing are described in [`docs/RELEASE-SIGNING.md`](docs/RELEASE-SIGNING.md) and [`docs/APK-DELIVERY.md`](docs/APK-DELIVERY.md).

## Privacy and security

- Passwords, payment credentials and service keys never ship in the app or the website.
- Row-level security protects user data in Supabase. Checks live in `supabase/tests/` and `supabase/audit_rls.sql`.
- Payments are created by a server-side checkout and activate the plan only after verification.

Report security concerns through a private channel rather than a public issue.

## Contributing

1. Create a branch from `main`.
2. Keep changes focused, and run `flutter test` before opening a pull request.
3. Update the app version in `pubspec.yaml` and `lib/services/app_version.dart` together. A test checks that they match.
4. Open a pull request with a clear description of the change and how it was tested.

## Documentation

| Topic | Document |
|---|---|
| Adding questions from a phone | [`docs/ADD-QUESTIONS-FROM-PHONE.md`](docs/ADD-QUESTIONS-FROM-PHONE.md) |
| Question bank migration plan | [`docs/question-bank-migration.md`](docs/question-bank-migration.md) |
| Release signing | [`docs/RELEASE-SIGNING.md`](docs/RELEASE-SIGNING.md) |
| APK delivery | [`docs/APK-DELIVERY.md`](docs/APK-DELIVERY.md) |
| Subscriptions (Supabase) | [`SUPABASE_GUIDE.md`](SUPABASE_GUIDE.md) |
| Payment setup | [`SUPABASE_BKASH_SETUP.md`](SUPABASE_BKASH_SETUP.md), [`SUPABASE_RUPANTOR_SETUP.md`](SUPABASE_RUPANTOR_SETUP.md) |

## License

No license file is included yet. Contact the maintainers before reusing the code, content or branding.

---

<div align="center">
<sub>Built for SSC teachers in Bangladesh.</sub>
</div>
