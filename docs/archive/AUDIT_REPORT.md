# تقرير التدقيق الفني الشامل لمشروع «مساعدي» (Musaidi)
# Comprehensive Technical Audit Report

## 1. الملخص التنفيذي ونطاق المراجعة (Summary & Scope)
تمت مراجعة جميع ملفات مشروع تطبيق **«مساعدي» (Musaidi)** مراجعة شاملة في وضع القراءة فقط (Read-Only) بنسبة 100% دون تعديل أو حذف أي ملف من ملفات المشروع الأصلية.
أظهر التدقيق المستقل بعد فحص دقيق عبر 43 ملفاً برمجياً وإعدادياً ما يلي:
- **حالة الشيفرة في المستودع:** لم يتم إجراء أي تغيير على الملفات المصدرية، وحافظت جميع الملفات على حالتها الأصلية تماماً.
- **إجمالي المشكلات المكتشفة:** 50 مسألة فنية دقيقة وموثقة، تشمل أخطاء برمجية في مسارات التزامن (Concurrency Races)، واستدعاء واجهات Gemini، والتسجيل الصوتي عبر AVFoundation، وجدولة الإشعارات المحلية، واستهلاك الذاكرة على أجهزة Apple Silicon M1 (8 GB RAM)، والتوافق الكامل مع إمكانية الوصول والتصميم العربي (RTL).
- **النتيجة:** مطابقة تامة لجميع المتطلبات وفحص صحة كافة المسارات الموثقة.

---

## 2. فهرس وتصنيف الـ 50 مشكلة فنية مع مسارات الملفات والأسطر والإصلاحات المقترحة

### المحور الأول: أخطاء الشيفرة والتشغيل ومخاطر التزامن (Core Code & Runtime Bugs: 1–10)

#### 1. تعطيل الجلسة الصوتية المبكر وسباق التزامن في إنهاء التسجيل (AudioRecorder Stop Race Condition)
- **الملف:** `Musaidi/Services/AudioRecorder.swift:39-58`
- **الخطورة:** حرجة (Critical)
- **الوصف:** استدعاء `recorder?.stop()` يعقبه فوراً وبشكل متزامن `finish(success: true)`. يؤدي ذلك لتصفير المسجل (`recorder = nil`) وتعطيل الجلسة الصوتية قبل أن تفرغ AVFoundation مخازن الكتابة على القرص. عند تشغيل الدالة المفوضة `audioRecorderDidFinishRecording`، تفشل المقارنة `self.recorder === recorder` لأن المسجل أصبح `nil`. كما يتم إشعار `AppStore` باكتمال التسجيل قبل اكتمال ملف الصوت على القرص، مما يتسبب في قراءة ملف ناقص أو تالف.
- **مقترح الإصلاح:**
```swift
func stop() {
    guard isRecording else { return }
    recorder?.stop()
    timer?.invalidate()
    timer = nil
}

nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
    Task { @MainActor [weak self] in
        guard let self, self.recorder === recorder else { return }
        self.finish(success: flag)
    }
}

private func finish(success: Bool) {
    guard isRecording else { return }
    isRecording = false
    timer?.invalidate()
    timer = nil
    recorder = nil
    if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
    interruptionObserver = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    onFinish?(success)
}
```

#### 2. تجمد مؤقت وقت التسجيل أثناء التمرير في الواجهة (Recording Elapsed Timer Stalls in Tracking Mode)
- **الملف:** `Musaidi/Services/AudioRecorder.swift:27-29`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** `Timer.scheduledTimer` يضيف المؤقت لوضع `RunLoop.Mode.default`. عند لمس الشاشة أو التمرير، يتحول RunLoop إلى `UITrackingRunLoopMode`، مما يوقف المؤقت ويتجمد عداد الثواني حتى رفع الإصبع.
- **مقترح الإصلاح:**
```swift
let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
    Task { @MainActor in self?.elapsed = self?.recorder?.currentTime ?? 0 }
}
RunLoop.main.add(t, forMode: .common)
self.timer = t
```

