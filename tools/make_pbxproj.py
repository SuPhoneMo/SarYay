"""Generates BurmeseAI.xcodeproj/project.pbxproj:
one app + two keyboard extensions (English and Burmese) built from the same keyboard code.
The iPhone's own 🌐 key switches between the two keyboards."""
import hashlib, os, sys

# Usually run through tools/setup.py, which passes your Team ID and bundle id.
ROOT = sys.argv[1]
TEAM = sys.argv[2] if len(sys.argv) > 2 else ""
BUNDLE = sys.argv[3] if len(sys.argv) > 3 else "com.example.saryay"

def oid(name):
    return hashlib.md5(name.encode()).hexdigest()[:24].upper()

app_sources = ["App/BurmeseAIApp.swift", "App/VoiceEngine.swift", "App/ConsentView.swift"]
ext_sources = [
    "KeyboardExtension/KeyboardViewController.swift", "KeyboardExtension/KeyboardView.swift",
    "KeyboardExtension/Layouts.swift", "KeyboardExtension/AIClient.swift",
    "KeyboardExtension/BurmeseSuggester.swift", "KeyboardExtension/ClipboardPanel.swift",
    "KeyboardExtension/EnglishAssistant.swift", "KeyboardExtension/EmojiPanel.swift",
    "KeyboardExtension/SwipeDecoder.swift",
]
ext_resources = ["KeyboardExtension/words_en.txt"]
shared = ["Shared/Config.swift", "Shared/ClipboardStore.swift", "Shared/VoiceBridge.swift", "Shared/KeyboardSettings.swift",
          "Shared/Account.swift"]
other_files = {
    "App": ["App/Info.plist", "App/BurmeseAI.entitlements", "App/Assets.xcassets"],
    "KeyboardExtension": ["KeyboardExtension/words_en.txt", "KeyboardExtension/Info.plist", "KeyboardExtension/Info-Burmese.plist",
                          "KeyboardExtension/BurmeseAIKeyboard.entitlements"],
}

# key → (target name, bundle id, Info.plist, display name)
EXTENSIONS = [
    ("ext", "BurmeseAIKeyboard", BUNDLE + ".Keyboard", "KeyboardExtension/Info.plist", "SarYay – English"),
    ("ext2", "BurmeseAIKeyboardMY", BUNDLE + ".KeyboardMY", "KeyboardExtension/Info-Burmese.plist", "SarYay – မြန်မာ"),
]

def ftype(p):
    if p.endswith(".swift"): return "sourcecode.swift"
    if p.endswith(".plist"): return "text.plist.xml"
    if p.endswith(".entitlements"): return "text.plist.entitlements"
    if p.endswith(".xcassets"): return "folder.assetcatalog"
    return "text"

all_files = app_sources + ext_sources + shared + other_files["App"] + other_files["KeyboardExtension"]
fileref = {p: oid("ref:" + p) for p in all_files}

APP_PRODUCT = oid("product:app")
PROJECT, MAIN_GROUP, PRODUCTS_GROUP = oid("project"), oid("group:main"), oid("group:products")
groups = {g: oid("group:" + g) for g in ["App", "KeyboardExtension", "Shared"]}
APP_T = oid("target:app")
ASSETS_BF = oid("bf:assets")
app_phases = {k: oid("phase:" + k) for k in ["app_src", "app_fw", "app_res", "app_embed"]}
cfg_proj = (oid("cfg:proj_d"), oid("cfg:proj_r"))
cfg_app = (oid("cfg:app_d"), oid("cfg:app_r"))
list_proj, list_app = oid("list:proj"), oid("list:app")

def ext_ids(key):
    return {
        "product": oid("product:" + key), "target": oid("target:" + key),
        "src": oid("phase:" + key + "_src"), "fw": oid("phase:" + key + "_fw"), "res": oid("phase:" + key + "_res"),
        "embed_bf": oid("bf:embed" if key == "ext" else "bf:embed:" + key),
        "proxy": oid("proxy" if key == "ext" else "proxy:" + key), "dep": oid("dep" if key == "ext" else "dep:" + key),
        "cfg": (oid("cfg:" + key + "_d"), oid("cfg:" + key + "_r")), "list": oid("list:" + key),
    }

def bf(target, p): return oid(f"bf:{target}:{p}")

out = []
w = out.append
w("// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 56;\n\tobjects = {\n")

