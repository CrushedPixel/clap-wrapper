add_subdirectory(clap-first-example)
add_subdirectory(standalone-asio)

if (CMAKE_SYSTEM_NAME STREQUAL "Darwin")
    # Drive the actual AU view controller with a statically linked CLAP and an offscreen window.
    enable_language(OBJCXX)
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
