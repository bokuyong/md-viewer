#!/usr/bin/env python3
"""MDViewer.xcodeproj 생성기 (xcodegen 없이).

사용: python3 ios/tools/gen_xcodeproj.py
- 앱 소스: ios/MDViewer/**/*.swift
- 리소스: ios/MDViewer/Resources/*.lproj, 그리고 ../core/web/{template.html,viewer.css,viewer.js} 를 복사 없이 참조
- C 코어: 로컬 Swift 패키지 ios/MdviewCore (core/ 를 심볼릭 링크로 참조)
"""
import hashlib
import os
from pathlib import Path

IOS = Path(__file__).resolve().parent.parent
APP = IOS / "MDViewer"
PROJ = IOS / "MDViewer.xcodeproj"
BUNDLE_ID = "com.harrycode.mdviewer"
WEB_FILES = ["template.html", "viewer.css", "viewer.js"]


def oid(*parts):
    return hashlib.md5("/".join(parts).encode()).hexdigest()[:24].upper()


def q(s):
    if s and all(c.isalnum() or c in "._/$" for c in s) and not s[0].isdigit():
        return s
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


objects = {}


def add(id_, isa, **props):
    objects[id_] = (isa, props)
    return id_


swift_files = sorted(p.relative_to(APP) for p in APP.rglob("*.swift"))
groups = {}  # relative dir -> list of child ids


def group_children(rel_dir):
    return groups.setdefault(rel_dir, [])


src_build_files = []
for rel in swift_files:
    fid = add(oid("file", str(rel)), "PBXFileReference", lastKnownFileType="sourcecode.swift",
              path=rel.name, sourceTree="<group>")
    bid = add(oid("build", str(rel)), "PBXBuildFile", fileRef=fid)
    src_build_files.append(bid)
    group_children(str(rel.parent)).append(fid)

# Info.plist
info_id = add(oid("file", "Info.plist"), "PBXFileReference", lastKnownFileType="text.plist.xml",
              path="Info.plist", sourceTree="<group>")
group_children("Resources").append(info_id)

# 에셋 카탈로그(앱 아이콘·강조색), 개인정보 매니페스트
res_build_files = []
for name, ftype in [("Assets.xcassets", "folder.assetcatalog"), ("PrivacyInfo.xcprivacy", "text.xml")]:
    fid = add(oid("file", name), "PBXFileReference", lastKnownFileType=ftype, path=name, sourceTree="<group>")
    group_children("Resources").append(fid)
    res_build_files.append(add(oid("build", name), "PBXBuildFile", fileRef=fid))

# 지역화 strings (variant groups)
for name in ["Localizable.strings", "InfoPlist.strings"]:
    children = []
    for lang in ["ko", "en"]:
        children.append(add(oid("file", lang, name), "PBXFileReference", lastKnownFileType="text.plist.strings",
                            name=lang, path=f"{lang}.lproj/{name}", sourceTree="<group>"))
    vg = add(oid("variant", name), "PBXVariantGroup", children=children, name=name, sourceTree="<group>")
    group_children("Resources").append(vg)
    res_build_files.append(add(oid("build", name), "PBXBuildFile", fileRef=vg))

# core/web 참조 (복사하지 않음)
web_children = []
for name in WEB_FILES:
    ftype = {"html": "text.html", "css": "text.css", "js": "sourcecode.javascript"}[name.rsplit(".", 1)[1]]
    fid = add(oid("file", "web", name), "PBXFileReference", lastKnownFileType=ftype, path=name, sourceTree="<group>")
    web_children.append(fid)
    res_build_files.append(add(oid("build", "web", name), "PBXBuildFile", fileRef=fid))
web_group = add(oid("group", "coreweb"), "PBXGroup", children=web_children, name="core-web", path="../core/web",
                sourceTree="SOURCE_ROOT")

# 그룹 트리 구성
def build_group(rel_dir):
    child_dirs = sorted({d for d in groups if d != rel_dir and str(Path(d).parent) == rel_dir})
    children = [build_group(d) for d in child_dirs] + groups.get(rel_dir, [])
    name = Path(rel_dir).name
    return add(oid("group", rel_dir), "PBXGroup", children=children, path=name, sourceTree="<group>")


# 중간 디렉터리 보장
for d in list(groups):
    p = Path(d)
    while str(p) not in (".", ""):
        groups.setdefault(str(p), [])
        p = p.parent

top_dirs = sorted(d for d in groups if str(Path(d).parent) == "." and d != ".")
app_group = add(oid("group", "MDViewer"), "PBXGroup",
                children=[build_group(d) for d in top_dirs] + groups.get(".", []),
                path="MDViewer", sourceTree="<group>")

product = add(oid("product"), "PBXFileReference", explicitFileType="wrapper.application", includeInIndex="0",
              path="MDViewer.app", sourceTree="BUILT_PRODUCTS_DIR")
products_group = add(oid("group", "Products"), "PBXGroup", children=[product], name="Products", sourceTree="<group>")

pkg_ref = add(oid("pkgref"), "XCLocalSwiftPackageReference", relativePath="MdviewCore")
pkg_dep = add(oid("pkgdep"), "XCSwiftPackageProductDependency", package=pkg_ref, productName="MdviewCore")
pkg_build = add(oid("build", "pkg"), "PBXBuildFile", productRef=pkg_dep)
pkg_file = add(oid("file", "MdviewCorePkg"), "PBXFileReference", lastKnownFileType="wrapper", path="MdviewCore",
               sourceTree="<group>")

main_group = add(oid("group", "main"), "PBXGroup", children=[app_group, pkg_file, web_group, products_group],
                 sourceTree="<group>")

