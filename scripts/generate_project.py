#!/usr/bin/env python3
"""Recreate the dependency-free Xcode project; no XcodeGen or CocoaPods required."""
from pathlib import Path
import hashlib
import json

ROOT = Path(__file__).resolve().parents[1]
objects = {}
def uid(key): return hashlib.sha256(key.encode()).hexdigest()[:24].upper()
def add(key, isa, **fields):
    ident = uid(key)
    objects[ident] = {'isa': isa, **fields}
    return ident

def file(path, kind):
    return add('file:' + path, 'PBXFileReference', lastKnownFileType=kind, path=path, sourceTree='<group>')

def config_list(key, base):
    refs = []
    for name in ['Debug', 'Release']:
        values = dict(base)
        if name == 'Debug':
            values.update(SWIFT_OPTIMIZATION_LEVEL='-Onone', DEBUG_INFORMATION_FORMAT='dwarf', ENABLE_TESTABILITY='YES', SWIFT_ACTIVE_COMPILATION_CONDITIONS='DEBUG', ONLY_ACTIVE_ARCH='YES')
        else:
            values.update(SWIFT_OPTIMIZATION_LEVEL='-O', DEBUG_INFORMATION_FORMAT='dwarf-with-dsym')
        refs.append(add(key + name, 'XCBuildConfiguration', buildSettings=values, name=name))
    return add(key + 'list', 'XCConfigurationList', buildConfigurations=refs, defaultConfigurationIsVisible=0, defaultConfigurationName='Release')

