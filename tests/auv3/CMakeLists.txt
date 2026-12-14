# Run AUv3 checks on the build Mac with a statically linked test CLAP.
enable_language(OBJCXX)
add_library(auv3-test-support STATIC
        ../../src/detail/auv3/auv3_audiounit.mm
        ../../src/detail/auv3/auv3_parameters.mm
        ../../src/detail/auv3/auv3_channellayout.mm
        ../../src/detail/auv3/process.mm
        ../../src/detail/os/macos.mm)
set_target_properties(auv3-test-support PROPERTIES OBJCXX_STANDARD 17)
target_compile_definitions(auv3-test-support PRIVATE STATICALLY_LINKED_CLAP_ENTRY=1)
target_compile_options(auv3-test-support PUBLIC -fobjc-arc)
target_link_libraries(auv3-test-support PUBLIC clap-wrapper-shared-detail
        "-framework AppKit" "-framework CoreAudioKit" "-framework AudioToolbox"
        "-framework AVFoundation" "-framework CoreMIDI" "-framework CoreAudio" "-framework Foundation")

# Each translation unit is a separate executable with its own plugin entry point.
add_custom_target(auv3-tests)
file(GLOB test_sources CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/*.mm")
foreach(source IN LISTS test_sources)
    get_filename_component(name "${source}" NAME_WE)
    string(REPLACE "_" "-" target "auv3-${name}")
    add_executable(${target} "${source}")
    set_target_properties(${target} PROPERTIES OBJCXX_STANDARD 17)
    target_link_libraries(${target} PRIVATE auv3-test-support)
    add_dependencies(auv3-tests ${target})
    add_test(NAME ${target} COMMAND ${target})
    add_custom_target(check-${target} COMMAND ${target})
endforeach()