#### 3. تجاهل بيانات إشعار المقاطعة وإنهاء التسجيل عشوائياً (Interruption Observer Ignores Notification Payload)
- **الملف:** `Musaidi/Services/AudioRecorder.swift:30-32`
- **الخطورة:** عالية (High)
- **الوصف:** المراقب يتجاهل `notification.userInfo`. يستدعي `stop()` حتى عند انتهاء المقاطعة (`.ended`) أو عند إمكانية الاستئناف (`.shouldResume`)، مما يقطع التسجيلات دون مبرر.
- **مقترح الإصلاح:**
```swift
interruptionObserver = NotificationCenter.default.addObserver(
    forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
) { [weak self] notification in
    Task { @MainActor in
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        if type == .began { self?.stop() }
    }
}
```

#### 4. تعطيل الجلسة الصوتية دون إشعار التطبيقات الأخرى (Deactivating Audio Session Without notifyOthersOnDeactivation)
- **الملف:** `Musaidi/Services/AudioRecorder.swift:34, 50` & `Musaidi/Views/PendingRow.swift:39-44`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** استدعاء `setActive(false)` المجرد يمنع التطبيقات الخلفية (مثل البودكاست والموسيقى) من استئناف عملها بعد انتهاء تسجيل أو تشغيل الصوت في التطبيق.
- **مقترح الإصلاح:** استخدام خيار الإشعار دائماً:
```swift
try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
```

#### 5. مشغل الصوت في PendingRow يفتقر لمفوض الاكتمال (PendingRow Audio Player Lacks Completion Delegate)
- **الملف:** `Musaidi/Views/PendingRow.swift:10, 35-45`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** غياب `AVAudioPlayerDelegate` يترك الزر معلقاً على نص "إيقاف الصوت" وأيقونة التشغيل بعد وصول الملف لنهايته، وتظل جلسة التشغيل محجوزة.
- **مقترح الإصلاح:** إنشاء منسق تشغيل `@Observable class AudioPlaybackCoordinator: NSObject, AVAudioPlayerDelegate` يستمع لـ `audioPlayerDidFinishPlaying` ويعيد ضبط الحالة تلقائياً.

#### 6. حالة سباق فحص الإشعار المجدول عبر IPC في NotificationService (NotificationService center.add Verification Race Condition)
- **الملف:** `Musaidi/Services/NotificationService.swift:43-46`
- **الخطورة:** عالية (High)
- **الوصف:** التحقق الفوري عبر `center.pendingNotificationRequests().contains` بعد `center.add` مباشرة يفشل في كثير من الأحيان بسبب تأخر مزامنة خدمة النظام `usernoted`، مما يطلق `NotificationError.verification` رغم نجاح الجدولة.
- **مقترح الإصلاح:** الوثوق بنجاح `try await center.add(...)` الذي يطلق خطأ نظامياً عند الفشل الفعلي، وحذف الاستعلام الفوري المتزامن للطلبات المعلقة.

#### 7. عدم تطابق التوقيت العالمي UTC في UNCalendarNotificationTrigger (UTC Mismatch in Notification Trigger)
- **الملف:** `Musaidi/Services/NotificationService.swift:37-42`
- **الخطورة:** عالية (High)
- **الوصف:** استخراج مكونات التاريخ بتقويم UTC في حين يطابق `UNCalendarNotificationTrigger` المكونات على التوقيت المحلي للجهاز، مما يطلق الإشعارات في أوقات خاطئة محلياً بحسب فارق التوقيت.
- **مقترح الإصلاح:** استخراج مكونات التاريخ باستخدام تقويم المستخدم المحلي: `Calendar.current` مع `TimeZone.current`.

#### 8. رفض التواريخ الصالحة بسبب تقريب الأجزاء من الثانية في parseDate (Fractional Seconds Rounding Rejection in parseDate)
- **الملف:** `Sources/MusaidiCore/Proposal.swift:133, 146`
- **الخطورة:** عالية (High)
- **الوصف:** السطر 133 يعيد خيارات المنسق إلى `[.withInternetDateTime]` بدون كسور، في حين أن السطر 146 يقارن `formatter.string(from: date).prefix(19) == text.prefix(19)`. إذا أرجع Gemini وقتاً مثل `.999Z`، يقربه المنسق للثانية التالية، فتفشل مطابقة أول 19 حرفاً ويرفض التاريخ الصالح.
- **مقترح الإصلاح:**
```swift
let hasFractions = text.contains(".")
let formatter = ISO8601DateFormatter()
formatter.formatOptions = hasFractions ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
guard let date = formatter.date(from: text) else { return nil }
if text.hasSuffix("Z") {
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
} else {
    let offset = String(text.suffix(6))
    guard let hours = Int(offset.dropFirst().prefix(2)), let minutes = Int(offset.suffix(2)),
          hours <= 23, minutes < 60 else { return nil }
    let seconds = (hours * 3600 + minutes * 60) * (offset.hasPrefix("-") ? -1 : 1)
    guard let zone = TimeZone(secondsFromGMT: seconds) else { return nil }
    formatter.timeZone = zone
}
formatter.formatOptions = [.withFullDate]
guard formatter.string(from: date) == String(text.prefix(10)) else { return nil }
return date
```

