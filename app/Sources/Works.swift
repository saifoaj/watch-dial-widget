import AppKit
import CoreText

/// What is written on the back of the owner's own watch, and the shape of its rotor. Part of the personal signature file, never in git.
struct Inscription: Decodable {
    struct Line: Decodable {
        /// `text`, or with none the maker's `name`, `scale` times its size and centred on `middle`.
        let text: String?, font: String?, cap: CGFloat?, scale: CGFloat?, middle: CGFloat?
        /// Along a circle, in degrees clockwise from 12 from the first letter to the last, or straight and centred `at` a point of the movement.
        let radius: CGFloat?, from: CGFloat?, to: CGFloat?, at: [CGFloat]?
        /// `raised`, `engraved` or `gilt`; `frame` draws a box round it.
        let on: String, frame: Bool?
    }
    /// The maker's name as it is cut into the case: letters set `from` one place `to` another along their foot, and what is drawn with a pen in one go,
    /// the first letter, the line under the name and the loops at its ends, as points "along,down,width".
    struct Name: Decodable { let runs: [Signature.Run], from: CGFloat, to: CGFloat, pen: [String] }
    struct Seal: Decodable { let above: String, below: String, angle: CGFloat, radius: CGFloat }
    let lines: [Line], seal: Seal?, name: Name?
    /// The openings of the rotor, as paths in the movement's own measure.
    let windows: [String]?
}

/// How a surface was finished; mirrors the constants in Back.metal.
enum Finish: UInt32 { case polished = 0, brushed, striped, perled, circular, sunray, blasted, ruby, blued, gilt, brass, dark, keep, ring, wall }

/// One part as the graphics chip sees it: an outline and what lies inside it. Mirrors `Stamp` in Back.metal.
struct Stamp {
    var box = SIMD4<Float>(), tint = SIMD4<Float>(1, 1, 1, 1), centre = SIMD2<Float>(), size: Float = 0, angle: Float = 0
    var z: Float = 0, bevel: Float = 0, dome: Float = 0, relative: Float = 0
    var first: UInt32 = 0, count: UInt32 = 0, finish: UInt32 = 0, over: UInt32 = 0
}

/// The back of the watch: every part of the movement that shows through the glass, laid one on another from the plate up, and the case back around it.
/// Drawn in the measure of the reference picture, 0.0012 dial units to a step, with the middle of the movement at (825, 885).
struct Works {
    static let step: CGFloat = 0.0012, middle = CGPoint(x: 825, y: 885)
    /// The balance: its middle and radius, in dial units, and how high it swings.
    static let balance = SIMD2<Float>(0.0564, 0.4680), wheel = SIMD2<Float>(0.3096, 0.0540)
    /// The two sunk plates of the case back, above and below: from here to there out from the middle.
    static let plate: ClosedRange<CGFloat> = 1.062...1.250
    private(set) var stamps: [Stamp] = [], lines: [SIMD4<Float>] = []
    private var over = false

