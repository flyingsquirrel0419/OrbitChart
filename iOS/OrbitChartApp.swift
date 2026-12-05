import SwiftUI
import Combine
import AVFoundation
import UniformTypeIdentifiers
import UIKit

@main struct OrbitChartApp: App {
    var body: some Scene { WindowGroup { RootView().preferredColorScheme(.dark) } }
}

@MainActor final class GameModel: ObservableObject {
    @Published private(set) var map: ImportedMap?
    @Published private(set) var busy = false
    @Published private(set) var playing = false
    @Published private(set) var finished = false
    @Published private(set) var score = Score()
    @Published private(set) var error: String?
    @Published private(set) var latest = "READY"
    @Published var calibration: Double = 0
    private var player: AVAudioPlayer?
    private var startTime = 0.0

    var chartTime: Double {
        guard playing, let player else {return 0}
        return (player.deviceCurrentTime-startTime)*Double(player.rate)
    }
    func prepare(_ work:@escaping @Sendable (URL)throws->ImportedMap) {
        stop()
        guard !busy else {return}
        busy=true;error=nil
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent("OrbitChartImports",isDirectory:true)
        Task {
            do {
                let selected=try await Task.detached(priority:.userInitiated){ try work(tmp) }.value
                try accept(selected)
            } catch {
                self.error=error.localizedDescription
            }
            busy=false
        }
    }
    func open(_ result:Result<URL, any Error>, isFolder:Bool) {
        do {
            let url=try result.get()
            prepare { root in
                let grant=url.startAccessingSecurityScopedResource()
                defer { if grant {url.stopAccessingSecurityScopedResource()} }
                if isFolder {return try MapImport.load(url,in:root)}
                var coordinationError:NSError?
                var output:Result<ImportedMap,any Error>?
                let c=NSFileCoordinator(filePresenter:nil)
                c.coordinate(readingItemAt:url,options:[],error:&coordinationError){ found in
                    output=Result{try MapImport.load(found,in:root)}
                }
                if let coordinationError {throw coordinationError}
                guard let output else {throw OrbitError("Could not open the selected ZIP.")}
                return try output.get()
            }
        } catch {
            let ns=error as NSError
            if ns.domain != NSCocoaErrorDomain || ns.code != NSUserCancelledError {self.error=error.localizedDescription}
        }
    }
    func demo() {
        guard let url=Bundle.main.url(forResource:"OrbitPulse",withExtension:"zip") else {
            error="The built-in demo was not bundled.";return
        }
        prepare { root in try MapImport.load(url,in:root) }
    }
    private func accept(_ selected:ImportedMap) throws {
        do {
            let a=try AVAudioPlayer(contentsOf:selected.audioURL)
            a.enableRate=true
            a.rate=Float(selected.chart.pitch)
            a.volume=Float(selected.chart.volume)
            guard a.duration>0, a.duration<=1200 else {throw OrbitError("Audio must be shorter than 20 minutes.")}
            guard let last=selected.chart.times.last,last<=a.duration+0.15 else {
                throw OrbitError("The chart runs past the audio. Import the matching track.")
            }
            guard a.prepareToPlay() else {throw OrbitError("This audio could not be prepared.")}
            if let old=map?.directory { try? FileManager.default.removeItem(at:old) }
            map=selected;player=a;error=nil;score=Score();finished=false;latest="READY"
        } catch {
            try? FileManager.default.removeItem(at:selected.directory)
            throw error
        }
    }
    func play() {
        guard let track=map?.chart, let a=player else {return}
        do {
            let s=AVAudioSession.sharedInstance()
            try s.setCategory(.playback,mode:.default)
            try s.setActive(true)
            a.stop();a.currentTime=0
            guard a.prepareToPlay() else {throw OrbitError("Audio preparation failed.")}
            let lead=max(1.1,0.35-(track.times.first ?? 0)/track.pitch)
            startTime=a.deviceCurrentTime+lead
            guard a.play(atTime:startTime) else {throw OrbitError("Audio could not start.")}
            score=Score();playing=true;finished=false;error=nil;latest="GET READY"
        } catch { self.error=error.localizedDescription }
    }
    func stop() {
        player?.stop()
        playing=false;finished=false;latest="READY"
    }
    func tick() {
        guard playing, let a=player, let times=map?.chart.times else {return}
        let rawTime=chartTime
        let t=rawTime-calibration/1000
        var next=score
        next.advance(times,t)
        if next.index != score.index {score=next;latest="MISS"}
        if next.index>=times.count {
            finish()
        } else if rawTime>=0.2 && !a.isPlaying {
            // An interruption is not a legitimate score.
            stop()
            error="Playback was interrupted. Tap Play to restart."
        }
    }
    func tap() {
        guard playing, let t=map?.chart.times else {return}
        var next=score
        let hit=next.tap(t,chartTime-calibration/1000)
        if hit || next.index != score.index {score=next}
        if hit, let d=next.error {
            latest=abs(d)<0.035 ? "PERFECT" : (d<0 ? "EARLY" : "LATE")
        } else if next.misses>0, latest=="GET READY" {latest="MISS"}
        if next.index>=t.count {finish()}
    }
    private func finish() {
        player?.stop();playing=false;finished=true;latest="COMPLETE"
    }
}

