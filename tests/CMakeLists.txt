add_subdirectory(clap-first-example)
add_subdirectory(standalone-asio)

# Exercise the AU preset adapter without launching an iOS host.
if (CMAKE_SYSTEM_NAME STREQUAL "Darwin")
    add_executable(auv3-presets auv3/presets.mm)
    set_target_properties(auv3-presets PROPERTIES OBJCXX_STANDARD 17)
    target_compile_options(auv3-presets PRIVATE -fobjc-arc)
    target_link_libraries(auv3-presets PRIVATE clap-wrapper-shared-detail "-framework AudioToolbox" "-framework Foundation")
    add_custom_target(check-auv3-presets COMMAND auv3-presets)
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
