import Foundation
let d=try Data(contentsOf:URL(fileURLWithPath:"OrbitChart.xcodeproj/project.pbxproj"))
var fmt=PropertyListSerialization.PropertyListFormat.openStep
let p=try PropertyListSerialization.propertyList(from:d,options:[],format:&fmt) as! [String:Any]
let os=p["objects"] as! [String:[String:Any]]
func get(_ id:String)->[String:Any] { guard let x=os[id] else {fatalError("Missing project reference: \(id)")};return x}
for o in os.values {
    if o["isa"] as? String == "PBXFileReference", o["sourceTree"] as? String == "<group>" {
        let path=o["path"] as! String
        precondition(FileManager.default.fileExists(atPath:path),path)
    }
    for k in ["children","files","buildPhases","targets","buildConfigurations"] {
        for r in (o[k] as? [String]) ?? [] { _=get(r) }
    }
    for k in ["fileRef","productReference","mainGroup","productRefGroup","buildConfigurationList","baseConfigurationReference"] {
        if let id=o[k] as? String {_=get(id)}
    }
}
let target=os.values.first{$0["isa"] as? String=="PBXNativeTarget"}!
let linkedFiles=(target["buildPhases"] as! [String]).flatMap { phase -> [String] in
    let files=get(phase)["files"] as? [String] ?? []
    return files.map { get(get($0)["fileRef"] as! String)["path"] as! String }
}
for f in ["iOS/OrbitChartApp.swift","iOS/OrbitPulse.zip","Sources/COrbit/Native.c","Sources/OrbitCore/Chart.swift","Sources/OrbitCore/Import.swift","iOS/Assets.xcassets"] {
    precondition(linkedFiles.contains(f),f)
}
print("Xcode project references and build/resource phases verified.")
