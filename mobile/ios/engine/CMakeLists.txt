cmake_minimum_required(VERSION 3.22)
project(osmium_ios_engine LANGUAGES C CXX OBJC OBJCXX)

if(NOT CMAKE_SYSTEM_NAME STREQUAL "iOS" OR NOT CMAKE_OSX_ARCHITECTURES STREQUAL "arm64")
    message(FATAL_ERROR "Configure this target for the arm64 iPhoneOS SDK")
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

get_filename_component(REPO "${CMAKE_CURRENT_SOURCE_DIR}/../../.." ABSOLUTE)
set(MOBILE "${REPO}/mobile/android/app/src/main/cpp")
set(APPLE "${REPO}/mac/macos/engine")
set(MBEDTLS "${REPO}/mobile/third_party/mbedtls")
if(NOT EXISTS "${MBEDTLS}/CMakeLists.txt")
    message(FATAL_ERROR "Run git submodule update --init --recursive from the repository root")
endif()
if(NOT EXISTS "${OSMIUM_MEDIA_PREFIX}/include/libavcodec/avcodec.h")
    message(FATAL_ERROR "Build the iOS media libraries with scripts/build-ios-engine.sh")
endif()

set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/lib")
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(ENABLE_TESTING OFF CACHE BOOL "" FORCE)
set(ENABLE_PROGRAMS OFF CACHE BOOL "" FORCE)
set(USE_SHARED_MBEDTLS_LIBRARY OFF CACHE BOOL "" FORCE)
set(USE_STATIC_MBEDTLS_LIBRARY ON CACHE BOOL "" FORCE)
set(MBEDTLS_FATAL_WARNINGS OFF CACHE BOOL "" FORCE)
set(OPUS_BUILD_SHARED_LIBRARY OFF CACHE BOOL "" FORCE)
set(OPUS_BUILD_TESTING OFF CACHE BOOL "" FORCE)
set(OPUS_BUILD_PROGRAMS OFF CACHE BOOL "" FORCE)
set(SDL_SHARED OFF CACHE BOOL "" FORCE)
set(SDL_STATIC ON CACHE BOOL "" FORCE)
set(SDL_TEST_LIBRARY OFF CACHE BOOL "" FORCE)
set(SDL_TESTS OFF CACHE BOOL "" FORCE)
set(SDL_EXAMPLES OFF CACHE BOOL "" FORCE)
set(SDL_INSTALL OFF CACHE BOOL "" FORCE)

add_subdirectory("${MBEDTLS}" mbedtls EXCLUDE_FROM_ALL)
add_subdirectory("${REPO}/native/deps/opus" opus EXCLUDE_FROM_ALL)
add_subdirectory("${REPO}/native/deps/sdl3" sdl3 EXCLUDE_FROM_ALL)

add_library(osmium_ios_engine STATIC
    IosSoftwareVideoDecoder.cpp
    "${APPLE}/AppleVideoDecoder.cpp"
    "${MOBILE}/MobileCrypto.cpp"
    "${MOBILE}/MobileTransport.cpp"
    "${MOBILE}/VideoReassembler.cpp"
    "${MOBILE}/AndroidAudioEngine.cpp"
    "${MOBILE}/OsmiumMobileApi.cpp"
)
set_target_properties(osmium_ios_engine PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(osmium_ios_engine PRIVATE OSMIUM_MOBILE_IOS=1)
target_include_directories(osmium_ios_engine PRIVATE
    . "${APPLE}" "${APPLE}/compat" "${MOBILE}"
    "${REPO}/native/osmium-engine/include" "${OSMIUM_MEDIA_PREFIX}/include"
)
target_link_libraries(osmium_ios_engine PRIVATE opus mbedcrypto SDL3::SDL3-static)
