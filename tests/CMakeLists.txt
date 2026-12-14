add_subdirectory(clap-first-example)
add_subdirectory(standalone-asio)

if (APPLE)
    add_subdirectory(clap-macos-embedded)
endif()

if (CMAKE_SYSTEM_NAME STREQUAL "Darwin")
    add_subdirectory(auv3)
endif()
