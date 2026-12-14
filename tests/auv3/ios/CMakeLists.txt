cmake_minimum_required(VERSION 3.27)
project(AUv3SimulatorTests LANGUAGES C CXX OBJC OBJCXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_OBJCXX_STANDARD 17)
add_subdirectory(../../.. wrapper EXCLUDE_FROM_ALL)
file(GLOB test_sources CONFIGURE_DEPENDS "*.mm")
foreach(source IN LISTS test_sources)
    get_filename_component(name "${source}" NAME_WE)
    add_executable(${name} MACOSX_BUNDLE "${source}"
            ../../../src/detail/auv3/auv3_audiounit.mm
            ../../../src/detail/auv3/auv3_parameters.mm
            ../../../src/detail/auv3/auv3_channellayout.mm
            ../../../src/detail/auv3/process.mm
            ../../../src/detail/os/macos.mm)
    set_target_properties(${name} PROPERTIES
            XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "org.clap-wrapper.tests.${name}"
            XCODE_ATTRIBUTE_CURRENT_PROJECT_VERSION 1
            XCODE_ATTRIBUTE_MARKETING_VERSION 1.0
            XCODE_ATTRIBUTE_GENERATE_INFOPLIST_FILE YES)
    target_compile_definitions(${name} PRIVATE STATICALLY_LINKED_CLAP_ENTRY=1
            CLAP_WRAPPER_AUV3_LARGEST_VIEW_ONLY=0 CLAP_WRAPPER_AUV3_MIN_VIEW_HEIGHT=0)
    target_compile_options(${name} PRIVATE -fobjc-arc)
    target_link_libraries(${name} PRIVATE clap-wrapper-shared-detail
            "-framework CoreGraphics" "-framework UIKit" "-framework CoreAudioKit" "-framework AudioToolbox"
            "-framework AVFoundation" "-framework CoreMIDI" "-framework CoreAudio" "-framework Foundation")
endforeach()