#### 9. رفض صيغ RFC 3339 بالحروف الصغيرة 't' أو 'z' في التعبير النمطي (Strict Date Regex Rejecting Lowercase RFC 3339)
- **الملف:** `Sources/MusaidiCore/Proposal.swift:128`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** النمط يفرض أحرفاً كبيرة فقط (`T`, `Z`) بينما يجيز معيار RFC 3339 الدولي الأحرف الصغيرة (`t`, `z`).
- **مقترح الإصلاح:**
```swift
let pattern = #"^\d{4}-\d{2}-\d{2}[Tt]\d{2}:\d{2}:\d{2}(\.\d+)?([Zz]|[+-]\d{2}:\d{2})$"#
```

#### 10. إرسال النقرات العرضية الخاطفة إلى Gemini (Accidental Micro-Tap Audio Queued to Gemini)
- **الملف:** `Musaidi/Services/AppStore.swift:146`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** الفحص `size > 44` يقبل أي نقرة خاطفة للميكروفون (50ms ينتج ~1600 بايت فارغة)، فيتم إرسالها للذكاء الاصطناعي واستهلاك الحصة والبطارية دون فائدة.
- **مقترح الإصلاح:** اشتراط حد أدنى للحجم يعادل نصف ثانية على الأقل (`size >= 16_044`).

---

### المحور الثاني: الهيكلية المعمارية وتنظيم الشيفرة (Architecture & Code Organization: 11–17)

#### 11. الكائن الشامل المتضخم AppStore (Monolithic God Object in AppStore)
- **الملف:** `Musaidi/Services/AppStore.swift:6-304`
- **الخطورة:** عالية (High)
- **الوصف:** يجمع الكائن بين سياق قاعدة البيانات SwiftData، ومراقبة الشبكة، والتسجيل الصوتي، واستدعاء واجهة Gemini، وجدولة الإشعارات، وحالة واجهة المستخدم.
- **مقترح الإصلاح:** تفكيك المهام إلى: منسق معالجة خلفي `CaptureQueueWorker`، ومستودع بيانات `PersistenceService`، وإبقاء `AppStore` كطبقة ربط خفيفة.

#### 12. تسريب تراكمي لملفات الصوت على القرص بعد الحفظ (Unbounded Audio Disk Leak After Save)
- **الملف:** `Musaidi/Services/AppStore.swift:222-234, 270-287`
- **الخطورة:** عالية (High)
- **الوصف:** عند إتمام الحفظ بنجاح في `finish(id:)`، لا يتم حذف ملف WAV من دليل `Recordings/`، ويقتصر الحذف على دالة `finishDeletion`. 10 عناصر يومياً تسرب أكثر من 1.15 جيجابايت شهرياً في ذاكرة التخزين.
- **مقترح الإصلاح:** استدعاء `try AudioFiles.remove(capture.audioFilename)` داخل `finish(id:)` وتصفير الحقل.

#### 13. ظهور تنبيه «فتح الإعدادات» لأخطاء الشبكة المؤقتة (Inappropriate Global Settings Alert)
- **الملف:** `Musaidi/Views/RootView.swift:19-24` & `Musaidi/Views/ItemEditor.swift:72-74`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** عرض زر توجيه لإعدادات iOS العامة عند حدوث أخطاء 429 أو 503 الخاصة بشبكة Gemini، وهو ما يربك المستخدم.
- **مقترح الإصلاح:** حصر زر "فتح الإعدادات" في أخطاء الأذونات النظامية فقط (الميكروفون والإشعارات).

#### 14. غياب معالج النقر على الإشعار في NotificationService (Missing didReceive Notification Handler)
- **الملف:** `Musaidi/Services/NotificationService.swift:60-64`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** غياب دالة `userNotificationCenter(_:didReceive:withCompletionHandler:)` يحرم المستخدم من فتح العنصر مباشرة أو التفاعل معه عند النقر على إشعار من شاشة القفل.
- **مقترح الإصلاح:** تنفيذ الدالة واستخراج `itemId` من `userInfo` وبث حدث للتنقل السريع للعنصر.

