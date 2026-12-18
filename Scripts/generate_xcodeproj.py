#!/usr/bin/env python3
"""Generates Example/ReadiumOCExample.xcodeproj for the ReadiumOC demo app.

Usage: python3 Scripts/generate_xcodeproj.py

The project only contains the app target; the ReadiumOC library is
integrated by CocoaPods (`cd Example && pod install`), which adds the
Pods project, the xcconfig files and the workspace.
"""

import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EXAMPLE = os.path.join(ROOT, "Example")
APP_DIR_NAME = "ReadiumOCExample"
APP_DIR = os.path.join(EXAMPLE, APP_DIR_NAME)
PROJECT_DIR = os.path.join(EXAMPLE, APP_DIR_NAME + ".xcodeproj")
TARGET = "ReadiumOCExample"
BUNDLE_ID = "org.readium.oc.example"


def uid(*parts):
    """Deterministic 24-hex-digit object identifier."""
    return hashlib.md5("/".join(parts).encode("utf-8")).hexdigest()[:24].upper()


def file_type(name):
    ext = os.path.splitext(name)[1].lower()
    return {
        ".m": "sourcecode.c.objc",
        ".h": "sourcecode.c.h",
        ".plist": "text.plist.xml",
        ".epub": "file",
        ".cbz": "file",
        ".pdf": "image.pdf",
        ".html": "text.html",
        ".txt": "text",
        ".docx": "file",
    }.get(ext, "file")


