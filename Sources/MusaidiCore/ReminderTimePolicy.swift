import Foundation

/// Ground a lone numeric clock in the capture's local day. Explicit dates and
/// multi-clock requests stay with the semantic parser; elapsed clocks need review.
public enum ReminderTimePolicy {
    public static func apply(_ result: AnalysisResult, source: String, capturedAt: Date, timeZoneID: String) -> AnalysisResult {
        let text = source.normalizedArabicForSearch()
        let dated = #"(?:امس|امبارح|خلال|لمده|غد|بكر|بعد|قبل|منذ|عقب|كل |يومين|ايام|اسبوع|شهر|سنه|السبت|الاحد|الاثنين|الثلاثاء|الاربعاء|الخميس|الجمعه|نوفمبر|ديسمبر|يناير|فبراير|مارس|ابريل|مايو|يونيو|يوليو|اغسطس|سبتمبر|اكتوبر|رمضان|شوال|شعبان|رجب|محرم|صفر|ربيع|جمادي|الحجه|القعده|tomorrow|yesterday|next|after|every|monday|tuesday|wednesday|thursday|friday|saturday|sunday|january|february|march|april|may|june|july|august|september|october|november|december|\d+\s*[/.-]\s*\d+|(?:^|\s)يوم\s)"#
        guard result.items.count == 1, text.range(of: dated, options: .regularExpression) == nil,
              let zone = TimeZone(identifier: timeZoneID),
              let regex = try? NSRegularExpression(pattern: #"(?<!\d)([0-2]?\d)\s*:\s*([0-5]\d)(?!\d)"#) else { return result }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard matches.count == 1, let match = matches.first,
              var hour = Int(ns.substring(with: match.range(at: 1))), hour <= 23,
              let minute = Int(ns.substring(with: match.range(at: 2))) else { return result }
        let suffix = text
        let morning = suffix.range(of: #"(?:صباح|\bص\b|\bam\b)"#, options: .regularExpression) != nil
        let evening = suffix.range(of: #"(?:مساء|عصرا|ظهرا|ليلا|\bم\b|\bpm\b)"#, options: .regularExpression) != nil
        if morning && evening { return result }
        if morning || evening {
            guard (1...12).contains(hour) else { return result }
            hour = hour % 12 + (evening ? 12 : 0)
        }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
        var components = calendar.dateComponents([.year, .month, .day], from: capturedAt)
        components.hour = hour; components.minute = minute; components.second = 0
        guard let candidate = calendar.date(from: components),
              calendar.component(.hour, from: candidate) == hour,
              calendar.component(.minute, from: candidate) == minute else { return result }
        let formatter = ISO8601DateFormatter(); formatter.timeZone = zone
        let items = result.items.map { proposal -> Proposal in
            guard proposal.type == .reminder else { return proposal }
            let elapsed = candidate <= capturedAt
            let question = elapsed ? "الساعة المذكورة مضت في يوم التسجيل. هل تقصد وقتًا آخر اليوم أم يومًا آخر؟" : proposal.question
            return Proposal(transcript: proposal.transcript, type: proposal.type, title: proposal.title,
                            notes: proposal.notes, project: proposal.project,
                            due: elapsed ? nil : formatter.string(from: candidate),
                            confidence: elapsed ? 0 : proposal.confidence, question: question,
                            alertType: proposal.alertType)
        }
        return AnalysisResult(transcript: result.transcript, items: items)
    }
}