    private static func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - middle.x) * step, y: (y - middle.y) * step) }
    private static let place = CGAffineTransform(a: step, b: 0, c: 0, d: step, tx: -middle.x * step, ty: -middle.y * step)

    // MARK: outlines

    /// A path as straight pieces.
    static func pieces(_ p: CGPath, fine: Int = 10) -> [SIMD4<Float>] {
        var out: [SIMD4<Float>] = [], here = CGPoint.zero, start = CGPoint.zero
        func to(_ q: CGPoint) { if q != here { out.append(SIMD4(Float(here.x), Float(here.y), Float(q.x), Float(q.y))) }; here = q }
        p.applyWithBlock { e in
            let k = e.pointee, a = here
            switch k.type {
            case .moveToPoint: if here != start { to(start) }; here = k.points[0]; start = here
            case .addLineToPoint: to(k.points[0])
            case .addQuadCurveToPoint: let b = k.points[0], c = k.points[1]; for i in 1...fine { let t = CGFloat(i) / CGFloat(fine), u = 1 - t; to(CGPoint(x: u*u*a.x + 2*u*t*b.x + t*t*c.x, y: u*u*a.y + 2*u*t*b.y + t*t*c.y)) }
            case .addCurveToPoint: let b = k.points[0], c = k.points[1], d = k.points[2]; for i in 1...fine { let t = CGFloat(i) / CGFloat(fine), u = 1 - t, w = (u*u*u, 3*u*u*t, 3*u*t*t, t*t*t); to(CGPoint(x: w.0*a.x + w.1*b.x + w.2*c.x + w.3*d.x, y: w.0*a.y + w.1*b.y + w.2*c.y + w.3*d.y)) }
            default: to(start)
            }
        }
        if here != start { to(start) }; return out
    }
    /// A closed outline through `points`, "x,y" or "x,y,r" with the corner rounded to r, in the movement's measure.
    static func outline(_ points: String, round: CGFloat = 0) -> CGPath {
        let v = points.split(separator: " ").map { $0.split(separator: ",").map { CGFloat(Double($0)!) } }, n = v.count, p = CGMutablePath()
        func pt(_ i: Int) -> CGPoint { let q = v[(i + n) % n]; return CGPoint(x: q[0], y: q[1]) }
        p.move(to: CGPoint(x: (pt(-1).x + pt(0).x) / 2, y: (pt(-1).y + pt(0).y) / 2))
        for i in 0..<n {
            let a = pt(i - 1), b = pt(i), c = pt(i + 1), half = min(hypot(a.x - b.x, a.y - b.y), hypot(c.x - b.x, c.y - b.y)) / 2, turn = abs(atan2((b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x), (b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)))
            let r = min(v[i].count > 2 ? v[i][2] : round, half / max(tan(turn / 2), 1e-3) * 0.98); if r > 0.5, turn > 0.02 { p.addArc(tangent1End: b, tangent2End: c, radius: r) } else { p.addLine(to: b) }
        }
        p.closeSubpath(); var t = place; return p.copy(using: &t)!
    }
    private static func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath { var t = place; return CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: &t) }
    /// A toothed wheel; `sharp` 0 square to 1 pointed.
    private static func gear(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, teeth n: Int, depth: CGFloat, sharp: CGFloat) -> CGPath {
        let p = CGMutablePath(); for i in 0..<n { for (f, d) in [(-0.27, 1.0), (-0.24 * (1 - sharp), 0.0), (0.24 * (1 - sharp), 0.0), (0.27, 1.0)] as [(CGFloat, CGFloat)] {
            let a = (CGFloat(i) + f) * 2 * .pi / CGFloat(n), q = CGPoint(x: x + cos(a) * (r - d * depth), y: y + sin(a) * (r - d * depth)); if i == 0, f < -0.26 { p.move(to: q) } else { p.addLine(to: q) } } }
        p.closeSubpath(); var t = place; return p.copy(using: &t)!
    }
    private static func bar(_ x: CGFloat, _ y: CGFloat, _ length: CGFloat, _ width: CGFloat, _ degrees: CGFloat) -> CGPath {
        var t = CGAffineTransform(translationX: x, y: y).rotated(by: degrees * .pi / 180).concatenating(place); return CGPath(rect: CGRect(x: -length / 2, y: -width / 2, width: length, height: width), transform: &t)
    }

    // MARK: laying parts

    private mutating func lay(_ p: CGPath, _ f: Finish, z: CGFloat, holes: [CGPath] = [], bevel: CGFloat = 0, dome: Bool = false, relative: Bool = false, centre: CGPoint = .zero, size: CGFloat = 0, angle: CGFloat = 0, tint: SIMD3<Float> = SIMD3(1, 1, 1)) {
        var s = Self.pieces(p); let b = p.boundingBoxOfPath; guard !s.isEmpty else { return }
        func area(_ l: [SIMD4<Float>]) -> Float { l.reduce(0) { $0 + $1.x * $1.w - $1.z * $1.y } }          // a hole has to run the other way round
        for h in holes.map({ Self.pieces($0) }) { s += area(h) * area(s) > 0 ? h.map { SIMD4($0.z, $0.w, $0.x, $0.y) } : h }
        stamps.append(Stamp(box: SIMD4(Float(b.minX), Float(b.minY), Float(b.maxX), Float(b.maxY)), tint: SIMD4(tint, 1), centre: SIMD2(Float(centre.x), Float(centre.y)), size: Float(size), angle: Float(angle * .pi / 180),
                            z: Float(z), bevel: Float(bevel), dome: dome ? 1 : 0, relative: relative ? 1 : 0, first: UInt32(lines.count), count: UInt32(s.count), finish: f.rawValue, over: over ? 1 : 0)); lines += s
    }
    private mutating func plate(_ points: String, _ f: Finish, z: CGFloat, bevel: CGFloat = 0.004, round: CGFloat = 0, angle: CGFloat = 0, about: CGPoint? = nil, holes: [CGPath] = []) {
        lay(Self.outline(points, round: round), f, z: z, holes: holes, bevel: bevel, centre: about.map { Self.at($0.x, $0.y) } ?? .zero, angle: angle)
    }
    private mutating func well(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, z: CGFloat, _ f: Finish = .dark) { lay(Self.disc(x, y, r), f, z: z, centre: Self.at(x, y), size: r * Self.step) }
    private mutating func stud(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, z: CGFloat) { well(x, y, r + 3.5, z: z - 0.012); lay(Self.disc(x, y, r), .polished, z: z + 0.010, bevel: r * Self.step, dome: true) }
    private mutating func screw(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ slot: CGFloat, z: CGFloat, blue: Bool = true) {
        let c = Self.at(x, y), R = r * Self.step
        lay(Self.disc(x, y, r + 7), .polished, z: z - 0.004, bevel: 0.004); well(x, y, r + 3.5, z: z - 0.022)
        lay(Self.disc(x, y, r), blue ? .blued : .circular, z: z + 0.006, bevel: 0.0045, centre: c, size: R); lay(Self.bar(x, y, r * 2.1, r * 0.26, slot), .dark, z: -0.010, relative: true, tint: blue ? SIMD3(0.25, 0.55, 1) : SIMD3(1, 1, 1))
    }
    private mutating func ruby(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, z: CGFloat, dotted: Bool = false) {
        let c = Self.at(x, y), R = r * Self.step
        lay(Self.disc(x, y, r + 5), .polished, z: z - 0.002, bevel: 0.006); lay(Self.disc(x, y, r), .ruby, z: z - 0.008, bevel: 0.010, dome: true, centre: c, size: R, angle: dotted ? 57.3 : 0)
        lay(Self.disc(x, y, r * 0.42), .dark, z: -0.005, relative: true, tint: SIMD3(2.4, 1.0, 1.4)); lay(Self.disc(x, y, r * 0.24), .polished, z: z - 0.007, bevel: r * 0.24 * Self.step, dome: true)
    }
    private mutating func pin(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, z: CGFloat) { well(x, y, r, z: z - 0.014, .polished); lay(Self.disc(x, y, r - 3), .dark, z: z - 0.018); lay(Self.disc(x, y, r - 5), .polished, z: z - 0.004, bevel: 0.007, dome: true) }
    private mutating func hole(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, z: CGFloat) { lay(Self.disc(x, y, r + 3), .polished, z: z - 0.002, bevel: 0.003); well(x, y, r, z: z - 0.055) }

    init(_ signature: Signature?) {
        let S = Self.step, words = signature?.back
        // the plate, spotted all over
        lay(Self.disc(825, 885, 752), .perled, z: 0.022)
        // the barrel, let into the plate
        lay(Self.disc(760, 538, 317), .polished, z: 0.024, bevel: 0.006); well(760, 538, 311, z: -0.020)
        lay(Self.gear(760, 538, 297, teeth: 150, depth: 15, sharp: 0.62), .circular, z: 0.030, bevel: 0.0022, centre: Self.at(760, 538), size: 0.35)
        // upper left: a brushed spring plate held by one screw, and the long bridge that runs down the side
        plate("401,304,30 440,304,34 462,335,40 452,378,40 372,442 300,506,6 272,532,8 243,480,30 250,440,30 300,392 350,335,20", .brushed, z: 0.042, bevel: 0.003, angle: 58)
        screw(363, 388, 29, 48, z: 0.042, blue: false); stud(417, 347, 13, z: 0.044); stud(317, 435, 13, z: 0.044)
        plate("352,436,8 402,440,20 470,480 520,640 560,900 520,1230 400,1262 309,1319,14 240,1232,12 186,1100 163,977 163,836 178,718 231,595 290,508", .brushed, z: 0.058, bevel: 0.004, angle: 66)
        plate("256,650,60 350,640 350,760 300,900 262,900,30 232,872,40 203,766,80 216,692,60", .circular, z: 0.028, bevel: 0.014, about: CGPoint(x: 290, y: 760)); plate("250,709,16 318,680,6 298,716 276,733,12", .dark, z: -0.02, bevel: 0)
        screw(367, 500, 40, 24, z: 0.058); screw(225, 960, 40, 80, z: 0.058); screw(312, 1230, 37, 50, z: 0.058)
        // the winding stem, where it comes in from the crown
        plate("40,836 162,836 162,962 40,962", .dark, z: -0.03, bevel: 0); plate("40,872 160,872 160,894 40,894", .polished, z: 0.016, bevel: 0.012); plate("40,898 160,898 160,908 40,908", .polished, z: 0.004, bevel: 0.006); plate("40,846 158,846 158,868 40,868", .circular, z: 0.004, bevel: 0.010)
        plate("40,942 160,942 160,962 40,962", .polished, z: 0.026, bevel: 0.004); hole(126, 776, 20, z: 0.022); stud(852, 186, 13, z: 0.026)
        // the clamp at the top, in its slot
        plate("965,120 979,175 966,244,40 1000,290,50 1040,294,50 1074,270,50 1092,200 1104,140", .circular, z: 0.018, bevel: 0.005, about: CGPoint(x: 1027, y: 222)); plate("975,120 988,178 975,240,40 1006,278,44 1038,282,44 1064,262,44 1080,200 1090,140", .dark, z: -0.02, bevel: 0); screw(1027, 220, 40, 98, z: 0.026, blue: false)
        // upper right: the train bridge with its blued screw, and the seconds wheel beside it
        lay(Self.disc(1262, 640, 122), .dark, z: -0.02); lay(Self.disc(1423, 648, 50), .polished, z: 0.024, bevel: 0.006); lay(Self.disc(1423, 648, 44), .circular, z: -0.004, bevel: 0.05, dome: true, centre: Self.at(1423, 648), size: 0.053)
        lay(Self.gear(1262, 640, 111, teeth: 54, depth: 12, sharp: 0.55), .brass, z: 0.030, bevel: 0.002, centre: Self.at(1262, 640), size: 0.13)
        for a in [45, 135, 225, 315] as [CGFloat] { let q = Self.outline("1280,628 1338,606,8 1346,640,6 1338,674,8 1280,652", round: 3); var t = CGAffineTransform(translationX: 0.5244, y: -0.294).rotated(by: a * .pi / 180).translatedBy(x: -0.5244, y: 0.294); lay(q.copy(using: &t)!, .dark, z: -0.02) }
        plate("1040,396 1100,372 1176,342,24 1208,346,26 1312,434,30 1322,470,30 1296,592 1200,700 1000,560", .brushed, z: 0.052, bevel: 0.0035, angle: 62); screw(1187, 408, 41, 31, z: 0.052)
        plate("1380,700 1440,704 1466,620,40 1482,700 1494,786 1570,768 1590,860 1500,884 1376,902 1378,800", .circular, z: 0.034, bevel: 0.004, about: CGPoint(x: 1428, y: 842)); screw(1404, 738, 33, -18, z: 0.034, blue: false)
        plate("1494,792 1572,774 1590,846 1500,868", .brushed, z: 0.050, bevel: 0.004, angle: 80); plate("1490,874 1592,850 1600,1046 1506,1026 1488,1000,10", .brushed, z: 0.044, bevel: 0.005, angle: 84)
        stud(1540, 828, 14, z: 0.052); stud(1531, 883, 12, z: 0.046); screw(1532, 934, 31, 66, z: 0.044, blue: false); stud(1524, 1000, 12, z: 0.046)
        // lower right: the plate with its bore, a foot for the case, and the long outer bridge
        plate("1120,1284,10 1190,1300 1300,1330 1440,1196 1480,1100 1560,1060 1600,1200 1420,1440 1210,1502,6 1134,1436,30 1112,1366,40", .perled, z: 0.036, bevel: 0.005); hole(1195, 1377, 43, z: 0.036); hole(1521, 1086, 21, z: 0.036); well(1489, 1152, 20, z: -0.02); screw(1467, 1187, 28, 18, z: 0.030, blue: false)
        plate("1377,900,8 1492,892,8 1488,1024 1441,1144 1388,1236 1294,1334,8 1196,1276 1300,1200 1360,1090", .brushed, z: 0.056, bevel: 0.005, angle: 68); screw(1433, 940, 41, 80, z: 0.056); screw(1291, 1256, 38, 50, z: 0.056)
        // the hollow the balance swings in
        lay(Self.disc(872, 1275, 228), .dark, z: -0.050, tint: SIMD3(2.2, 2.2, 2.3)); lay(Self.disc(872, 1275, 216), .circular, z: -0.034, bevel: 0.010, centre: Self.at(872, 1275), size: 0.26, tint: SIMD3(0.40, 0.40, 0.41))
        plate("690,1440 727,1452 727,1625 887,1628 887,1486 872,1462 800,1440", .perled, z: 0.030, bevel: 0.005); plate("893,1488 1050,1462 1052,1600 893,1628", .perled, z: 0.020, bevel: 0.005); plate("1056,1300 1106,1310 1108,1380 1128,1444 1196,1510 1056,1590", .perled, z: 0.024, bevel: 0.004)
        lay(Self.gear(905, 1080, 118, teeth: 62, depth: 12, sharp: 0.6), .circular, z: -0.012, bevel: 0.002, centre: Self.at(905, 1080), size: 0.14, tint: SIMD3(0.34, 0.33, 0.33)); lay(Self.gear(1090, 1235, 46, teeth: 15, depth: 16, sharp: 0.9), .polished, z: -0.004, bevel: 0.002)
        plate("1062,1290,10 1096,1270,16 1118,1290,12 1112,1336,14 1086,1346,12 1064,1318,10", .brushed, z: 0.010, bevel: 0.004, angle: 20)
        plate("897,1140 951,1150,14 984,1178,12 1016,1184,26 1038,1212,24 1024,1264,8 978,1270,8 950,1216,18 897,1190", .brushed, z: 0.012, bevel: 0.004, angle: 40); ruby(1002, 1220, 19, z: 0.012)
        // the lever beside the winding bridge
        plate("604,1040,12 700,1030,12 722,1072,10 676,1130,8 618,1186,10 588,1172,10 616,1120,14 622,1076,10", .brushed, z: 0.040, bevel: 0.006, angle: 30); screw(640, 1020, 35, 92, z: 0.052); hole(650, 1111, 17, z: 0.040)
        plate("600,1160 660,1150 780,1060 900,1040 960,1070 940,1110 860,1086 760,1110 690,1168 640,1200", .polished, z: 0.004, bevel: 0.008)
        // lower left: the foot of the balance bridge
        plate("352,1330,16 432,1254,14 560,1230 700,1330 668,1412,10 616,1500,10 430,1412 350,1366,10", .brushed, z: 0.050, bevel: 0.006, angle: 66); hole(418, 1322, 15, z: 0.050); hole(589, 1416, 15, z: 0.050)
        plate("586,1640 590,1552 602,1512,30 648,1484,34 694,1520,34 690,1640", .circular, z: 0.012, bevel: 0.006, about: CGPoint(x: 645, y: 1570)); hole(645, 1566, 23, z: 0.012); hole(220, 1262, 15, z: 0.022)

        // the train bridge under the balance's right, with the click that holds the winding
        plate("996,1040,10 1120,1046 1236,1010 1300,930 1334,896 1376,898,6 1370,1008 1336,1108 1282,1200 1192,1296,6 1071,1212,14 1048,1172", .striped, z: 0.082, bevel: 0.0045)
        ruby(1117, 1151, 25, z: 0.082); plate("1220,1046,20 1262,1040,20 1300,1076,18 1270,1172,10 1248,1192,10 1246,1212,16 1222,1226,18 1199,1212,12 1202,1196,8 1190,1160,16", .brushed, z: 0.092, bevel: 0.004, angle: 76); screw(1244, 1113, 27, -12, z: 0.092)
        well(1195, 762, 132, z: 0.010); lay(Self.gear(1195, 756, 130, teeth: 62, depth: 14, sharp: 0.7), .circular, z: 0.050, bevel: 0.003, centre: Self.at(1195, 756), size: 0.156)
        plate("1290,846,10 1380,820,10 1392,870,24 1350,900,30 1298,886,16", .circular, z: 0.040, bevel: 0.004, about: CGPoint(x: 1340, y: 852)); well(1339, 838, 40, z: 0.0); lay(Self.disc(1247, 921, 45), .circular, z: 0.098, bevel: 0.004, centre: Self.at(1247, 921), size: 0.054)
        well(1083, 930, 104, z: 0.040); lay(Self.disc(1083, 930, 80), .brushed, z: 0.060, bevel: 0.002)            // under the winding wheel, which turns

        // the big striped bridge, with what turns below its openings
        lay(Self.gear(1090, 618, 146, teeth: 74, depth: 13, sharp: 0.7), .circular, z: 0.024, bevel: 0.002, centre: Self.at(1090, 618), size: 0.175)
        well(1303, 742, 40, z: -0.01); lay(Self.gear(1322, 752, 34, teeth: 11, depth: 14, sharp: 0.8), .circular, z: 0.012, bevel: 0.004, centre: Self.at(1322, 752), size: 0.04, tint: SIMD3(0.75, 0.75, 0.75)); lay(Self.disc(1296, 754, 11), .polished, z: 0.03, bevel: 0.004)
        plate("398,536,8 448,486 500,448 548,418 624,384 701,360 775,347 848,345 918,351 985,366 1047,386 1129,424 1165,453 1235,518 1300,589 1341,695 1365,765 1375,826,8 1356,843,14 1326,845,14 1290,833,10 1106,832 1030,832 1010,960 940,1040 840,1070 740,1060 690,1010 640,1070,12 614,1130,30 583,1169,14 403,1228,8 333,1112 290,1050 275,977 275,848 262,832,10 268,792,10 290,776 296,724 336,642 378,577", .striped, z: 0.086, bevel: 0.0045, holes: [Self.outline("1137,444,3 1182,468 1228,524,3 1204,528,10 1160,500,20"), Self.disc(1303, 742, 30)])
        plate("398,570,4 392,598 362,622,4 370,598", .dark, z: 0.0, bevel: 0)
        pin(443, 748, 17, z: 0.086); pin(457, 886, 17, z: 0.086); pin(577, 1140, 17, z: 0.086)
        ruby(762, 527, 27, z: 0.086); ruby(1098, 580, 33, z: 0.086); ruby(1020, 752, 33, z: 0.086); ruby(1245, 627, 23, z: 0.086, dotted: true); ruby(1195, 768, 24, z: 0.086, dotted: true); ruby(1337, 800, 17, z: 0.086)
        screw(310, 815, 31, -45, z: 0.086, blue: false)
        // the middle of the rotor's bearing, which stands still
        lay(Self.disc(825, 885, 170), .dark, z: 0.10, tint: SIMD3(6, 5, 4.4)); lay(Self.disc(825, 885, 164), .circular, z: 0.126, bevel: 0.014, dome: true, centre: Self.at(825, 885), size: 0.196, tint: SIMD3(0.92, 0.92, 0.92)); lay(Self.disc(825, 885, 137), .dark, z: 0.096, tint: SIMD3(4, 4, 4))
        lay(Self.disc(825, 885, 130), .polished, z: 0.120, bevel: 0.006); lay(Self.disc(825, 885, 122), .sunray, z: 0.124, bevel: 0.004, centre: Self.at(825, 885), size: 0.146)
        for a in stride(from: 0.0, to: 360, by: 45) { let t = CGFloat(a + 20) * .pi / 180; lay(Self.bar(825 + cos(t) * 127, 885 + sin(t) * 127, 9, 26, CGFloat(a + 20)), .dark, z: -0.012, relative: true, tint: SIMD3(5, 5, 5)) }
        for (x, y, a) in [(783, 860, -45), (866, 860, -6), (825, 930, -25)] as [(CGFloat, CGFloat, CGFloat)] { screw(x, y, 23, a, z: 0.122) }; well(825, 880, 13, z: 0.07)

        // the bridge that holds the balance, over it
        over = true
        plate("420,1254,8 541,1214 631,1186,10 700,1185 756,1190 822,1202,6 792,1232 786,1272 794,1312 836,1342,6 668,1392,8 566,1352 500,1310", .striped, z: 0.092, bevel: 0.0045)
        lay(Self.disc(872, 1272, 71), .circular, z: 0.096, bevel: 0.006, centre: Self.at(872, 1272), size: 0.085)
        plate("916,1290,10 948,1296,10 986,1352,14 978,1388,16 940,1402,14 884,1330", .brushed, z: 0.098, bevel: 0.004, angle: 52); screw(960, 1360, 13, 110, z: 0.098, blue: false)
        well(872, 1272, 52, z: 0.030); lay(Self.disc(872, 1272, 48), .brass, z: 0.066, bevel: 0.012, dome: true, centre: Self.at(872, 1272), size: 0.05); well(872, 1272, 34, z: 0.020)
        lay(Self.disc(872, 1272, 27), .ruby, z: 0.070, bevel: 0.026, dome: true, centre: Self.at(872, 1272), size: 0.036, tint: SIMD3(1.5, 1.6, 1.5))
        for a in [0, 120, 240] as [CGFloat] { let t = a * .pi / 180; lay(Self.bar(872 + cos(t) * 27, 1272 + sin(t) * 27, 9, 30, a), .polished, z: 0.078, bevel: 0.004) }
        over = false; well(525, 1306, 37, z: 0.046, .brushed); screw(523, 1332, 35, 48, z: 0.052)

        // writing on the bridges
        for l in words?.lines ?? [] where l.on == "gilt" {
            guard let p = Self.writing(l, signature) else { continue }
            lay(p, .gilt, z: -0.0022, bevel: 0.0016, relative: true)
            if l.frame == true { let b = p.boundingBoxOfPath.insetBy(dx: -8 * S, dy: -9 * S); lay(CGPath(rect: b, transform: nil).copy(strokingWithWidth: 4.5 * S, lineCap: .butt, lineJoin: .miter, miterLimit: 4), .gilt, z: -0.0022, relative: true) }
        }

        // the case back, turned from one piece, and everything let into it
        stamps.append(Stamp(box: SIMD4(-1.41, -1.41, 1.41, 1.41), finish: Finish.ring.rawValue))
        for low in [false, true] {
            func arc(_ grow: CGFloat) -> CGPath {
                let p = CGMutablePath(), g = grow, turn: CGFloat = low ? .pi : 0
                func on(_ r: CGFloat, _ d: CGFloat) -> CGPoint { let a = d * .pi / 180 + turn; return CGPoint(x: sin(a) * r, y: -cos(a) * r) }
                let k = g * 46, o = Self.plate.upperBound + g, i = Self.plate.lowerBound - g
                p.move(to: on(i, -44.0 - k)); for d in stride(from: -44.0 - k, through: 44.0 + k, by: 2) { p.addLine(to: on(i, d)) }; p.addLine(to: on(i, 44 + k)); p.addLine(to: on(1.163 + g * 0.4, 44.2 + k)); p.addQuadCurve(to: on(o, 36.2 + k * 0.5), control: on(1.186 + g, 38.6 + k * 0.6))
                for d in stride(from: 36.0 + k * 0.5, through: -36.0 - k * 0.5, by: -2) { p.addLine(to: on(o, d)) }; p.addLine(to: on(o, -36.2 - k * 0.5)); p.addQuadCurve(to: on(1.163 + g * 0.4, -44.2 - k), control: on(1.186 + g, -38.6 - k * 0.6)); p.closeSubpath(); return p
            }
            lay(arc(0.018), .dark, z: 0.200, tint: SIMD3(4, 4, 4)); lay(arc(0.015), .polished, z: 0.226, bevel: 0.008, dome: true); lay(arc(0), .blasted, z: 0.206, bevel: 0.006)
        }
        for (d, slot) in [(44.5, 32), (134.5, 48), (225.5, 48), (315.5, -68)] as [(CGFloat, CGFloat)] {
            let a = d * .pi / 180, x = sin(a) * 1.285 / S + 825, y = -cos(a) * 1.285 / S + 885
            lay(Self.disc(x, y, 50), .dark, z: 0.19); lay(Self.disc(x, y, 45), .circular, z: 0.236, bevel: 0.006, centre: Self.at(x, y), size: 0.054); lay(Self.bar(x, y, 96, 8, slot), .dark, z: -0.012, relative: true, tint: SIMD3(3, 3, 3))
        }
        // the fish that says it may get wet
        do {
            let a: CGFloat = 249.6 * .pi / 180; var t = CGAffineTransform(translationX: sin(a) * 1.104, y: -cos(a) * 1.104).rotated(by: a + .pi)
            let f = Artwork.path(svg: "M -0.075 -0.030 C -0.055 -0.010 -0.052 0.000 -0.046 0.004 C -0.010 0.030 0.040 0.026 0.082 0.006 C 0.060 -0.018 0.020 -0.024 -0.010 -0.016 L 0.004 -0.034 L -0.022 -0.012 C -0.034 -0.006 -0.040 0.000 -0.046 0.004 C -0.056 0.010 -0.066 0.018 -0.078 0.020").copy(using: &t)!
            lay(f.copy(strokingWithWidth: 0.0042, lineCap: .round, lineJoin: .round, miterLimit: 2), .blasted, z: -0.004, bevel: 0.0016, relative: true)
        }
        for l in words?.lines ?? [] where l.on != "gilt" {
            guard let p = Self.writing(l, signature) else { continue }
            if l.on == "raised" { lay(p.copy(strokingWithWidth: 0.0085, lineCap: .round, lineJoin: .round, miterLimit: 2), .blasted, z: -0.003, relative: true, tint: SIMD3(0.42, 0.42, 0.43)); lay(p, .polished, z: 0.016, bevel: 0.0026, relative: true) } else { lay(p, .blasted, z: -0.005, bevel: 0.0020, relative: true) }
        }
        if let s = words?.seal {
            let a = s.angle * .pi / 180; var t = CGAffineTransform(translationX: sin(a) * s.radius, y: -cos(a) * s.radius).rotated(by: a + .pi); let p = CGMutablePath(), w: CGFloat = 0.0030
            p.addPath(CGPath(ellipseIn: CGRect(x: -0.090, y: -0.052, width: 0.180, height: 0.104), transform: nil).copy(strokingWithWidth: w, lineCap: .butt, lineJoin: .miter, miterLimit: 4))
            if let g = signature { var k = CGAffineTransform(scaleX: 0.62, y: 0.62); p.addPath(Artwork.path(svg: g.emblem).copy(using: &k)!) }
            func curve(_ s: String, top: Bool) { let n = CGFloat(s.count); for (i, g) in Artwork.glyphs(s, font: "TimesNewRomanPSMT", size: 0.030).enumerated() {
                let u = (CGFloat(i) + 0.5) / n * 2 - 1, v = u * 1.12; var m = CGAffineTransform(translationX: sin(v) * 0.074, y: (top ? -1 : 1) * cos(v) * 0.037 + (top ? 0.006 : 0.013)).rotated(by: (top ? 1 : -1) * v * 0.55).translatedBy(x: -g.advance / 2, y: 0); if let o = g.path?.copy(using: &m) { p.addPath(o) } } }
            curve(s.above, top: true); curve(s.below, top: false); lay(p.copy(using: &t)!, .blasted, z: -0.004, bevel: 0.0014, relative: true)
        }
    }

    /// A line of writing as outlines.
    static func writing(_ l: Inscription.Line, _ s: Signature?) -> CGPath? {
        var g: [Artwork.Glyph] = []
        func size(_ font: String, cap: CGFloat) -> CGFloat { let f = CTFontCreateWithName(font as CFString, 1000, nil); return cap * 1000 / CTFontGetCapHeight(f) }
        if l.text == nil { return named(l, s, size) }
        let f = l.font ?? "TimesNewRomanPSMT"; g = Artwork.glyphs(l.text!, font: f, size: size(f, cap: l.cap ?? 0.05))
        if let a = l.at { var t = CGAffineTransform(translationX: Self.at(a[0], a[1]).x, y: Self.at(a[0], a[1]).y); return Artwork.line(g).copy(using: &t) }
        guard let r = l.radius, let a = l.from, let b = l.to else { return nil }
        return b > a ? Artwork.topArc(g, radius: r, from: a, to: b) : Artwork.bottomArc(g, radius: r, from: a, to: b)
    }
    /// The maker's name, bent round a circle.
    private static func named(_ l: Inscription.Line, _ s: Signature?, _ size: (String, CGFloat) -> CGFloat) -> CGPath? {
        guard let s, let name = s.back?.name, let r = l.radius, let middle = l.middle else { return nil }
        let k = l.scale ?? 1, top = cos(middle * .pi / 180) > 0, way: CGFloat = top ? 1 : -1; func along(_ u: CGFloat) -> CGFloat { middle + way * u * k / r * 180 / .pi }
        let g = name.runs.flatMap { Artwork.glyphs($0.text, font: s.font, size: size(s.font, $0.cap * k)) }
        let letters = top ? Artwork.topArc(g, radius: r, from: along(name.from), to: along(name.to)) : Artwork.bottomArc(g, radius: r, from: along(name.from), to: along(name.to))
        return name.pen.map { stroke($0) { u, v in let a = along(u) * .pi / 180, q = r - way * v * k; return CGPoint(x: sin(a) * q, y: -cos(a) * q) } width: { $0 * k } }.reduce(letters) { $0.union($1, using: .winding) }
    }
    /// How near to the middle and how far from it an outline comes.
    static func reach(_ p: CGPath) -> ClosedRange<CGFloat> { let r = pieces(p).map { hypot(CGFloat($0.x), CGFloat($0.y)) }; return (r.min() ?? 0)...(r.max() ?? 0) }
    /// The mark of a pen that presses harder and softer, through points "x,y,width".
    static func stroke(_ points: String, fine: Int = 14, place: (CGFloat, CGFloat) -> CGPoint, width: (CGFloat) -> CGFloat) -> CGPath {
        let v = points.split(separator: " ").map { $0.split(separator: ",").map { CGFloat(Double($0)!) } }, n = v.count, p = CGMutablePath(); var dots: [(CGPoint, CGFloat)] = []
        for i in 0..<n - 1 { for j in 0..<(i == n - 2 ? fine + 1 : fine) {
            let t = CGFloat(j) / CGFloat(fine); func at(_ c: Int) -> CGFloat {          // a smooth curve through them all, however far apart they are
                func pt(_ m: Int) -> [CGFloat] { v[min(max(m, 0), n - 1)] }; func gap(_ a: Int) -> CGFloat { max(hypot(pt(a + 1)[0] - pt(a)[0], pt(a + 1)[1] - pt(a)[1]).squareRoot(), 1e-4) }
                let (a, b, c0, d) = (pt(i - 1)[c], pt(i)[c], pt(i + 1)[c], pt(i + 2)[c]), (g0, g1, g2) = (i == 0 ? gap(i) : gap(i - 1), gap(i), i == n - 2 ? gap(i) : gap(i + 1))
                let m1 = g1 * ((b - a) / g0 - (c0 - a) / (g0 + g1) + (c0 - b) / g1), m2 = g1 * ((c0 - b) / g1 - (d - b) / (g1 + g2) + (d - c0) / g2)
                return (2*t*t*t - 3*t*t + 1) * b + (t*t*t - 2*t*t + t) * m1 + (3*t*t - 2*t*t*t) * c0 + (t*t*t - t*t) * m2
            }
            dots.append((place(at(0), at(1)), width(max(at(2), 0.002)) / 2))
        } }
        func add(_ q: [CGPoint]) { let area = q.indices.reduce(CGFloat(0)) { let a = q[$1], b = q[($1 + 1) % q.count]; return $0 + a.x * b.y - b.x * a.y }; p.addLines(between: area < 0 ? q.reversed() : q); p.closeSubpath() }          // all the same way round
        for (c, r) in dots { add((0..<20).map { let a = CGFloat($0) * .pi / 10; return CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r) }) }
        for ((a, r), (b, q)) in zip(dots, dots.dropFirst()) { let d = hypot(b.x - a.x, b.y - a.y); if d < 1e-7 { continue }; let x = -(b.y - a.y) / d, y = (b.x - a.x) / d; add([CGPoint(x: a.x + x * r, y: a.y + y * r), CGPoint(x: b.x + x * q, y: b.y + y * q), CGPoint(x: b.x - x * q, y: b.y - y * q), CGPoint(x: a.x - x * r, y: a.y - y * r)]) }
        return p.normalized(using: .winding)
    }

    // MARK: the rotor

    /// The rotor hanging at rest: its outline, and the openings in it.
    static func rotor(_ signature: Signature?) -> (body: [SIMD4<Float>], windows: [SIMD4<Float>]) {
        let p = CGMutablePath(); func on(_ r: CGFloat, _ d: CGFloat) -> CGPoint { let a = d * .pi / 180; return CGPoint(x: cos(a) * r, y: sin(a) * r) }
        p.move(to: at(1553, 972)); for d in stride(from: 7.0, through: 173, by: 1) { p.addLine(to: on(0.885, d)) }
        for q in [(97, 972), (190, 963), (272, 985), (612, 846)] as [(CGFloat, CGFloat)] { p.addLine(to: at(q.0, q.1)) }
        p.addQuadCurve(to: on(0.246, 206), control: at(632, 836)); for d in stride(from: 208.0, through: 332, by: 2) { p.addLine(to: on(0.246, d)) }; p.addQuadCurve(to: at(1038, 846), control: at(1018, 836))
        for q in [(1376, 988), (1457, 970)] as [(CGFloat, CGFloat)] { p.addLine(to: at(q.0, q.1)) }; p.closeSubpath()
        var cut: [SIMD4<Float>] = []; let plain = ["340,1094 372,1062 620,990 690,1050 760,1090 770,1360 640,1370 500,1317 390,1220", "1310,1094 1278,1062 1030,990 960,1050 890,1090 880,1360 1010,1370 1150,1317 1260,1220"]
        for w in signature?.back?.windows ?? plain { cut += pieces(outline(w, round: 14)) }
        return (pieces(p), cut)
    }
}