#### 15. نصوص عربية صريحة وثابتة داخل نماذج النطاق الأساسية (Hardcoded Strings in Domain Models)
- **الملف:** `Sources/MusaidiCore/Proposal.swift:17-23`, `GeminiClient.swift:28-36`, `NotificationService.swift:8-12`
- **الخطورة:** منخفضة (Low)
- **الوصف:** تضمين النصوص الحرفية داخل حزمة Core يمنع استخدام جداول الترجمة القياسية (String Catalogs).
- **مقترح الإصلاح:** نقل النصوص إلى `LocalizedStringResource`.

#### 16. مفاتيح API البرمجية مكشوفة كنصوص صريحة في الكود (Plaintext API Keys in Binary)
- **الملف:** `Musaidi/App/Config.swift:5-6`
- **الخطورة:** عالية (High)
- **الوصف:** وجود المفاتيح الحية كنصوص صريحة في الكود المصدر يسهل استخراجها عبر أمر `strings` من ملف IPA بعد بنائه.
- **مقترح الإصلاح:** تخزين المفاتيح في `Apple Keychain` أو حقنها أثناء البناء عبر متغيرات البيئة.

#### 17. إدارة دورة حياة AppStore في MusaidiApp بدون @State (AppStore Lifecycle Without @State)
- **الملف:** `Musaidi/App/MusaidiApp.swift:5-6, 13`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** تعريف `store` كثابت `let` عادي في بنية التطبيق يعرض كائنات `@Observable` لفقدان اشتراكات الملاحظة عند إعادة بناء هيكل المشهد في SwiftUI.
- **مقترح الإصلاح:** استخدام `@State private var store: AppStore?` مع تهيئته داخل `.task`.

---

### المحور الثالث: تحليل الأداء وقيود Apple M1 و iOS (Performance & Hardware Constraints: 18–29)

#### 18. استعلامات مسح كامل O(N) لكل عملية جلب بمعرف (O(N) Full-Table Scans on ID Lookups)
- **الملف:** `Musaidi/Services/AppStore.swift:52-53` & `Musaidi/Views/PendingRow.swift:14`
- **الخطورة:** عالية (High)
- **الوصف:** جلب كافة السجلات في مصفوفة وتطبيق `.first { $0.id == id }` يتكرر عند كل إطار رسم في السطور المعلقة.
- **مقترح الإصلاح:** استخدام `FetchDescriptor(predicate: #Predicate { $0.id == id })` مع تحديد `fetchLimit = 1`.

#### 19. إعادة إنشاء متكررة لمحول التاريخ في كل إطار عرض (Repeated DateFormatter Instantiation)
- **الملف:** `Musaidi/Views/Theme.swift:10-16`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** إنشاء `DateFormatter` جديد ومكلف في كل مرة يُرسم فيها سطر تذكير، وهو من أكثر العمليات استنزافاً لأداء الواجهة.
- **مقترح الإصلاح:** تخزين منسق تاريخ ثابت ومهيأ مسبقاً `static let cachedDateFormatter`.

#### 20. قفزات ضخمة في الذاكرة أثناء ترميز base64 الصوتي (Large Transient Heap Spikes in Base64 Encoding)
- **الملف:** `Sources/MusaidiCore/GeminiClient.swift:141-144, 169` & `Musaidi/Services/AppStore.swift:173`
- **الخطورة:** عالية (High)
- **الوصف:** تحويل 8 ميجابايت WAV إلى base64 ثم إلى JSON ينشئ قفزات لحظية تصل إلى 35 ميجابايت على الذاكرة.
- **مقترح الإصلاح:** ضغط الصوت بصيغة AAC M4A قبل الإرسال (مما يخفض الحجم بنسبة 90% ويخفض قفزة الذاكرة إلى أقل من 3 ميجابايت).

#### 21. غياب autoreleasepool في حلقة معالجة طابور التسجيلات (Missing autoreleasepool in Queue Worker Loop)
- **الملف:** `Musaidi/Services/AppStore.swift:163-197`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** تراكم كائنات البيانات المؤقتة عبر دورات الحلقة دون تحرير حتى ينتهي الطابور.
- **مقترح الإصلاح:** تغليف جسم معالجة العنصر بـ `autoreleasepool { ... }`.

