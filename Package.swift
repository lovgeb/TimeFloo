// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TimeFloo",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .library(
            name: "TimeFlooCore",
            targets: ["TimeFlooCore"]
        ),
        .executable(
            name: "timefloo",
            targets: ["TimeFlooCLI"]
        ),
    ],
    targets: [
        .systemLibrary(
            name: "CSQLite",
            path: "Sources/CSQLite",
            pkgConfig: "sqlite3",
            providers: [
                .apt(["libsqlite3-dev"]),
                .brew(["sqlite"]),
            ]
        ),
        .target(
            name: "TimeFlooCore",
            dependencies: [
                .target(name: "CSQLite", condition: .when(platforms: [.linux])),
            ]
        ),
        .executableTarget(
            name: "TimeFlooCLI",
            dependencies: ["TimeFlooCore"]
        ),
        .testTarget(
            name: "TimeFlooCoreTests",
            dependencies: ["TimeFlooCore"]
        ),
    ]
)
