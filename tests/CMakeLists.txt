add_subdirectory(clap-first-example)
add_subdirectory(standalone-asio)

if (CMAKE_SYSTEM_NAME STREQUAL "Darwin")
    enable_language(OBJCXX)

    # Exercise the AU preset adapter without launching an iOS host.
    add_executable(auv3-presets auv3/presets.mm)
    set_target_properties(auv3-presets PROPERTIES OBJCXX_STANDARD 17)
    target_compile_options(auv3-presets PRIVATE -fobjc-arc)
    target_link_libraries(auv3-presets PRIVATE clap-wrapper-shared-detail "-framework AudioToolbox" "-framework Foundation")
    add_custom_target(check-auv3-presets COMMAND auv3-presets)

    # Drive the actual AU view controller with a statically linked CLAP and an offscreen window.
    add_executable(auv3-editor-attachment EXCLUDE_FROM_ALL
            auv3/editor_attachment.mm
            ../src/detail/auv3/auv3_audiounit.mm
            ../src/detail/auv3/auv3_parameters.mm
            ../src/detail/auv3/auv3_channellayout.mm
            ../src/detail/auv3/process.mm
            ../src/detail/os/macos.mm)
    set_target_properties(auv3-editor-attachment PROPERTIES OBJCXX_STANDARD 17)
    target_compile_definitions(auv3-editor-attachment PRIVATE STATICALLY_LINKED_CLAP_ENTRY=1)
    target_compile_options(auv3-editor-attachment PRIVATE -fobjc-arc)
    target_link_libraries(auv3-editor-attachment PRIVATE clap-wrapper-shared-detail
            "-framework AppKit" "-framework CoreAudioKit" "-framework AudioToolbox"
            "-framework AVFoundation" "-framework CoreMIDI" "-framework CoreAudio" "-framework Foundation")
    add_custom_target(check-auv3-editor-attachment COMMAND auv3-editor-attachment)
endif()

if (APPLE)
    add_subdirectory(clap-macos-embedded)
endif()

# Run the iOS sizing logic against Core Audio on the build Mac without an app or device.
if (CMAKE_SYSTEM_NAME STREQUAL "Darwin")
    add_executable(auv3-view-configurations auv3/view_configurations.mm)
    set_target_properties(auv3-view-configurations PROPERTIES OBJCXX_STANDARD 17)
    target_compile_options(auv3-view-configurations PRIVATE -fobjc-arc)
    target_include_directories(auv3-view-configurations PRIVATE ../src)
    target_link_libraries(auv3-view-configurations PRIVATE clap "-framework CoreAudioKit" "-framework Foundation")
    add_custom_target(check-auv3-view-configurations COMMAND auv3-view-configurations)
endif()
