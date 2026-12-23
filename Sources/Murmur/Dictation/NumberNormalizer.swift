import Foundation

/// Rewrites Chinese spoken-form numerals in the **final** transcript using
/// Murmur's writing standard:
/// - 1–9 ordinary counts (一个想法 / 两杯咖啡 / 三个人) stay Chinese;
/// - exact counts ≥10 and dates/times/money/percent/units/versions/phones
///   become Arabic digits;
/// - all approximations (两三个 / 一百多人 / 十几个 / 大约十个) stay Chinese;
/// - discourse ordinals (第一章 / 第一点 / 第一次) stay Chinese while ranks
///   and question numbers (第1名 / 第2题) use digits;
/// - idioms/fixed phrases and malformed numeral runs are never touched.
/// English number words stay exactly as spoken.
///
/// Qwen3-ASR does not expose inverse text normalization (`itn` is false for
/// its model family). This deterministic, local pass is applied only to the
/// finished transcript. It never rewrites wording, word order or punctuation.
enum NumberNormalizer {
    static func normalize(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        return ChineseNumerals.normalize(text)
    }
}

// MARK: - Chinese numerals

private enum ChineseNumerals {
    private static let digitValues: [Character: Int] = [
        "零": 0, "〇": 0, "○": 0, "一": 1, "幺": 1, "二": 2, "两": 2,
        "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9
    ]
    private static let unitValues: [Character: Int64] = [
        "十": 10, "百": 100, "千": 1000, "万": 10_000, "亿": 100_000_000
    ]

    /// Phrases that look numeric but are idioms or adverbs. Long numeric runs
    /// inside them would otherwise be converted (千万, 十万火急, 一日千里 …).
    private static let protectedPhrases: [String] = [
        "千万", "万万", "万千", "千百", "十万火急", "一日千里", "一日三秋",
        "一天到晚", "有一天", "一天天", "一天比一天", "三天两头", "一个劲",
        "一个样", "一回事", "一毛不拔", "九牛一毛", "一步登天", "一步步",
        "一步一步", "一步一个脚印", "一年到头", "一场空", "一度", "一度认为",
        "一五一十", "十有八九", "三心二意", "五花八门", "七上八下", "十全十美",
        "乱七八糟", "四面八方", "五湖四海", "千真万确", "万无一失", "百发百中",
        "千里迢迢", "接二连三", "不三不四", "朝三暮四", "举一反三", "独一无二",
        "说一不二", "数一数二", "三番五次", "一干二净", "一清二白", "七嘴八舌",
        "三言两语", "四通八达", "五颜六色", "七零八落", "九死一生", "十拿九稳",
        "半斤八两", "一马当先", "一石二鸟", "两全其美", "两败俱伤", "三思而行",
        "四面楚歌", "五体投地", "六神无主", "七手八脚", "八面玲珑", "九霄云外",
        "一帆风顺", "一鸣惊人", "一见钟情", "一心一意", "一举两得", "一刀两断",
        "一箭双雕", "两面三刀", "千家万户", "千军万马", "万水千山", "千山万水",
        "千言万语", "千头万绪", "千丝万缕", "千变万化", "万古长青", "万马奔腾",
        "万众一心", "百思不解", "百般", "千百年来", "零零散散", "零零星星",
        "零七八碎", "一塌糊涂", "一模一样的", "一模一样", "一场", "一阵", "一番",
        "一系列", "一部分", "一丝", "一口气", "一起", "一直", "一样", "一些",
        "一边", "一旦", "一定", "一般", "一向", "一时", "一手", "一头", "一味",
        "一概", "一并", "一同", "一致", "一切", "一半", "一会儿", "一点点",
        "一点儿", "一点一滴", "一下", "一下子", "一刹那", "一瞬间", "一转眼",
        "一眨眼", "一溜烟", "一团糟", "一窝蜂", "一边倒", "一模一样", "一辈子",
        "三角形", "三点一线", "一年半载", "三年五载", "一年一度", "三天打鱼两天晒网",
        "三天打鱼", "两天晒网", "一目十行", "十字路口", "十字架", "十字绣",
        "一日三餐", "五角星", "三角函数", "一元一次方程", "冰山一角",
        "一元复始", "十万八千里", "三十而立", "十年寒窗", "十年树木", "三十年河东"
    ]

