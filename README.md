# Save Later 🔖

> **Save now. Find anytime.**
>
> A private, offline-first bookmark manager and read-later utility built with Flutter, designed to eliminate digital clutter and combat link rot—with zero cloud lock-in.

---

## ⚡ Overview

**Save Later** is a standalone, privacy-first personal knowledge vault and link archiver. Built from the ground up on a strict **local-first** paradigm, Save Later ensures that your personal web library stays completely on your device—free from telemetry, third-party analytics, ad networks, or mandatory user accounts.

Featuring a distinctive **soft neo-brutalist** interface with tactile hard drop shadows, crisp border geometries, Light & Dark modes, pastel accents, and damped-spring micro-interactions, Save Later treats every bookmark and note as a physical, collectible digital card.

---

## ✨ Core Pillars & Features

### 1. Frictionless Ingestion & Rich Metadata
* **Native OS Share Target:** Capture links, text snippets, and media directly from external apps via native platform share intents (`receive_sharing_intent`).
* **Quick-Save Bar:** Instant clipboard paste directly from the home dashboard with automatic URL extraction and sanitization.
* **Automated Enrichment:** Scrapes Open Graph tags, Twitter Cards, and standard HTML metadata (`<title>`, `<meta name="description">`, canonical favicons, preview thumbnails).
* **Instagram Link Support:** Fetches real post headlines, descriptions, and clean video thumbnails for Instagram links instead of generic login shells.

### 2. Custom Editing & Smart Refresh
* **Custom Headlines & Notes:** Edit any bookmark's headline and save personal notes right from the detail screen. Save buttons stay disabled until changes are made.
* **Custom Gallery Cover Images:** Replace blurry or missing bookmark thumbnails with any high-resolution image from your device gallery (`file_picker`), copied into persistent local app storage.
* **Edit-Safe Metadata Refresh:** Tapping **Refresh** updates webpage descriptions and non-custom previews while always preserving your custom headline, custom cover image, notes, tags, pin state, and collection.

### 3. Zero-Overhead Organization
* **Color-Coded Collections:** Group saves into custom folders with pastel palettes, custom outline icons, and dynamic item counters.
* **Sub-Collections:** Organize deep research hierarchies into nested folder structures.
* **Canonical Tag System:** Tag bookmarks with autocomplete suggestions to prevent duplicate variations (e.g., `#design`, `#flutter`).
* **Pin & Unsorted Queues:** Pin critical links to the top of your workspace or triage new saves in the Unsorted inbox.

### 4. Review Mode (Flashcard Deck)
* **Distraction-Free Catch-Up:** Review unread links one by one in a focused, responsive flashcard deck tuned for smooth soft swipes.
* **Segmented Progress Trackers:** Dynamic brutalist progress bars tracking reading sessions with a satisfying *"You're all caught up!"* completion screen.

### 5. Anti-Link Rot & Offline Readiness
* **Local Asset Caching:** Downloads remote thumbnails and banner images to local storage so visual context stays intact even if the original URL changes or disappears.
* **Full-Resolution Detail Banners:** Detail headers decode at screen-width resolution instead of grid thumbnail sizes for crisp display on high-DPI phones.
* **Unified Search:** High-speed querying across URLs, titles, user notes, domain sources, and tags.

### 6. Personalization, Privacy & Portability
* **Light & Dark Mode:** Seamless circular theme transition across the app, paired with smooth damped-spring icon animations on every Settings row (respecting system **Reduce Motion**).
* **Multi-Language & Custom Headline:** Built-in localization (`en`, `de`, `es`, `fr`, `hi`, `ja`) plus a customizable home screen headline.
* **100% Local Storage:** Embedded Isar database keeps all data on-device unless you explicitly export it.
* **Universal Import & Export:** Backup and restore your library via structured JSON or standard Netscape HTML bookmarks (compatible with major browsers).

---

## 🎨 Design System: Soft Neo-Brutalism

Save Later rejects glassmorphism and soft blurs in favor of a bold, physical, and punchy design language:

* **Color Palette:**
  * Cream Canvas (Light): `#F4F0EB`
  * Dark Canvas (Dark): `#161513`
  * Pastel Pink (Primary): `#FF9EAA`
  * Pastel Green (Secondary): `#3AC19F`
  * Pastel Yellow (Accent): `#FFD166`
  * Deep Charcoal / Outlines: `#1C1C1C`
* **Typography:** Heavyweight modern sans-serif (**Gabarito** / **Bricolage Grotesque**) with bold headings (`FontWeight.w900`) and tight tracking.
* **Tactile Components (`NeoBox`, `NeoButton`, `NeoPressable`):** Solid 2.5px–3.0px borders, crisp non-blurred hard drop shadows, immediate pointer-down feedback, and smooth damped-spring physics.

---

## 🏗️ Architecture & Project Structure

Structured using a clean, feature-driven repository pattern powered by **Flutter Riverpod**, **Isar**, and **GoRouter**:

