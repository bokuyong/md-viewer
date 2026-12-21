// swift-tools-version:5.9
// cmark-gfm + mdview C 코어를 iOS 앱에 붙이는 로컬 패키지.
// 소스는 복사하지 않고 Sources/CMdview 안의 심볼릭 링크로 ../../core 를 참조한다.
import PackageDescription

let package = Package(
    name: "MdviewCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "MdviewCore", targets: ["MdviewCore"]),
    ],
    targets: [
        .target(
            name: "CMdview",
            path: "Sources/CMdview",
            exclude: [
                "cmark-src/main.c",
                "cmark-src/scanners.re",
                "cmark-src/CMakeLists.txt",
                "cmark-src/config.h.in",
                "cmark-src/cmark-gfm_version.h.in",
                "cmark-src/libcmark-gfm.pc.in",
                "cmark-src/case_fold_switch.inc",
                "cmark-src/entities.inc",
                "cmark-ext/ext_scanners.re",
                "cmark-ext/CMakeLists.txt",
            ],
            sources: ["cmark-src", "cmark-ext", "mdview.c"],
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("generated"),
                .headerSearchPath("cmark-src"),
                .headerSearchPath("cmark-ext"),
                .define("CMARK_GFM_STATIC_DEFINE"),
                .define("NDEBUG"),
                .unsafeFlags(["-O3", "-Wno-everything"]),
            ]
        ),
        .target(
            name: "MdviewCore",
            dependencies: ["CMdview"],
            path: "Sources/MdviewCore"
        ),
        .testTarget(
            name: "MdviewCoreTests",
            dependencies: ["MdviewCore"],
            path: "Tests/MdviewCoreTests"
        ),
    ]
)
