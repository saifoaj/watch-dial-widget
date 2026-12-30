import Foundation
// Checks on the watch's behaviour. Run with app/test.sh
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "  ok   " : "  FAIL ", what); if !ok { failures += 1 } }
func near(_ a: Double, _ b: Double, _ e: Double) -> Bool { abs(a - b) <= e }
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0, ns: Int = 0) -> Date {
    cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!.addingTimeInterval(Double(ns) / 1e9)
}
func mv(_ d: Date) -> Movement { Movement(d, calendar: cal) }

print("hands")
let a = mv(at(2025, 12, 14, 10, 9, 12))
check(near(a.minute, 55.2, 1e-6), "10:09:12 minute hand at 55.2 degrees")
check(near(a.hour, 304.6, 1e-6), "10:09:12 hour hand at 304.6 degrees")
check(near(a.seconds, 72, 1e-6), "12 s on the counter is 72 degrees")
check(near(mv(at(2026, 1, 1, 0, 0, 0)).hour, 0, 1e-9) && near(mv(at(2026, 1, 1, 12)).hour, 0, 1e-9), "midnight and noon both point at 12")
let steps = Set((0..<1000).map { mv(at(2026, 1, 1, 3, 0, 5, ns: $0 * 1_000_000 + 500_000)).seconds })
check(steps.count == 8, "seconds hand takes 8 steps in one second (got \(steps.count))")

print("calendar")
check(a.day == "SUN" && a.month == "DEC" && a.dayOfMonth == 14 && a.date == 126, "14 Dec 2025 is SUN DEC, pointer at 126 degrees as in the photo")
check(Movement.dateAngle(31) == 360 && Movement.dateAngle(1) == 9, "31 sits at 12 o'clock, 1 follows it")
check(Movement.dateAngle(16) - Movement.dateAngle(15) == 90, "15 to 16 is a 90 degree jump")
check((1...31).allSatisfy { d in d == 15 || d == 31 || Movement.dateAngle(d + 1) - Movement.dateAngle(d) == 9 }, "every other step is 9 degrees")
check((1...31).allSatisfy { let x = Movement.dateAngle($0); return x <= 135 || x >= 225 }, "the pointer never rests over the moon")
let nye = mv(at(2026, 12, 31, 23, 59, 59)), ny = mv(at(2027, 1, 1))
check(nye.month == "DEC" && ny.month == "JAN" && ny.day == "FRI" && mv(at(2027, 1, 1, 9)).date == 9, "new year rolls to FRI JAN 1")
check(mv(at(2028, 2, 29)).dayOfMonth == 29, "29 Feb 2028 exists")

print("the nightly date change")
func hand(_ d: Int, _ h: Int, _ mi: Int, _ s: Int = 0) -> Double { mv(at(2026, 1, d, h, mi, s)).date }
check(hand(15, 23, 59, 59) == 135 && hand(16, 0, 0) == 225, "leaps from 15 to 16 at midnight, with nothing in between")
check((0..<(800 * 96)).allSatisfy { let m = mv(at(2026, 1, 1).addingTimeInterval(Double($0) * 900)); return m.date == Movement.dateAngle(m.dayOfMonth) }, "rests exactly on today's number, every quarter of an hour for 800 days")
check(near(mv(at(2026, 3, 1, 9)).date, 9, 0) && near(mv(at(2026, 2, 28, 12)).date, 333, 0), "28 Feb to 1 Mar needs no correction")

print("quantième demonstration")
for today in [342.0, 63, 135, 225, 360] {
    let q = Quantieme(from: today, today: today); var last = q.angle(at: 0)!, forward = true, seen = Set<Int>(), t = 0.0, arrive = [Int: Double]()
    while let a = q.angle(at: t) {
        if a < last - 1e-9 { forward = false }
        for d in 0...16 where abs(a - 360 - (d == 0 ? 0 : Movement.dateAngle(d))) < 1e-6 { if arrive[d] == nil { arrive[d] = t }; if a == last { seen.insert(d) } }
        last = a; t += 0.001
    }
    let gaps = (2...15).map { arrive[$0]! - arrive[$0 - 1]! }
    check(forward && seen == Set(0...16) && near((last - today + 180).truncatingRemainder(dividingBy: 360), 180, 0.1), "today at \(Int(today)): forwards only, rests on 31, 1 to 15 and 16, ends on today")
    check(gaps[0..<9].allSatisfy { near($0, 0.13, 0.003) } && zip(gaps[8...], gaps[9...]).allSatisfy { $1 > $0 + 0.03 }, "  1 to 10 quick and even, then each day slower than the last")
    let leaving = Array(stride(from: arrive[15]!, to: arrive[16]!, by: 0.001)).last { abs(q.angle(at: $0)! - 495) < 1e-9 }!
    check(near(arrive[16]! - leaving, 0.1, 0.003), "  15 to 16 in \(String(format: "%.3f", arrive[16]! - leaving)) s, about \(Int(((arrive[16]! - leaving) * 120).rounded())) frames; whole show \(String(format: "%.1f", Quantieme.length)) s")
}