    /// Units that make a preceding numeral a count/amount. Ordered longest
    /// first so “公里” wins over “公”. Single-character entries are matched as
    /// character prefixes.
    private static let measureSuffixes: [String] = [
        "摄氏度", "华氏度", "平方米", "立方米", "公里", "千米", "厘米", "毫米",
        "公斤", "千克", "毫克", "毫升", "分钟", "小时", "毫秒", "美元", "欧元",
        "英镑", "港元", "港币", "人民币", "日元", "韩元", "岁", "周岁", "个",
        "只", "条", "张", "本", "页", "行", "字", "位", "台", "部", "辆", "艘",
        "架", "件", "份", "项", "种", "类", "次", "遍", "趟", "回", "年", "月",
        "日", "号", "时", "分", "秒", "周", "天", "晚", "元", "块", "角", "毛",
        "米", "克", "斤", "吨", "升", "度", "倍", "层", "楼", "路", "线", "期",
        "届", "名", "人", "篇", "首", "集", "季", "级", "班", "组", "队", "排",
        "列", "章", "节", "段", "句", "声", "步", "杯", "碗", "盘", "瓶", "罐",
        "盒", "包", "袋", "箱", "桌", "把", "支", "根", "颗", "粒", "片", "朵",
        "棵", "间", "座", "栋", "幢", "笔", "单", "项", "度", "瓦", "伏", "安",
        "%", "％", "GB", "MB", "KB", "TB", "GHz", "MHz", "kHz", "千元", "百元",
        "万元", "亿元", "千赫", "千瓦时"
    ]

    private static let timePrefixes: [String] = [
        "上午", "下午", "中午", "早上", "早晨", "晚上", "凌晨", "夜晚", "傍晚",
        "白天", "今晚", "明早", "今天", "明天", "昨天", "现在", "刚刚", "大概"
    ]

    /// Suffixes that make a single digit (一–九) an explicit measurement,
    /// date/time, money amount, location number or other numeric unit rather
    /// than an ordinary small count. Everything else keeps the Chinese digit.
    private static let singleDigitNumericSuffixes: Set<String> = [
        "摄氏度", "华氏度", "平方米", "立方米", "公里", "千米", "厘米", "毫米",
        "公斤", "千克", "毫克", "毫升", "分钟", "小时", "毫秒", "美元", "欧元",
        "英镑", "港元", "港币", "人民币", "日元", "韩元", "元", "角", "毛",
        "米", "克", "斤", "吨", "升", "度", "倍", "瓦", "伏", "安",
        "GB", "MB", "KB", "TB", "GHz", "MHz", "kHz", "千元", "百元", "万元",
        "亿元", "千赫", "千瓦时",
        "年", "月", "日", "号", "时", "秒", "天", "周", "晚", "楼", "层",
        "岁", "周岁"
    ]

    /// 个 + a duration unit still counts as an exact time/unit quantity:
    /// 三个小时 → 3个小时, 三个月 → 3个月; 三个苹果 stays Chinese.
    private static let geUnitSuffixes: [String] = [
        "小时", "分钟", "秒钟", "星期", "礼拜", "钟头", "季度", "月"
    ]

    private static let timeFollowingPrefixes: [String] = [
        "开会", "开始", "出发", "结束", "上班", "下班", "上课", "下课", "起床",
        "睡觉", "吃饭", "见面", "碰头", "见", "到", "走", "来", "去", "回", "前", "后"
    ]