w("\n/* Begin PBXBuildFile section */\n")
for p in app_sources + shared:
    w(f"\t\t{bf('app', p)} /* {os.path.basename(p)} in Sources */ = {{isa = PBXBuildFile; fileRef = {fileref[p]}; }};\n")
for key, name, *_ in EXTENSIONS:
    for p in ext_sources + shared:
        w(f"\t\t{bf(key, p)} /* {os.path.basename(p)} in Sources */ = {{isa = PBXBuildFile; fileRef = {fileref[p]}; }};\n")
    ids = ext_ids(key)
    for p in ext_resources:
        w(f"\t\t{bf(key, p)} /* {os.path.basename(p)} in Resources */ = {{isa = PBXBuildFile; fileRef = {fileref[p]}; }};\n")
    w(f"\t\t{ids['embed_bf']} /* {name}.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {ids['product']}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};\n")
w(f"\t\t{ASSETS_BF} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {fileref['App/Assets.xcassets']}; }};\n")
w("/* End PBXBuildFile section */\n")

w("\n/* Begin PBXContainerItemProxy section */\n")
for key, name, *_ in EXTENSIONS:
    ids = ext_ids(key)
    w(f"\t\t{ids['proxy']} = {{isa = PBXContainerItemProxy; containerPortal = {PROJECT}; proxyType = 1; remoteGlobalIDString = {ids['target']}; remoteInfo = {name}; }};\n")
w("/* End PBXContainerItemProxy section */\n")