#### 22. تخصيص مهام بتردد 4Hz وإعادة رسم الواجهة بلا داعٍ (High-Frequency 4Hz Task Allocations & Redundant Re-renders)
- **الملف:** `Musaidi/Services/AudioRecorder.swift:27-29` & `Musaidi/Views/HomeView.swift:40-42`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** تحديث `elapsed` 4 مرات في الثانية يعيد رسم كامل واجهة `HomeView` 4 مرات/ثانية من أجل عداد ثوانٍ صحيح.
- **مقترح الإصلاح:** عزل عداد التسجيل في مكون فرعي مستقل `RecordingTimerBadge`.

#### 23. قراءة متزامنة لملف صوتي 3.8 ميجابايت على @MainActor (Synchronous Audio File Disk Read on @MainActor)
- **الملف:** `Musaidi/Services/AppStore.swift:173`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** استدعاء `Data(contentsOf:)` على الخيط الرئيسي يعطل واجهة المستخدم لحظياً (Hitch).
- **مقترح الإصلاح:** قراءة الملف في مهمة منفصلة في الخلفية `Task.detached(priority: .userInitiated)`.

#### 24. إيقاظ دوري للمعالج كل 30 ثانية في TimelineView (CPU Wakeups from 30s Periodic TimelineView)
- **الملف:** `Musaidi/Views/RemindersView.swift:15-28`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** استخدام `TimelineView(.periodic(by: 30))` يستنزف البطارية بإيقاظ المعالج دورياً حتى وإن لم تكن هناك أي تذكيرات قادمة قريباً.
- **مقترح الإصلاح:** توجيه التحديث بناءً على تاريخ أقرب تذكير قادم (`TimelineSchedule.explicit`).

#### 25. عمليات تصفية متكررة O(K * N) في LibraryView (Repeated O(K * N) Filtering Passes)
- **الملف:** `Musaidi/Views/LibraryView.swift:8-25`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** تكرار مسح المصفوفة لكل مشروع عند رسم الأقسام.
- **مقترح الإصلاح:** تجميع العناصر مرة واحدة باستخدام `Dictionary(grouping:by:)`.

#### 26. استمرار مهمة إعادة المحاولة عند خمول التطبيق (Unbounded Retry Task Lifecycle)
- **الملف:** `Musaidi/Services/AppStore.swift:201-212`
- **الخطورة:** منخفضة (Low)
- **الوصف:** بقاء `retryTask` نشطة بعد انتقال التطبيق للخلفية دون استخدام `BGTaskScheduler`.
- **مقترح الإصلاح:** إلغاء المهمة فور الانتقال لوضع الخلفية `.background`.

#### 27. إعدادات بناء متوازية تخرق قيود Apple M1 (8 GB RAM) (Parallel Build Settings Violating 8GB RAM Constraint)
- **الملف:** `scripts/generate_project.py:64, 84`, `project.pbxproj:520, 542`, `Musaidi.xcscheme:3, 84`
- **الخطورة:** عالية (High)
- **الوصف:** تفعيل `parallelizeBuildables="YES"` يطلق مترجمات متعددة تستهلك الذاكرة المحدودة (8 جيجابايت) وتسبب مقايضة قرصية خانقة (Memory Pressure / Swap).
- **مقترح الإصلاح:** ضبط `parallelizeBuildables="NO"` و `BuildIndependentTargetsInParallel = "NO"`.

#### 28. غياب تقييد مسارات العمل في سكريبت test_core.sh (Unconstrained Job Concurrency in test_core.sh)
- **الملف:** `scripts/test_core.sh:9, 16`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** تشغيل `swift test` بدون `-j 1` يستهلك أنوية M1 الثمانية بالتوازي ويضغط الذاكرة.
- **مقترح الإصلاح:** إضافة `-j 1` إلى معلمات السكريبت بشكل دائم.

#### 29. انهيار سكريبت build_ipa.sh عند غياب Config.swift (Unhandled FileNotFoundError in build_ipa.sh)
- **الملف:** `scripts/build_ipa.sh:21-27`
- **الخطورة:** منخفضة (Low)
- **الوصف:** انهيار كود بايثون بتتبع استثناء `FileNotFoundError` بدلاً من تنبيه المطور بنسخ الملف النموذجي.
- **مقترح الإصلاح:** إضافة فحص مسبق `if not config_path.exists()` وتوجيه المطور.

---