    /// Ordinals after 第 use digits only for ranks/identifiers; chapter,
    /// point and occurrence ordinals stay Chinese.
    private static let rankingSuffixes: [String] = [
        "名次", "名", "题", "号", "组", "队", "排", "位", "届", "期", "道", "卷", "页"
    ]

    private static let approximatePrefixWords: [String] = [
        "大约", "大概", "将近", "接近", "差不多", "约莫"
    ]
    private static let approximatePrefixChars: Set<Character> = ["近", "数", "几", "约"]
    private static let approximateLinkers: Set<Character> = ["有", "为", "是", "达"]
    private static let approximateTailWords: [String] = [
        "多", "几", "余", "来", "左右", "上下", "开外", "出头", "挂零"
    ]
    private static let phoneContextWords: [String] = [
        "电话", "手机号", "手机", "分机号", "分机", "号码", "报警", "热线", "座机", "传真", "验证码", "账号"
    ]
    private static let phraseBoundaries: Set<Character> = [
        "，", "。", "；", "：", "！", "？", ",", ".", ";", ":", "!", "?", " ",
        "\n", "\t", "（", "(", "）", ")", "、", "—", "-", "“", "”", "\"", "'"
    ]

    static func normalize(_ text: String) -> String {
        let chars = Array(text)
        let mask = protectedMask(chars)
        var out = String()
        out.reserveCapacity(chars.count)
        var i = 0

        while i < chars.count {
            if mask[i] {
                out.append(chars[i]); i += 1; continue
            }

            // Spoken version chains: v零点二点零 → v0.2.0.
            if i + 1 < chars.count, chars[i] == "v" || chars[i] == "V",
               isNumeral(chars[i + 1]), !mask[i + 1] {
                var j = i + 1
                var segments: [String] = []
                var hasDot = false
                while j < chars.count, isNumeral(chars[j]), !mask[j] {
                    let segEnd = scanRun(chars, from: j, mask: mask)
                    let segment = String(chars[j..<segEnd])
                    guard let rendered = digitwise(segment) ?? parseInteger(segment).map(String.init) else { break }
                    segments.append(rendered)
                    j = segEnd
                    if j + 1 < chars.count, chars[j] == "点", isNumeral(chars[j + 1]) {
                        hasDot = true; j += 1; continue
                    }
                    break
                }
                if hasDot, segments.count >= 2 {
                    out.append(chars[i]); out += segments.joined(separator: ".")
                    i = j; continue
                }
            }

            // 百分比 → X%. Approximate percentages stay Chinese:
            // 百分之十几 / 百分之八十左右 / 大约百分之八十.
            if i + 3 < chars.count, chars[i] == "百", chars[i + 1] == "分", chars[i + 2] == "之",
               isNumeral(chars[i + 3]) {
                let end = scanExpression(chars, from: i + 3, mask: mask)
                if hasApproximatePrefix(chars, before: i) || hasApproximateTail(chars, afterRawEnd: end) {
                    out.append(contentsOf: chars[i..<end]); i = end; continue
                }
                if let value = renderExpression(String(chars[(i + 3)..<end])) {
                    out += value + "%"
                    i = end
                    continue
                }
                out += "百分之"; i += 3; continue
            }
            if i + 2 < chars.count, chars[i] == "百", chars[i + 1] == "分", chars[i + 2] == "百" {
                let after = i + 3
                if hasApproximatePrefix(chars, before: i) || hasApproximateTail(chars, afterRawEnd: after) {
                    out.append(contentsOf: chars[i..<after]); i = after; continue
                }
                out += "100%"; i += 3; continue
            }

            // Multi-dot version chains without a leading v: 二点零点一 → 2.0.1.
            if isNumeral(chars[i]), !mask[i], let chain = versionChain(chars, from: i, mask: mask) {
                out += chain.output; i = chain.next; continue
            }

            if isNumeral(chars[i]) {
                let end = scanRun(chars, from: i, mask: mask)

                // Fractions such as 三分之一 are left in their spoken form.
                if end + 2 < chars.count, chars[end] == "分", chars[end + 1] == "之", isNumeral(chars[end + 2]) {
                    let denomEnd = scanRun(chars, from: end + 2, mask: mask)
                    out.append(contentsOf: chars[i..<denomEnd]); i = denomEnd; continue
                }

                if let converted = convertRun(chars, start: i, end: end, mask: mask) {
                    out += converted.output
                    i = converted.next
                    continue
                }
                // Keep the whole candidate together: 二三十 / 十五六 / 两三
                // are approximate expressions, not a convertible numeral plus
                // a convertible remainder.
                out.append(contentsOf: chars[i..<end]); i = end; continue
            }

            out.append(chars[i]); i += 1
        }
        return out
    }

