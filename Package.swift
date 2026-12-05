// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "OrbitChartCore", platforms: [.macOS(.v12), .iOS(.v16)], products: [.library(name:"OrbitCore", targets:["OrbitCore"])], targets:[
    .target(name:"COrbit", exclude:["stb_vorbis.inc"], linkerSettings:[.linkedLibrary("z"), .linkedLibrary("m")]),
    .target(name:"OrbitCore", dependencies:["COrbit"]),
    .testTarget(name:"OrbitCoreTests", dependencies:["OrbitCore"], exclude:["Fixtures"])
])
