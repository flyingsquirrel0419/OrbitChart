import Foundation
#if SWIFT_PACKAGE
import COrbit
#endif

struct SafeZIP {
    struct Entry {
        let path: String; let header, methods, flags, compressed, count: Int; let crc: UInt32
    }
    let data: Data
    let entries: [String:Entry]
    let centralOffset: Int
    static let maxZIP=120*1024*1024
    static func readFile(_ url:URL, limit:Int) throws -> Data {
        let values=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard values.isRegularFile==true, values.isSymbolicLink != true, let size=values.fileSize,
              size>0, size<=limit else {throw OrbitError("Missing file or size limit exceeded.")}
        let f=try FileHandle(forReadingFrom:url); defer {try? f.close()}
        let d=try f.read(upToCount:limit+1) ?? Data()
        guard !d.isEmpty, d.count<=limit else {throw OrbitError("Empty file or size limit exceeded.")}
        return d
    }
    init(_ url: URL) throws {
        let d=try Self.readFile(url,limit:Self.maxZIP)
        var cursor=d.count-22
        guard cursor>=0 else {throw OrbitError("Invalid ZIP.")}
        let minIndex=max(0,cursor-65535)
        while cursor>=minIndex {
            if d.u32(cursor)==0x06054b50 && cursor+22+d.u16(cursor+20)==d.count {break}
            cursor-=1
        }
        guard cursor>=minIndex, d.u16(cursor+4)==0,d.u16(cursor+6)==0 else {throw OrbitError("Split, ZIP64 or invalid ZIP is not supported.")}
        let count=d.u16(cursor+10), csize=Int(d.u32(cursor+12)), cstart=Int(d.u32(cursor+16))
        guard count==d.u16(cursor+8), (1...3000).contains(count), csize>=46, cstart+csize==cursor else {throw OrbitError("ZIP directory is invalid or too large.")}
        var out:[String:Entry]=[:], j=cstart
        for _ in 0..<count {
            guard j+46<=cursor, d.u32(j)==0x02014b50 else {throw OrbitError("Corrupt ZIP directory.")}
            let flags=d.u16(j+8), method=d.u16(j+10), compressed=Int(d.u32(j+20)), count=Int(d.u32(j+24))
            let length=d.u16(j+28), n=j+46+length+d.u16(j+30)+d.u16(j+32)
            let crc=d.u32(j+16), header=Int(d.u32(j+42))
            let typ=(d.u32(j+38)>>16)&0xf000
            let disk=d.u16(j+34)
            guard (1...1024).contains(length), n<=cursor,disk==0,
                  let s=String(data:d.subdata(in:j+46..<j+46+length),encoding:.utf8) else {throw OrbitError("ZIP names must use UTF‑8.")}
            j=n
            let isDir=s.hasSuffix("/")
            let p=try relativePath(isDir ? String(s.dropLast()) : s).joined(separator:"/")
            guard typ != 0xa000, header<cstart else {throw OrbitError("ZIP symbolic links or invalid offsets are not supported.")}
            if isDir || p.split(separator:"/").contains("__MACOSX") || p.split(separator:"/").last?.hasPrefix(".")==true {continue}
            let key=p.precomposedStringWithCanonicalMapping.lowercased()
            guard out[key]==nil else {throw OrbitError("ZIP contains ambiguous duplicate paths.")}
            out[key]=Entry(path:p,header:header,methods:method,flags:flags,compressed:compressed,count:count,crc:crc)
        }
        guard j==cursor else {throw OrbitError("ZIP directory length does not match.")}
        data=d;entries=out;centralOffset=cstart
    }
    func bytes(_ e:Entry, limit:Int) throws -> Data {
        guard e.count>0,e.count<=limit,e.compressed>0,e.compressed<=Self.maxZIP else {throw OrbitError("Chart or audio is too large or empty.")}
        guard e.flags & 1==0, [0,8].contains(e.methods) else {throw OrbitError("Encrypted ZIP or an unsupported compression method.")}
        let j=e.header
        guard j+30<=centralOffset, data.u32(j)==0x04034b50,data.u16(j+8)==e.methods, data.u16(j+6)==e.flags else {throw OrbitError("Corrupt local ZIP entry.")}
        let nameEnd=j+30+data.u16(j+26)
        let start=nameEnd+data.u16(j+28)
        guard start+e.compressed<=centralOffset, let name=String(data:data.subdata(in:j+30..<nameEnd),encoding:.utf8),
              try relativePath(name).joined(separator:"/")==e.path else {throw OrbitError("ZIP entry points to unexpected data.")}
        let slice=data.subdata(in:start..<start+e.compressed)
        let result:Data
        if e.methods==0 {
            guard e.count==slice.count else {throw OrbitError("Stored ZIP entry size mismatch.")}
            result=slice
        } else {
            var out=Data(count:e.count)
            let ok=out.withUnsafeMutableBytes { dest in slice.withUnsafeBytes { src in
                orbit_inflate(src.bindMemory(to:UInt8.self).baseAddress,slice.count,dest.bindMemory(to:UInt8.self).baseAddress,e.count)
            }}
            guard ok==1 else {throw OrbitError("ZIP decompression failed.")}
            result=out
        }
        let crc=result.withUnsafeBytes { orbit_crc($0.bindMemory(to:UInt8.self).baseAddress,result.count) }
        guard crc==e.crc else {throw OrbitError("ZIP checksum mismatch; try downloading it again.")}
        return result
    }
}
extension Data {
    func u16(_ i:Int)->Int {Int(self[i]) | Int(self[i+1])<<8}
    func u32(_ i:Int)->UInt32 {UInt32(u16(i)) | UInt32(u16(i+2))<<16}
}

