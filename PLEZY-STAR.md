# Plezy*

Persönliche Variante von [Plezy](https://github.com/edde746/plezy) 3.x (Kotlin Multiplatform), Branch `plezy-star`.
Basis: `3.0.0-beta.4`, ohne funktionale Änderungen.

- App-ID `biz.kreye.plezystar`, Name „Plezy*“: installierbar neben Plezy und Plezy+ (`biz.kreye.plezy`).
- Build: GitHub Actions, Workflow „Plezy* APK“ (`.github/workflows/plezy-star.yml`), bei jedem Push auf
  `plezy-star` oder von Hand. Artefakt `plezy-star-apk` mit `plezy-star-arm64-v8a.apk` (Shield, Handy, Tablet)
  und `plezy-star-armeabi-v7a.apk` (Fire TV).
- Signiert mit denselben Repository-Secrets wie Plezy+ (`ANDROID_*`).
- Keine Absturzberichte an bugs.plezy.app (kein `PLEZY_SENTRY_DSN`).