struct RootView:View {
    @StateObject private var model=GameModel()
    @Environment(\.scenePhase) private var phase
    @State private var picker=false
    @State private var folder=false
    private let ink=Color(red:0.053,green:0.058,blue:0.105)
    private let mint=Color(red:0.51,green:0.97,blue:0.84)
    var body:some View {
        GeometryReader { g in
            ZStack {
                ink.ignoresSafeArea()
                if model.playing {
                    PlayView(model:model,mint:mint)
                } else if g.size.width>g.size.height*1.15 {
                    HStack(spacing:24){intro.frame(maxWidth:310); ScrollView {controls}.frame(maxWidth:520)}
                        .padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView { VStack(alignment:.leading,spacing:22){intro;controls}.padding(22).frame(maxWidth:550) }
                        .frame(maxWidth:.infinity)
                }
            }
        }
        .fileImporter(isPresented:$picker,allowedContentTypes:folder ? [.folder] : [.zip]) { model.open($0,isFolder:folder) }
        .onChange(of:phase) { if $0 != .active && model.playing {model.stop()} }
        .onReceive(NotificationCenter.default.publisher(for:AVAudioSession.interruptionNotification)) { note in
            if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt==AVAudioSession.InterruptionType.began.rawValue,
               model.playing {model.stop()}
        }
    }
    private var intro:some View {
        VStack(alignment:.leading,spacing:8){
            Label("LOCAL RHYTHM PLAYER",systemImage:"circle.dotted.circle").foregroundStyle(mint).font(.system(.caption,design:.monospaced).weight(.bold))
            Text("OrbitChart").font(.system(size:50,weight:.black,design:.rounded)).lineLimit(1).minimumScaleFactor(0.65)
            Text("Import a chart. Catch the beat.").foregroundStyle(.secondary)
        }
        .accessibilityElement(children:.combine)
    }
    private var controls:some View {
        VStack(alignment:.leading,spacing:15){
            if let map=model.map {
                VStack(alignment:.leading,spacing:7){
                    Text(model.finished ? "LAST RUN" : "NOW LOADED").font(.system(.caption,design:.monospaced)).foregroundStyle(mint)
                    Text(map.chart.title).font(.title2.bold()).lineLimit(2)
                    Text("\(map.chart.author)  /  \(Int(map.chart.bpm)) BPM  /  \(map.chart.times.count) taps").font(.footnote).foregroundStyle(.secondary)
                    if model.finished {
                        let points=model.score
                        Text("\(points.hits)/\(points.hits+points.misses) hit · Best combo \(points.best)").font(.headline).foregroundStyle(mint)
                    }
                    if !map.chart.ignoredEffects.isEmpty {Text("Visual effects are simplified.").font(.footnote).foregroundStyle(.secondary)}
                }.frame(maxWidth:.infinity,alignment:.leading).padding(16).background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:16))
                Button {model.play()} label: {
                    Label(model.finished ? "Play again" : "Play chart",systemImage:"play.fill").frame(maxWidth:.infinity)
                }.buttonStyle(.borderedProminent).tint(mint).foregroundStyle(ink).controlSize(.large).disabled(model.busy)
            }
            HStack {
                Button {folder=false;picker=true} label: {Label("Import ZIP",systemImage:"archivebox")}
                Button {folder=true;picker=true} label: {Label("Import folder",systemImage:"folder")}
            }.buttonStyle(.bordered).controlSize(.large).disabled(model.busy)
            Button {model.demo()} label: {Label("Load included demo",systemImage:"waveform")}
                .tint(mint).disabled(model.busy)
            if model.busy {ProgressView("Preparing chart and audio…").tint(mint)}
            if let e=model.error {Text(e).foregroundStyle(.pink).font(.callout).accessibilityLabel("Import or playback error: \(e)")}
            Divider()
            VStack(alignment:.leading,spacing:8){
                Text("Tap calibration: \(Int(model.calibration)) ms").font(.subheadline.monospacedDigit())
                Slider(value:$model.calibration,in:-200...200,step:5).tint(mint).accessibilityLabel("Tap calibration in milliseconds")
                Text("Increase if your taps are consistently late. Keep this at 0 to start.").font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct PlayView:View {
    @ObservedObject var model:GameModel
    let mint:Color
    var body:some View {
        if let track=model.map?.chart {
            VStack(spacing:8) {
                HStack {
                    Button {model.stop()} label: {Label("Quit",systemImage:"xmark")}
                        .buttonStyle(.bordered).tint(.white)
                    Spacer()
                    Text(track.title).lineLimit(1).font(.subheadline.bold())
                    Spacer()
                    Text("\(model.score.combo)×").font(.system(.headline,design:.monospaced)).foregroundStyle(mint)
                }.padding(.horizontal,18)
                TimelineView(.animation(minimumInterval:1.0/60)) { _ in
                    let time=model.chartTime
                    Canvas { c,s in draw(c,s,track,time) }
                        .onChange(of:time) { _ in model.tick() }
                }
                .overlay(alignment:.top){
                    Text(model.latest).font(.system(.title3,design:.monospaced).weight(.heavy))
                        .foregroundStyle(model.latest=="MISS" ? Color.pink : mint).padding(.top,14)
                }
                .overlay { TouchPad {model.tap()}.accessibilityHidden(true) }
                .clipShape(RoundedRectangle(cornerRadius:18))
                .padding(.horizontal,12)
                Button {model.tap()} label:{Text("TAP").font(.system(.headline,design:.monospaced).weight(.heavy)).frame(maxWidth:.infinity)}
                    .buttonStyle(.bordered).controlSize(.large).tint(mint).padding(.horizontal,16)
                ProgressView(value:Double(model.score.index),total:Double(track.times.count)).tint(mint).padding(.horizontal,16)
            }.padding(.vertical,8)
        }
    }
    private func draw(_ context:GraphicsContext,_ s:CGSize,_ track:Chart,_ time:Double) {
        guard !track.tiles.isEmpty else {return}
        let n=track.times.count, i=min(max(model.score.index,0),n-1)
        let previous=max(0,i-1)
        let target=track.tiles[i], prev=track.tiles[previous]
        let expected=track.times[i]
        let last=i==0 ? (expected-0.55) : track.times[previous]
        let travel=max(0.015,expected-last)
        let progress=max(0,min(1,(time-last)/travel))
        let panX=prev.x+(target.x-prev.x)*progress*0.7
        let panY=prev.y+(target.y-prev.y)*progress*0.7
        let scale:CGFloat=min(max(s.width/9,28),80)
        let origin=CGPoint(x:s.width*0.45,y:s.height/2)
        func pixel(_ p:OrbitPoint)->CGPoint {
            CGPoint(x:origin.x+CGFloat(p.x-panX)*scale,y:origin.y+CGFloat(p.y-panY)*scale)
        }
        let pad=CGRect(origin:.zero,size:s)
        context.fill(Path(pad),with:.color(Color(red:0.085,green:0.098,blue:0.165)))
        var grid=Path()
        for x in stride(from:0.0,through:Double(s.width),by:24) {grid.move(to:CGPoint(x:x,y:0));grid.addLine(to:CGPoint(x:x,y:s.height))}
        for y in stride(from:0.0,through:Double(s.height),by:24) {grid.move(to:CGPoint(x:0,y:y));grid.addLine(to:CGPoint(x:s.width,y:y))}
        context.stroke(grid,with:.color(.white.opacity(0.05)),lineWidth:0.5)
        let visible=max(0,i-5)..<min(n,i+13)
        var road=Path()
        for (off,j) in visible.enumerated(){
            let p=pixel(track.tiles[j])
            if off==0 {road.move(to:p)} else {road.addLine(to:p)}
        }
        context.stroke(road,with:.color(.white.opacity(0.23)),style:StrokeStyle(lineWidth:7,lineCap:.round,lineJoin:.round))
        func dot(_ p:CGPoint,_ r:CGFloat)->Path {Path(ellipseIn:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r))}
        for j in visible {
            let p=pixel(track.tiles[j])
            context.fill(dot(p,j==i ? 11 : 6),with:.color(j==i ? mint : .white.opacity(j<i ? 0.22 : 0.6)))
        }
        let a=pixel(prev), b=pixel(target)
        let r=scale*0.28
        let wave=CGFloat(sin(progress*Double.pi))*r
        let dx=b.x-a.x,dy=b.y-a.y,dist=max(1,hypot(dx,dy))
        let ball=CGPoint(x:a.x+dx*CGFloat(progress)-dy/dist*wave, y:a.y+dy*CGFloat(progress)+dx/dist*wave)
        context.fill(dot(ball,18),with:.color(.pink.opacity(0.17)))
        context.fill(dot(ball,9),with:.color(Color(red:1,green:0.45,blue:0.54)))
        if time<last {
            let y=s.height-56
            let message=Text("LISTEN • TAP WHEN THE DOT LANDS").font(.caption.monospaced()).foregroundColor(.white)
            context.draw(message,at:CGPoint(x:s.width/2,y:y))
        }
    }
}
struct TouchPad:UIViewRepresentable {
    let action:()->Void
    func makeUIView(context:Context)->TouchView {let v=TouchView();v.action=action;v.backgroundColor = .clear;return v}
    func updateUIView(_ view:TouchView,context:Context) {view.action=action}
    final class TouchView:UIView {
        var action:(()->Void)?
        override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {action?()}
    }
}