src_phase = add(oid("phase", "sources"), "PBXSourcesBuildPhase", buildActionMask="2147483647",
                files=src_build_files, runOnlyForDeploymentPostprocessing="0")
fw_phase = add(oid("phase", "frameworks"), "PBXFrameworksBuildPhase", buildActionMask="2147483647",
               files=[pkg_build], runOnlyForDeploymentPostprocessing="0")
res_phase = add(oid("phase", "resources"), "PBXResourcesBuildPhase", buildActionMask="2147483647",
                files=res_build_files, runOnlyForDeploymentPostprocessing="0")

common_target = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "1",
    "MARKETING_VERSION": "1.0.0",
    "GENERATE_INFOPLIST_FILE": "NO",
    "INFOPLIST_FILE": "MDViewer/Resources/Info.plist",
    "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
    "LD_RUNPATH_SEARCH_PATHS": "\"$(inherited) @executable_path/Frameworks\"",
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
    "PRODUCT_NAME": "MDViewer",
    "SDKROOT": "iphoneos",
    "SUPPORTED_PLATFORMS": "\"iphoneos iphonesimulator\"",
    "SUPPORTS_MACCATALYST": "NO",
    "SWIFT_VERSION": "5.0",
    "TARGETED_DEVICE_FAMILY": "\"1,2\"",
    "LOCALIZATION_PREFERS_STRING_CATALOGS": "NO",
}
common_proj = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "CLANG_ENABLE_MODULES": "YES",
    "CLANG_ENABLE_OBJC_ARC": "YES",
    "ENABLE_STRICT_OBJC_MSGSEND": "YES",
    "GCC_C_LANGUAGE_STANDARD": "gnu11",
    "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
    "SDKROOT": "iphoneos",
    "SWIFT_EMIT_LOC_STRINGS": "YES",
}


def configs(kind, extra):
    ids = []
    for name in ["Debug", "Release"]:
        s = dict(extra)
        if kind == "proj":
            if name == "Debug":
                s.update({"DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0",
                          "ONLY_ACTIVE_ARCH": "YES", "SWIFT_OPTIMIZATION_LEVEL": "\"-Onone\"",
                          "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
                          "GCC_PREPROCESSOR_DEFINITIONS": "\"DEBUG=1 $(inherited)\""})
            else:
                s.update({"DEBUG_INFORMATION_FORMAT": "\"dwarf-with-dsym\"", "SWIFT_COMPILATION_MODE": "wholemodule",
                          "SWIFT_OPTIMIZATION_LEVEL": "\"-O\"", "VALIDATE_PRODUCT": "YES"})
        ids.append(add(oid("cfg", kind, name), "XCBuildConfiguration", buildSettings=s, name=name))
    return add(oid("cfglist", kind), "XCConfigurationList", buildConfigurations=ids,
               defaultConfigurationIsVisible="0", defaultConfigurationName="Release")


target_cfg = configs("target", common_target)
proj_cfg = configs("proj", common_proj)

target = add(oid("target"), "PBXNativeTarget", buildConfigurationList=target_cfg,
             buildPhases=[src_phase, fw_phase, res_phase], buildRules=[], dependencies=[], name="MDViewer",
             packageProductDependencies=[pkg_dep], productName="MDViewer", productReference=product,
             productType="\"com.apple.product-type.application\"")

project = add(oid("project"), "PBXProject",
              attributes={"BuildIndependentTargetsInParallel": "1", "LastSwiftUpdateCheck": "2700",
                          "LastUpgradeCheck": "2700"},
              buildConfigurationList=proj_cfg, compatibilityVersion="\"Xcode 14.0\"", developmentRegion="ko",
              hasScannedForEncodings="0", knownRegions=["ko", "en", "Base"], mainGroup=main_group,
              packageReferences=[pkg_ref], productRefGroup=products_group, projectDirPath="\"\"", projectRoot="\"\"",
              targets=[target])


def fmt(v, indent):
    pad = "\t" * indent
    if isinstance(v, list):
        if not v:
            return "(\n" + pad + ")"
        return "(\n" + "".join(f"{pad}\t{fmt(x, indent + 1)},\n" for x in v) + pad + ")"
    if isinstance(v, dict):
        return "{\n" + "".join(f"{pad}\t{q(k)} = {fmt(x, indent + 1)};\n" for k, x in sorted(v.items())) + pad + "}"
    s = str(v)
    if s.startswith('"'):
        return s
    return q(s)


lines = ["// !$*UTF8*$!", "{", "\tarchiveVersion = 1;", "\tclasses = {", "\t};", "\tobjectVersion = 60;", "\tobjects = {"]
by_isa = {}
for id_, (isa, props) in objects.items():
    by_isa.setdefault(isa, []).append((id_, props))
for isa in sorted(by_isa):
    lines.append(f"\n/* Begin {isa} section */")
    for id_, props in sorted(by_isa[isa]):
        body = {"isa": isa, **props}
        lines.append(f"\t\t{id_} = " + fmt(body, 2) + ";")
    lines.append(f"/* End {isa} section */")
lines += ["\t};", f"\trootObject = {project};", "}", ""]

PROJ.mkdir(exist_ok=True)
(PROJ / "project.pbxproj").write_text("\n".join(lines), encoding="utf-8")

scheme_dir = PROJ / "xcshareddata" / "xcschemes"
scheme_dir.mkdir(parents=True, exist_ok=True)
ref = f'''<BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{target}"
               BuildableName = "MDViewer.app"
               BlueprintName = "MDViewer"
               ReferencedContainer = "container:MDViewer.xcodeproj">
            </BuildableReference>'''
(scheme_dir / "MDViewer.xcscheme").write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "2700" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            {ref}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         {ref}
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         {ref}
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
''', encoding="utf-8")
print("wrote", PROJ)