app_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'Musaidi').rglob('*.swift'))
shared_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'MusaidiAlarmShared').glob('*.swift'))
widget_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'MusaidiAlarmWidget').glob('*.swift'))
app_sources += shared_sources
test_sources = sorted(str(p.relative_to(ROOT)) for p in (ROOT / 'MusaidiTests').glob('*.swift'))
app_files = [file(p, 'sourcecode.swift') for p in app_sources]
widget_files = [file(p, 'sourcecode.swift') for p in widget_sources]
shared_files = [uid('file:' + p) for p in shared_sources]
test_files = [file(p, 'sourcecode.swift') for p in test_sources]
app_builds = [add('build:' + p, 'PBXBuildFile', fileRef=r) for p, r in zip(app_sources, app_files)]
widget_builds = [add('widgetbuild:' + p, 'PBXBuildFile', fileRef=r) for p, r in zip(widget_sources + shared_sources, widget_files + shared_files)]
test_builds = [add('testbuild:' + p, 'PBXBuildFile', fileRef=r) for p, r in zip(test_sources, test_files)]
assets = file('Musaidi/Resources/Assets.xcassets', 'folder.assetcatalog')
info = file('Musaidi/Resources/Info.plist', 'text.plist.xml')
resource = add('assetbuild', 'PBXBuildFile', fileRef=assets)
success_sound = file('Musaidi/Resources/save-confirmation.wav', 'audio.wav')
success_sound_build = add('success_sound_build', 'PBXBuildFile', fileRef=success_sound)
localized_info = add('localized_info_ar', 'PBXFileReference', lastKnownFileType='text.plist.strings', name='ar', path='Musaidi/Resources/ar.lproj/InfoPlist.strings', sourceTree='<group>')
localized_group = add('localized_info', 'PBXVariantGroup', children=[localized_info], name='InfoPlist.strings', sourceTree='<group>')
localized_build = add('localized_info_build', 'PBXBuildFile', fileRef=localized_group)
package = add('package', 'XCLocalSwiftPackageReference', relativePath='.')
core_app = add('core_app', 'XCSwiftPackageProductDependency', package=package, productName='MusaidiCore')
core_test = add('core_test', 'XCSwiftPackageProductDependency', package=package, productName='MusaidiCore')
app_link = add('app_link', 'PBXBuildFile', productRef=core_app)
test_link = add('test_link', 'PBXBuildFile', productRef=core_test)
app_product = add('app_product', 'PBXFileReference', explicitFileType='wrapper.application', includeInIndex=0, path='Musaidi.app', sourceTree='BUILT_PRODUCTS_DIR')
test_product = add('test_product', 'PBXFileReference', explicitFileType='wrapper.cfbundle', includeInIndex=0, path='MusaidiTests.xctest', sourceTree='BUILT_PRODUCTS_DIR')
widget_product = add('widget_product', 'PBXFileReference', explicitFileType='wrapper.app-extension', includeInIndex=0, path='MusaidiAlarmWidget.appex', sourceTree='BUILT_PRODUCTS_DIR')
products = add('products', 'PBXGroup', children=[app_product, test_product, widget_product], name='Products', sourceTree='<group>')
widget_info = file('MusaidiAlarmWidget/Info.plist', 'text.plist.xml')
widget_group = add('widget_group', 'PBXGroup', children=widget_files + [widget_info], name='MusaidiAlarmWidget', sourceTree='<group>')
app_group = add('app_group', 'PBXGroup', children=app_files + [assets, info, localized_group, success_sound], name='Musaidi', sourceTree='<group>')
test_group = add('test_group', 'PBXGroup', children=test_files, name='Tests', sourceTree='<group>')
main_group = add('main_group', 'PBXGroup', children=[app_group, widget_group, test_group, products], sourceTree='<group>')
base = dict(SDKROOT='iphoneos', IPHONEOS_DEPLOYMENT_TARGET='17.0', SWIFT_VERSION='5.0', CLANG_ENABLE_MODULES='YES', CLANG_ENABLE_OBJC_ARC='YES')
project_configs = config_list('projectconfig', base)
app_configs = config_list('appconfig', dict(PRODUCT_NAME='$(TARGET_NAME)', PRODUCT_BUNDLE_IDENTIFIER='com.personal.musaidi', CODE_SIGN_STYLE='Automatic', GENERATE_INFOPLIST_FILE='NO', INFOPLIST_FILE='Musaidi/Resources/Info.plist', ASSETCATALOG_COMPILER_APPICON_NAME='AppIcon', TARGETED_DEVICE_FAMILY='1', SUPPORTED_PLATFORMS='iphoneos iphonesimulator', SUPPORTS_MACCATALYST='NO', ENABLE_PREVIEWS='YES', LD_RUNPATH_SEARCH_PATHS=['$(inherited)', '@executable_path/Frameworks']))
test_configs = config_list('testconfig', dict(PRODUCT_NAME='$(TARGET_NAME)', PRODUCT_BUNDLE_IDENTIFIER='com.personal.musaidi.tests', CODE_SIGN_STYLE='Automatic', GENERATE_INFOPLIST_FILE='YES', TARGETED_DEVICE_FAMILY='1', SUPPORTED_PLATFORMS='iphoneos iphonesimulator', TEST_HOST='$(BUILT_PRODUCTS_DIR)/Musaidi.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Musaidi', BUNDLE_LOADER='$(TEST_HOST)', LD_RUNPATH_SEARCH_PATHS=['$(inherited)', '@executable_path/Frameworks', '@loader_path/Frameworks']))
widget_configs = config_list('widgetconfig', dict(PRODUCT_NAME='$(TARGET_NAME)', PRODUCT_BUNDLE_IDENTIFIER='com.personal.musaidi.alarms', CODE_SIGN_STYLE='Automatic', GENERATE_INFOPLIST_FILE='NO', INFOPLIST_FILE='MusaidiAlarmWidget/Info.plist', IPHONEOS_DEPLOYMENT_TARGET='26.0', APPLICATION_EXTENSION_API_ONLY='YES', SKIP_INSTALL='YES', TARGETED_DEVICE_FAMILY='1', SUPPORTED_PLATFORMS='iphoneos iphonesimulator', SUPPORTS_MACCATALYST='NO', LD_RUNPATH_SEARCH_PATHS=['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']))
def phase(key, isa, files):
    return add(key, isa, buildActionMask=2147483647, files=files, runOnlyForDeploymentPostprocessing=0)