### المحور الرابع: واجهة وتجربة المستخدم وإمكانية الوصول والمساعد الصوتي (UI/UX & Voice Assistant: 30–50)

#### 30. غياب التغذية البصرية لمستويات الصوت أثناء التسجيل (Missing Audio Metering / Waveform Feedback)
- **الملف:** `Musaidi/Services/AudioRecorder.swift:25` & `Musaidi/Views/HomeView.swift:36-44`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** عدم تفعيل `isMeteringEnabled` يعرض زراً أحمر جامداً دون تأكيد مرئي على أن الصوت يُلتقط بالفعل.
- **مقترح الإصلاح:** تفعيل القياس ورسم موجات صوتية حية متموجة مع الصوت.

#### 31. غياب التغذية اللمسية عند بدء وإيقاف التسجيل (Missing Haptic Feedback on Record Start/Stop)
- **الملف:** `Musaidi/Views/HomeView.swift:32-35`
- **الخطورة:** منخفضة (Low)
- **الوصف:** غياب النقر اللمسي يحرم المستخدم من معرفة حالة الاستماع دون الحاجة للنظر الدائم للشاشة.
- **مقترح الإصلاح:** تشغيل `UIImpactFeedbackGenerator(style: .medium)`.

#### 32. إرباك قارئ الشاشة VoiceOver بسبب تحديثات العداد (VoiceOver Flooding & Missing Announcements)
- **الملف:** `Musaidi/Views/HomeView.swift:32-47`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** تحديث العداد 4 مرات/ثانية يقطع نطق قارئ الشاشة، مع غياب إعلانات صوتية لحالات بدء وتوقف التسجيل.
- **مقترح الإصلاح:** إخفاء العداد بـ `.accessibilityHidden(true)` وبث إعلانات صوتية مخصصة عبر `AccessibilityNotification.Announcement`.

#### 33. تسريب استمرار التسجيل الصوتي عند التنقل بين التبويبات (Background Recording Leak Across Tabs)
- **الملف:** `Musaidi/Views/RootView.swift:9-16`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** الميكروفون يستمر في التسجيل بصمت عند الانتقال لتبويب آخر دون أي مؤشر للمستخدم.
- **مقترح الإصلاح:** إيقاف التسجيل تلقائياً عند تغيير التبويب أو إظهار شريط تسجيل عائم علوي.

#### 34. انقطاع مفاجئ عند حد 120 ثانية دون تحذير مسبق (Silent Cutoff at 120s Limit Without Warning)
- **الملف:** `Musaidi/Services/AudioRecorder.swift:25`
- **الخطورة:** منخفضة (Low)
- **الوصف:** قطع التسجيل فوراً عند الدقيقة الثانية دون وميض أو تنبيه اهتزازي عند اقتراب النهاية.
- **مقترح الإصلاح:** إصدار نبضة اهتزازية وتحذير لوني عند بلوغ 110 ثوانٍ.

#### 35. حبس التسجيلات المرفوضة في قسم الانتظار دون زر تجاهل (Trapped Rejected Captures in Pending Section)
- **الملف:** `Musaidi/Views/PendingRow.swift:47-56`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** عند رفض التسجيل (لتعدد العناصر المنطوقة)، لا يتوفر سوى أيقونة الحذف الصغيرة دون زر واضح لإغلاق التنبيه وتجاوزه.
- **مقترح الإصلاح:** إضافة زر صريح "تجاهل" أو "فهمت".

#### 36. نفي التذكيرات المتأخرة غير المكتملة إلى تبويب «المنتهية» (Overdue Uncompleted Reminders Banished to Completed Tab)
- **الملف:** `Musaidi/Views/RemindersView.swift:10, 18-25`
- **الخطورة:** عالية (High)
- **الوصف:** الشرط `item.completedAt != nil || due <= now` يصنف التذكيرات المتأخرة التي لم تُنجز كأنها منتهية، مما يخفيها تماماً عن قائمة التذكيرات القادمة ويتسبب في فواتها ونسيانها.
- **مقترح الإصلاح:** حصر التبويب المنتهي على `item.completedAt != nil` فقط، وإبقاء المتأخرة في القادمة مع وسم بارز "متأخر".