    private static func protectedMask(_ chars: [Character]) -> [Bool] {
        var mask = [Bool](repeating: false, count: chars.count)
        let text = String(chars)
        for phrase in protectedPhrases {
            var search = text.startIndex..<text.endIndex
            while let range = text.range(of: phrase, range: search) {
                // Don't mask “千万” inside a genuine larger number like 三千万.
                let lower = text.distance(from: text.startIndex, to: range.lowerBound)
                if phrase == "千万" || phrase == "万万" || phrase == "千百" || phrase == "万千" {
                    if lower > 0, isNumeral(chars[lower - 1]) { search = range.upperBound..<text.endIndex; continue }
                }
                for k in lower..<(lower + phrase.count) where k < mask.count { mask[k] = true }
                search = range.upperBound..<text.endIndex
            }
        }
        return mask
    }

    private static func isNumeral(_ c: Character) -> Bool {
        digitValues[c] != nil || unitValues[c] != nil
    }

    private static func scanRun(_ chars: [Character], from start: Int, mask: [Bool]) -> Int {
        var i = start
        while i < chars.count, !mask[i], isNumeral(chars[i]) { i += 1 }
        return i
    }

    /// After 点 only digits and 十 (for clock minutes such as 十五) are read as
    /// the fractional part. This stops 一千 from swallowing the 千 of 千克.
    private static func scanFraction(_ chars: [Character], from start: Int, mask: [Bool]) -> Int {
        var i = start
        while i < chars.count, !mask[i], digitValues[chars[i]] != nil || chars[i] == "十" { i += 1 }
        return i
    }

    private static func scanExpression(_ chars: [Character], from start: Int, mask: [Bool]) -> Int {
        var end = scanRun(chars, from: start, mask: mask)
        while end < chars.count, chars[end] == "点", end + 1 < chars.count, isNumeral(chars[end + 1]) {
            end = scanFraction(chars, from: end + 1, mask: mask)
        }
        return end
    }

    private static func renderExpression(_ raw: String) -> String? {
        guard !raw.isEmpty else { return nil }
        if let dot = raw.firstIndex(of: "点") {
            let wholeRaw = String(raw[..<dot])
            let fracRaw = String(raw[raw.index(after: dot)...])
            guard let whole = parseInteger(wholeRaw), !fracRaw.isEmpty else { return nil }
            let fraction = digitwise(fracRaw) ?? parseInteger(fracRaw).map(String.init) ?? fracRaw
            return "\(whole).\(fraction)"
        }
        if let digits = digitwise(raw), raw.count > 1,
           raw.contains(where: { "零〇○幺".contains($0) }) || raw.count >= 5 { return digits }
        return parseInteger(raw).map(String.init)
    }

    private static func hasPrefix(_ chars: [Character], at index: Int, _ phrase: String) -> Bool {
        let p = Array(phrase)
        guard index >= 0, index + p.count <= chars.count else { return false }
        for k in 0..<p.count where chars[index + k] != p[k] { return false }
        return true
    }

    private static func hasMeasureSuffix(_ chars: [Character], at index: Int) -> Bool {
        measureSuffixAt(chars, at: index, mask: nil) != nil
    }