print("the show")
for strap in [true, false] {
    let demo = Quantieme(from: 261, today: 261), show = Show(demo: demo, x: 186, y: 221, unit: 110, width: 1512, height: 982, strap: strap), dt = 1.0 / 240
    let film = (0..<Int(Show.length / dt)).map { show.scene(at: Double($0) * dt)! }, a = film.first!, z = film.last!
    func home(_ s: Scene) -> Bool { abs(s.x - 186) < 0.1 && abs(s.y - 221) < 0.1 && abs(s.unit - 110) < 0.05 && abs(s.roll) < 0.02 && s.blur < 0.01 && s.dim < 0.01 && s.key > 0.99 && s.focus < 0.01 && s.flash < 0.01 && abs(s.strap - (strap ? 1 : 0)) < 0.01 }
    check(home(a) && home(z) && show.scene(at: Show.length) == nil && abs(z.hand.truncatingRemainder(dividingBy: 360) - 261) < 0.01, "\(strap ? "on its strap" : "watch only"): starts and ends exactly as the desktop shows it")
    var jump = 0.0, swell = 0.0, same = true
    for i in 1..<film.count {
        let t = Double(i) * dt, p = film[i - 1], s = film[i]; if abs(t - Show.leapEnd) > dt { jump = max(jump, hypot(s.x - p.x, s.y - p.y)); swell = max(swell, abs(log(s.unit / p.unit))) }
        if t >= Show.lead, let q = demo.angle(at: t - Show.lead), abs(q - s.hand) > 1e-9 { same = false }
    }
    check(jump < 9 && swell < 0.02, String(format: "the camera never jumps: at most %.1f pt in 1/240 s", jump)); check(same, "the date hand keeps to the agreed timing throughout")
    let close = show.scene(at: Show.leapEnd - 0.12)!, black = show.scene(at: Show.lead)!
    let fits = [135.0, 225].allSatisfy { let r = $0 * .pi / 180, x = close.x + 1.15 * close.unit * sin(r), y = close.y - 1.15 * close.unit * cos(r); return x > 0 && x < 1512 && y > 0 && y < 982 }
    check(fits && close.focus > 0.99 && close.unit > 1.5 * black.unit, "the 15th and the 16th are both in the close-up"); check(black.dim == 1 && abs(black.x - 756) < 0.5 && abs(black.y - 491) < 0.5, "centred on black when the days begin")
    var worst = 0.0, ends = true
    for c in stride(from: 0.02, to: Show.length, by: 0.37) {
        var s = show; s.cut = c; let b = s.scene(at: c)!, n = s.scene(at: c + 0.004)!; worst = max(worst, hypot(b.x - n.x, b.y - n.y)); let e = s.scene(at: c + Show.escape - 1e-4)!
        if !home(e) || abs(e.hand.truncatingRemainder(dividingBy: 360) - 261) > 0.01 || s.scene(at: c + Show.escape) != nil || n.hand < b.hand - 1e-9 { ends = false }
    }
    check(ends && worst < 9, "cut short at any moment, it glides home and the hand moves on to today")
    var quiet = show; quiet.calm = true
    check(stride(from: 0, to: Show.length, by: 0.1).allSatisfy { let s = quiet.scene(at: $0)!; return s.x == 186 && s.unit == 110 && s.flash == 0 && s.sparks < 0 }, "with Reduce Motion the watch stays where it is")
}