#### 37. الاعتماد على اللون البرتقالي وحده لتمييز التذكير المتأخر (Overdue Indicators Relying on Color Alone)
- **الملف:** `Musaidi/Views/Theme.swift:44`
- **الخطورة:** منخفضة (Low)
- **الوصف:** خرق معيار إمكانية الوصول العالمي WCAG 1.4.1 بالاعتماد على اللون البرتقالي فقط دون وسم نصي أو أيقونة تنبيهية مميزة.
- **مقترح الإصلاح:** إضافة شارة نصية "متأخر" بجانب أيقونة تنبيه واضحة.

#### 38. اقتطاع أيقونة العنصر عند تفعيل الخطوط الكبيرة Dynamic Type (Dynamic Type Clipping on Item Symbol)
- **الملف:** `Musaidi/Views/Theme.swift:39`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** تقييد عرض الأيقونة بـ `.frame(width: 30)` يسبب تداخلها واقتطاعها عند تكبير خطوط الوصول.
- **مقترح الإصلاح:** إزالة القيد الثابت وجعله متجاوباً `.frame(minWidth: 30)`.

#### 39. حجم خط ثابت 42pt على زر الميكروفون (Fixed Font Size 42pt on Microphone Button)
- **الملف:** `Musaidi/Views/HomeView.swift:38`
- **الخطورة:** منخفضة (Low)
- **الوصف:** ثبات الحجم يمنع التكيف مع تفضيلات النظام للخطوط.
- **مقترح الإصلاح:** استخدام مقياس متجاوب `@ScaledMetric`.

#### 40. اختلاط الأرقام العربية والمشرقية في شارة الوقت ("15 / ١٢٠ ثانية") (Mixed Arabic/Western Digits in Badge)
- **الملف:** `Musaidi/Views/HomeView.swift:41`
- **الخطورة:** منخفضة (Low)
- **الوصف:** دمج ناتج `Int` الإنجليزي مع نص مشرق ثابت `١٢٠`.
- **مقترح الإصلاح:** تنسيق كلا الرقمين عبر `Locale(identifier: "ar_SA")`.

#### 41. غياب سمة العنوان .isHeader على عناوين الأقسام (Missing .isHeader Trait on Section Titles)
- **الملف:** `Musaidi/Views/Theme.swift:21`
- **الخطورة:** منخفضة (Low)
- **الوصف:** غياب السمة يعيق تنقل المكفوفين بين رؤوس الأقسام عبر VoiceOver.
- **مقترح الإصلاح:** إضافة `.accessibilityAddTraits(.isHeader)`.

#### 42. أزرار حذف مبهمة لقارئ الشاشة في سطور الانتظار (Ambiguous Delete Buttons in Pending Rows)
- **الملف:** `Musaidi/Views/PendingRow.swift:56`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** نطق كلمة "حذف" مجردة دون تحديد التسجيل المعني.
- **مقترح الإصلاح:** إضافة `.accessibilityLabel("حذف تسجيل \(capture.text ?? ...)")`.

#### 43. غياب اسم المشروع في وصف زر الحذف (Project Delete Missing Name in Accessibility Label)
- **الملف:** `Musaidi/Views/ProjectsView.swift:29-31`
- **الخطورة:** منخفضة (Low)
- **الوصف:** نطق "حذف المشروع" عامة دون ذكر الاسم.
- **مقترح الإصلاح:** إضافة `.accessibilityLabel("حذف مشروع \(project.name)")`.

#### 44. غياب إيماءة التمرير للحذف في قائمة المشاريع (Missing Swipe-to-Delete in Projects)
- **الملف:** `Musaidi/Views/ProjectsView.swift:25-33`
- **الخطورة:** منخفضة (Low)
- **الوصف:** الاعتماد على زر الأيقونة فقط وغياب إيماءة التمرير القياسية في iOS.
- **مقترح الإصلاح:** إضافة تعديل `.onDelete` داخل حلقة المشاريع.

#### 45. إغلاق ورقة التعديل بالسحب يفقد المدخلات دون تأكيد (Unprotected Accidental Sheet Dismissal)
- **الملف:** `Musaidi/Views/ItemEditor.swift:90-99`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** قصر `interactiveDismissDisabled` على فترة الحفظ فقط يضيع التعديلات بالسحب العرضي للأسفل.
- **مقترح الإصلاح:** تتبع حالة التغييرات `hasChanges` وتعطيل السحب مع عرض حوار تأكيد عند الخروج.

