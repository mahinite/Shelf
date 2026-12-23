<!-- Shelf · Study library -->
<p align="center">
  <img src="docs/shelf-hero.svg" alt="Shelf — A home for your notes" width="100%">
</p>

<p align="center">
  <strong>A calm, notebook-inspired study library for Android and Windows.</strong>
  <br>
  Collect your notes, organize your subjects, and study from a single place.
</p>

<p align="center">
  <a href="#the-library">The library</a> &nbsp;·&nbsp;
  <a href="#features">Features</a> &nbsp;·&nbsp;
  <a href="#getting-started">Getting started</a> &nbsp;·&nbsp;
  <a href="docs/WINDOWS.md">Windows guide</a>
</p>

---

## The library

Shelf gives your study materials a familiar structure. Create a room for a course or a shared study space, organize it into subjects and chapters, and keep the relevant documents close at hand.

```text
Room
 └── Subject
      └── Chapter
           └── Document
```

## Features

- **Organize your study space** — Create and manage rooms, subjects, chapters, and documents.
- **Capture notes** — Turn scanned pages into a PDF and append pages to an existing document.
- **Read and download PDFs** — Open documents in the built-in reader and save a copy when you need one.
- **Share study rooms** — Invite others to a room and manage its members.
- **Keep recent documents close** — Shelf caches downloaded PDFs locally for faster repeat access.
- **Make it yours** — Switch between light and dark appearance.

## Getting started

You’ll need the Flutter SDK and a configured Shelf environment. The project includes an example environment file and a [Windows development guide](docs/WINDOWS.md).

```sh
flutter pub get
flutter analyze
flutter devices
```

Run Shelf on Windows with

```sh
flutter run -d windows
```

For Android or another connected device, choose its ID from `flutter devices` and run `flutter run -d <device-id>`.

## Under the hood

| Component | Role |
| --- | --- |
| Flutter | Cross-platform interface and document workflows |
| Supabase | Accounts and library metadata |
| Cloudflare Workers | Document delivery service |
| Backblaze B2 | PDF file storage |

The app lives in [`lib/`](lib/), the document service in [`cloudflare-worker/`](cloudflare-worker/), and database migrations in [`supabase/`](supabase/).

---

<p align="center">
  <em>Made for the work of learning.</em>
</p>