print("the light of the hour")
let tab = "# comment\nAE\t+2518+05518\tAsia/Dubai\nGB\t+513030-0000731\tEurope/London\nAR\t-3436-05827\tAmerica/Argentina/Buenos_Aires\n"
let dubai = Daylight.place(zone: TimeZone(identifier: "Asia/Dubai")!, list: tab), london = Daylight.place(zone: TimeZone(identifier: "Europe/London")!, list: tab), south = Daylight.place(zone: TimeZone(identifier: "America/Argentina/Buenos_Aires")!, list: tab)
check(near(dubai.latitude, 25.3, 0.001) && near(dubai.longitude, 55.3, 0.001) && near(london.latitude, 51.5083, 0.001) && near(london.longitude, -0.1253, 0.001) && near(south.latitude, -34.6, 0.001) && near(south.longitude, -58.45, 0.001), "reads a zone's city from the system's list")
check(near(Daylight.place(zone: TimeZone(secondsFromGMT: 14400)!, list: nil).longitude, 60, 0.001), "and makes do without one")
/// First moment after `t` at which the sun crosses the horizon as almanacs count it, 50 minutes of arc below.
func crossing(_ t: Date, _ p: Daylight.Place, rising: Bool) -> Date { var x = t; while !(Daylight.sun(at: x, p).rising == rising && (Daylight.sun(at: x, p).height > -0.833) == rising) { x += 20 }; return x }
func utc(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date { var c = DateComponents(); (c.year, c.month, c.day, c.hour, c.minute) = (y, mo, d, h, mi); var g = Calendar(identifier: .gregorian); g.timeZone = TimeZone(secondsFromGMT: 0)!; return g.date(from: c)! }
for (name, from, place, up, want) in [("London, midsummer sunrise 04:43 BST", utc(2026, 6, 21, 1, 0), london, true, utc(2026, 6, 21, 3, 43)), ("London, midsummer sunset 21:21 BST", utc(2026, 6, 21, 12, 30), london, false, utc(2026, 6, 21, 20, 21)),
                                      ("London, midwinter sunrise 08:04", utc(2026, 12, 21, 2, 0), london, true, utc(2026, 12, 21, 8, 4)), ("London, midwinter sunset 15:53", utc(2026, 12, 21, 12, 30), london, false, utc(2026, 12, 21, 15, 53))] {
    let off = crossing(from, place, rising: up).timeIntervalSince(want) / 60; check(abs(off) < 3, "\(name): \(String(format: "%.1f", off)) min off")
}
let dawn = crossing(utc(2026, 12, 29, 22, 0), dubai, rising: true), dusk = crossing(utc(2026, 12, 30, 9, 0), dubai, rising: false), clockTime = DateFormatter(); clockTime.timeZone = TimeZone(identifier: "Asia/Dubai"); clockTime.dateFormat = "HH:mm"
print("        Dubai, 30 Dec 2026: the sun rises \(clockTime.string(from: dawn)) and sets \(clockTime.string(from: dusk))")
var before = Daylight(height: -40, rising: false), smoothLight = true
for h in stride(from: -40.0, through: 80, by: 0.05) { let l = Daylight(height: h, rising: false); let a = l.ambient - before.ambient, b = l.sun - before.sun; if max(abs(a.x), abs(a.y), abs(a.z), abs(b.x), abs(b.y), abs(b.z), abs(l.night - before.night)) > 0.02 { smoothLight = false }; before = l }
check(smoothLight && Daylight(height: 40, rising: true) == { var d = Daylight(); d.side = -1; return d }() && !Daylight(height: -20, rising: false).sunny && Daylight(height: 2, rising: true).side == -1, "changes without steps; full daylight is the studio's; mornings light the left side, evenings the right")

print("the sound of the show")
let film = Show(demo: Quantieme(from: 270, today: 270), x: 1200, y: 400, unit: 120, width: 1512, height: 982, strap: true), track = Soundtrack(show: film, beat: 0.05, pan: 0.5)
func level(_ a: Double, _ b: Double) -> Float { let r = Int(a * Soundtrack.rate)..<Int(b * Soundtrack.rate); return max(track.left[r].map { abs($0) }.max()!, track.right[r].map { abs($0) }.max()!) }
let loudest = track.left.indices.max { abs(track.left[$0]) < abs(track.left[$1]) }!
check(near(Double(loudest) / Soundtrack.rate, Show.leapEnd, 0.012), "the loudest moment is the hand landing on the 16th, within \(Int(abs(Double(loudest) / Soundtrack.rate - Show.leapEnd) * 1000)) ms")
check(level(0, Show.length + 1.19) <= 0.701 && level(Show.length + 1.1, Show.length + 1.19) < 0.002 && level(0, 0.2) == 0, "never clips, and starts and ends in silence")
check(Soundtrack.days.enumerated().allSatisfy { i, t in level(t, t + 0.004) > 3 * level(t - 0.012, t - 0.001) && near(film.demo.angle(at: t - Show.lead)! , 360 + 9 * Double(i + 1), 0.6) }, "a click for each of the 15 days, as the hand arrives on it")
let held = Show.lead + Quantieme.leapStart; check(level(held - 0.15, held - 0.01) < 0.012 && level(held, held + 0.004) > 0.05, "the movement holds its breath before the leap")

print("phone schedule")
for start in [at(2026, 12, 29, 21, 40, 7), at(2027, 1, 14, 9, 12), at(2027, 2, 28, 23, 58, 30)] {
    let e = Schedule.moments(from: start, days: 2, calendar: cal); var worst = 0.0, same = true, k = 0
    for i in 0..<(2 * 1440 - 10) {
        let t = start.addingTimeInterval(Double(i) * 60); while k + 1 < e.count && e[k + 1] <= t { k += 1 }
        let shown = Movement(e[k], calendar: cal), real = Movement(t, calendar: cal); var d = abs(shown.date - real.date); d = min(d, 360 - d); worst = max(worst, d)
        if shown.day != real.day || shown.month != real.month || Schedule.moonStep(shown.moon) != Schedule.moonStep(real.moon) && Schedule.moonStep(shown.moon) + 1 != Schedule.moonStep(real.moon) { same = false }
    }
    check(same && worst == 0 && e.count < 32 && zip(e, e.dropFirst()).allSatisfy { $0 < $1 }, "\(e.count) pictures cover two days, the date hand on its number throughout")
}
check(Schedule.moments(from: at(2027, 1, 15, 20), calendar: cal).contains(at(2027, 1, 16)), "a new picture exactly at midnight for the leap to the 16th")

print("setting the watch's moon")
func plan(_ d: Date) -> MoonSetting { MoonSetting(d, calendar: cal) }
check(plan(at(2026, 12, 29, 17)).presses == 5 && near(plan(at(2026, 12, 29, 17)).lastFull.timeIntervalSince(at(2026, 12, 24, 1, 28)), 0, 3600), "29 Dec 2026: 5 presses after the full moon of 24 Dec")
check(plan(at(2026, 12, 24, 20)).presses == 0 && plan(at(2026, 12, 23, 9)).presses >= 28, "full moon day needs none, the day before a full round")
let year = (0..<730).map { at(2026, 1, 4).addingTimeInterval(Double($0) * 86400) }
check(year.allSatisfy { plan($0).presses == plan($0.addingTimeInterval(23 * 3600)).presses }, "the answer does not change during a day")
check(year.allSatisfy { (0...30).contains(plan($0).presses) } && zip(year, year.dropFirst()).allSatisfy { let a = plan($0).presses, b = plan($1).presses; return b == a + 1 || b == 0 }, "grows by one a day and restarts at each full moon, for two years")
check(!MoonSetting.isSafe(at(2026, 1, 1, 22), calendar: cal) && !MoonSetting.isSafe(at(2026, 1, 1, 2, 59), calendar: cal) && MoonSetting.isSafe(at(2026, 1, 1, 3), calendar: cal) && MoonSetting.isSafe(at(2026, 1, 1, 21, 59), calendar: cal), "pushers barred 22:00 to 03:00 only")

print("a different strap every day")
let days = (0..<2100).map { Strap.day(at(2026, 1, 1)) + $0 }, worn = days.map(Strap.of)
check(zip(worn, worn.dropFirst()).allSatisfy { $0 != $1 }, "never the same two days running, over \(days.count) days")
let first = days.firstIndex { $0 % Strap.allCases.count == 0 }!, weeks = stride(from: first, to: days.count - 7, by: 7).map { Array(worn[$0..<$0 + 7]) }
check(weeks.allSatisfy { Set($0).count == Strap.allCases.count }, "all \(Strap.allCases.count) straps come round every week, for \(weeks.count) weeks")
check(Set(weeks.map { $0.map(\.rawValue) }).count > weeks.count * 9 / 10, "in a new order nearly every week")
check(days.map(Strap.of) == worn && Set(Strap.allCases.map(\.index)).count == Strap.allCases.count, "the same answer every time it is asked")
for z in ["Asia/Dubai", "Europe/London", "America/New_York"] {
    let zone = TimeZone(identifier: z)!; var c = Calendar(identifier: .gregorian); c.timeZone = zone; var day = c.date(from: DateComponents(year: 2026, month: 1, day: 1))!, ok = true
    for _ in 0..<800 { let n = c.date(byAdding: .day, value: 1, to: day)!; ok = ok && Strap.day(n, in: zone) == Strap.day(day, in: zone) + 1 && Strap.day(n.addingTimeInterval(-1), in: zone) == Strap.day(day, in: zone); day = n }
    check(ok, "\(z): changes exactly at midnight on 800 days running, clock changes included")
}

print("turning the crown")
do {
    let now = at(2026, 12, 30, 10, 8, 36), day = 86400.0
    func turned(_ points: Double, _ seconds: Double) -> Travel { var t = Travel(at: 0, stopped: now); let n = max(1, Int(seconds * 60)); for _ in 0..<n { t.turn(points / Double(n), over: 1 / 60.0, radius: 24); t.step(1 / 60.0) }; for _ in 0..<60 { t.step(1 / 60.0) }; return t }
    let slow = turned(60, 1.5), quick = turned(300, 0.3), back = turned(-300, 0.3)
    check(slow.ahead > 1 * 3600 && slow.ahead < 2 * 3600, String(format: "a slow 60 points is %.1f hours", slow.ahead / 3600))
    check(quick.ahead > 3 * day && quick.ahead < 10 * day && near(back.ahead, -quick.ahead, 1), String(format: "a flick of 300 points is %.1f days, and as many the other way", quick.ahead / day))
    var far = turned(20000, 2); check(far.ahead == Travel.farthest || near(far.ahead, Travel.farthest, 60), "never more than \(Int(Travel.farthest / day)) days")
    check(quick.shown(at: 5, now: now.addingTimeInterval(5)) == now.addingTimeInterval(quick.ahead) && quick.seconds(at: 5, now: 246) == 216, "held, the watch stands still, its seconds too")
    for (n, t0) in [("a few hours", slow), ("days", quick), ("days back", back), ("a year", far)] {
        var t = t0; let from = t.shown(at: 10, now: now.addingTimeInterval(10))!; t.release(at: 10, now: now.addingTimeInterval(10)); var times = [(Double, Double)](), x = 10.0, angle = 0.0
        while let s = t.shown(at: x, now: now.addingTimeInterval(x)) { times.append((x, s.timeIntervalSince(now.addingTimeInterval(x)))); t.step(1 / 120.0); angle = t.angle; x += 1 / 120.0 }
        let gap = abs(times[0].1), falls = zip(times, times.dropFirst()).allSatisfy { abs($0.1) >= abs($1.1) - 1e-6 && $0.1 * $1.1 >= -1e-6 }
        check(near(times[0].1, from.timeIntervalSince(now.addingTimeInterval(10)), 0.01) && falls && abs(times.last!.1) < max(2, gap * 1e-4) && x - 10 > 0.75 && x - 10 < 1.6, String(format: "from %@ away it comes straight home in %.2f s, ending %.1f s off", n, x - 10, abs(times.last!.1)))
        check(t.pull(at: x) < 0.001 && t.pushed! < x && t.pushed! > x - 0.05 && abs((angle / Travel.flute).rounded() * Travel.flute - angle) < 0.01, "   the crown is in, its flutes where they were")
    }
    far.release(at: 1, now: now); check(slow.pull(at: 0) == 0 && near(slow.pull(at: 0.6), 1, 0.01) && stride(from: 0.0, to: 1, by: 0.01).allSatisfy { slow.pull(at: $0) < 1.12 }, "it comes out with a small jerk")
}
for c in Soundtrack.Clip.allCases { let t = Soundtrack(clip: c), p = t.left.map(abs).max()!; check(p > 0.01 && p < 0.5 && t.left.last! == 0 && t.left.firstIndex { abs($0) == p }! < Int(0.02 * Soundtrack.rate), "\(c): sounds at once and dies away") }

print("turning it over")
do {
    let go = Flip(toBack: true), home = Flip(toBack: false), all = stride(from: 0.0, to: Flip.length + 2 * Flip.hold, by: 1 / 120.0).map { $0 }, a = all.map { go.angle(at: $0)! }
    check(a[0] == 0 && near(a.last!, .pi, 1e-3) && go.angle(at: Flip.length + 2 * Flip.hold) == nil && zip(a, a.dropFirst()).allSatisfy { $1 >= $0 }, "it goes from the dial to the back without ever stopping short or going too far")
    check(all.allSatisfy { near(go.angle(at: $0)! + home.angle(at: $0)!, .pi, 1e-9) }, "and the same way back")
    check(all.filter { $0 < Flip.hold || $0 > Flip.length + Flip.hold }.allSatisfy { [0, .pi].contains(go.angle(at: $0)!) }, "it stands still while the windows change over")
    func swing(_ n: Double, from: Rotor = Rotor(), _ x: Double, _ y: Double = 0, rate: Double = 60) -> (Rotor, [Double]) { var r = from, all = [Double](); for _ in 0..<Int(n * rate) { r.step(1 / rate, leanX: x, leanY: y); all.append(r.angle) }; return (r, all) }
    let still = swing(5, 0).0, (right, path) = swing(6, 0.15), left = swing(6, -0.15).0, deg = 180 / Double.pi
    check(still.angle == 0 && still.speed == 0, "the rotor hangs still while nothing moves")
    check(right.angle < -0.5 && right.angle > -0.9 && near(right.angle, -left.angle, 1e-9) && near(right.angle, Rotor.rest(0.15, 0), 0.002), String(format: "it comes to rest %.0f degrees towards the pointer, on either side", -right.angle * deg))
    check(path.min()! < right.angle * 1.35 && path.lastIndex { abs($0 - right.angle) > 0.02 }! < 60 * 5, String(format: "swinging past to %.0f degrees first, and quiet after %.1f s", -path.min()! * deg, Double(path.lastIndex { abs($0 - right.angle) > 0.02 }!) / 60))
    check(near(swing(1.3, 0.15, rate: 60).0.angle, swing(1.3, 0.15, rate: 120).0.angle, 0.01), "the same at 60 and at 120 frames a second")
    var hit = Rotor(); hit.kick(60); for _ in 0..<600 { hit.step(1 / 60) }; check(abs(hit.angle) < 0.05 && hit.wound > 6, "flung right round it still ends hanging down, having wound the watch")
    var worst = Rotor(), ok = true; for i in 0..<4000 { worst.step(i % 9 == 0 ? 0.5 : 1 / 60, leanX: sin(Double(i)), leanY: cos(Double(i) * 1.7), pushX: 1.6 * sin(Double(i) * 0.3), pushY: 1.6 * cos(Double(i) * 0.2)); ok = ok && abs(worst.angle) <= .pi && abs(worst.speed) <= 40 }; check(ok, "and nothing it is put through upsets it")
    check((0..<16).allSatisfy { abs(Balance.at(1000 + Double($0) / 8, open: 0).angle) < 1e-6 } && near(Balance.at(1000 + 1 / 16.0, open: 0).angle * deg, 285, 0.01) && near(Balance.at(1000 + 3 / 16.0, open: 0).angle * deg, -285, 0.01), "the balance swings 285 degrees either way, through the middle on every beat of the seconds hand")
    let t = Soundtrack(turning: 0.2), loud = t.left.indices.max { abs(t.left[$0]) < abs(t.left[$1]) }!; check(abs(t.left[loud]) > 0.01 && abs(t.left[loud]) < 0.5 && t.left.last! == 0 && Double(loud) / Soundtrack.rate < Flip.length + Flip.hold + 0.05, "its sound is soft and ends with it")
}

print("carrying it about")
do {
    func carry(from s: Sway = Sway(), _ v: SIMD2<Double>, _ seconds: Double, rate: Double = 120) -> (Sway, [SIMD2<Double>]) { var s = s, all = [SIMD2<Double>](); for _ in 0..<Int(seconds * rate) { s.step(1 / rate, moved: v / rate); all.append(s.tilt) }; return (s, all) }
    func size(_ v: SIMD2<Double>) -> Double { (v * v).sum().squareRoot() }
    let deg = 180 / Double.pi, slow = carry([80, 0], 2).0.tilt, right = carry([950, 0], 2), up = carry([0, -950], 2).0.tilt, fast = carry([30000, 30000], 2)
    check(right.0.tilt.x > 0 && right.0.tilt.y == 0 && near(up.y, -right.0.tilt.x, 1e-9) && near(asin(right.0.tilt.x) * deg, 14.4, 0.3), String(format: "it tips the way it goes: %.1f degrees at a brisk pace", asin(right.0.tilt.x) * deg))
    check(asin(slow.x) * deg < 2, String(format: "put in its place slowly it hardly does: %.1f degrees", asin(slow.x) * deg)); check(fast.1.allSatisfy { size($0) <= Sway.most * 1.1501 }, String(format: "and however it is flung, never more than %.0f degrees", asin(Sway.most * 1.15) * deg))
    let down = carry(from: right.0, .zero, 3).1, back = down.map(\.x).min()!, quiet = down.lastIndex { size($0) > 0.002 }!
    check(back < -0.02 && back > -right.0.tilt.x * 0.35 && Double(quiet) / 120 < 1.3 && down.last! == .zero, String(format: "put down it rocks %.1f degrees past level and lies still after %.1f s", asin(-back) * deg, Double(quiet) / 120))
    check(near(carry([950, 300], 0.4, rate: 60).0.tilt.x, carry([950, 300], 0.4, rate: 120).0.tilt.x, 0.012), "the same at 60 and at 120 frames a second")
    var jerky = Sway(), worst = 0.0; for i in 0..<240 { jerky.step(1 / 120, moved: i % 2 == 0 ? [950 / 60, 0] : .zero); if i > 120 { worst = max(worst, abs(jerky.tilt.x - right.0.tilt.x)) } }; check(worst < 0.012, "a mouse that reports only every other frame does not make it shake")
    var late = right.0; late.step(3); check(size(late.tilt) <= Sway.most * 1.15 && carry(from: late, .zero, 3).0.level, "nor does a long pause upset it")
}

print("the name on the back")
do {
    // a made-up one, with a loop in the pen's line
    let json = #"{"font":"TimesNewRomanPS-BoldMT","runs":[],"width":0.6,"baseline":0,"flourish":"","flourishWidth":0.006,"emblem":"","emblemY":0,"back":{"lines":[{"scale":1,"radius":1.18,"middle":180,"on":"raised"},{"scale":0.6,"radius":0.55,"middle":-8,"on":"gilt"},{"text":"ABOVE","cap":0.08,"radius":1.11,"from":-20,"to":20,"on":"raised"}],"name":{"runs":[{"text":"ANYBODY","cap":0.07}],"from":-0.4,"to":0.4,"pen":["-0.45,-0.09,0.02 -0.47,0,0.006 -0.52,-0.01,0.01 -0.50,-0.03,0.008 -0.47,0.01,0.005 -0.40,0.045,0.014 0,0.04,0.014 0.45,0.035,0.006"]}}}"#
    let s = try JSONDecoder().decode(Signature.self, from: Data(json.utf8)), all = s.back!.lines.map { Works.writing($0, s)! }, low = Works.reach(all[0]), gold = Works.reach(all[1]), high = Works.reach(all[2])
    check(low.lowerBound > Works.plate.lowerBound && low.upperBound < Works.plate.upperBound && high.lowerBound > Works.plate.lowerBound && high.upperBound < Works.plate.upperBound, String(format: "both plates hold their writing: from %.3f to %.3f and from %.3f to %.3f", low.lowerBound, low.upperBound, high.lowerBound, high.upperBound))
    check(all[0].boundingBox.midY > 1 && abs(all[0].boundingBox.midX) < 0.06 && all[1].boundingBox.midY < 0 && gold.upperBound < 0.65, "the name reads below on the case, and above in gold on the movement")
    let at = { (u: CGFloat, v: CGFloat) -> CGPoint in let a = CGFloat.pi - u / 1.18; return CGPoint(x: sin(a) * (1.18 + v), y: -cos(a) * (1.18 + v)) }
    check([(-0.2, 0.0425), (0, 0.04), (0.2, 0.0385)].allSatisfy { all[0].contains(at($0.0, $0.1)) } && !all[0].contains(at(0, 0.0275)) && !all[0].contains(at(-0.499, -0.013)), "the line runs under the letters, clear of them, and its loop is open")
}

print("changing the strap")
let swap = StrapChange(reach: 6.4), moments = stride(from: 0.0, to: StrapChange.length, by: 1 / 120.0).map { ($0, swap.at($0)!) }
check(moments.first!.1 == StrapChange.Moment() && swap.at(StrapChange.length) == nil && moments.last!.1.whole == 1 && moments.last!.1.out < 0.0002, "begins and ends as one piece, with nothing left out of place")
let turned = moments.firstIndex { $0.1.next }!
check(moments[turned - 1].1.out == 6.4 && moments[turned].1.out > 6.0 && !moments[turned...].contains { !$0.1.next }, "the new strap comes on only when the old one is off the screen")
check(zip(moments, moments.dropFirst()).allSatisfy { $0.1.next != $1.1.next || ($0.1.next ? $1.0 > StrapChange.snap || $1.1.out <= $0.1.out + 1e-9 : $1.1.out >= $0.1.out) }, "the old one only ever leaves, and the new one only ever arrives")
check(moments.allSatisfy { $0.1.whole == 0 || $0.1.out < 0.0005 }, "it is never drawn as one piece while the strap is off")
for (a, b) in [(Strap.black, Strap.tan), (.tan, .steel)] {
    let t = Soundtrack(changeTo: b, from: a, pan: 0.3), r = Soundtrack.rate, loud = t.left.indices.max { abs(t.left[$0]) < abs(t.left[$1]) }!, at_ = Double(loud) / r
    let rest = t.left.indices.filter { abs(Double($0) / r - at_) > 0.03 }.map { abs(t.left[$0]) }.max()!
    check(abs(at_ - StrapChange.snap) < 0.02 && abs(t.left[loud]) < 0.72 && rest < abs(t.left[loud]) * 0.8 && t.left.last! == 0, "\(b.rawValue): the loudest moment is the click home, \(String(format: "%.0f", (at_ - StrapChange.snap) * 1000)) ms after it is seen")
}

print("moon against every new and full moon of 2026 and 2027 (US Naval Observatory)")
let usno = "2026-01-03 10:03 full|2026-01-18 19:52 new|2026-02-01 22:09 full|2026-02-17 12:01 new|2026-03-03 11:38 full|2026-03-19 01:23 new|2026-04-02 02:12 full|2026-04-17 11:52 new|2026-05-01 17:23 full|2026-05-16 20:01 new|2026-05-31 08:45 full|2026-06-15 02:54 new|2026-06-29 23:56 full|2026-07-14 09:43 new|2026-07-29 14:36 full|2026-08-12 17:37 new|2026-08-28 04:18 full|2026-09-11 03:27 new|2026-09-26 16:49 full|2026-10-10 15:50 new|2026-10-26 04:12 full|2026-11-09 07:02 new|2026-11-24 14:53 full|2026-12-09 00:52 new|2026-12-24 01:28 full|2027-01-07 20:24 new|2027-01-22 12:17 full|2027-02-06 15:56 new|2027-02-20 23:23 full|2027-03-08 09:29 new|2027-03-22 10:44 full|2027-04-06 23:51 new|2027-04-20 22:27 full|2027-05-06 10:58 new|2027-05-20 10:59 full|2027-06-04 19:40 new|2027-06-19 00:44 full|2027-07-04 03:02 new|2027-07-18 15:45 full|2027-08-02 10:05 new|2027-08-17 07:29 full|2027-08-31 17:41 new|2027-09-15 23:03 full|2027-09-30 02:36 new|2027-10-15 13:47 full|2027-10-29 13:36 new|2027-11-14 03:26 full|2027-11-28 03:24 new|2027-12-13 16:09 full|2027-12-27 20:12 new"
var worst = 0.0, count = 0
for e in usno.split(separator: "|") {
    let n = e.split(whereSeparator: { "- :".contains($0) }), d = at(Int(n[0])!, Int(n[1])!, Int(n[2])!, Int(n[3])!, Int(n[4])!)
    var x = Movement.moonPhase(d) - (n[5] == "full" ? 0.5 : 0); x -= x.rounded(); worst = max(worst, abs(x) * 180); count += 1
}
check(count == 50 && worst < 0.5, "\(count) events, worst error \(String(format: "%.2f", worst)) degrees on the disc")

print("moon (published times, UTC)")
func off(_ d: Date, _ target: Double) -> Double { var x = Movement.moonPhase(d) - target; x -= x.rounded(); return abs(x) * Movement.synodicMonth * 24 }
for (n, d, t) in [("total lunar eclipse 3 Mar 2026 11:38", at(2026, 3, 3, 11, 38), 0.5), ("total solar eclipse 12 Aug 2026 17:37", at(2026, 8, 12, 17, 37), 0.0),
                  ("total solar eclipse 8 Apr 2024 18:21", at(2024, 4, 8, 18, 21), 0.0), ("total lunar eclipse 14 Mar 2025 06:55", at(2025, 3, 14, 6, 55), 0.5)] {
    let h = off(d, t); check(h < 6, "\(n): \(String(format: "%.1f", h)) h off")
}
check(near(mv(at(2026, 3, 3, 11, 38)).moon, 0, 2), "full moon stands centred in the window")
check(mv(at(2026, 3, 10)).moon > 0 && mv(at(2026, 2, 24)).moon < 0, "waxing on the left, waning on the right")
print(failures == 0 ? "all passed" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
