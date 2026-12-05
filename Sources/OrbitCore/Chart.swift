import Foundation

public struct OrbitError: LocalizedError, Equatable {
    public let detail: String
    public init(_ detail: String) { self.detail = detail }
    public var errorDescription: String? { detail }
}
public struct OrbitPoint: Sendable, Equatable {
    public let x, y: Double
}
public struct Chart: Sendable {
    public let title, author, audioName: String
    public let times: [Double]
    public let tiles: [OrbitPoint]
    public let ignoredEffects: [String]
    public let bpm: Double
    public let volume: Double
    public let pitch: Double
    private struct Source: Decodable { let angleData: [Double]?; let pathData: String?; let settings: Settings; let actions: [Action]? }
    private struct Settings: Decodable {
        let bpm: Double; let offset, volume, pitch: Double?
        let song, artist, author, songFilename: String?
    }
    private struct Action: Decodable {
        let floor: Int; let eventType: String
        let speedType: String?; let beatsPerMinute, bpmMultiplier: Double?
        let active: Bool?
    }
    public static let maxChart = 4 * 1024 * 1024
    private static let safeVisuals: Set<String> = [
        "AddDecoration","AddText","AddObject","MoveDecorations","SetText","MoveCamera","ColorTrack",
        "RecolorTrack","AnimateTrack","MoveTrack","PositionTrack","Flash","CustomBackground","Bloom",
        "ShakeScreen","SetFilter","SetFilterAdvanced","HallOfMirrors","SetHoldSound","SetHitsound",
        "SetPlanetRotation","SetPlanetColor","ScalePlanets","ScaleRadius","Hide","ScreenTile","ScreenScroll",
        "SetFloorIcon","EditorComment","Bookmark","Checkpoint","SetFrameRate","TileDimensions"
    ]
    public static func parse(_ input: Data) throws -> Chart {
        guard !input.isEmpty, input.count <= maxChart,
              var str = String(data:input, encoding:.utf8) else {throw OrbitError("Chart must be UTF‑8 and under 4 MB.")}
        if str.hasPrefix("\u{FEFF}") {str.removeFirst()}
        let source: Source
        do { source = try JSONDecoder().decode(Source.self,from:stripTrailingCommas(str)) }
        catch {throw OrbitError("Could not read this .adofai chart.")}
        let s=source.settings
        guard s.bpm.isFinite, (10...1000).contains(s.bpm) else {throw OrbitError("Invalid starting BPM.")}
        let pitch=(s.pitch ?? 100)/100
        let offset=(s.offset ?? 0)/1000
        guard (0.5...2).contains(pitch), offset.isFinite, abs(offset)<=120 else {throw OrbitError("Unsupported pitch or song offset.")}
        let pieces = try relativePath(s.songFilename ?? "")
        let angles: [Double]
        if let v=source.angleData, !v.isEmpty { angles=v }
        else if let p=source.pathData { angles=try pathAngles(p) }
        else {throw OrbitError("No tiles found in the chart.")}
        guard (2...20000).contains(angles.count), angles.allSatisfy({abs($0)<=10000 && $0.isFinite}) else {throw OrbitError("Invalid tile count or angles.")}
        guard angles.first != 999, angles.last != 999 else {throw OrbitError("A chart cannot start or end with a midspin in this build.")}
        var events:[Int:[Action]]=[:], visual=Set<String>()
        for event in source.actions ?? [] where event.active != false {
            guard (0..<angles.count).contains(event.floor) else {throw OrbitError("An event references a missing tile.")}
            switch event.eventType {
            case "SetSpeed","Twirl": events[event.floor,default:[]].append(event)
            default:
                guard safeVisuals.contains(event.eventType) else {throw OrbitError("Not supported yet: \(event.eventType).")}
                visual.insert(event.eventType)
            }
        }
        var bpm=s.bpm, direction=1.0, previous=mod(angles[0]), time=offset
        var hits=[offset], points=[OrbitPoint(x:0,y:0)]
        var midspin=false
        for i in 0..<angles.count-1 {
            for a in events[i] ?? [] {
                if a.eventType=="Twirl" { direction = -direction }
                else {
                    let value = a.speedType=="Multiplier" ? bpm*(a.bpmMultiplier ?? 0) : (a.beatsPerMinute ?? 0)
                    guard (10...2000).contains(value) else {throw OrbitError("Invalid speed-change value.")}
                    bpm=value
                }
            }
            let next=angles[i+1]
            // A midspin reverses the reference direction without adding a tap.
            if next==999 {
                guard !midspin, events[i+1]==nil else {throw OrbitError("Unsupported chained or event-bearing midspin.")}
                previous = mod(previous+180)
                midspin=true
                continue
            }
            let current=mod(next)
            var sweep=mod((previous-current)*direction + 180)
            if sweep < 1e-8 {sweep=360}
            time += (60/bpm)*(sweep/180)
            guard time-offset<=1200 else {throw OrbitError("Charts longer than 20 minutes are not supported.")}
            let prior=points[points.count-1]
            let rad=current * Double.pi/180
            points.append(OrbitPoint(x:prior.x+cos(rad),y:prior.y-sin(rad)))
            hits.append(time)
            previous=current
            midspin=false
        }
        let title = s.song?.trimmingCharacters(in:.whitespacesAndNewlines)
        return Chart(title: String((title?.isEmpty==false ? title! : "Untitled chart").prefix(120)),
                     author: String((s.author ?? s.artist ?? "Unknown creator").prefix(120)),
                     audioName: pieces.joined(separator:"/"), times:hits,tiles:points,
                     ignoredEffects:visual.sorted(), bpm:s.bpm,volume:min(max((s.volume ?? 100)/100,0),1),pitch:pitch)
    }
    static func mod(_ v:Double)->Double { (v.truncatingRemainder(dividingBy:360)+360).truncatingRemainder(dividingBy:360) }
    static func pathAngles(_ path:String) throws -> [Double] {
        let keys=Array("RpJEToUqGQHWLxNZFVDYBCMA")
        let special:[Character:Double]=["5":72,"6":(-72),"7":52,"8":(-52),"9":(-30),"h":120,"j":(-120),"t":60,"y":300]
        var out:[Double]=[], prior=0.0
        for c in path where !c.isWhitespace {
            if let i=keys.firstIndex(of:c) {prior=Double(i*15)}
            else if let delta=special[c] {prior=mod(prior+delta)}
            else if c=="!" {out.append(999);continue}
            else {throw OrbitError("Unsupported legacy tile code: \(c).")}
            out.append(prior)
        }
        return out
    }
    static func stripTrailingCommas(_ s:String)->Data {
        let a=Array(s.utf8)
        var out=[UInt8](); out.reserveCapacity(a.count)
        var quoted=false, escaped=false
        for i in a.indices {
            let c=a[i]
            if quoted {
                if escaped {escaped=false}
                else if c==92 {escaped=true}
                else if c==34 {quoted=false}
            } else if c==34 {quoted=true}
            else if c==44 {
                var j=i+1
                while j<a.count && (a[j]==32 || a[j]==10 || a[j]==13 || a[j]==9) {j+=1}
                if j<a.count && (a[j]==93 || a[j]==125) {continue}
            }
            out.append(c)
        }
        return Data(out)
    }
}