widget_phases = [phase('widget_sources', 'PBXSourcesBuildPhase', widget_builds), phase('widget_frameworks', 'PBXFrameworksBuildPhase', []), phase('widget_resources', 'PBXResourcesBuildPhase', [])]
widget_target = add('widget_target', 'PBXNativeTarget', buildConfigurationList=widget_configs, buildPhases=widget_phases, buildRules=[], dependencies=[], name='MusaidiAlarmWidget', productName='MusaidiAlarmWidget', productReference=widget_product, productType='com.apple.product-type.app-extension')
widget_proxy = add('widget_proxy', 'PBXContainerItemProxy', containerPortal=uid('project'), proxyType=1, remoteGlobalIDString=widget_target, remoteInfo='MusaidiAlarmWidget')
widget_dependency = add('widget_dependency', 'PBXTargetDependency', target=widget_target, targetProxy=widget_proxy)
widget_embed = add('widget_embed', 'PBXBuildFile', fileRef=widget_product, settings={'ATTRIBUTES': ['RemoveHeadersOnCopy']})
embed_phase = add('embed_extensions', 'PBXCopyFilesBuildPhase', buildActionMask=2147483647, dstPath='', dstSubfolderSpec=13, files=[widget_embed], name='Embed App Extensions', runOnlyForDeploymentPostprocessing=0)
app_phases = [phase('app_sources', 'PBXSourcesBuildPhase', app_builds), phase('app_frameworks', 'PBXFrameworksBuildPhase', [app_link]), phase('app_resources', 'PBXResourcesBuildPhase', [resource, localized_build, success_sound_build]), embed_phase]
test_phases = [phase('test_sources', 'PBXSourcesBuildPhase', test_builds), phase('test_frameworks', 'PBXFrameworksBuildPhase', [test_link]), phase('test_resources', 'PBXResourcesBuildPhase', [])]
app_target = add('app_target', 'PBXNativeTarget', buildConfigurationList=app_configs, buildPhases=app_phases, buildRules=[], dependencies=[widget_dependency], name='Musaidi', packageProductDependencies=[core_app], productName='Musaidi', productReference=app_product, productType='com.apple.product-type.application')
proxy = add('proxy', 'PBXContainerItemProxy', containerPortal=uid('project'), proxyType=1, remoteGlobalIDString=app_target, remoteInfo='Musaidi')
dependency = add('test_dependency', 'PBXTargetDependency', target=app_target, targetProxy=proxy)
test_target = add('test_target', 'PBXNativeTarget', buildConfigurationList=test_configs, buildPhases=test_phases, buildRules=[], dependencies=[dependency], name='MusaidiTests', packageProductDependencies=[core_test], productName='MusaidiTests', productReference=test_product, productType='com.apple.product-type.bundle.unit-test')
project = add('project', 'PBXProject', attributes={'BuildIndependentTargetsInParallel': 'NO', 'LastUpgradeCheck': '1600', 'TargetAttributes': {app_target: {'CreatedOnToolsVersion': '16.0'}, test_target: {'CreatedOnToolsVersion': '16.0', 'TestTargetID': app_target}, widget_target: {'CreatedOnToolsVersion': '26.0'}}}, buildConfigurationList=project_configs, compatibilityVersion='Xcode 14.0', developmentRegion='ar', hasScannedForEncodings=0, knownRegions=['ar', 'en', 'Base'], mainGroup=main_group, packageReferences=[package], productRefGroup=products, projectDirPath='', projectRoot='', targets=[app_target, test_target, widget_target])

def encode(value, depth=0):
    pad = '\t' * depth
    if isinstance(value, dict):
        return '{\n' + ''.join('\t' * (depth + 1) + json.dumps(str(k)) + ' = ' + encode(v, depth + 1) + ';\n' for k, v in value.items()) + pad + '}'
    if isinstance(value, list):
        return '(' + ', '.join(encode(v, depth + 1) for v in value) + ')'
    if isinstance(value, int): return str(value)
    return json.dumps(value, ensure_ascii=False)

project_dir = ROOT / 'Musaidi.xcodeproj'
project_dir.mkdir(exist_ok=True)
(project_dir / 'project.pbxproj').write_text('// !$*UTF8*$!\n' + encode({'archiveVersion': 1, 'classes': {}, 'objectVersion': 56, 'objects': objects, 'rootObject': project}) + '\n')
schemes = project_dir / 'xcshareddata/xcschemes'
schemes.mkdir(parents=True, exist_ok=True)
app_ref = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{app_target}" BuildableName="Musaidi.app" BlueprintName="Musaidi" ReferencedContainer="container:Musaidi.xcodeproj"/>'
test_ref = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{test_target}" BuildableName="MusaidiTests.xctest" BlueprintName="MusaidiTests" ReferencedContainer="container:Musaidi.xcodeproj"/>'
(schemes / 'Musaidi.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
+ <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{app_ref}</BuildActionEntry></BuildActionEntries></BuildAction>
+ <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO" parallelizable="NO">{test_ref}</TestableReference></Testables></TestAction>
+ <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{app_ref}</BuildableProductRunnable></LaunchAction>
+ <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{app_ref}</BuildableProductRunnable></ProfileAction>
+ <AnalyzeAction buildConfiguration="Debug"/>
+ <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
'''.replace('\n+ ', '\n  '))
print(f'Generated {len(app_sources)} app sources and {len(test_sources)} test sources.')
