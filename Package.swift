// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TimeFloo",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "TimeFlooCore",
            targets: ["TimeFlooCore"]
        ),
        .executable(
            name: "timefloo",
            targets: ["TimeFlooCLI"]
        )
    ],
    targets: [
        .systemLibrary(
            name: "CSQLite",
            pkgConfig: "sqlite3",
            providers: [
                .apt(["libsqlite3-dev"]),
                .brew(["sqlite3"])
            ]
        ),
        .target(
            name: "TimeFlooCore",
            dependencies: ["CSQLite"]
        ),
        .target(
            name: "TimeFlooCLILib",
            dependencies: ["TimeFlooCore"]
        ),
        .executableTarget(
            name: "TimeFlooCLI",
            dependencies: ["TimeFlooCLILib"]
        ),
        .testTarget(
            name: "TimeFlooCoreTests",
            dependencies: ["TimeFlooCore"]
        ),
        .testTarget(
            name: "TimeFlooCLITests",
            dependencies: ["TimeFlooCLILib", "TimeFlooCore"]
        )
    ]
)