func relativePath(_ p:String) throws -> [String] {
    guard !p.isEmpty, p.utf8.count<=1024, !p.hasPrefix("/"), !p.hasPrefix("\\"),
          !p.contains(":"), !p.unicodeScalars.contains(where:{$0.value<32}) else {throw OrbitError("Unsafe or missing file path.")}
    let parts=p.replacingOccurrences(of:"\\",with:"/").split(separator:"/",omittingEmptySubsequences:false).map(String.init)
    guard parts.count<=24, parts.allSatisfy({!$0.isEmpty && $0 != "." && $0 != ".."}) else {throw OrbitError("Unsafe file path.")}
    return parts
}

public struct Score: Sendable {
    public private(set) var index=0, hits=0, misses=0, combo=0, best=0
    public private(set) var error: Double?
    public static func window(_ times:[Double], _ i:Int) -> Double {
        var width=0.12
        if i>0 {width=min(width, (times[i]-times[i-1])*0.47)}
        if i+1<times.count {width=min(width, (times[i+1]-times[i])*0.47)}
        return width
    }
    public init() {}
    public mutating func advance(_ times:[Double], _ t:Double) {
        while index<times.count && t > times[index]+Self.window(times,index) {
            index+=1;misses+=1;combo=0
        }
    }
    @discardableResult public mutating func tap(_ times:[Double], _ t:Double) -> Bool {
        advance(times,t)
        guard index<times.count else {return false}
        let delta=t-times[index]
        guard abs(delta)<=Self.window(times,index) else {return false}
        hits+=1;index+=1;combo+=1;best=max(best,combo);error=delta
        return true
    }
}