    private static func measureSuffixAt(_ chars: [Character], at index: Int, mask: [Bool]?) -> String? {
        for suffix in measureSuffixes where hasPrefix(chars, at: index, suffix) {
            if let mask {
                let p = Array(suffix)
                var blocked = false
                for k in 0..<p.count where index + k < mask.count && mask[index + k] { blocked = true; break }
                if blocked { continue }
            }
            return suffix
        }
        return nil
    }

    /// A numeral chain with at least two dots: 二点零点一 → 2.0.1. Single-dot
    /// expressions stay decimals; this only matches consecutive X点Y点Z chains.
    private static func versionChain(_ chars: [Character], from start: Int,
                                     mask: [Bool]) -> (output: String, next: Int)? {
        var index = start
        var segments: [String] = []
        var dots = 0
        while true {
            let end = scanRun(chars, from: index, mask: mask)
            guard end > index else { break }
            guard let rendered = renderExpression(String(chars[index..<end])) else { return nil }
            segments.append(rendered)
            index = end
            guard index + 1 < chars.count, chars[index] == "点",
                  !mask[index + 1], isNumeral(chars[index + 1]) else { break }
            dots += 1
            index += 1
        }
        guard dots >= 2 else { return nil }
        return (segments.joined(separator: "."), index)
    }

    private static func hasGeUnitSuffix(_ chars: [Character], at index: Int) -> Bool {
        for unit in geUnitSuffixes where hasPrefix(chars, at: index, unit) {
            let after = index + unit.count
            if unit == "月" {
                guard after < chars.count else { return true }
                let next = chars[after]
                if phraseBoundaries.contains(next) { return true }
                if "底初中末前后多来余左右的了时就才是内里间份".contains(next) { return true }
                return isNumeral(next)
            }
            if unit == "星期" || unit == "礼拜" {
                if after < chars.count, "一二三四五六日天末".contains(chars[after]) { return false }
            }
            return true
        }
        return false
    }

    private static func hasRankingSuffix(_ chars: [Character], at index: Int) -> Bool {
        rankingSuffixes.contains { hasPrefix(chars, at: index, $0) }
    }

    /// Approximation markers like 大约 / 近 / 数 / 几十 before a numeral.
    /// Also catches 大约有 X, 目前约有 X, 已有近 X, and an approximation that
    /// spans a date/time tail such as 大约三月五日.
    private static func hasApproximatePrefix(_ chars: [Character], before index: Int) -> Bool {
        guard index > 0 else { return false }
        let start = max(0, index - 8)
        let before = String(chars[start..<index])
        var base = before
        var hadLinker = false
        if let last = base.last, approximateLinkers.contains(last) {
            base.removeLast()
            hadLinker = true
        }
        for word in approximatePrefixWords {
            if base.hasSuffix(word) { return true }
            if base.hasSuffix(word + "有") || base.hasSuffix(word + "为") ||
               base.hasSuffix(word + "是") || base.hasSuffix(word + "达") { return true }
            if !hadLinker, let range = base.range(of: word, options: .backwards) {
                let tail = base[range.upperBound...]
                if !tail.isEmpty, tail.count <= 4,
                   !tail.contains(where: { phraseBoundaries.contains($0) }) { return true }
            }
        }
        if let last = base.last, approximatePrefixChars.contains(last) {
            if hadLinker { return true }
            if base.count > 1 {
                let prev = base[base.index(base.endIndex, offsetBy: -2)]
                if phraseBoundaries.contains(prev) || approximateLinkers.contains(prev) { return true }
            }
        }
        return false
    }