w("\n/* Begin PBXCopyFilesBuildPhase section */\n")
embed_files = "".join(f"\t\t\t\t{ext_ids(k)['embed_bf']},\n" for k, *_ in EXTENSIONS)
w(f"\t\t{app_phases['app_embed']} /* Embed Foundation Extensions */ = {{\n\t\t\tisa = PBXCopyFilesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tdstPath = \"\";\n\t\t\tdstSubfolderSpec = 13;\n\t\t\tfiles = (\n{embed_files}\t\t\t);\n\t\t\tname = \"Embed Foundation Extensions\";\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
w("/* End PBXCopyFilesBuildPhase section */\n")

w("\n/* Begin PBXFileReference section */\n")
for p in all_files:
    name = os.path.basename(p)
    w(f"\t\t{fileref[p]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype(p)}; path = \"{name}\"; sourceTree = \"<group>\"; }};\n")
w(f"\t\t{APP_PRODUCT} /* BurmeseAI.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = BurmeseAI.app; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
for key, name, *_ in EXTENSIONS:
    w(f"\t\t{ext_ids(key)['product']} /* {name}.appex */ = {{isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; includeInIndex = 0; path = {name}.appex; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
w("/* End PBXFileReference section */\n")

w("\n/* Begin PBXFrameworksBuildPhase section */\n")
for phase in [app_phases["app_fw"]] + [ext_ids(k)["fw"] for k, *_ in EXTENSIONS]:
    w(f"\t\t{phase} = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (\n\t\t\t); runOnlyForDeploymentPostprocessing = 0; }};\n")
w("/* End PBXFrameworksBuildPhase section */\n")

w("\n/* Begin PBXGroup section */\n")
w(f"\t\t{MAIN_GROUP} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n")
for g in ["App", "KeyboardExtension", "Shared"]:
    w(f"\t\t\t\t{groups[g]} /* {g} */,\n")
w(f"\t\t\t\t{PRODUCTS_GROUP} /* Products */,\n\t\t\t);\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
products = "".join(f"\t\t\t\t{x},\n" for x in [APP_PRODUCT] + [ext_ids(k)["product"] for k, *_ in EXTENSIONS])
w(f"\t\t{PRODUCTS_GROUP} /* Products */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n{products}\t\t\t);\n\t\t\tname = Products;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
members = {
    "App": app_sources + other_files["App"],
    "KeyboardExtension": ext_sources + other_files["KeyboardExtension"],
    "Shared": shared,
}
for g, files in members.items():
    w(f"\t\t{groups[g]} /* {g} */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n")
    for p in files:
        w(f"\t\t\t\t{fileref[p]} /* {os.path.basename(p)} */,\n")
    w(f"\t\t\t);\n\t\t\tpath = {g};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
w("/* End PBXGroup section */\n")

w("\n/* Begin PBXNativeTarget section */\n")
deps = "".join(f"\t\t\t\t{ext_ids(k)['dep']},\n" for k, *_ in EXTENSIONS)
w(f"""\t\t{APP_T} /* BurmeseAI */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {list_app};
\t\t\tbuildPhases = (
\t\t\t\t{app_phases['app_src']},
\t\t\t\t{app_phases['app_fw']},
\t\t\t\t{app_phases['app_res']},
\t\t\t\t{app_phases['app_embed']},
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
{deps}\t\t\t);
\t\t\tname = BurmeseAI;
\t\t\tproductName = BurmeseAI;
\t\t\tproductReference = {APP_PRODUCT};
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};
""")
for key, name, *_ in EXTENSIONS:
    ids = ext_ids(key)
    w(f"""\t\t{ids['target']} /* {name} */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {ids['list']};
\t\t\tbuildPhases = (
\t\t\t\t{ids['src']},
\t\t\t\t{ids['fw']},
\t\t\t\t{ids['res']},
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = {name};
\t\t\tproductName = {name};
\t\t\tproductReference = {ids['product']};
\t\t\tproductType = "com.apple.product-type.app-extension";
\t\t}};
""")
w("/* End PBXNativeTarget section */\n")

w("\n/* Begin PBXProject section */\n")
target_attrs = "".join(f"\t\t\t\t\t{t} = {{ CreatedOnToolsVersion = 15.0; }};\n" for t in [APP_T] + [ext_ids(k)["target"] for k, *_ in EXTENSIONS])
target_list = "".join(f"\t\t\t\t{t},\n" for t in [APP_T] + [ext_ids(k)["target"] for k, *_ in EXTENSIONS])
w(f"""\t\t{PROJECT} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 1500;
\t\t\t\tLastUpgradeCheck = 1500;
\t\t\t\tTargetAttributes = {{
{target_attrs}\t\t\t\t}};
\t\t\t}};
\t\t\tbuildConfigurationList = {list_proj};
\t\t\tcompatibilityVersion = "Xcode 14.0";
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = {MAIN_GROUP};
\t\t\tproductRefGroup = {PRODUCTS_GROUP};
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
{target_list}\t\t\t);
\t\t}};
""")
w("/* End PBXProject section */\n")

w("\n/* Begin PBXResourcesBuildPhase section */\n")
w(f"\t\t{app_phases['app_res']} = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (\n\t\t\t\t{ASSETS_BF},\n\t\t\t); runOnlyForDeploymentPostprocessing = 0; }};\n")
for key, *_ in EXTENSIONS:
    res_files = "".join(f"\t\t\t\t{bf(key, p)},\n" for p in ext_resources)
    w(f"\t\t{ext_ids(key)['res']} = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (\n{res_files}\t\t\t); runOnlyForDeploymentPostprocessing = 0; }};\n")
w("/* End PBXResourcesBuildPhase section */\n")

w("\n/* Begin PBXSourcesBuildPhase section */\n")
phases_list = [(app_phases["app_src"], "app", app_sources + shared)] + [(ext_ids(k)["src"], k, ext_sources + shared) for k, *_ in EXTENSIONS]
for phase, target, files in phases_list:
    w(f"\t\t{phase} = {{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n")
    for p in files:
        w(f"\t\t\t\t{bf(target, p)},\n")
    w("\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};\n")
w("/* End PBXSourcesBuildPhase section */\n")

w("\n/* Begin PBXTargetDependency section */\n")
for key, *_ in EXTENSIONS:
    ids = ext_ids(key)
    w(f"\t\t{ids['dep']} = {{isa = PBXTargetDependency; target = {ids['target']}; targetProxy = {ids['proxy']}; }};\n")
w("/* End PBXTargetDependency section */\n")

def settings_block(d):
    lines = []
    for k, v in d.items():
        if isinstance(v, list):
            items = "".join(f"\t\t\t\t\t\"{i}\",\n" for i in v)
            lines.append(f"\t\t\t\t{k} = (\n{items}\t\t\t\t);\n")
        else:
            lines.append(f"\t\t\t\t{k} = \"{v}\";\n")
    return "".join(lines)

project_common = {
    "ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES",
    "COPY_PHASE_STRIP": "NO", "ENABLE_STRICT_OBJC_MSGSEND": "YES", "GCC_C_LANGUAGE_STANDARD": "gnu17",
    "IPHONEOS_DEPLOYMENT_TARGET": "17.0", "SDKROOT": "iphoneos", "SWIFT_VERSION": "5.0", "TARGETED_DEVICE_FAMILY": "1",
}
proj_debug = dict(project_common, **{
    "DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0",
    "ONLY_ACTIVE_ARCH": "YES", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)", "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
})
proj_release = dict(project_common, **{
    "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "ENABLE_NS_ASSERTIONS": "NO",
    "SWIFT_COMPILATION_MODE": "wholemodule", "VALIDATE_PRODUCT": "YES",
})
app_settings = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "CODE_SIGN_ENTITLEMENTS": "App/BurmeseAI.entitlements",
    "CODE_SIGN_STYLE": "Automatic", "CURRENT_PROJECT_VERSION": "1", "DEVELOPMENT_TEAM": TEAM,
    "GENERATE_INFOPLIST_FILE": "YES", "INFOPLIST_FILE": "App/Info.plist",
    "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": "YES", "INFOPLIST_KEY_UILaunchScreen_Generation": "YES",
    "INFOPLIST_KEY_UISupportedInterfaceOrientations": "UIInterfaceOrientationPortrait",
    "INFOPLIST_KEY_NSMicrophoneUsageDescription": "BurmeseAI listens when you tap the mic on the BurmeseAI keyboard.",
    "INFOPLIST_KEY_NSSpeechRecognitionUsageDescription": "Used to turn your English speech into text quickly, right on your iPhone.",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
    "MARKETING_VERSION": "1.0", "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE,
    "PRODUCT_NAME": "$(TARGET_NAME)", "SWIFT_EMIT_LOC_STRINGS": "YES",
}
def ext_settings(bundle_id, plist, display):
    return {
        "APPLICATION_EXTENSION_API_ONLY": "YES",
        "CODE_SIGN_ENTITLEMENTS": "KeyboardExtension/BurmeseAIKeyboard.entitlements",
        "CODE_SIGN_STYLE": "Automatic", "CURRENT_PROJECT_VERSION": "1", "DEVELOPMENT_TEAM": TEAM,
        "GENERATE_INFOPLIST_FILE": "YES", "INFOPLIST_FILE": plist,
        "INFOPLIST_KEY_CFBundleDisplayName": display,
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"],
        "MARKETING_VERSION": "1.0", "PRODUCT_BUNDLE_IDENTIFIER": bundle_id,
        "PRODUCT_NAME": "$(TARGET_NAME)", "SKIP_INSTALL": "YES", "SWIFT_EMIT_LOC_STRINGS": "YES",
    }

w("\n/* Begin XCBuildConfiguration section */\n")
configs = [(cfg_proj[0], "Debug", proj_debug), (cfg_proj[1], "Release", proj_release),
           (cfg_app[0], "Debug", app_settings), (cfg_app[1], "Release", app_settings)]
for key, name, bundle_id, plist, display in EXTENSIONS:
    ids = ext_ids(key)
    s = ext_settings(bundle_id, plist, display)
    configs += [(ids["cfg"][0], "Debug", s), (ids["cfg"][1], "Release", s)]
for cid, name, s in configs:
    w(f"\t\t{cid} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n{settings_block(s)}\t\t\t}};\n\t\t\tname = {name};\n\t\t}};\n")
w("/* End XCBuildConfiguration section */\n")

w("\n/* Begin XCConfigurationList section */\n")
config_lists = [(list_proj, cfg_proj), (list_app, cfg_app)] + [(ext_ids(k)["list"], ext_ids(k)["cfg"]) for k, *_ in EXTENSIONS]
for lid, (d, r) in config_lists:
    w(f"\t\t{lid} = {{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t{d},\n\t\t\t\t{r},\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}};\n")
w("/* End XCConfigurationList section */\n")

w(f"\t}};\n\trootObject = {PROJECT} /* Project object */;\n}}\n")

proj_dir = os.path.join(ROOT, "BurmeseAI.xcodeproj")
os.makedirs(proj_dir, exist_ok=True)
open(os.path.join(proj_dir, "project.pbxproj"), "w").write("".join(out))

scheme_dir = os.path.join(proj_dir, "xcshareddata", "xcschemes")
os.makedirs(scheme_dir, exist_ok=True)
ref = f'''<BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{APP_T}"
               BuildableName = "BurmeseAI.app"
               BlueprintName = "BurmeseAI"
               ReferencedContainer = "container:BurmeseAI.xcodeproj">
            </BuildableReference>'''
open(os.path.join(scheme_dir, "BurmeseAI.xcscheme"), "w").write(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1500" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            {ref}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
   </TestAction>
   <LaunchAction buildConfiguration = "Release" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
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
''')
print("written", proj_dir)