public struct ImportedMap: Sendable {
    public let chart:Chart
    public let audioURL:URL
    public let directory:URL
}

public enum MapImport {
    static let maxAudio=64*1024*1024
    public static func load(_ url:URL, in privateDirectory:URL) throws -> ImportedMap {
        let directory=privateDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        do {
            let chart:Chart, sound:Data
            if url.pathExtension.lowercased()=="zip" {
                let zip=try SafeZIP(url)
                let candidates=zip.entries.keys.filter{$0.hasSuffix(".adofai")}
                let key=try primary(candidates)
                guard let e=zip.entries[key] else {throw OrbitError("No chart in ZIP.")}
                chart=try Chart.parse(zip.bytes(e,limit:Chart.maxChart))
                let folder=key.split(separator:"/").dropLast().map(String.init)
                let audio=(folder+[chart.audioName.precomposedStringWithCanonicalMapping.lowercased()]).joined(separator:"/")
                guard let track=zip.entries[audio] else {throw OrbitError("Audio not found beside the chart: \(chart.audioName).")}
                sound=try zip.bytes(track,limit:maxAudio)
            } else {
                let fm=FileManager.default
                let keys:[URLResourceKey]=[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey]
                let base=try url.resourceValues(forKeys:Set(keys))
                guard base.isDirectory==true,base.isSymbolicLink != true, let walk=fm.enumerator(at:url,includingPropertiesForKeys:keys,options:[.skipsHiddenFiles]) else {
                    throw OrbitError("Select a chart ZIP or folder.")
                }
                var candidates:[String:URL]=[:], count=0
                for case let t as URL in walk {
                    count+=1
                    guard count<=3000 else {throw OrbitError("Folder has more than 3,000 entries.")}
                    let v=try t.resourceValues(forKeys:Set(keys))
                    if v.isSymbolicLink==true {walk.skipDescendants();continue}
                    if v.isRegularFile==true,t.pathExtension.lowercased()=="adofai" {
                        // Relative to the selected security-scoped folder, not the app container.
                        let k=t.pathComponents.dropFirst(url.pathComponents.count).joined(separator:"/").precomposedStringWithCanonicalMapping.lowercased()
                        guard candidates[k]==nil else {throw OrbitError("Folder contains ambiguous chart paths.")}
                        candidates[k]=t
                    }
                }
                let key=try primary(Array(candidates.keys))
                guard let map=candidates[key] else {throw OrbitError("No chart in folder.")}
                chart=try Chart.parse(SafeZIP.readFile(map,limit:Chart.maxChart))
                var audio=map.deletingLastPathComponent()
                for part in try relativePath(chart.audioName) {
                    let children=try fm.contentsOfDirectory(at:audio,includingPropertiesForKeys:keys,options:[.skipsHiddenFiles])
                    let name=part.precomposedStringWithCanonicalMapping.lowercased()
                    let matches=children.filter{$0.lastPathComponent.precomposedStringWithCanonicalMapping.lowercased()==name}
                    guard matches.count==1, let child=matches.first,
                          try child.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else {
                        throw OrbitError("Audio not found or unsafe path: \(chart.audioName).")
                    }
                    audio=child
                }
                sound=try SafeZIP.readFile(audio,limit:maxAudio)
            }
            let suffix=URL(fileURLWithPath:chart.audioName).pathExtension.lowercased()
            guard ["ogg","oga","wav","mp3","m4a","aac","caf","aif","aiff"].contains(suffix) else {
                throw OrbitError("Unsupported audio format (use Ogg Vorbis, WAV, MP3 or AAC).")
            }
            var song=directory.appendingPathComponent("audio.\(suffix)")
            try sound.write(to:song,options:.atomic)
            if suffix=="ogg" || suffix=="oga" {
                let pcm=directory.appendingPathComponent("audio.wav")
                let ok=song.path.withCString { src in pcm.path.withCString { dst in orbit_vorbis_to_wav(src,dst) }}
                guard ok==1 else {throw OrbitError("Could not decode this Ogg Vorbis file. Opus and multichannel audio are not supported.")}
                try FileManager.default.removeItem(at:song);song=pcm
            }
            return ImportedMap(chart:chart,audioURL:song,directory:directory)
        } catch {
            try? FileManager.default.removeItem(at:directory)
            throw error
        }
    }
    static func primary(_ names:[String]) throws -> String {
        if names.count==1 {return names[0]}
        guard !names.isEmpty else {throw OrbitError("The import does not contain an .adofai chart.")}
        for base in ["main.adofai","level.adofai"] {
            let n=names.filter{$0.split(separator:"/").last==Substring(base)}
            if n.count==1 {return n[0]}
        }
        throw OrbitError("More than one chart found. Pick a folder or ZIP containing a single map.")
    }
}
