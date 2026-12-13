<p align="center"><img src="flutter/assets/logo_light.png" width="360" alt="وصله"></p>

# وصله (Wasla)

برنامج تحكم عن بُعد بين الكمبيوتر والموبايل — شبيه TeamViewer — من **Al Basha Palace**.

- تحكم كامل في الشاشة والماوس والكيبورد
- نقل ملفات وحافظة مشتركة
- Windows و Android

## التحميل

آخر نسخة دايمًا في صفحة [Releases](../../releases/tag/latest):

| الجهاز | الملف |
|---|---|
| Windows (64-bit) | `wasla-*-x86_64.exe` |
| Android (معظم الموبايلات) | `wasla-*-universal.apk` أو `wasla-*-aarch64.apk` |

## البناء

كل `push` على فرع `master` بيبني النسخ تلقائيًا عن طريق GitHub Actions
(`.github/workflows/wasla-release.yml`) ويرفعها في Release اسمه `latest`.

## الرخصة والمصدر

وصله مبني على مشروع [RustDesk](https://github.com/rustdesk/rustdesk) مفتوح المصدر،
ومرخّص بنفس رخصة **GNU AGPL-3.0** (ملف [LICENCE](LICENCE)).
الكود الكامل لكل نسخة متاح في هذا المستودع. "RustDesk" علامة تجارية لأصحابها.