def quote(value):
    if value and all(c.isalnum() or c in "._/$" for c in value):
        return value
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    if not os.path.isdir(APP_DIR):
        sys.exit("Missing %s" % APP_DIR)

    app_files = sorted(f for f in os.listdir(APP_DIR) if os.path.splitext(f)[1] in (".h", ".m", ".plist"))
    samples_dir = os.path.join(APP_DIR, "Samples")
    samples = sorted(os.listdir(samples_dir)) if os.path.isdir(samples_dir) else []
    samples = [s for s in samples if not s.startswith(".")]

    sources = [f for f in app_files if f.endswith(".m")]

    ids = {
        "project": uid("project"),
        "main_group": uid("group", "main"),
        "app_group": uid("group", "app"),
        "samples_group": uid("group", "samples"),
        "products_group": uid("group", "products"),
        "frameworks_group": uid("group", "frameworks"),
        "product": uid("product", TARGET),
        "target": uid("target", TARGET),
        "sources_phase": uid("phase", "sources"),
        "resources_phase": uid("phase", "resources"),
        "frameworks_phase": uid("phase", "frameworks"),
        "project_configs": uid("configlist", "project"),
        "target_configs": uid("configlist", "target"),
        "project_debug": uid("config", "project", "Debug"),
        "project_release": uid("config", "project", "Release"),
        "target_debug": uid("config", "target", "Debug"),
        "target_release": uid("config", "target", "Release"),
    }

    def ref_id(path):
        return uid("ref", path)

    def build_id(path):
        return uid("build", path)

    out = []
    w = out.append
    w("// !$*UTF8*$!")
    w("{")
    w("\tarchiveVersion = 1;")
    w("\tclasses = {")
    w("\t};")
    w("\tobjectVersion = 54;")
    w("\tobjects = {")

    # PBXBuildFile
    w("")
    w("/* Begin PBXBuildFile section */")
    for f in sources:
        w("\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };"
          % (build_id(f), f, ref_id(f), f))
    for s in samples:
        p = "Samples/" + s
        w("\t\t%s /* %s in Resources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };"
          % (build_id(p), s, ref_id(p), s))
    w("/* End PBXBuildFile section */")

    # PBXFileReference
    w("")
    w("/* Begin PBXFileReference section */")
    w("\t\t%s /* %s.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = %s.app; sourceTree = BUILT_PRODUCTS_DIR; };"
      % (ids["product"], TARGET, TARGET))
    for f in app_files:
        w("\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = %s; path = %s; sourceTree = \"<group>\"; };"
          % (ref_id(f), f, file_type(f), quote(f)))
    for s in samples:
        p = "Samples/" + s
        w("\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = %s; path = %s; sourceTree = \"<group>\"; };"
          % (ref_id(p), s, file_type(s), quote(s)))
    w("/* End PBXFileReference section */")

    # PBXFrameworksBuildPhase
    w("")
    w("/* Begin PBXFrameworksBuildPhase section */")
    w("\t\t%s /* Frameworks */ = {" % ids["frameworks_phase"])
    w("\t\t\tisa = PBXFrameworksBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXFrameworksBuildPhase section */")

    # PBXGroup
    w("")
    w("/* Begin PBXGroup section */")
    w("\t\t%s = {" % ids["main_group"])
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w("\t\t\t\t%s /* %s */," % (ids["app_group"], APP_DIR_NAME))
    w("\t\t\t\t%s /* Frameworks */," % ids["frameworks_group"])
    w("\t\t\t\t%s /* Products */," % ids["products_group"])
    w("\t\t\t);")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")

    w("\t\t%s /* %s */ = {" % (ids["app_group"], APP_DIR_NAME))
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    for f in app_files:
        w("\t\t\t\t%s /* %s */," % (ref_id(f), f))
    w("\t\t\t\t%s /* Samples */," % ids["samples_group"])
    w("\t\t\t);")
    w("\t\t\tpath = %s;" % APP_DIR_NAME)
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")

    w("\t\t%s /* Samples */ = {" % ids["samples_group"])
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    for s in samples:
        w("\t\t\t\t%s /* %s */," % (ref_id("Samples/" + s), s))
    w("\t\t\t);")
    w("\t\t\tpath = Samples;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")

    w("\t\t%s /* Frameworks */ = {" % ids["frameworks_group"])
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w("\t\t\t);")
    w("\t\t\tname = Frameworks;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")

    w("\t\t%s /* Products */ = {" % ids["products_group"])
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w("\t\t\t\t%s /* %s.app */," % (ids["product"], TARGET))
    w("\t\t\t);")
    w("\t\t\tname = Products;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w("/* End PBXGroup section */")

    # PBXNativeTarget
    w("")
    w("/* Begin PBXNativeTarget section */")
    w("\t\t%s /* %s */ = {" % (ids["target"], TARGET))
    w("\t\t\tisa = PBXNativeTarget;")
    w("\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXNativeTarget \"%s\" */;" % (ids["target_configs"], TARGET))
    w("\t\t\tbuildPhases = (")
    w("\t\t\t\t%s /* Sources */," % ids["sources_phase"])
    w("\t\t\t\t%s /* Frameworks */," % ids["frameworks_phase"])
    w("\t\t\t\t%s /* Resources */," % ids["resources_phase"])
    w("\t\t\t);")
    w("\t\t\tbuildRules = (")
    w("\t\t\t);")
    w("\t\t\tdependencies = (")
    w("\t\t\t);")
    w("\t\t\tname = %s;" % TARGET)
    w("\t\t\tproductName = %s;" % TARGET)
    w("\t\t\tproductReference = %s /* %s.app */;" % (ids["product"], TARGET))
    w("\t\t\tproductType = \"com.apple.product-type.application\";")
    w("\t\t};")
    w("/* End PBXNativeTarget section */")

    # PBXProject
    w("")
    w("/* Begin PBXProject section */")
    w("\t\t%s /* Project object */ = {" % ids["project"])
    w("\t\t\tisa = PBXProject;")
    w("\t\t\tattributes = {")
    w("\t\t\t\tBuildIndependentTargetsInParallel = YES;")
    w("\t\t\t\tLastUpgradeCheck = 1500;")
    w("\t\t\t\tTargetAttributes = {")
    w("\t\t\t\t\t%s = {" % ids["target"])
    w("\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;")
    w("\t\t\t\t\t};")
    w("\t\t\t\t};")
    w("\t\t\t};")
    w("\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXProject \"%s\" */;" % (ids["project_configs"], TARGET))
    w("\t\t\tcompatibilityVersion = \"Xcode 14.0\";")
    w("\t\t\tdevelopmentRegion = \"zh-Hans\";")
    w("\t\t\thasScannedForEncodings = 0;")
    w("\t\t\tknownRegions = (")
    w("\t\t\t\ten,")
    w("\t\t\t\tBase,")
    w("\t\t\t\t\"zh-Hans\",")
    w("\t\t\t);")
    w("\t\t\tmainGroup = %s;" % ids["main_group"])
    w("\t\t\tproductRefGroup = %s /* Products */;" % ids["products_group"])
    w("\t\t\tprojectDirPath = \"\";")
    w("\t\t\tprojectRoot = \"\";")
    w("\t\t\ttargets = (")
    w("\t\t\t\t%s /* %s */," % (ids["target"], TARGET))
    w("\t\t\t);")
    w("\t\t};")
    w("/* End PBXProject section */")

    # PBXResourcesBuildPhase
    w("")
    w("/* Begin PBXResourcesBuildPhase section */")
    w("\t\t%s /* Resources */ = {" % ids["resources_phase"])
    w("\t\t\tisa = PBXResourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    for s in samples:
        w("\t\t\t\t%s /* %s in Resources */," % (build_id("Samples/" + s), s))
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXResourcesBuildPhase section */")

    # PBXSourcesBuildPhase
    w("")
    w("/* Begin PBXSourcesBuildPhase section */")
    w("\t\t%s /* Sources */ = {" % ids["sources_phase"])
    w("\t\t\tisa = PBXSourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    for f in sources:
        w("\t\t\t\t%s /* %s in Sources */," % (build_id(f), f))
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXSourcesBuildPhase section */")

    # XCBuildConfiguration
    common = {
        "ALWAYS_SEARCH_USER_PATHS": "NO",
        "CLANG_ANALYZER_NONNULL": "YES",
        "CLANG_CXX_LANGUAGE_STANDARD": "gnu++20",
        "CLANG_ENABLE_MODULES": "YES",
        "CLANG_ENABLE_OBJC_ARC": "YES",
        "CLANG_ENABLE_OBJC_WEAK": "YES",
        "CLANG_WARN_BLOCK_CAPTURE_AUTORELEASING": "YES",
        "CLANG_WARN_BOOL_CONVERSION": "YES",
        "CLANG_WARN_COMMA": "YES",
        "CLANG_WARN_CONSTANT_CONVERSION": "YES",
        "CLANG_WARN_DIRECT_OBJC_ISA_USAGE": "YES_ERROR",
        "CLANG_WARN_DOCUMENTATION_COMMENTS": "YES",
        "CLANG_WARN_EMPTY_BODY": "YES",
        "CLANG_WARN_ENUM_CONVERSION": "YES",
        "CLANG_WARN_INFINITE_RECURSION": "YES",
        "CLANG_WARN_INT_CONVERSION": "YES",
        "CLANG_WARN_OBJC_LITERAL_CONVERSION": "YES",
        "CLANG_WARN_OBJC_ROOT_CLASS": "YES_ERROR",
        "CLANG_WARN_RANGE_LOOP_ANALYSIS": "YES",
        "CLANG_WARN_STRICT_PROTOTYPES": "YES",
        "CLANG_WARN_SUSPICIOUS_MOVE": "YES",
        "CLANG_WARN_UNREACHABLE_CODE": "YES",
        "CLANG_WARN__DUPLICATE_METHOD_MATCH": "YES",
        "COPY_PHASE_STRIP": "NO",
        "ENABLE_STRICT_OBJC_MSGSEND": "YES",
        "GCC_C_LANGUAGE_STANDARD": "gnu11",
        "GCC_NO_COMMON_BLOCKS": "YES",
        "GCC_WARN_64_TO_32_BIT_CONVERSION": "YES",
        "GCC_WARN_ABOUT_RETURN_TYPE": "YES_ERROR",
        "GCC_WARN_UNDECLARED_SELECTOR": "YES",
        "GCC_WARN_UNINITIALIZED_AUTOS": "YES_AGGRESSIVE",
        "GCC_WARN_UNUSED_FUNCTION": "YES",
        "GCC_WARN_UNUSED_VARIABLE": "YES",
        "IPHONEOS_DEPLOYMENT_TARGET": "14.0",
        "MTL_FAST_MATH": "YES",
        "SDKROOT": "iphoneos",
    }
    project_debug = dict(common, **{
        "DEBUG_INFORMATION_FORMAT": "dwarf",
        "ENABLE_TESTABILITY": "YES",
        "GCC_DYNAMIC_NO_PIC": "NO",
        "GCC_OPTIMIZATION_LEVEL": "0",
        "GCC_PREPROCESSOR_DEFINITIONS": ["DEBUG=1", "$(inherited)"],
        "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
        "ONLY_ACTIVE_ARCH": "YES",
    })
    project_release = dict(common, **{
        "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
        "ENABLE_NS_ASSERTIONS": "NO",
        "MTL_ENABLE_DEBUG_INFO": "NO",
        "VALIDATE_PRODUCT": "YES",
    })
    target_common = {
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "GENERATE_INFOPLIST_FILE": "NO",
        "INFOPLIST_FILE": APP_DIR_NAME + "/Info.plist",
        "IPHONEOS_DEPLOYMENT_TARGET": "14.0",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
        "MARKETING_VERSION": "1.0",
        "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
        "PRODUCT_NAME": "$(TARGET_NAME)",
        "TARGETED_DEVICE_FAMILY": "1,2",
    }

    def write_config(config_id, name, settings, base_ref=None):
        w("\t\t%s /* %s */ = {" % (config_id, name))
        w("\t\t\tisa = XCBuildConfiguration;")
        if base_ref:
            w("\t\t\tbaseConfigurationReference = %s;" % base_ref)
        w("\t\t\tbuildSettings = {")
        for key in sorted(settings):
            value = settings[key]
            if isinstance(value, list):
                w("\t\t\t\t%s = (" % key)
                for v in value:
                    w("\t\t\t\t\t%s," % quote(v))
                w("\t\t\t\t);")
            else:
                w("\t\t\t\t%s = %s;" % (key, quote(value)))
        w("\t\t\t};")
        w("\t\t\tname = %s;" % name)
        w("\t\t};")

    w("")
    w("/* Begin XCBuildConfiguration section */")
    write_config(ids["project_debug"], "Debug", project_debug)
    write_config(ids["project_release"], "Release", project_release)
    write_config(ids["target_debug"], "Debug", target_common)
    write_config(ids["target_release"], "Release", target_common)
    w("/* End XCBuildConfiguration section */")

    # XCConfigurationList
    w("")
    w("/* Begin XCConfigurationList section */")
    for list_id, owner, debug_id, release_id in (
        (ids["project_configs"], "PBXProject \"%s\"" % TARGET, ids["project_debug"], ids["project_release"]),
        (ids["target_configs"], "PBXNativeTarget \"%s\"" % TARGET, ids["target_debug"], ids["target_release"]),
    ):
        w("\t\t%s /* Build configuration list for %s */ = {" % (list_id, owner))
        w("\t\t\tisa = XCConfigurationList;")
        w("\t\t\tbuildConfigurations = (")
        w("\t\t\t\t%s /* Debug */," % debug_id)
        w("\t\t\t\t%s /* Release */," % release_id)
        w("\t\t\t);")
        w("\t\t\tdefaultConfigurationIsVisible = 0;")
        w("\t\t\tdefaultConfigurationName = Release;")
        w("\t\t};")
    w("/* End XCConfigurationList section */")

    w("\t};")
    w("\trootObject = %s /* Project object */;" % ids["project"])
    w("}")

    os.makedirs(PROJECT_DIR, exist_ok=True)
    with open(os.path.join(PROJECT_DIR, "project.pbxproj"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(out) + "\n")

    # Shared scheme so `xcodebuild -scheme ReadiumOCExample` works before Xcode opens the project.
    scheme_dir = os.path.join(PROJECT_DIR, "xcshareddata", "xcschemes")
    os.makedirs(scheme_dir, exist_ok=True)
    ref = ("<BuildableReference BuildableIdentifier = \"primary\" BlueprintIdentifier = \"%s\" "
           "BuildableName = \"%s.app\" BlueprintName = \"%s\" ReferencedContainer = \"container:%s.xcodeproj\">"
           "</BuildableReference>") % (ids["target"], TARGET, TARGET, APP_DIR_NAME)
    scheme = """<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1500" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            %(ref)s
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         %(ref)s
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         %(ref)s
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
""" % {"ref": ref}
    with open(os.path.join(scheme_dir, TARGET + ".xcscheme"), "w", encoding="utf-8") as fh:
        fh.write(scheme)

    print("Generated %s (%d sources, %d resources)" % (os.path.relpath(PROJECT_DIR, ROOT), len(sources), len(samples)))


if __name__ == "__main__":
    main()