    /// Approximation markers after a numeral or its measure word: 一百多人,
    /// 三百人左右, 二十来岁, 一百多万, 三百人出头.
    private static func hasApproximateTail(_ chars: [Character], afterRawEnd end: Int) -> Bool {
        guard end < chars.count else { return false }
        let tail = String(chars[end..<min(chars.count, end + 5)])
        if approximateTailWords.contains(where: { tail.hasPrefix($0) }) { return true }
        return tail.contains("左右") || tail.contains("上下") || tail.contains("开外")
            || tail.contains("出头") || tail.contains("挂零")
    }

    private static func hasTimeFollowing(_ chars: [Character], from index: Int) -> Bool {
        guard index < chars.count else { return false }
        let tail = String(chars[index..<min(chars.count, index + 3)])
        return timeFollowingPrefixes.contains { tail.hasPrefix($0) }
    }

    private static func hasRankingPrefix(_ chars: [Character], beforeDi index: Int) -> Bool {
        let start = max(0, index - 3)
        let prefix = String(chars[start..<index])
        return ["排名", "排在", "位列", "位居", "排行", "名列", "排"].contains { prefix.hasSuffix($0) }
    }

    private static func hasPhoneContext(_ chars: [Character], before index: Int) -> Bool {
        let start = max(0, index - 6)
        let prefix = String(chars[start..<index])
        return phoneContextWords.contains { prefix.hasSuffix($0) }
    }

    private static func hasTimePrefix(_ chars: [Character], before index: Int) -> Bool {
        let start = max(0, index - 4)
        let before = String(chars[start..<index])
        return timePrefixes.contains { before.hasSuffix($0) }
    }

    private static func digitwise(_ raw: String) -> String? {
        var result = ""
        for c in raw {
            guard let d = digitValues[c] else { return nil }
            result.append(String(d))
        }
        return result
    }

    private static func parseInteger(_ raw: String) -> Int64? {
        if let digits = digitwise(raw), let value = Int64(digits) { return value }
        let chars = Array(raw)
        // A high unit with no leading number is not a cardinal: 万一 is an
        // idiom, not 11000. (十万 / 一百万 are valid and start with a digit or 十.)
        if let first = chars.first, let unit = unitValues[first], unit >= 10_000, chars.count > 1 {
            return nil
        }
        var total: Int64 = 0
        var section: Int64 = 0
        var number: Int64 = 0
        var lastUnit: Int64 = 0
        var zeroSinceUnit = false
        var sawAny = false
        var previousWasDigit = false

        for c in chars {
            if let d = digitValues[c] {
                sawAny = true
                if d == 0 {
                    zeroSinceUnit = true
                    number = 0
                    previousWasDigit = false
                } else {
                    if previousWasDigit { return nil } // 二三… is approximate, not a cardinal
                    number = Int64(d)
                    previousWasDigit = true
                }
                continue
            }
            guard let unit = unitValues[c] else { return nil }
            sawAny = true
            previousWasDigit = false
            if unit < 10_000 {
                let base = number == 0 ? 1 : number
                section += base * unit
                number = 0
                lastUnit = unit
                zeroSinceUnit = false
            } else {
                let group = section + number
                let base = group == 0 ? 1 : group
                total += base * unit
                section = 0
                number = 0
                lastUnit = unit
                zeroSinceUnit = false
            }
        }
        guard sawAny else { return nil }

        // Colloquial omitted lower unit: 一百二 → 120, 两千三 → 2300, 一万二 → 12000.
        if number > 0, lastUnit >= 100, !zeroSinceUnit {
            let multiplier = lastUnit / 10
            return total + section + number * multiplier
        }
        return total + section + number
    }

