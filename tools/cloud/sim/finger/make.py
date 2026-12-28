"""Finger.swift を動かすための、Xcodeの入れ物(Finger.xcodeproj)を作る。 python3 make.py 作る場所"""
import shutil, sys
from pathlib import Path
D = Path(sys.argv[1]); P = D / 'Finger.xcodeproj'; (P / 'xcshareddata/xcschemes').mkdir(parents=True, exist_ok=True); shutil.copy(Path(__file__).with_name('Finger.swift'), D / 'Finger.swift')
S = 'ALWAYS_SEARCH_USER_PATHS = NO; CODE_SIGN_IDENTITY = "-"; CODE_SIGN_STYLE = Manual; ENABLE_USER_SCRIPT_SANDBOXING = NO; GENERATE_INFOPLIST_FILE = YES; IPHONEOS_DEPLOYMENT_TARGET = 18.4; ONLY_ACTIVE_ARCH = YES; PRODUCT_BUNDLE_IDENTIFIER = com.yoshihama.finger; PRODUCT_NAME = "$(TARGET_NAME)"; SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphonesimulator iphoneos"; SWIFT_VERSION = 5.0; TARGETED_DEVICE_FAMILY = "1,2";'
(P / 'project.pbxproj').write_text('''// !$*UTF8*$!
{ archiveVersion = 1; classes = {}; objectVersion = 56; objects = {
F01 = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Finger.swift; sourceTree = "<group>"; };
F02 = {isa = PBXBuildFile; fileRef = F01; };
F03 = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = Finger.xctest; sourceTree = BUILT_PRODUCTS_DIR; };
F05 = {isa = PBXGroup; children = (F01, F06, ); sourceTree = "<group>"; };
F06 = {isa = PBXGroup; children = (F03, ); name = Products; sourceTree = "<group>"; };
F07 = {isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (F02, ); runOnlyForDeploymentPostprocessing = 0; };
F08 = {isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; };
F04 = {isa = PBXNativeTarget; buildConfigurationList = F11; buildPhases = (F07, F08, ); buildRules = (); dependencies = (); name = Finger; productName = Finger; productReference = F03; productType = "com.apple.product-type.bundle.ui-testing"; };
F09 = {isa = PBXProject; attributes = {BuildIndependentTargetsInParallel = 1; }; buildConfigurationList = F12; compatibilityVersion = "Xcode 14.0"; developmentRegion = ja; hasScannedForEncodings = 0; knownRegions = (ja, Base, ); mainGroup = F05; productRefGroup = F06; projectDirPath = ""; projectRoot = ""; targets = (F04, ); };
F10 = {isa = XCBuildConfiguration; buildSettings = {SDKROOT = iphoneos; }; name = Debug; };
F13 = {isa = XCBuildConfiguration; buildSettings = {''' + S + '''}; name = Debug; };
F11 = {isa = XCConfigurationList; buildConfigurations = (F13, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug; };
F12 = {isa = XCConfigurationList; buildConfigurations = (F10, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug; };
}; rootObject = F09; }
''', 'utf8')
R = '<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="F04" BuildableName="Finger.xctest" BlueprintName="Finger" ReferencedContainer="container:Finger.xcodeproj"></BuildableReference>'
(P / 'xcshareddata/xcschemes/Finger.xcscheme').write_text('<?xml version="1.0" encoding="UTF-8"?>\n<Scheme LastUpgradeVersion="1600" version="1.7"><BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="NO">' + R + '</BuildActionEntry></BuildActionEntries></BuildAction><TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.PosixSpawn" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">' + R + '</TestableReference></Testables></TestAction></Scheme>\n', 'utf8')
print('作りました', P)