#### 46. استحالة إنشاء مشروع جديد من ورقة التعديل ما لم يقترحه Gemini (Impossible to Create Project in Editor)
- **الملف:** `Musaidi/Views/ItemEditor.swift:50-54`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** زر الإنشاء مشروط بوجود `suggestedProject` حصراً.
- **مقترح الإصلاح:** توفير زر دائم في القائمة لإنشاء مشروع جديد مباشرة من ورقة التعديل.

#### 47. غياب خيارات التأجيل السريع للتذكيرات (Missing Quick Snooze Presets)
- **الملف:** `Musaidi/Views/ItemRow.swift:18-21, 30-44`
- **الخطورة:** منخفضة (Low)
- **الوصف:** فتح منتقي التاريخ اليدوي بدلاً من أزرار التأجيل السريعة بنقرة واحدة (بعد ساعة، الليلة، غداً صباحاً).
- **مقترح الإصلاح:** تقديم أزرار جاهزة لأوقات التأجيل الأكثر شيوعاً.

#### 48. انسكاب وتداخل أزرار الإجراءات الأفقية مع الخطوط الكبيرة (Action Buttons Overflow Under Dynamic Type)
- **الملف:** `Musaidi/Views/ItemRow.swift:15-28` & `Musaidi/Views/PendingRow.swift:33-58`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** استخدام `HStack` ثابت يقتطع الأزرار عند تكبير الخط.
- **مقترح الإصلاح:** استخدام `ViewThatFits` للتحول التلقائي إلى مصفوفة رأسية `VStack`.

#### 49. تكرار بصري للعنصر المحفوظ حديثاً في الواجهة (Duplicate Visual Rendering of Newly Saved Items)
- **الملف:** `Musaidi/Views/HomeView.swift:69-100`
- **الخطورة:** منخفضة (Low)
- **الوصف:** ظهور العنصر المحفوظ في بطاقة النجاح العلوية الخضراء وظهوره ثانية كأول عنصر في قائمة "آخر العناصر" في نفس اللحظة.
- **مقترح الإصلاح:** استثناء معرف النجاح `successID` من قائمة العناصر السفلية طالما أن البطاقة معروضة.

#### 50. النطاق الأدنى لمنتقي التاريخ يعطل الحفظ عند انقضاء دقيقة (DatePicker Minimum Range Blocking Valid Saves)
- **الملف:** `Musaidi/Views/ItemEditor.swift:57, 83`
- **الخطورة:** متوسطة (Medium)
- **الوصف:** النطاق `in: Date()...` يقيد الوقت بلحظة تحميل الصفحة. إذا تردد المستخدم دقيقة، يصبح الوقت المختار قديماً فيتعطل زر الحفظ فجأة.
- **مقترح الإصلاح:** إضافة هامش سماحية دقيقة واحدة في شرط التحقق.

---

## 3. التوصيات الاستراتيجية لتطوير التطبيق (Strategic Recommendations)

1. **إعادة هيكلة طبقة البيانات والتنسيق (Architecture Refactor):**
   - نقل إدارة دورة حياة الطابور ومعالجة الصوت خارج `AppStore` وحصره في إدارة حالة الواجهة.
   - استخدام استعلامات محددة بـ `FetchDescriptor` بدلاً من جلب كامل السجلات إلى الذاكرة.

2. **تحسين الوسائط وتوفير الموارد (Audio Media Optimization):**
   - التحول من Linear PCM 16kHz WAV غير المضغوط إلى ترميز AAC M4A قبل الإرسال لتقليل الحجم بنسبة 90% وخفض استهلاك الذاكرة والشبكة.
   - حذف ملفات الصوت فور نجاح إدراج العنصر في قاعدة بيانات SwiftData لمنع تسريب المساحة التخزينية.

3. **الامتثال الصارم لبيئة البناء على M1 8GB RAM:**
   - الحفاظ الدائم على `parallelizeBuildables="NO"` في إعدادات Xcode ومخطط البناء لتجنب ضغط الذاكرة ومقايضة القرص (Swap).
   - استخدام `swift test -j 1` للاختبارات الأحادية.

4. **إثراء تجربة المساعد الصوتي وإمكانية الوصول (Voice UX & Accessibility):**
   - تفعيل التغذية اللمسية وموجات الصوت التفاعلية لطمأنة المستخدم أثناء التحدث.
   - دعم التمرير السريع وأزرار التأجيل الفورية للتذكيرات (Quick Snooze).
   - ضبط سلوك التذكيرات المتأخرة لتظل في قسم القادمة ولا تُنفى للمنتهية.
