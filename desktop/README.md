# Modern Technology ERP — نسخة سطح المكتب (Windows)

تطبيق Flutter أصلي لسطح المكتب، يُغلَّف بملف تثبيت `ModernTechERP-Setup.exe` عبر Inno Setup.

## ما تحتاجه على جهاز البناء (ويندوز)

1. **Flutter SDK** (نفس إصدار المشروع) مع تفعيل دعم ويندوز:
   ```powershell
   flutter config --enable-windows-desktop
   ```
2. **Visual Studio 2022** مع حمولة «تطوير سطح المكتب باستخدام C++» (مترجم MSVC وأدوات بناء CMake).
3. **Inno Setup 6** من https://jrsoftware.org/isdl.php

> ملاحظة: لا يمكن بناء ويندوز من بيئة Linux/ARM64؛ الخطوات التالية تعمل على ويندوز x64.

## خطوات البناء

```powershell
cd modern-technology-erp
flutter pub get
flutter build windows --release
```

الناتج في: `build\windows\x64\runner\Release\` (ملف `modern_tech_erp.exe` وملفات الدعم).

ثم ولّد المثبّت:

```powershell
& "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" desktop\windows\setup.iss
```

الناتج: `desktop\windows\Output\ModernTechERP-Setup.exe`

## التثبيت والبيانات

- المثبّت يضع البرنامج في `Program Files\ModernTechERP` مع اختصارات (ابدأ/سطح المكتب اختياري) وإلغاء تثبيت قياسي.
- **بيانات التطبيق لا تتبع البرنامج**: قاعدة SQLite (`modern_tech_erp.sqlite`) تُحفظ في مجلد بيانات التطبيق:
  `%LOCALAPPDATA%\com.moderntech\modern_tech_erp\` — فتبقى سليمة عند تحديث البرنامج أو إعادة تثبيته.
- نافذة التطبيق الافتراضية 1280×800 (مناسبة لشاشات المحاسبة)، بعنوان «Modern Technology ERP».

## النسخ الاحتياطي الآلي المشفّر

من **الإعدادات ← النسخ الاحتياطي** فعّل «النسخ الاحتياطي الآلي المشفّر» وحدّد عبارة مرور (تُحفظ في التخزين الآمن للمنصة ولا تُعرض أبدًا):

- تُنشأ نسخة مشفرة (Argon2id + AES-256-GCM، نفس صيغة التصدير اليدوي) عند أول فتح كل يوم، وتُحفظ في `%LOCALAPPDATA%\...\backups\auto-backup-*.mtbak`.
- يُحتفظ بآخر 30 نسخة؛ الأقدم يُحذف تلقائيًا.
- يمكن إنشاء نسخة فورية في أي وقت من زر «إنشاء نسخة آلية الآن»، وإيقاف الميزة يحذف عبارة المرور المحفوظة.
- لاستعادة نسخة: **الإعدادات ← استيراد نسخة** والصق محتوى الملف مع عبارة المرور نفسها.

## الطباعة

من داخل التطبيق تفتح تقارير وفواتير قابلة للطباعة عبر حوار طباعة النظام (A4). دعم الطابعات الحرارية 80mm/58mm عبر إعدادات الطابعة في ويندوز (تعريف الطابعة كطابعة A4 ضيقة أو محوّل ورق) — يُضاف تخصيص المقاسات لاحقًا عند الحاجة.