    private static func convertRun(_ chars: [Character], start: Int, end: Int,
                                   mask: [Bool]) -> (output: String, next: Int)? {
        let raw = String(chars[start..<end])
        let n = chars.count
        let prev: Character? = start > 0 ? chars[start - 1] : nil
        let next: Character? = end < n ? chars[end] : nil

        // Decimal or clock time: 三点一四 → 3.14, 下午三点十五分 → 下午3点15分.
        if next == "点" {
            // Approximations win over time: 大约三点, 三点左右, 十点左右.
            if hasApproximatePrefix(chars, before: start) || hasApproximateTail(chars, afterRawEnd: end) {
                return nil
            }
            // 第二点 / 第三点 are discourse ordinals, not clock times.
            if start > 0, chars[start - 1] == "第" { return nil }

            let hour = parseInteger(raw)
            let hasFraction = end + 1 < n && isNumeral(chars[end + 1]) && !mask[end + 1]
            if hasFraction {
                let fracEnd = scanFraction(chars, from: end + 1, mask: mask)
                let fracRaw = String(chars[(end + 1)..<fracEnd])
                let trailing: Character? = fracEnd < n ? chars[fracEnd] : nil
                let minute = parseInteger(fracRaw) ?? 0
                let fracHasUnit = fracRaw.contains(where: { unitValues[$0] != nil })
                var isTime = false
                if hour != nil, let hour, (0...24).contains(hour) {
                    if trailing == "分" {
                        isTime = (0...59).contains(minute)
                    } else if trailing == "刻" {
                        isTime = true
                    } else if trailing == "半" || trailing == "整" || trailing == "钟" {
                        isTime = true
                    } else if hasTimePrefix(chars, before: start) {
                        isTime = true
                    } else if fracHasUnit, (0...59).contains(minute) {
                        // 三点十五开始: 十 is a spoken number, not a decimal digit.
                        isTime = true
                    }
                }
                if isTime, let hour {
                    // 三点一刻 → 3点一刻: only the hour digit changes; 刻 stays.
                    if trailing == "刻" { return (String(hour), end) }
                    let minuteText = digitwise(fracRaw) ?? String(minute)
                    return ("\(hour)点\(minuteText)", fracEnd)
                }
                if let hour {
                    let fraction = digitwise(fracRaw) ?? String(minute)
                    var text = "\(hour).\(fraction)"
                    var next = fracEnd
                    // 一点五千克: 千 begins the measure 千克, not another unit.
                    if fracEnd < n, unitValues[chars[fracEnd]] != nil,
                       let suffix = measureSuffixAt(chars, at: fracEnd, mask: mask) {
                        text += suffix
                        next = fracEnd + suffix.count
                    }
                    return (text, next)
                }
                return nil
            }

            // 三点半 / 三点整 / 三点钟 / 三点开会: convert the hour, keep 点.
            // Without a time prefix or explicit clock ending, require a known
            // time-following phrase so 两点意见 / 三点水 / 三点一线 stay Chinese.
            let afterPoint: Character? = end + 1 < n ? chars[end + 1] : nil
            let explicitClock = afterPoint.map { "半整钟刻".contains($0) } ?? false
            if explicitClock || hasTimePrefix(chars, before: start) || hasTimeFollowing(chars, from: end + 1) {
                if let hour = parseInteger(raw), (0...24).contains(hour) {
                    return (String(hour), end)
                }
            }
            return nil
        }

        guard shouldConvert(raw: raw, prev: prev, end: end, chars: chars) else { return nil }
        let rendered: String?
        if let digits = digitwise(raw), raw.count > 1,
           raw.contains(where: { "零〇○幺".contains($0) }) || raw.count >= 5 {
            rendered = digits
        } else if let value = parseInteger(raw) {
            rendered = String(value)
        } else {
            rendered = nil
        }
        guard let rendered else { return nil }
        return (rendered, end)
    }