```
lib/
├── config/
│   ├── app_config.dart              # Environment-driven app config & links
│   └── app_constants.dart           # Sizing tokens, padding, durations, layout bounds
├── l10n/                            # Localization bundles (en, de, es, fr, hi, ja)
├── models/
│   ├── bookmark.dart                # Bookmark schema (metadata, notes, custom edit flags)
│   └── collection.dart              # Collection & nested folder hierarchy schema
├── providers/
│   ├── app_settings_provider.dart   # Theme, locale, haptics, reminders, custom headline
│   └── providers.dart               # Riverpod notifiers (BookmarkNotifier, library state)
├── repositories/
│   └── isar_repository.dart         # Local Isar database repository
├── services/
│   ├── app_update_service.dart      # GitHub release update checker
│   ├── thumbnail_cache_service.dart # Persistent local thumbnail cache
│   └── thumbnail_preloader.dart     # Background grid thumbnail prewarming
├── theme/
│   └── app_theme.dart               # Light & Dark neo-brutalist theme definitions
├── ui/
│   ├── screens/
│   │   ├── home_screen.dart             # Dashboard with Quick-Save bar & Collections grid
│   │   ├── bookmark_detail_screen.dart  # Detail view, custom gallery cover, headline & notes editor
│   │   ├── collection_detail_screen.dart# Filtered link feed, batch actions, folder menu
│   │   ├── icon_picker_screen.dart      # Collection icon selector
│   │   ├── review_mode_screen.dart      # Swipeable flashcard deck for unread links
│   │   ├── search_screen.dart           # Unified search, tag filtering & library stats
│   │   ├── settings_screen.dart         # Preferences, backups, theme, language & updates
│   │   └── welcome_screen.dart          # Animated onboarding walkthrough
│   └── widgets/
│       ├── animated_settings_icon.dart  # Damped-spring icon animation container
│       ├── app_launch_overlay.dart      # Silent 3-stage cold-launch splash transition
│       ├── bookmark_grid_item.dart      # Rich bookmark card with preview thumbnail
│       ├── bookmark_image.dart          # Remote/cached/local file image loader with fallbacks
│       ├── bookmark_radial_menu.dart    # Long-press radial contextual actions
│       ├── collection_editor_modal.dart # Bottom sheet for creating & styling folders
│       ├── folder_box.dart              # Brutalist folder graphic with custom tab
│       ├── neo_box.dart                 # Core brutalist container with hard shadows
│       ├── neo_button.dart              # Tactile button with spring press states
│       ├── neo_pressable.dart           # Low-latency pointer-down press wrapper
│       ├── neo_switch.dart              # Animated neo-brutalist toggle switch
│       └── theme_transition_overlay.dart# Circular Light/Dark mode reveal overlay
└── utils/
    ├── app_haptics.dart             # Centralized haptic feedback controller
    ├── bookmark_backup_service.dart # JSON backup & restore service
    ├── netscape_bookmark_service.dart# Browser HTML bookmark import/export
    ├── tag_helper.dart              # Canonical tag sanitation and normalization
    └── url_helper.dart              # URL parsing, redirects, Instagram & Open Graph fetcher
```

---

## 🚀 Getting Started

### Prerequisites

* [Flutter SDK](https://flutter.dev/docs/get-started/install) (3.27.x or compatible)
* [Dart SDK](https://dart.dev/get-dart) (`^3.6.2`)
* Android Studio / Android SDK (for Android builds) or Xcode (for iOS builds)

### Installation & Setup

1. **Clone the repository:**
   ```bash
   git clone https://github.com/upmanyu430/Save-Later.git
   cd "Save Later"
   ```

2. **Install dependencies:**
   ```bash
   flutter pub get
   ```

3. **Configure Environment Variables:**
   Create `assets/env` (optional at runtime; safe defaults are provided in `AppConfig`):
   ```env
   APP_NAME=Save Later
   SUPPORT_EMAIL=support@yourdomain.com
   HOW_TO_URL=https://yourusername.github.io/savelater-web/howto.html
   PRIVACY_POLICY_URL=https://yourusername.github.io/savelater-web/privacy.html
   TERMS_OF_SERVICE_URL=https://yourusername.github.io/savelater-web/terms.html
   ```

4. **Generate Code & Database Models:**
   ```bash
   dart run build_runner build --delete-conflicting-outputs
   ```

5. **Run Tests & Launch:**
   ```bash
   flutter test
   flutter run
   ```

---

## 🔒 Privacy Philosophy

Save Later is built on the belief that personal bookmarks, notes, and reading habits belong solely to the user:

* **Zero Cloud Dependency:** Operates completely offline without forced accounts or server sync.
* **No Telemetry:** No analytics SDKs, trackers, or behavioral profiling.
* **Local Processing:** Metadata extraction, text normalization, custom cover storage, and thumbnail caching all run locally on your device.

---

## 📄 License

This project is licensed under the [MIT License](LICENSE).