    private static func shouldConvert(raw: String, prev: Character?, end: Int,
                                      chars: [Character]) -> Bool {
        let n = chars.count
        let next: Character? = end < n ? chars[end] : nil
        let next2: Character? = end + 1 < n ? chars[end + 1] : nil
        let pureDigits = raw.allSatisfy { digitValues[$0] != nil }
        let hasDigit = raw.contains { digitValues[$0] != nil }
        let runStart = end - raw.count

        if next == "几" { return false }
        // 十几二十个人: a numeral right after 几 is its continuation, not a new number.
        if runStart > 0, chars[runStart - 1] == "几" { return false }
        if raw == "十", next == "分" {
            // 十分满意 is an adverb; 他考了十分 / 十分钟 is a number. 十分之X
            // is handled by the fraction branch before reaching here.
            if let n2 = next2, !phraseBoundaries.contains(n2), n2 != "钟" { return false }
        }
        if raw == "百", next == "分" { return false }               // 百分(比/百), not a count

        // 万一: a high unit followed by a digit with no leading number is a
        // malformed cardinal (an idiom), never 11000. parseInteger repeats
        // this guard for callers that parse directly.
        if let first = raw.first, let unit = unitValues[first], unit >= 10_000, raw.count > 1 {
            return false
        }

        let measureSuffix = measureSuffixAt(chars, at: end, mask: nil)

        // All approximations win over conversion, including before units,
        // times and percentages: 大约十公里 / 两天左右 / 百分之八十左右.
        if hasApproximatePrefix(chars, before: runStart) || hasApproximateTail(chars, afterRawEnd: end) {
            return false
        }

        // A bare unit without any digit is too ambiguous: 万分感谢 / 数百人 /
        // 近百万. 十/十万/十亿 are useful exact-number exceptions.
        if !hasDigit {
            guard raw.first == "十" else { return false }
            if prev == "第" { return hasRankingSuffix(chars, at: end) }
            if measureSuffix != nil || next == "块" || next == "钱" { return true }
            return raw.count > 1
        }

        if pureDigits {
            if raw.count == 1 {
                if raw == "零" { return false }
                if prev == "第" {
                    return hasRankingSuffix(chars, at: end)
                        || hasRankingPrefix(chars, beforeDi: runStart - 1)
                }
                // 一块钱 / 三块五毛 are amounts; 一块去 / 一块蛋糕 stay Chinese.
                // A bare price like 五块钱 is accepted, while 一块 is left alone
                // because it often means "together" (我们一块).
                if next == "块" {
                    if next2 == "钱" { return true }
                    if let n2 = next2, isNumeral(n2) { return true }
                    if raw != "一" {
                        if next2 == nil || phraseBoundaries.contains(next2!) { return true }
                    }
                    return false
                }
                // 三个小时 / 三个月: 个 + a duration unit is a numeric quantity.
                // Excludes 一个月亮/月饼 and 一个星期天 by checking the follow char.
                if next == "个", hasGeUnitSuffix(chars, at: end + 1) { return true }
                if let suffix = measureSuffix, singleDigitNumericSuffixes.contains(suffix) { return true }
                return false
            }
            // 零/〇/幺 and long digit strings are read digit-by-digit (二零二六, 幺三八…).
            if raw.contains(where: { "零〇○幺".contains($0) }) || raw.count >= 5 { return true }
            // 4-digit spoken years: 一九九八年 → 1998年.
            if raw.count == 4, next == "年" { return true }
            // Phone/short-code context: 报警电话一一九 / 分机号八八八八.
            if hasPhoneContext(chars, before: runStart) { return true }
            // 两三 / 七八 / 三五 are approximations, never convert. Ranges such
            // as 三到五 are approximations too.
            return false
        }

        guard raw.contains(where: { unitValues[$0] != nil }) else { return false }

        if prev == "第" {
            return hasRankingSuffix(chars, at: end)
                || hasRankingPrefix(chars, beforeDi: runStart - 1)
        }

        // Mixed adjacent digits (二三十, 十五六) express an approximate range.
        var previousWasDigit = false
        for c in raw {
            let isDigit = digitValues[c] != nil
            if isDigit {
                if digitValues[c] == 0 { previousWasDigit = false; continue }
                if previousWasDigit { return false }
                previousWasDigit = true
            } else {
                previousWasDigit = false
            }
        }
        return true
    }
}
